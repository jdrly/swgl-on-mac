#!/bin/bash
# Checks the game's icon and name in the Mac driver (patches/winemac-app-icon.patch) without Wine or
# macOS; needs only a C compiler ($CC). Two functions cut out of the patch run on their own:
#   swgl_app_icon_path      with a readable file, a missing one, an empty SWGL_APP_ICON and none
#   swgl_set_app_identity   on a stand-in LaunchServices, with each part of it missing in turn, and
#                           with a readable, a missing, an empty and no SWGL_APP_BUNDLE
# and the patch must set the identity before the process becomes a foreground app, when the Dock
# reads it. Each check runs again on a control without its guard, which must fail.
#
#   scripts/test-winemac-app-icon.sh
set -eu
cd "$(dirname "$0")/.."
PATCH=patches/winemac-app-icon.patch
W="$(mktemp -d)"
trap 'rm -rf "$W"' EXIT
cut_out() { sed -n "/^+static .*$1(.*)\$/,/^+}\$/s/^+//p" "$PATCH"; }

{
  printf '#include <stdio.h>\n#include <stdlib.h>\n#include <unistd.h>\n'
  cut_out swgl_app_icon_path
  printf 'int main(void) { const char *p = swgl_app_icon_path(); puts(p ? p : "none"); return 0; }\n'
} >"$W/icon.c"
sed 's/ && !access(path, R_OK)//' "$W/icon.c" >"$W/icon-control.c"

# The stand-in prints what LaunchServices is told: "<key>=<value>" lines.
{
  cat <<'EOF_C'
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#define RTLD_LAZY 1
#define RTLD_LOCAL 4
#define CFSTR(s) (s)
#define kCFStringEncodingUTF8 0
typedef const void *CFTypeRef, *CFDictionaryRef;
typedef const char *CFStringRef;
static const char *missing;
static int strings;
static CFStringRef key = "name";
static CFStringRef CFStringCreateWithFileSystemRepresentation(void *a, const char *s) { (void)a; strings++; return s; }
static CFStringRef CFStringCreateWithCString(void *a, const char *s, int e) { (void)a; (void)e; strings++; return s; }
static void CFRelease(CFTypeRef s) { (void)s; strings--; }
static CFTypeRef get_asn_stub(void) { return strcmp(missing, "asn") ? "asn" : NULL; }
static int32_t set_item_stub(int32_t session, CFTypeRef asn, CFStringRef k, CFTypeRef value, CFDictionaryRef *info)
{
    if (session == -2 && !strcmp(asn, "asn") && !info) printf("%s=%s\n", k, (const char *)value);
    return 0;
}
static void *dlopen(const char *path, int mode) { (void)path; (void)mode; return strcmp(missing, "lib") ? &strings : NULL; }
static void *dlsym(void *lib, const char *name)
{
    (void)lib;
    if (!strcmp(missing, name)) return NULL;
    if (!strcmp(name, "_LSGetCurrentApplicationASN")) return get_asn_stub;
    if (!strcmp(name, "_LSSetApplicationInformationItem")) return set_item_stub;
    return strcmp(name, "_kLSDisplayNameKey") ? NULL : &key;
}
EOF_C
  cut_out swgl_set_app_identity
  cat <<'EOF_C'
int main(int argc, char **argv)
{
    missing = argc > 1 ? argv[1] : "";
    if (!strcmp(missing, "key")) key = NULL;
    swgl_set_app_identity("SWG Legends");
    return strings;
}
EOF_C
} >"$W/identity.c"
sed '/^    if (!get_asn || /s/.*/    asn = get_asn();/' "$W/identity.c" >"$W/identity-control.c"
sed 's/ || access(bundle, R_OK | X_OK)//' "$W/identity.c" >"$W/bundle-control.c"

for t in icon icon-control identity identity-control bundle-control; do
  if [ "$t" = icon-control ]; then ! cmp -s "$W/icon.c" "$W/$t.c"; elif [ "$t" != icon ] && [ "$t" != identity ]; then ! cmp -s "$W/identity.c" "$W/$t.c"; fi ||
    { echo "$t is the same as the driver" >&2; exit 1; }
  "${CC:-cc}" -std=gnu99 -Wall -Wextra -Werror -o "$W/$t" "$W/$t.c"
done
touch "$W/app.icns"; mkdir "$W/SWG Legends.app"

icon_ok() { # <program>
  [ "$(SWGL_APP_ICON="$W/app.icns" "$1")" = "$W/app.icns" ] &&
    [ "$(SWGL_APP_ICON="$W/missing.icns" "$1")" = none ] &&
    [ "$(SWGL_APP_ICON="" "$1")" = none ] &&
    [ "$(unset SWGL_APP_ICON; "$1")" = none ]
}
identity() { # <bundle> <bundle ID> <program> [missing part]
  SWGL_APP_BUNDLE="$1" SWGL_APP_BUNDLE_ID="$2" "$3" ${4:+"$4"} 2>/dev/null
}
identity_ok() { # <program>
  local b="$W/SWG Legends.app" m
  [ "$(identity "$b" the.id "$1")" = "name=SWG Legends
LSBundlePath=$b
CFBundleIdentifier=the.id" ] || return 1
  [ "$(identity "$b" "" "$1")" = "name=SWG Legends
LSBundlePath=$b" ] || return 1
  for m in lib _LSGetCurrentApplicationASN _LSSetApplicationInformationItem _kLSDisplayNameKey key asn; do
    m="$(identity "$b" the.id "$1" "$m")" || return 1   # a crash
    [ -z "$m" ] || return 1
  done
}
bundle_ok() { # <program>
  [ "$(identity "$W/missing.app" the.id "$1")" = "name=SWG Legends" ] &&
    [ "$(identity "" the.id "$1")" = "name=SWG Legends" ] &&
    [ "$(unset SWGL_APP_BUNDLE SWGL_APP_BUNDLE_ID; "$1")" = "name=SWG Legends" ]
}
order_ok() { # <patch>: the call, then setActivationPolicy, with nothing between them
  awk '/^\+.*if \(appName\) swgl_set_app_identity\(/ { getline; found = /^ .*setActivationPolicy:NSApplicationActivationPolicyRegular/ }
    END { exit !found }' "$1"
}
awk '/^\+.*if \(appName\) swgl_set_app_identity\(/ { held = $0; getline; print; print held; next } { print }' "$PATCH" >"$W/order-control"

failures=0
check() { # check <description> <check> <driver> <control>
  if ! "$2" "$3"; then echo "FAIL  $1"; failures=$((failures + 1))
  elif "$2" "$4" 2>/dev/null; then echo "FAIL  $1: the control passed"; failures=$((failures + 1))
  else echo "ok    $1"; fi
}
check "the icon: a readable SWGL_APP_ICON, else the exe's" icon_ok "$W/icon" "$W/icon-control"
check "the identity: name, bundle and identifier; nothing without a part of LaunchServices" identity_ok "$W/identity" "$W/identity-control"
check "the identity: the name alone without a readable bundle" bundle_ok "$W/identity" "$W/bundle-control"
check "the identity is set right before the process becomes a foreground app" order_ok "$PATCH" "$W/order-control"
[ "$failures" = 0 ] && echo "all passed" || { echo "$failures failed"; exit 1; }
