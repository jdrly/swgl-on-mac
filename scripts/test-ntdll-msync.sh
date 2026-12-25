#!/bin/bash
# Checks that msync is on only with the patched ntdll.so (swgl_msync_env in src/common.sh), for every
# Wine program the app starts, and that build.sh takes prebuilt/ntdll only when it is complete and
# built from the current patches. Wine and its server are stand-ins in a sandbox. Runs on macOS, and
# on Linux with stand-ins for the macOS tools the shim calls.
#
#   scripts/test-ntdll-msync.sh
set -u
cd "$(dirname "$0")/.." || exit 1
SANDBOX="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$SANDBOX"' EXIT
unset WINEMSYNC SWGL_REQUIRE_NTDLL SWGL_TEST_LSREGISTER
export HOME="$SANDBOX/home" SWGL_HOME="$SANDBOX/support" SANDBOX
RES="$SANDBOX/SWGL on Mac.app/Contents/Resources"
UNIX="$RES/wine/lib/wine/x86_64-unix"
RECORD="$SWGL_HOME/Prefix/.swgl-msync"
mkdir -p "$HOME" "$SWGL_HOME/Game" "$SWGL_HOME/Prefix" "$SANDBOX/bin" "$SANDBOX/tmp" "$RES/bin" "$RES/gamemode" \
  "$RES/tools" "$RES/wine/bin" "$UNIX"

stub() { cat >"$1"; chmod 755 "$1"; }
cp src/common.sh "$RES/common.sh"
stub "$RES/bin/wine" <src/wine-shim.sh
sed 's/@VERSION@/1.0/g' src/gamemode-Info.plist >"$RES/gamemode/Info.plist"
echo "wine test app 1.0" >"$RES/VERSIONS"
echo icon >"$RES/AppIcon.icns"
echo loader >"$UNIX/wine"; chmod 755 "$UNIX/wine"
echo ntdll >"$UNIX/ntdll.so"
echo dpapi >"$RES/tools/swgl-dpapi.exe"
# Wine: "<program> <WINEMSYNC>" per program. Its server: the same, and -k0 says whether one runs.
stub "$RES/wine/bin/wine" <<'STUB'
#!/bin/bash
echo "${1##*[/\\]} ${WINEMSYNC-unset}" >>"$SANDBOX/seen"
STUB
stub "$RES/wine/bin/wineserver" <<'STUB'
#!/bin/bash
if [ "$1" = -k0 ]; then
  # With server-ends, it runs for this one check and has ended by the next.
  if [ -e "$SANDBOX/server-ends" ]; then rm "$SANDBOX/server-ends"; exit 0; fi
  [ -e "$SANDBOX/server-runs" ]; exit
fi
echo "wineserver$1 ${WINEMSYNC-unset}" >>"$SANDBOX/seen"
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
start() { # start [VAR=value…]: the game through the shim, with the registry and DPAPI helpers before it
  rm -f "$SANDBOX/seen" "$SWGL_HOME/Prefix/.swgl-applied"
  echo "loginClientEncHashedPassword=blob" >"$SWGL_HOME/Game/legends.cfg"
  touch -t 203001010000 "$SWGL_HOME/Game/legends.cfg"  # or the shim waits 2 s for the launcher to write it
  ( cd "$SWGL_HOME/Game" && env PATH="$SANDBOX/bin:$PATH" "$@" /bin/bash "$RES/bin/wine" SwgClient_r.exe )
}
seen() { LC_ALL=C sort -u "$SANDBOX/seen" | tr '\n' ' '; }
all() { echo "SwgClient_r.exe $1 reg $1 swgl-dpapi.exe $1 "; }
main_helpers() { # what src/main.sh runs: wine_cmd, and wineserver in a subshell
  rm -f "$SANDBOX/seen"
  # shellcheck disable=SC2016 # expanded by that bash
  env ${1:+"$1"} /bin/bash -c '. "$1/common.sh"; wine_cmd wineboot -u
    ( swgl_wine_env; "$WINE_HOME/bin/wineserver" -w ); echo "after ${WINEMSYNC-unset}" >>"$SANDBOX/seen"' - "$RES"
}

