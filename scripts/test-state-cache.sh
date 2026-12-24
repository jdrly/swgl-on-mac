#!/bin/bash
# Checks d9mt's pipeline state cache (swgl_wine_env and migrate_state_cache in src/common.sh) by
# starting the game through the wine shim in a sandbox: its folder, its limit, the optional seed, and
# the one copy of the files 0.1.2 and older kept in the folder every d9mt app shares. HOME is the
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
MARKER="$HOME/Library/Application Support/SWGLonMac/.state-cache-migrated"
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

# A cp for the starts that need one (PATH="$FAKE"): it logs the file, then $CP_HOOK runs around the
# real copy.
FAKE="$SANDBOX/fake:$PATH"
REAL_CP="$(command -v cp)"
export REAL_CP
mkdir -p "$SANDBOX/fake"
stub "$SANDBOX/fake/cp" <<'STUB'
#!/bin/bash
case "$1" in *.d9mtstate|*.d9mtstate.journal) ;; *) exec "$REAL_CP" "$@" ;; esac
echo "${1##*/}" >>"$SANDBOX/copies"
eval "$CP_HOOK"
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
shared() { # shared <file> [journal]: what 0.1.2 left ("" for no such file), and nothing of the app's own
  rm -rf "$STATE" "$SHARED" "$MARKER" "$SANDBOX/copies"; mkdir -p "$SHARED"
  if [ -n "$1" ]; then echo "$1" >"$SHARED/$FILE"; fi
  if [ -n "${2:-}" ]; then echo "$2" >"$SHARED/$FILE.journal"; fi
  echo other >"$SHARED/swtor.exe.d9mtstate"
  echo bytecode >"$SHARED/$FILE.shaders"
}
no_temps() { [ -z "$(find "$HOME/Library" -name '*tmp*')" ]; }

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
  'is "$SHARED/$FILE" warm && is "$SHARED/$FILE.journal" journal && is "$SHARED/swtor.exe.d9mtstate" other &&
   is "$SHARED/$FILE.shaders" bytecode'
check "first start: marked as done, no temporary files left" '[ -e "$MARKER" ] && no_temps'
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

shared "" journal
start A=
check "only a journal: it is copied" \
  'is "$STATE/$FILE.journal" journal && [ ! -e "$STATE/$FILE" ] && [ -e "$MARKER" ] && grep -q "^Copied d9mt" "$LOG"'

# Once
shared warm journal
start A=
rm "$STATE/$FILE" "$STATE/$FILE.journal"
start A=
check "d9mt dropped the copied file: it does not come back" \
  '[ "$seen" = "$STATE|2048|none|" ] && [ -z "$(ls -A "$STATE")" ] && ! grep -q "state cache" "$LOG"'
shared warm journal
mkdir -p "$STATE"; echo own >"$STATE/$FILE"
start A=
rm "$STATE/$FILE"
start A=
check "d9mt dropped a file of the app's own: the shared one does not replace it" '[ -z "$(ls -A "$STATE")" ]'

# The crash guard
for guard in prewarm trips; do
  shared warm journal
  echo "trips 1" >"$SHARED/$FILE.$guard"
  start A=
  check "a .$guard in the shared folder: nothing copied, logged, marked as done" \
    '[ "$seen" = "$STATE|2048|none|" ] && [ ! -e "$STATE" ] && [ -e "$MARKER" ] && grep -q "^Did not copy d9mt" "$LOG"'
  rm "$SHARED/$FILE.$guard"
  start A=
  check "a .$guard in the shared folder: not tried again" '[ ! -e "$STATE" ] && ! grep -q "state cache" "$LOG"'
done
shared "" journal
: >"$SHARED/$FILE.prewarm"
start A=
check "an empty .prewarm beside a journal alone: nothing copied" '[ ! -e "$STATE" ] && [ -e "$MARKER" ]'
shared warm
: >"$SHARED/$FILE.trips"
start A=
check "an empty .trips: the file is copied, .trips is not" 'is "$STATE/$FILE" warm && [ ! -e "$STATE/$FILE.trips" ]'
for guard in prewarm trips seedskip; do
  shared warm journal
  mkdir -p "$STATE"; echo mine >"$STATE/$FILE.$guard"
  start A=
  check "a .$guard of the app's own: it stays, nothing is copied beside it" \
    'is "$STATE/$FILE.$guard" mine && [ "$(ls -A "$STATE")" = "$FILE.$guard" ] && [ -e "$MARKER" ]'
