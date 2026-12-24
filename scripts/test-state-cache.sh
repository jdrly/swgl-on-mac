#!/bin/bash
# Checks d9mt's pipeline state cache (swgl_wine_env and migrate_state_cache in src/common.sh) by
# starting the game through the wine shim in a sandbox: its folder, its limit, the optional seed, and
# the copy of the file 0.1.2 and older kept in the folder every d9mt app shares. HOME is the
# sandbox's and Wine is a stand-in: nothing touches the real caches or Application Support. Runs on
# macOS, and on Linux too.
#
#   scripts/test-state-cache.sh
set -u
cd "$(dirname "$0")/.." || exit 1
SANDBOX="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$SANDBOX"' EXIT
unset SWGL_HOME D9MT_STATE_CACHE D9MT_STATE_CACHE_MAX D9MT_STATE_CACHE_SEED
export HOME="$SANDBOX/home" SANDBOX
RES="$SANDBOX/SWGL on Mac.app/Contents/Resources"
STATE="$HOME/Library/Caches/SWGLonMac/d9mt/state"
SHARED="$HOME/Library/Caches/d9mt/state"
FILE=SwgClient_r.exe.d9mtstate
LOG="$HOME/Library/Logs/SWGLonMac/app.log"
SEED="$RES/d9mt/$FILE"
mkdir -p "$SHARED" "$HOME/Library/Application Support/SWGLonMac/Prefix" "$SANDBOX/support/Prefix" "$RES/bin" "$RES/d9mt" "$RES/wine/bin"

stub() { cat >"$1"; chmod 755 "$1"; }
cp src/common.sh "$RES/common.sh"
stub "$RES/bin/wine" <src/wine-shim.sh
echo "wine test app 1.0" >"$RES/VERSIONS"
# Wine: "<folder>|<limit>|<seed>|<the state file there at that moment>", for the game only.
stub "$RES/wine/bin/wine" <<'STUB'
#!/bin/bash
[ "$1" = SwgClient_r.exe ] || exit 0
echo "$D9MT_STATE_CACHE|$D9MT_STATE_CACHE_MAX|${D9MT_STATE_CACHE_SEED-none}|$(cat "$D9MT_STATE_CACHE/SwgClient_r.exe.d9mtstate" 2>/dev/null)" >"$SANDBOX/seen"
STUB

failures=0
check() { # check <description> '<condition>': the whole condition, evaluated as one
  if eval "$2"; then echo "ok    $1"; else echo "FAIL  $1"; failures=$((failures + 1)); fi
}
start() { # start [VAR=value…]: the game, through the shim; what Wine saw goes to $seen
  rm -f "$SANDBOX/seen" "$LOG"
  env "$@" /bin/bash "$RES/bin/wine" SwgClient_r.exe
  # shellcheck disable=SC2034 # read in check's conditions
  seen="$(cat "$SANDBOX/seen")"
}
is() { [ "$(cat "$1" 2>/dev/null)" = "$2" ]; }
shared() { # shared <file> [journal]: what 0.1.2 left, and nothing of the app's own
  rm -rf "$STATE" "$SHARED"; mkdir -p "$SHARED"
  echo "$1" >"$SHARED/$FILE"
  if [ -n "${2:-}" ]; then echo "$2" >"$SHARED/$FILE.journal"; fi
  echo other >"$SHARED/swtor.exe.d9mtstate"
}

# The variables
start A=
check "the cache is in the app's own folder, 2048 pipelines, no seed" '[ "$seen" = "$STATE|2048|none|" ]'
check "nothing in the shared folder: nothing copied" '[ ! -e "$STATE" ] && ! grep -q "state cache" "$LOG"'
start D9MT_STATE_CACHE_MAX=4096
check "a limit given by the caller stays" '[ "$seen" = "$STATE|4096|none|" ]'
echo seed >"$SEED"
start A=
check "a seed in the app is given to d9mt" '[ "$seen" = "$STATE|2048|$SEED|" ]'
start D9MT_STATE_CACHE_SEED=/mine
check "a seed given by the caller stays" '[ "$seen" = "$STATE|2048|/mine|" ]'
start D9MT_STATE_CACHE_SEED=
check "a seed the caller emptied stays empty" '[ "$seen" = "$STATE|2048||" ]'
rm "$SEED"

# The copy
shared warm journal
start A=
check "first start: the game finds the shared folder's pipelines in its own" \
  '[ "$seen" = "$STATE|2048|none|warm" ] && is "$STATE/$FILE.journal" journal'
check "first start: only the game's two files are copied, and it is logged" \
  '[ "$(ls -A "$STATE" | wc -l)" -eq 2 ] && grep -q "^Copied d9mt" "$LOG"'
check "first start: the shared folder is as it was" \
  'is "$SHARED/$FILE" warm && is "$SHARED/$FILE.journal" journal && is "$SHARED/swtor.exe.d9mtstate" other'
echo newer >"$SHARED/$FILE"; echo own >"$STATE/$FILE"; rm "$STATE/$FILE.journal"
start A=
check "next start: the app's own file stays, and gets no journal of another" \
  'is "$STATE/$FILE" own && [ ! -e "$STATE/$FILE.journal" ] && ! grep -q "state cache" "$LOG"'

shared warm
start A=
check "no journal: the file alone is copied" 'is "$STATE/$FILE" warm && [ ! -e "$STATE/$FILE.journal" ]'

shared warm journal
mkdir -p "$STATE"; echo "own journal" >"$STATE/$FILE.journal"
start A=
check "a journal of the app's own stays" 'is "$STATE/$FILE" warm && is "$STATE/$FILE.journal" "own journal"'

shared warm journal
mkdir -p "${STATE%/*}"; echo "in the way" >"$STATE"
start A= 2>/dev/null
check "a failed copy: the game starts, and the log says so" '[ "$seen" = "$STATE|2048|none|" ] && grep -q "^Could not copy d9mt" "$LOG"'
rm "$STATE"
start A=
check "a failed copy: the next start does it" 'is "$STATE/$FILE" warm && is "$STATE/$FILE.journal" journal'

# Not copied
shared warm journal
start D9MT_STATE_CACHE="$SANDBOX/mine"
check "a folder given by the caller stays, and nothing is copied" \
  '[ "$seen" = "$SANDBOX/mine|2048|none|" ] && [ ! -e "$SANDBOX/mine" ] && [ ! -e "$STATE" ]'
start D9MT_STATE_CACHE=0
check "a cache turned off stays off, and nothing is copied" '[ "$seen" = "0|2048|none|" ] && [ ! -e "$STATE" ]'
start SWGL_HOME="$SANDBOX/support"
check "a sandbox (SWGL_HOME): the cache is in its caches folder, and nothing is copied" \
  '[ "$seen" = "$STATE|2048|none|" ] && [ ! -e "$STATE" ] && is "$SHARED/$FILE" warm'

[ "$failures" = 0 ] && echo "all passed" || { echo "$failures failed"; exit 1; }
