#!/bin/bash
# Checks the change of the Retina setting (apply_prefix_settings in src/common.sh) by starting the
# game through the wine shim, and the launcher through main.sh, in a sandbox: options.cfg is scaled
# exactly once, whatever fails or ends early, and nothing starts with half of the settings. Wine,
# Java, osascript and the failures are stand-ins: nothing touches the real prefix or game folder.
# Runs on macOS, and on Linux too.
#
#   scripts/test-retina.sh
set -u
cd "$(dirname "$0")/.." || exit 1
SANDBOX="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$SANDBOX"' EXIT
unset SWGL_HOME
export HOME="$SANDBOX/home" PATH="$SANDBOX/bin:$PATH" SANDBOX SWGL_RELAUNCHED=1
RES="$SANDBOX/SWGL on Mac.app/Contents/Resources"
SUPPORT="$HOME/Library/Application Support/SWGLonMac"
CFG="$SUPPORT/Game/options.cfg"
STAMP="$SUPPORT/Prefix/.swgl-applied"
RECORD="$SUPPORT/.retina-transition"
LOG="$HOME/Library/Logs/SWGLonMac/app.log"
mkdir -p "$SANDBOX/bin" "$RES/bin" "$RES/wine/bin" "$RES/jre/Contents/Home/bin"

stub() { cat >"$1"; chmod 755 "$1"; }
cp src/common.sh "$RES/common.sh"
# Not under test: Rosetta and the DirectX download.
printf '%s\n' 'swgl_x86_ok() { :; }' 'ensure_d3dx9() { :; }' >>"$RES/common.sh"
cp src/main.sh "$RES/main.sh"
stub "$RES/bin/wine" <src/wine-shim.sh
echo "wine test app 1.0" >"$RES/VERSIONS"

# $SANDBOX/fail names the step that fails, or that the start is killed at.
# Wine: "reg add" keeps the value in a file; the game notes the settings it was started with.
stub "$RES/wine/bin/wine" <<'STUB'
#!/bin/bash
if [ "$1 $2" = "reg add" ]; then
  mkdir "$SANDBOX/in-reg" 2>/dev/null || touch "$SANDBOX/overlap"
  [ ! -e "$SANDBOX/slow" ] || sleep 0.1
  if [ -e "$SANDBOX/server" ]; then sleep 20 >/dev/null 2>&1 & echo $! >>"$SANDBOX/server"; fi
  rmdir "$SANDBOX/in-reg" 2>/dev/null
  [ "$(cat "$SANDBOX/fail" 2>/dev/null)" != "reg $5" ] || exit 1
  echo "${9}" >"$SANDBOX/reg.$5"; echo "$5" >>"$SANDBOX/reg.log"
fi
case "$1" in SwgClient*) echo "game $(cat "$SANDBOX/reg.RetinaMode")" >>"$SANDBOX/started" ;; esac
exit 0
STUB
stub "$RES/jre/Contents/Home/bin/java" <<'STUB'
#!/bin/bash
echo "launcher $(cat "$SANDBOX/reg.RetinaMode")" >>"$SANDBOX/started"
STUB
stub "$SANDBOX/bin/osascript" <<'STUB'
#!/bin/bash
case "$*" in
  *backingScaleFactor*) cat "$SANDBOX/scale" ;;
  *"display "*) echo "$*" >>"$SANDBOX/told" ;;
esac
STUB
printf '#!/bin/bash\n' | stub "$SANDBOX/bin/system_profiler"
REAL_AWK="$(command -v awk)" REAL_MV="$(command -v mv)"
export REAL_AWK REAL_MV
stub "$SANDBOX/bin/awk" <<'STUB'
#!/bin/bash
case "$(cat "$SANDBOX/fail" 2>/dev/null) $*" in "awk "*screenWidth*) echo half; exit 2 ;; esac
exec "$REAL_AWK" "$@"
STUB
stub "$SANDBOX/bin/mv" <<'STUB'
#!/bin/bash
for to; do from=${last:-}; last=$to; done
case "$(cat "$SANDBOX/fail" 2>/dev/null) ${to##*/}" in
  "mv options.cfg"|"record .retina-transition") exit 1 ;;
  "stamp .swgl-applied") ! grep -q baseline "$from" || exit 1 ;;
  "kill-before options.cfg") kill -9 $PPID; exit 1 ;;
  "kill-after options.cfg") "$REAL_MV" "$@"; kill -9 $PPID; exit 1 ;;