done

# Copies that fail or change halfway
retried() { # the next start, with the real cp
  start A=
  is "$STATE/$FILE" warm && [ -e "$MARKER" ] && no_temps
}
untouched() { [ -n "$seen" ] && [ -z "$(ls -A "$STATE")" ] && [ ! -e "$MARKER" ] && grep -q "^Could not copy d9mt" "$LOG"; }
shared warm journal
start PATH="$FAKE" CP_HOOK='case "$1" in *.journal) exec "$REAL_CP" "$@" ;; esac; printf wa >"$2"; exit 1'
check "a copy that breaks off: the game starts, nothing of it is left" untouched
check "a copy that breaks off: the next start does it" 'retried && is "$STATE/$FILE.journal" journal'
shared warm journal
start PATH="$FAKE" CP_HOOK='"$REAL_CP" "$@"; echo more >>"$1"'
check "a file written while it is copied: not used" untouched
shared warm journal
start PATH="$FAKE" CP_HOOK='"$REAL_CP" "$@"; echo "trips 1" >"${1%.journal}.prewarm"'
check "a guard that appears while copying: not used" untouched
shared warm journal
start PATH="$FAKE" CP_HOOK='"$REAL_CP" "$@"; echo own >"${2%.tmp-*}"'
check "a file d9mt writes while copying stays, with no journal of another" \
  'is "$STATE/$FILE" own && [ "$(ls -A "$STATE")" = "$FILE" ]'
shared warm
mkdir "$MARKER.tmp"
start A= 2>/dev/null
check "the marker can't be saved: the game starts with the copy, the next start marks it" \
  '[ "$seen" = "$STATE|2048|none|warm" ] && [ ! -e "$MARKER" ] && rmdir "$MARKER.tmp" && retried'

# Starts at the same time
shared warm journal
rm -f "$LOG"
for _ in 1 2 3; do
  env PATH="$FAKE" CP_HOOK='sleep 1; exec "$REAL_CP" "$@"' /bin/bash "$RES/bin/wine" SwgClient_r.exe &
done
wait
check "three starts at once: one copies, all three start" \
  '[ "$(sort "$SANDBOX/copies")" = "$FILE
$FILE.journal" ] && [ "$(grep -c "^Copied d9mt" "$LOG")" -eq 1 ] && [ "$(grep -c "game start" "$LOG")" -eq 3 ]'
check "three starts at once: the files are whole" \
  'is "$STATE/$FILE" warm && is "$STATE/$FILE.journal" journal && [ -e "$MARKER" ] && no_temps'

# Not copied
shared warm journal
start D9MT_STATE_CACHE="$SANDBOX/mine"
check "a folder given by the caller stays, and nothing is copied" \
  '[ "$seen" = "$SANDBOX/mine|2048|none|" ] && [ ! -e "$SANDBOX/mine" ] && [ ! -e "$STATE" ] && [ ! -e "$MARKER" ]'
start D9MT_STATE_CACHE=0
check "a cache turned off stays off, and nothing is copied" '[ "$seen" = "0|2048|none|" ] && [ ! -e "$STATE" ] && [ ! -e "$MARKER" ]'
start SWGL_HOME="$SANDBOX/support"
check "a sandbox (SWGL_HOME): the cache is in its caches folder, and nothing is copied" \
  '[ "$seen" = "$STATE|2048|none|" ] && [ ! -e "$STATE" ] && is "$SHARED/$FILE" warm &&
   [ ! -e "$MARKER" ] && [ ! -e "$SANDBOX/support/.state-cache-migrated" ]'
rm "$SHARED/$FILE" "$SHARED/$FILE.journal"
start A=
check "only another app's file and shaders there: nothing copied" '[ ! -e "$STATE" ] && ! grep -q "state cache" "$LOG"'
start D9MT_STATE_CACHE=
check "an empty D9MT_STATE_CACHE is as good as none, as in d9mt" '[ "$seen" = "$STATE|2048|none|" ]'

[ "$failures" = 0 ] && echo "all passed" || { echo "$failures failed"; exit 1; }
