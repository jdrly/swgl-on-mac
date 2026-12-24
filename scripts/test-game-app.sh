#!/bin/bash
# Checks the game's bundle, icon and name (ensure_game_bundle, enable_game_mode and
# game_app_identity in src/common.sh) by starting the game through the wine shim in a sandbox. Wine,
# lsregister and the user's temporary folder are stand-ins: nothing touches the real Application
# Support, LaunchServices or Game Mode links. Runs on macOS, and on Linux with stand-ins for the
# macOS tools the shim calls.
#
#   scripts/test-game-app.sh
set -u
cd "$(dirname "$0")/.." || exit 1
SANDBOX="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$SANDBOX"' EXIT
export HOME="$SANDBOX/home" SWGL_HOME="$SANDBOX/support" SWGL_TEST_LSREGISTER="$SANDBOX/lsregister"
export PATH="$SANDBOX/bin:$PATH" SANDBOX
RES="$SANDBOX/SWGL on Mac.app/Contents/Resources"
GM="$SWGL_HOME/GameMode"
APP="$GM/SWG Legends.app"
OLD="$GM/SWGLGame.app"
ID=io.github.jdrly.swglonmac.swglegends
LOADER="$RES/wine/lib/wine/x86_64-unix/wine"
mkdir -p "$HOME" "$GM" "$SWGL_HOME/Game" "$SWGL_HOME/Prefix" "$SANDBOX/bin" "$SANDBOX/tmp" "$RES/bin" "$RES/gamemode" "$RES/tools" \
  "$RES/wine/bin" "${LOADER%/*}"

stub() { cat >"$1"; chmod 755 "$1"; }
cp src/common.sh "$RES/common.sh"
stub "$RES/bin/wine" <src/wine-shim.sh
sed 's/@VERSION@/1.0/g' src/gamemode-Info.plist >"$RES/gamemode/Info.plist"
echo "wine test app 1.0" >"$RES/VERSIONS"
echo "the app's icon" >"$RES/AppIcon.icns"
echo loader >"$LOADER"; chmod 755 "$LOADER"
echo ntdll >"${LOADER%/*}/ntdll.so"
# A saved password makes the shim run the DPAPI helper before the game.
echo dpapi >"$RES/tools/swgl-dpapi.exe"
echo "loginClientEncHashedPassword=blob" >"$SWGL_HOME/Game/legends.cfg"
# Wine: one line per program, "<program>|<icon>|<name>|<bundle>|<bundle ID>|<WINEDLLPATH>".
stub "$RES/wine/bin/wine" <<'STUB'
#!/bin/bash
echo "${1##*[/\\]}|${SWGL_APP_ICON-none}|${SWGL_APP_NAME-none}|${SWGL_APP_BUNDLE-none}|${SWGL_APP_BUNDLE_ID-none}|${WINEDLLPATH-none}" >>"$SANDBOX/seen"
STUB
# lsregister: "<option> <bundle> <the icon it had then>".
stub "$SANDBOX/lsregister" <<'STUB'
#!/bin/bash
echo "$1 $2 $(cat "$2/Contents/Resources/app.icns" 2>/dev/null || echo "no icon")" >>"$SANDBOX/registered"
[ ! -e "$SANDBOX/lsregister-fails" ]
STUB
stub "$SANDBOX/bin/getconf" <<'STUB'
#!/bin/bash
echo "$SANDBOX/tmp/"
STUB
if [ "$(uname -s)" != Darwin ]; then
  stub "$SANDBOX/bin/cp" <<'STUB'
#!/bin/bash
[ "$1" != -c ] || shift
exec /bin/cp "$@"
STUB
  stub "$SANDBOX/bin/stat" <<'STUB'