esac
exec "$REAL_MV" "$@"
STUB
if [ "$(uname -s)" != Darwin ]; then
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
cfg() { # cfg <width> <height> <UI scale>: an options.cfg, CRLF like the game's
  printf '[ClientGraphics]\r\n\tscreenWidth=%s\r\n\tscreenHeight=%s\r\n\twindowed=0\r\n[ClientUserInterface]\r\n\tuiScalingFactor=%s\r\n[Other]\r\n\tname=\304\215 = "a\\b"\r\n' "$@"
}
FULL="3024 1964 2.000000" HALF="1512 982 1.000000"
# shellcheck disable=SC2086 # three arguments
is() { cfg $1 | cmp -s - "$CFG"; }
setting() { echo "RETINA=$1" >"$SUPPORT/settings.conf"; }
fail() { echo "$1" >"$SANDBOX/fail"; }
applied() { grep -q "^retina=$1 baseline" "$STAMP"; }
fresh() { # fresh <setting> <"width height scale">: all applied, on a 2x display
  rm -rf "$SUPPORT" "$SANDBOX"/reg.* "$SANDBOX"/told "$SANDBOX/fail"
  mkdir -p "$SUPPORT/Game" "$SUPPORT/Prefix/dosdevices"
  : >"$SUPPORT/Prefix/system.reg"; : >"$SUPPORT/Game/SWGLegendsLauncher.exe"
  head -1 "$RES/VERSIONS" >"$SUPPORT/Prefix/.swgl-wine-version"
  echo "retina=$1 baseline=d9mt-1 mouse=1" >"$STAMP"
  case "$1" in on) echo y ;; *) echo n ;; esac >"$SANDBOX/reg.RetinaMode"
  # shellcheck disable=SC2086 # three arguments
  cfg $2 >"$CFG"
  echo 2 >"$SANDBOX/scale"
}
start() { # start [main|--prepare]: the shim without an argument; what reached the pipe goes to $out
  rm -f "$SANDBOX/started" "$LOG"
  case "${1:-}" in
    "") out="$(/bin/bash "$RES/bin/wine" SwgClient_r.exe 2>&1)" ;;
    main) out="$(/bin/bash "$RES/main.sh" 2>&1)" ;;
    *) out="$(/bin/bash "$RES/main.sh" "$1" 2>&1)" ;;
  esac
  # shellcheck disable=SC2034 # read in check's conditions
  status=$?
}
retry() { rm -f "$SANDBOX/fail"; start "$@"; }
started() { [ "$(cat "$SANDBOX/started" 2>/dev/null)" = "$1" ]; }
blocked() { [ "$status" != 0 ] && [ ! -e "$SANDBOX/started" ] && [ -z "$out" ] && grep -q "couldn't apply" "$SANDBOX/told"; }
clean() { # no record and no temporary file left
  local left
  left="$(find "$SUPPORT" -name 'options.cfg?*' -o -name '.retina-transition*')"
  [ -z "$left" ] || { echo "left: $left"; return 1; }
}
logged() { grep -q "$1" "$LOG"; }

# Without a failure
for by in "" main; do
  what=game; [ -z "$by" ] || what=launcher
  fresh on "$FULL"; setting off; chmod 640 "$CFG"; start $by
  check "$what, on to off: exact sizes, CRLF and the rest kept, a quiet pipe" \
    'is "$HALF" && applied off && started "$what n" && clean && [ -z "$out" ]'
  check "$what: the file mode is kept" '[ "$(find "$CFG" -perm 640)" = "$CFG" ]'
  setting on; start $by
  check "$what, off to on" 'is "$FULL" && applied on && started "$what y" && clean && [ -z "$out" ]'
done
rm -f "$SANDBOX/reg.log"; start
check "nothing changed: no registry write" '[ ! -e "$SANDBOX/reg.log" ] && is "$FULL" && started "game y"'
for scale in 1 1.0; do
  fresh on "$FULL"; setting off; echo "$scale" >"$SANDBOX/scale"; start
  check "display scale $scale: options.cfg stays, the setting is applied" 'is "$FULL" && applied off && started "game n"'
done
fresh on "$FULL"; setting off; rm "$CFG"; : >"$SANDBOX/scale"; start
check "no options.cfg: the setting is applied without the display's scale" '[ ! -e "$CFG" ] && applied off && started "game n"'
fresh on "$FULL"; setting off; LC_ALL=cs_CZ.UTF-8 start
check "a locale with a decimal comma: off" 'is "$HALF"'
setting on; LC_ALL=cs_CZ.UTF-8 start
check "a locale with a decimal comma: on" 'is "$FULL"'
fresh on "$FULL"; setting off; chmod 444 "$CFG"; start
check "a read-only options.cfg is scaled and stays read-only" 'is "$HALF" && [ "$(find "$CFG" -perm 444)" = "$CFG" ]'