# Wine's own ntdll.so
start
check "Wine's own ntdll.so: WINEMSYNC stays unset for every program" '[ "$(seen)" = "$(all unset)" ] && [ ! -e "$RECORD" ]'
main_helpers
check "Wine's own ntdll.so: unset for wineboot and wineserver" '[ "$(seen)" = "after unset wineboot unset wineserver-w unset " ]'
start WINEMSYNC=1
check "Wine's own ntdll.so: the caller's WINEMSYNC=1 stays" '[ "$(seen)" = "$(all 1)" ]'
touch "$SANDBOX/server-runs"
start
check "Wine's own ntdll.so: a running msync wineserver doesn't turn it on" '[ "$(seen)" = "$(all unset)" ] && [ "$(cat "$RECORD")" = 1 ]'
rm "$SANDBOX/server-runs" "$RECORD"

# The patched one
echo patched >"$UNIX/ntdll.patched"
main_helpers
check "patched ntdll.so: 1 for wineboot and wineserver, and not left in the app's own environment" \
  '[ "$(seen)" = "after unset wineboot 1 wineserver-w 1 " ]'
start
check "patched ntdll.so: 1 for the game and its helpers" '[ "$(seen)" = "$(all 1)" ] && [ "$(cat "$RECORD")" = 1 ]'
check "the Game Mode bundle's ntdll.so is the app's" \
  '[ "$(readlink "$SWGL_HOME/GameMode/SWG Legends.app/Contents/MacOS/ntdll.so")" = "$UNIX/ntdll.so" ]'
start WINEMSYNC=0
check "the caller's WINEMSYNC=0 wins" '[ "$(seen)" = "$(all 0)" ]'
main_helpers WINEMSYNC=0
check "the caller's WINEMSYNC=0 wins for wineboot and wineserver" '[ "$(seen)" = "after 0 wineboot 0 wineserver-w 0 " ]'
echo WINEMSYNC=0 >"$SWGL_HOME/debug.env"
start
check "debug.env's WINEMSYNC=0 wins" '[ "$(seen)" = "$(all 0)" ]'
rm "$SWGL_HOME/debug.env"

# A wineserver that runs in the other mode
rm "$RECORD"; touch "$SANDBOX/server-runs"
start
check "a wineserver from before the update: the game joins it without msync" '[ "$(seen)" = "$(all 0)" ] && [ ! -e "$RECORD" ]'
rm "$SANDBOX/server-runs"
start
check "once it has ended: msync" '[ "$(seen)" = "$(all 1)" ]'
touch "$SANDBOX/server-runs"; echo WINEMSYNC=0 >"$SWGL_HOME/debug.env"
start
check "a new debug.env waits for the running msync wineserver" '[ "$(seen)" = "$(all 1)" ] && [ "$(cat "$RECORD")" = 1 ]'
rm "$SANDBOX/server-runs"
start
check "once it has ended: debug.env's mode" '[ "$(seen)" = "$(all 0)" ] && [ "$(cat "$RECORD")" = 0 ]'
echo 1 >"$RECORD"; touch "$SANDBOX/server-ends"
start
check "a wineserver that ends while the settings are applied: the game has the new one's mode" \
  '[ "$(grep -v "^reg " "$SANDBOX/seen" | tr "\n" " ")" = "swgl-dpapi.exe 0 SwgClient_r.exe 0 " ] && [ "$(cat "$RECORD")" = 0 ]'
echo WINEMSYNC=off >"$SWGL_HOME/debug.env"
start
check "a WINEMSYNC that is no number is off, as for Wine" '[ "$(cat "$RECORD")" = 0 ]'
rm "$SWGL_HOME/debug.env" "$SANDBOX/seen"

for i in 1 2 3 4 5 6 7 8 9 10; do
  rm -f "$RECORD"
  for j in 1 2 3 4; do /bin/bash -c '. "$1/common.sh"; wine_cmd reg' - "$RES" & done
  wait