#!/bin/bash
[ "$1" = -f ] || exec /usr/bin/stat "$@"
f=${2//%Fm/%.9Y}; f=${f//%z/%s}; f=${f//%m/%Y}
exec /usr/bin/stat -c "$f" "$3"
STUB
fi

failures=0
check() { # check <description> '<condition>': the whole condition, evaluated as one
  if eval "$2"; then echo "ok    $1"; else echo "FAIL  $1"; failures=$((failures + 1)); fi
}
start() { # start [program]: through the shim, from an environment that has the variables already
  rm -f "$SANDBOX/seen" "$SANDBOX/registered"
  ( cd "$SWGL_HOME/Game" && SWGL_APP_ICON=stale SWGL_APP_NAME=stale SWGL_APP_BUNDLE=stale SWGL_APP_BUNDLE_ID=stale \
      /bin/bash "$RES/bin/wine" "${1:-SwgClient_r.exe}" )
}
seen() { grep "^$1|" "$SANDBOX/seen"; }
registered() { cat "$SANDBOX/registered" 2>/dev/null; }
bundle_ok() { # the bundle is complete and is this app's
  local c="$APP/Contents" exe="${1:-SwgClient_r.exe}"
  [ -x "$c/MacOS/$exe" ] && cmp -s "$LOADER" "$c/MacOS/$exe" && [ "$(readlink "$c/MacOS/ntdll.so")" = "${LOADER%/*}/ntdll.so" ] &&
    cmp -s "$RES/AppIcon.icns" "$c/Resources/app.icns" && [ "$(ls -A "$GM")" = "SWG Legends.app" ] &&
    grep -qF "<key>CFBundleExecutable</key><string>$exe</string>" "$c/Info.plist" &&
    grep -qF "<key>CFBundleIconFile</key><string>app.icns</string>" "$c/Info.plist" &&
    grep -qF "<key>CFBundleIdentifier</key><string>$ID</string>" "$c/Info.plist" &&
    grep -qF "<key>CFBundleName</key><string>SWG Legends</string>" "$c/Info.plist" &&
    grep -qF "<key>CFBundleDisplayName</key><string>SWG Legends</string>" "$c/Info.plist" &&
    grep -qF "<key>LSSupportsGameMode</key><true/>" "$c/Info.plist" &&
    grep -qF "<key>GCSupportsGameMode</key><true/>" "$c/Info.plist" && ! grep -q @ "$c/Info.plist"
}
# shellcheck disable=SC2034 # read in check's conditions
{
  IDENTITY="$RES/AppIcon.icns|SWG Legends|$APP|$ID"
  NONE="none|none|none|none"
  REGISTERED="-f $APP the app's icon"
}
old_bundle() { # as 0.1.1 made it: another name and identifier, no icon
  mkdir -p "$OLD/Contents/MacOS"
  echo '<key>CFBundleIdentifier</key><string>io.github.jdrly.swglonmac.game</string>' >"$OLD/Contents/Info.plist"
}

# First start, over 0.1.1's bundle
old_bundle
start
check "first start: the bundle has the icon, the name and its own identifier" bundle_ok
check "first start: registered once with its icon in place, the former bundle unregistered and removed" \
  '[ "$(registered)" = "$REGISTERED
-u $OLD no icon" ] && [ ! -e "$OLD" ]'
check "first start: the game gets its icon, name and bundle, and WINEDLLPATH" \
  '[ "$(seen SwgClient_r.exe)" = "SwgClient_r.exe|$IDENTITY|$RES/wine/lib/wine" ]'
check "first start: the registry and DPAPI helpers get none of them" \
  '[ "$(seen reg | sort -u)" = "reg|$NONE|none" ] && [ "$(seen swgl-dpapi.exe)" = "swgl-dpapi.exe|$NONE|none" ]'
check "first start: Wine's link starts the game from the bundle" \
  '[ "$(readlink "$SANDBOX"/tmp/winetemp-*/wine)" = "$APP/Contents/MacOS/SwgClient_r.exe" ]'
if [ -x /usr/bin/plutil ]; then check "the Info.plist is valid" 'plutil -lint -s "$APP/Contents/Info.plist"'; fi

start
check "next start: the bundle is left as it is, nothing registered" 'bundle_ok && [ -z "$(registered)" ]'
start SwgClientSetup_r.exe
check "the game's setup program gets none of them" '[ "$(seen SwgClientSetup_r.exe)" = "SwgClientSetup_r.exe|$NONE|none" ]'
old_bundle
start
check "a former bundle beside a current one goes too" 'bundle_ok && [ "$(registered)" = "-u $OLD no icon" ]'

# Game Mode off
rm -rf "$APP" "$SANDBOX"/tmp/winetemp-*
echo GAME_MODE=off >"$SWGL_HOME/settings.conf"
start
check "Game Mode off: the bundle is there for the icon and name, registered" 'bundle_ok && [ "$(registered)" = "$REGISTERED" ]'
check "Game Mode off: the game gets them, but doesn't run from the bundle" \
  '[ "$(seen SwgClient_r.exe)" = "SwgClient_r.exe|$IDENTITY|none" ] && [ -z "$(ls -A "$SANDBOX/tmp")" ]'
rm "$SWGL_HOME/settings.conf"

# What makes the bundle stale
repaired() { # repaired <description>: the next start makes the bundle again and registers it once
  if [ "$1" != "the app's Wine changed" ] && bundle_ok; then echo "FAIL  $1: the check doesn't see it"; failures=$((failures + 1)); fi
  start
  check "made again and registered: $1" 'bundle_ok && [ "$(registered | grep -c "^-f $APP ")" = 1 ]'
}
rm "$APP/Contents/Resources/app.icns"; repaired "its icon is missing"
echo "another icon" >"$RES/AppIcon.icns"; repaired "the app's icon changed"
echo "the app's icon" >"$RES/AppIcon.icns"; repaired "the app's icon changed back"
grep -v CFBundleIconFile "$APP/Contents/Info.plist" >"$SANDBOX/plist"; cat "$SANDBOX/plist" >"$APP/Contents/Info.plist"
repaired "its Info.plist names no icon"
sed 's/@VERSION@/1.1/g' src/gamemode-Info.plist >"$RES/gamemode/Info.plist"
start
check "made again and registered: the app's version changed" \
  'bundle_ok && grep -q "<string>1.1</string>" "$APP/Contents/Info.plist" && [ "$(registered)" = "$REGISTERED" ]'
echo "another loader" >"$LOADER"; repaired "the app's Wine changed"
start SwgClient_Latest-x64.exe
check "another client: the bundle's program takes its name" 'bundle_ok SwgClient_Latest-x64.exe && [ "$(registered)" = "$REGISTERED" ]'

# Failures
rm -rf "$APP"; touch "$SANDBOX/lsregister-fails"
start; first="$(registered)"
rm "$SANDBOX/lsregister-fails"
start
check "a failed registration: the game starts, and the next start tries again" \
  '[ "$first" = "$REGISTERED" ] && [ "$(registered)" = "$REGISTERED" ] && bundle_ok'
rm -rf "$APP" "$RES/AppIcon.icns"; old_bundle
start
check "no icon in the app: no bundle without one, nothing registered, the former one stays" \
  '[ "$(ls -A "$GM")" = SWGLGame.app ] && [ -z "$(registered)" ]'
check "no icon in the app: the game starts with the name alone" \
  '[ "$(seen SwgClient_r.exe)" = "SwgClient_r.exe|none|SWG Legends|none|none|none" ]'

# lsregister: the system's for a player, none in a sandbox
lsregister_of() { /bin/bash -c '. "$1/common.sh"; echo "$LSREGISTER"' - "$RES"; }
check "a sandbox has no lsregister of its own" '[ -z "$(unset SWGL_TEST_LSREGISTER; lsregister_of)" ]'
check "a player's install has the system's" '[ "$(unset SWGL_HOME; lsregister_of)" != "$SWGL_TEST_LSREGISTER" ] &&
  case "$(unset SWGL_HOME; lsregister_of)" in /System/Library/*/lsregister) ;; *) false ;; esac'

[ "$failures" = 0 ] && echo "all passed" || { echo "$failures failed"; exit 1; }