# A step fails: nothing starts, and neither a retry nor going back scales twice.
for step in "reg RetinaMode" "reg MouseSpeed" "reg RawMouseGameControllerScale" awk record mv; do
  for by in "" main; do
    fresh on "$FULL"; setting off; fail "$step"; start $by
    check "${by:-shim}, $step fails: nothing starts, options.cfg as it was, no success logged" \
      'blocked && is "$FULL" && ! applied off && ! logged "^Scaled"'
  done
  start
  check "$step fails again: the same" 'blocked && is "$FULL" && ! applied off'
  retry
  check "$step works again: scaled once" 'is "$HALF" && applied off && started "game n" && clean'
  fresh on "$FULL"; setting off; fail "$step"; start; setting on; retry
  check "$step fails, then back to on: as before, registry too" 'is "$FULL" && applied on && started "game y" && clean'
done
for scale in "" 0 -2 1,5 undefined; do
  fresh on "$FULL"; setting off; echo "$scale" >"$SANDBOX/scale"; start
  check "display scale '$scale': nothing starts, options.cfg as it was" 'blocked && is "$FULL" && ! applied off'
done
echo 2 >"$SANDBOX/scale"; start
check "the display's scale is back: scaled once" 'is "$HALF" && applied off && started "game n"'
fresh on "$FULL"; setting off; fail mv; start --prepare
check "the welcome window's preparation fails without an alert of its own" '[ "$status" != 0 ] && [ ! -e "$SANDBOX/told" ]'

# options.cfg is replaced, the stamp is not; or the start is killed on either side of that.
for step in stamp kill-after; do
  fresh on "$FULL"; setting off; fail "$step"; start 2>/dev/null
  check "$step: options.cfg is scaled, nothing starts" \
    'is "$HALF" && ! applied off && [ -e "$RECORD" ] && [ ! -e "$SANDBOX/started" ]'
  retry
  check "$step, retry: only the stamp is left to do" 'is "$HALF" && applied off && started "game n" && clean && ! logged "^Scaled"'
  setting on; start
  check "$step, then on: 3024x1964 again" 'is "$FULL" && applied on'
  fresh on "$FULL"; setting off; fail "$step"; start 2>/dev/null; setting on; retry main
  check "$step, then back to on: scaled back once" 'is "$FULL" && applied on && started "launcher y" && clean'
  fresh off "$HALF"; setting on; fail "$step"; start 2>/dev/null; retry
  check "$step from off to on, retry: scaled once" 'is "$FULL" && applied on && started "game y" && clean'
done
fresh on "$FULL"; setting off; fail kill-before; start 2>/dev/null
check "killed before the replacement: options.cfg as it was" 'is "$FULL" && [ -e "$RECORD" ] && [ ! -e "$SANDBOX/started" ]'
retry
check "killed before the replacement, retry: scaled once, no file left" 'is "$HALF" && applied off && started "game n" && clean'
fresh on "$FULL"; setting off; fail kill-before; start 2>/dev/null; setting on; retry
check "killed before the replacement, then back to on: as before" 'is "$FULL" && applied on && started "game y" && clean'
fresh on "$FULL"; setting off; fail stamp; start; rm -rf "$SUPPORT/Prefix"; mkdir -p "$SUPPORT/Prefix"; setting on; retry
check "the Wine environment reset in between: scaled back once" 'is "$FULL" && applied on && clean'
fresh off "$HALF"; setting off; echo "on off before after" >"$RECORD"; start
check "a record left by a complete change is dropped" 'is "$HALF" && applied off && clean && ! logged edited'

# The player edits options.cfg in between.
for to in off on; do
  fresh on "$FULL"; setting off; fail stamp; start; cfg 1280 720 1.25 >"$CFG"; rm "$SANDBOX/told"; setting "$to"; retry
  check "edited in between, then $to: the edit stays, and the player is told" \
    'is "1280 720 1.25" && applied "$to" && clean && logged "options.cfg was edited" && grep -q "was kept" "$SANDBOX/told"'
done

# Starts at the same time, and Wine's server living on after one.
fresh on "$FULL"; setting off; rm -f "$SANDBOX/started" "$SANDBOX/overlap" "$SANDBOX/reg.log"; : >"$SANDBOX/slow"
for i in 1 2 3; do /bin/bash "$RES/bin/wine" SwgClient_r.exe >"$SANDBOX/out.$i" 2>&1 & done
wait
check "three starts at once: one applies the settings, all three start with them" \
  'is "$HALF" && applied off && started "$(printf "game n\ngame n\ngame n")" && [ ! -e "$SANDBOX/overlap" ] && [ "$(grep -c RetinaMode "$SANDBOX/reg.log")" = 1 ] && clean'
check "three starts at once: a quiet pipe" '[ -z "$(cat "$SANDBOX"/out.*)" ]'
rm "$SANDBOX/slow"
fresh on "$FULL"; setting off; : >"$SANDBOX/server"; start
setting on; before=$SECONDS; start
check "Wine's server does not hold the lock" '[ $((SECONDS - before)) -lt 10 ] && is "$FULL" && applied on'
xargs kill <"$SANDBOX/server" 2>/dev/null

[ "$failures" = 0 ] && echo "all passed" || { echo "$failures failed"; exit 1; }