done
check "starts at the same time agree on the mode, and leave no file behind" \
  '[ "$(sort "$SANDBOX/seen" | uniq -c | tr -s " ")" = " 40 reg 1" ] && [ "$(ls -A "$SWGL_HOME/Prefix")" = "$(printf ".swgl-applied\n.swgl-msync")" ]'

# build.sh's check, in a copy of the files it reads. Its first download is a stand-in that fails.
B="$SANDBOX/build"
NT="$B/prebuilt/ntdll"
mkdir -p "$B/scripts" "$SANDBOX/buildbin" "$SANDBOX/noshasum"
cp build.sh "$B/"; cp scripts/build-ntdll.sh "$B/scripts/"
stub "$SANDBOX/buildbin/curl" <<'STUB'
#!/bin/bash
echo "reached the downloads" >&2
exit 1
STUB
stub "$SANDBOX/noshasum/shasum" <<'STUB'
#!/bin/bash
exit 1
STUB
plant() { # a complete prebuilt/ntdll, from the current patches
  local p f
  rm -rf "$NT" "$B/patches"; mkdir -p "$NT"; cp -R patches "$B/"
  for f in ntdll.so COPYING.LIB LICENSE; do echo "$f" >"$NT/$f"; done
  sed -n 's/^WINE_TAG=//p' build.sh >"$NT/wine-tag"
  for p in ntdll-msync-alert-fd ntdll-foreign-thread-faults; do
    echo "  patches/$p.patch sha256 $(shasum -a 256 "patches/$p.patch" | cut -d' ' -f1)"
  done >"$NT/VERSION"
}
build() { # build <in build.sh's output> [VAR=value…]: it fails with that, at the downloads or before them
  local want=$1; shift
  env PATH="$SANDBOX/buildbin:$PATH" "$@" /bin/bash "$B/build.sh" >"$SANDBOX/build.log" 2>&1 && return 1
  grep -qF "$want" "$SANDBOX/build.log" && { [ "$want" = "$PASSED" ] || ! grep -qF "$PASSED" "$SANDBOX/build.log"; }
}
PASSED="reached the downloads"

check "build.sh without prebuilt/ntdll goes on, with a note" 'build "$PASSED" && grep -q "^note: no prebuilt/ntdll" "$SANDBOX/build.log"'
check "build.sh without a required prebuilt/ntdll fails" 'build "Missing prebuilt/ntdll/ntdll.so" SWGL_REQUIRE_NTDLL=1'
plant
check "build.sh takes a complete prebuilt/ntdll" 'build "$PASSED" SWGL_REQUIRE_NTDLL=1 && ! grep -q "prebuilt/ntdll" "$SANDBOX/build.log"'
for f in ntdll.so wine-tag VERSION COPYING.LIB LICENSE; do
  plant; rm "$NT/$f"
  check "build.sh refuses it without $f" 'build "Missing prebuilt/ntdll/$f"'
done
plant; echo cx-0 >"$NT/wine-tag"
check "build.sh refuses it for another Wine" 'build "not built for"'
for p in ntdll-msync-alert-fd ntdll-foreign-thread-faults; do
  plant; echo changed >>"$B/patches/$p.patch"
  check "build.sh refuses it after a change of $p.patch" 'build "not built from the current patches/$p.patch"'
  plant; rm "$B/patches/$p.patch"
  check "build.sh refuses it without $p.patch" 'build "not built from the current patches/$p.patch"'
done
plant; echo "  patches/ntdll-other.patch sha256 0" >>"$NT/VERSION"
check "build.sh refuses it with a patch more" 'build "built from other patches too"'
plant; sed 's/sha256 .*/sha256 /' "$NT/VERSION" >"$SANDBOX/VERSION"; cp "$SANDBOX/VERSION" "$NT/VERSION"
check "build.sh refuses it when shasum fails" 'build "not built from the current" PATH="$SANDBOX/noshasum:$PATH"'

[ "$failures" = 0 ] && echo "all passed" || { echo "$failures failed"; exit 1; }
