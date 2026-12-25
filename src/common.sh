# Shared paths and environment for SWGL on Mac.
# Sourced by Resources/main.sh and the shims in Resources/bin.

RES="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_BUNDLE="$(cd "$RES/../.." && pwd)"

SUPPORT="${SWGL_HOME:-$HOME/Library/Application Support/SWGLonMac}"
GAME="$SUPPORT/Game"
PREFIX="$SUPPORT/Prefix"
SETTINGS="$SUPPORT/settings.conf"
APPLIED="$PREFIX/.swgl-applied"  # the settings the prefix and options.cfg have (apply_prefix_settings)
RETINA_RECORD="$SUPPORT/.retina-transition"  # a change of options.cfg in progress: from, to, sha256 before, after
SETTINGS_FAILED="SWGL on Mac couldn't apply the Retina Mode and mouse settings, so the game wasn't started. Open SWGL on Mac again to retry. If it keeps failing, collect the logs: hold Option while opening the app."
LOGS="$HOME/Library/Logs/SWGLonMac"
CACHES="$HOME/Library/Caches/SWGLonMac"
STATE_CACHE="$CACHES/d9mt/state"  # d9mt's pipeline state cache (swgl_wine_env)
STATE_CACHE_FILE=SwgClient_r.exe.d9mtstate
STATE_CACHE_MIGRATED="$SUPPORT/.state-cache-migrated"  # migrate_state_cache is done; not in d9mt's folder

# Builds before the rename kept everything in "SWGLegends" folders: move them over once.
for dir in "Application Support" Logs Caches; do
  [ "$dir" = "Application Support" ] && [ -n "${SWGL_HOME:-}" ] && continue
  [ -d "$HOME/Library/$dir/SWGLegends" ] && [ ! -e "$HOME/Library/$dir/SWGLonMac" ] &&
    mv "$HOME/Library/$dir/SWGLegends" "$HOME/Library/$dir/SWGLonMac"
done

WINE_HOME="$RES/wine"
NTDLL_PATCHED="$WINE_HOME/lib/wine/x86_64-unix/ntdll.patched"  # there when ntdll.so has patches/ntdll-*.patch (build.sh)
MSYNC_RECORD="$PREFIX/.swgl-msync"  # 1: the prefix's wineserver was last started with msync (swgl_msync_env)
# The official launcher, downloaded on first run (SWGL allows using this URL).
LAUNCHER_ZIP_URL=https://backup.swglegends.com/SWGLegendsLauncher.zip
JAVA_HOME="$RES/jre/Contents/Home"
GAME_DRIVE="s:"

# The Game Mode bundle (ensure_game_bundle). The Dock shows its file name as the game's name. macOS
# keeps "no icon" for a bundle identifier it once saw without one, and 0.1.1 and older had
# GAME_APP_OLD (io.github.jdrly.swglonmac.game) without an icon: never use that identifier again.
GAME_APP_NAME="SWG Legends"
GAME_APP_ID=io.github.jdrly.swglonmac.swglegends
GAME_APP="$SUPPORT/GameMode/$GAME_APP_NAME.app"
GAME_APP_OLD="$SUPPORT/GameMode/SWGLGame.app"
# The app's own icon, the game's too. It has the margin macOS icons have (src/make-icon.swift).
GAME_APP_ICON="$RES/AppIcon.icns"
# lsregister, for that icon. None in a sandbox (SWGL_HOME), whose bundle must not become the
# registered one, unless a test gives a stand-in.
if [ -n "${SWGL_HOME:-}" ]; then LSREGISTER="${SWGL_TEST_LSREGISTER:-}"
else LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister; fi

# User-tweakable settings (also written by the maintenance menu).
D3D9=d9mt         # d9mt (Metal) | wined3d (OpenGL)
X87=on            # on | off  (x87sidecar Rosetta acceleration)
RETINA=on         # on | off  (render at full Retina resolution)
FPS_HUD=off       # on | off  (Apple's Metal performance HUD over the game)
GAME_MODE=on      # on | off  (macOS Game Mode while the game is full screen)
DEBUG=off         # on | off  (Debug Mode: much more logging from the game, see swgl_debug_env)
MOUSE_SPEED=1     # mouse-look speed: Windows mickeys per mouse count, 0.1 to 10 (1 = as on Windows)
[ -f "$SETTINGS" ] && . "$SETTINGS"
[ "$D3D9" = mtld3d ] && D3D9=d9mt   # settings written by the former mtld3d build
swgl_valid_mouse_speed() {
  [[ $1 =~ ^[0-9]{1,2}(\.[0-9]{1,2})?$ ]] && LC_ALL=C awk -v s="$1" 'BEGIN { exit !(s >= 0.1 && s <= 10) }'
}
swgl_valid_mouse_speed "$MOUSE_SPEED" || MOUSE_SPEED=1

swgl_settings() {
  printf 'D3D9=%s\nX87=%s\nRETINA=%s\nFPS_HUD=%s\nGAME_MODE=%s\nDEBUG=%s\nMOUSE_SPEED=%s\n' \
    "$D3D9" "$X87" "$RETINA" "$FPS_HUD" "$GAME_MODE" "$DEBUG" "$MOUSE_SPEED"
}

swgl_save_settings() {
  mkdir -p "$SUPPORT"
  swgl_settings >"$SETTINGS"
}

swgl_wine_env() {
  export WINEPREFIX="$PREFIX"
  # Drop Wine debug channels into $SUPPORT/winedebug to trace the next game launch,
  # and extra exports (VAR=value lines) into $SUPPORT/debug.env.
  if [ -s "$SUPPORT/winedebug" ]; then
    WINEDEBUG="$(head -1 "$SUPPORT/winedebug")"
  fi
  if [ -s "$SUPPORT/debug.env" ]; then
    set -a; . "$SUPPORT/debug.env"; set +a
  fi
  swgl_msync_env
  # The game's alone (game_app_identity), not the Wine tools'.
  unset SWGL_APP_ICON SWGL_APP_NAME SWGL_APP_BUNDLE SWGL_APP_BUNDLE_ID
  SWGL_WINEDEBUG_GIVEN=${WINEDEBUG:+1}  # Debug Mode leaves channels given here alone
  export WINEDEBUG="${WINEDEBUG:--all}"
  if [ "$FPS_HUD" = on ]; then
    export MTL_HUD_ENABLED=1
  else
    unset MTL_HUD_ENABLED
  fi
  export WINEDLLOVERRIDES="winemenubuilder.exe=d${WINEDLLOVERRIDES:+;$WINEDLLOVERRIDES}"
  # dxgi stays off DXMT's tree: its own winemetal.dll would shadow the d9mt bridge.
  if [ "$D3D9" = wined3d ]; then
    export WINE_COMPATDB=$'v=5\nname=swgl;exe=*;d3d9=wined3d;dxgi=wined3d'
  else
    export WINE_COMPATDB=$'v=5\nname=swgl;exe=*;dxgi=wined3d'
  fi
  # d9mt: config, and caches/debug flags apart from other d9mt users on this Mac.
  export DXVK_CONFIG_FILE="$RES/d9mt.conf"
  export D9MT_AIR_CACHE="$CACHES/d9mt/air-cache.sqlite3"
  export D9MT_PSO_ARCHIVE_DIR="$CACHES/d9mt/pso"
  # The pipelines the game used, which d9mt rebuilds in the background in later sessions. Without
  # the folder they go to ~/Library/Caches/d9mt/state, which every d9mt app shares; d9mt's own
  # limit of 1024 is less than SWG uses across planets and settings.
  export D9MT_STATE_CACHE="${D9MT_STATE_CACHE:-$STATE_CACHE}"
  export D9MT_STATE_CACHE_MAX="${D9MT_STATE_CACHE_MAX:-2048}"
  # A state file to start from, for a d9mt that reads one. The app ships none yet.
  if [ -z "${D9MT_STATE_CACHE_SEED+set}" ] && [ -f "$RES/d9mt/$STATE_CACHE_FILE" ]; then
    export D9MT_STATE_CACHE_SEED="$RES/d9mt/$STATE_CACHE_FILE"
  fi
  D9MT_DEBUG_FILE="Z:$(printf '%s' "$HOME" | tr / '\\')\\Library\\Logs\\SWGLonMac\\d9mt-debug.txt"
  export D9MT_DEBUG_FILE
  if [ "$X87" = off ]; then
    export ROSETTA_X87_PATH=""
  else
    unset ROSETTA_X87_PATH
  fi
}

swgl_msync_env() {
  # msync: threads wait for each other in shared memory instead of asking wineserver. Only with the
  # patched ntdll.so: under msync Wine's own closes unrelated files when a thread exits
  # (patches/ntdll-msync-alert-fd.patch). A WINEMSYNC given by the caller or debug.env wins.
  #
  # Wine exits when its wineserver runs in the other mode, as after an app update or a new
  # debug.env while a game is still running. The mode of a running wineserver then stays in use,
  # and the change waits until the prefix's last program has ended.
  local mode=0 had=0
  if [ -f "$NTDLL_PATCHED" ]; then WINEMSYNC="${WINEMSYNC:-1}"; fi
  if [[ ${WINEMSYNC:-} =~ ^[[:space:]]*[+-]?0*[1-9] ]]; then mode=1; fi  # as Wine reads it (atoi)
  [ "$(cat "$MSYNC_RECORD" 2>/dev/null)" != 1 ] || had=1
  # -k0 sends no signal; it only tells whether the prefix's wineserver runs.
  if [ "$had" != "$mode" ] && { "$WINE_HOME/bin/wineserver" -k0 >/dev/null 2>&1 ||
      ! write_msync_record "$mode" 2>/dev/null; }; then
    # Never on for Wine's own ntdll.so: there Wine refuses to start until the old one has ended.
    if [ "$had" = 0 ] || [ -f "$NTDLL_PATCHED" ]; then WINEMSYNC=$had; fi
  fi
  if [ -n "${WINEMSYNC:-}" ]; then export WINEMSYNC; fi
}

write_msync_record() { # <1 or 0>
  local tmp
  tmp="$(mktemp "$MSYNC_RECORD.XXXXXX")" || return 1
  echo "$1" >"$tmp" && mv -f "$tmp" "$MSYNC_RECORD" || { rm -f "$tmp"; return 1; }
}

migrate_state_cache() {
  # 0.1.2 and older left the pipeline state cache in the folder every d9mt app shares: copy the
  # game's file and its journal (the records not in it yet, which can be all there is) once, so its
  # pipelines stay warm. The originals stay, another app may use them. Not for a sandbox or a cache
  # put elsewhere.
  local old="$HOME/Library/Caches/d9mt/state/$STATE_CACHE_FILE"
  [ -z "${SWGL_HOME:-}" ] && [ "${D9MT_STATE_CACHE:-}" = "$STATE_CACHE" ] || return 0
  [ ! -e "$STATE_CACHE_MIGRATED" ] && { [ -f "$old" ] || [ -f "$old.journal" ]; } || return 0
  # One start at a time, locked as in apply_prefix_settings, but the game doesn't wait long for it.
  {
    perl -e 'open(my $f, ">&=", 9) or die "$!\n"; alarm 10; flock($f, 2) or die "$!\n"' &&
      import_state_cache "$old" "$STATE_CACHE/$STATE_CACHE_FILE"
  } 9>"$SUPPORT/.swgl-state-cache.lock" ||
    echo "Could not copy d9mt's pipeline state cache; the next game start tries again"
  return 0
}

import_state_cache() { # <shared file> <own file>
  local old=$1 new=$2 tmp="$2.tmp-$$" part  # d9mt deletes leftovers with this name
  [ ! -e "$STATE_CACHE_MIGRATED" ] || return 0  # another start did it meanwhile
  if has_own_state_cache "$new"; then
    :
  elif [ -e "$old.prewarm" ] || [ -s "$old.trips" ]; then
    # d9mt's crash guard: a session ended while it rebuilt these pipelines, so one may crash the game.
    echo "Did not copy d9mt's pipeline state cache: its last session there may have crashed on it"
  else
    if ! { mkdir -p "$STATE_CACHE" && snapshot_state_cache "$old" "$tmp" && ! has_own_state_cache "$new"; }; then
      rm -f "$tmp" "$tmp.journal"
      return 1
    fi
    # The file last: without it, a copy that was interrupted is done again.
    for part in .journal ""; do
      [ ! -e "$tmp$part" ] || [ -e "$new$part" ] || mv -n "$tmp$part" "$new$part" ||
        { rm -f "$tmp" "$tmp.journal"; return 1; }
    done
    rm -f "$tmp" "$tmp.journal"
    echo "Copied d9mt's pipeline state cache from the shared folder to $STATE_CACHE"
  fi
  # d9mt drops its file after repeated crashes; without the marker the next start would bring it back.
  : >"$STATE_CACHE_MIGRATED.tmp" && mv -f "$STATE_CACHE_MIGRATED.tmp" "$STATE_CACHE_MIGRATED"
}

# Whether d9mt has a file of its own there, or a crash guard. A journal alone can be from a copy that
# was interrupted, and d9mt merges it with the file.
has_own_state_cache() { [ -e "$1" ] || [ -e "$1.prewarm" ] || [ -e "$1.trips" ] || [ -e "$1.seedskip" ]; }

snapshot_state_cache() { # <file> <copy>: fails when d9mt writes the file or its journal meanwhile
  local part
  # The journal first: d9mt removes it once its records are in the file.
  for part in .journal ""; do
    [ ! -f "$1$part" ] || cp "$1$part" "$2$part" || return 1
  done
  for part in .journal ""; do
    [ ! -e "$1$part" ] && [ ! -e "$2$part" ] || cmp -s "$1$part" "$2$part" || return 1
  done
  [ ! -e "$1.prewarm" ] && [ ! -s "$1.trips" ]
}

swgl_debug_env() {
  # Debug Mode (Settings window), for the game client only (the wine shim), so the registry and
  # DPAPI helpers stay quiet. Logging costs some performance and grows wine.log quickly, so it
  # is a bounded set aimed at what goes wrong on a Mac:
  #   Wine: timestamps and process ids to line the log up with d9mt's lines; errors and
  #   fixmes (Wine's own default); warn+seh, the exceptions Wine reports (a crash still gets
  #   Wine's backtrace); +loaddll, every DLL with native/builtin (which d3d9, mods); thread
  #   names. Left out: trace-level +seh (WoW64 unwinds every window callback, ~110 a second,
  #   each with a register dump: 99% of the log), and +dinput and +cursor, the mouse
  #   problems' channels, which log every mouse move; put them in $SUPPORT/winedebug instead.
  #   d9mt: its profiler (a PROF line every 256 frames, a HITCH line for every frame over
  #   50 ms, saying whether the time went to d9mt or the game) and memory statistics (a DIAG
  #   MEM line every 256 frames: the 32-bit game runs out of address space before RAM).
  # Channels from $SUPPORT/winedebug, debug.env or the environment win.
  [ "$DEBUG" = on ] || return 0
  [ -n "${SWGL_WINEDEBUG_GIVEN:-}" ] ||
    export WINEDEBUG=+timestamp,+pid,err+all,fixme+all,warn+seh,+loaddll,+threadname
  export D9MT_PROFILE="${D9MT_PROFILE:-1}" D9MT_HITCH_MS="${D9MT_HITCH_MS:-50}" D9MT_MEMSTATS="${D9MT_MEMSTATS:-1}"
}

wine_cmd() {
  # Without apply_prefix_settings' lock (9), which Wine's server would hold on to. Closed here and
  # not on a function: bash 3.2 then keeps a copy open that Wine inherits.
  ( swgl_wine_env; "$WINE_HOME/bin/wine" "$@" 9>&- )
}

apply_mac_driver_settings() {
  local key='HKCU\Software\Wine\Mac Driver' v=n
  [ "$RETINA" = on ] && v=y
  wine_cmd reg add "$key" /v RetinaMode /t REG_SZ /d "$v" /f >/dev/null || return
  # Stock Mac driver behaviour otherwise: drop values earlier builds experimented with.
  for value in RawMouseWhenCursorHidden IgnoreStaleCursorWarps UseConfinementCursorClipping CaptureDisplaysForFullscreen; do
    wine_cmd reg delete "$key" /v "$value" /f >/dev/null 2>&1
  done
  # SWG applies Windows pointer acceleration to each mouse-look input event, and Wine batches
  # mouse moves differently from Windows, so the turn speed would vary. Without acceleration
  # mouse-look is a constant 1:1.
  wine_cmd reg add 'HKCU\Control Panel\Mouse' /v MouseSpeed /t REG_SZ /d 0 /f >/dev/null || return
  # Mouse-look moves come from GCMouse as device counts (patches/winemac-input.patch), like
  # Windows raw input, so 1 turns as fast as on Windows; the Settings window scales it.
  wine_cmd reg add "$key" /v RawMouseGameControllerScale /t REG_SZ /d "$MOUSE_SPEED" /f >/dev/null
}

# Microsoft's 64-bit d3dx9_31.dll (October 2006) from the DirectX End-User Runtime, which
# SWG Legends' 64-bit client compiles its HLSL shaders with: Wine's own d3dx9_31
# (vkd3d-shader) rejects them ("unexpected KW_POINT": a variable named point). The app doesn't
# ship it (Microsoft's terms cover Windows); each Mac gets it from Microsoft's redistributable,
# or winetricks' mirror of it. The DLL's checksum is what counts: the mirror's installer is an
# older build of the same redistributable.
D3DX9_31_SHA256=84167b7df7e97c63f0cc15c1d272cdc7bba942f6f36a8801aec9840825891d0d
DXREDIST_URLS=(
  https://download.microsoft.com/download/8/4/A/84A35BF1-DAFE-4AE8-82AF-AD2AE20B6B14/directx_Jun2010_redist.exe
  https://files.holarse-linuxgaming.de/mirrors/microsoft/directx_Jun2010_redist.exe
)
D3DX9_OVERRIDE_KEY='HKCU\Software\Wine\AppDefaults\SwgClient_r.exe\DllOverrides'

sha256_of() { shasum -a 256 "$1" 2>/dev/null | cut -d' ' -f1; }

# fetch_d3dx9 <file>: d3dx9_31.dll out of the redistributable (a cabinet of cabinets, which
# macOS's tar reads), from the first source that gives the expected DLL.
fetch_d3dx9() {
  local out=$1 tmp url
  tmp="$(mktemp -d "${out%/*}/download.XXXXXX")" || return 1
  for url in "${DXREDIST_URLS[@]}"; do
    echo "Downloading d3dx9_31 from $url"
    if curl -fsSL --retry 2 -o "$tmp/redist.exe" "$url" &&
       tar -xf "$tmp/redist.exe" -C "$tmp" OCT2006_d3dx9_31_x64.cab &&
       tar -xf "$tmp/OCT2006_d3dx9_31_x64.cab" -C "$tmp" d3dx9_31.dll &&
       [ "$(sha256_of "$tmp/d3dx9_31.dll")" = "$D3DX9_31_SHA256" ] &&
       mv -f "$tmp/d3dx9_31.dll" "$out"; then
      rm -rf "$tmp"
      return 0
    fi
    echo "  no usable d3dx9_31 from there"
    rm -rf "${tmp:?}"/*
  done
  rm -rf "$tmp"
  return 1
}

# Whether the game's override (native d3dx9_31 first) is in the prefix's user.reg, read as text
# so no Wine starts for it.
d3dx9_override_set() {
  awk -v sec='[Software\\\\Wine\\\\AppDefaults\\\\SwgClient_r.exe\\\\DllOverrides]' '
    index($0, sec) == 1 { in_s = 1; next }
    /^\[/ { in_s = 0 }
    in_s && $0 == "\"d3dx9_31\"=\"native,builtin\"" { found = 1 }
    END { exit !found }' "$PREFIX/user.reg" 2>/dev/null
}

# ensure_d3dx9 [--prepare]: Microsoft's d3dx9_31 in the prefix (a Wine update's wineboot puts
# Wine's back) and the game set to prefer it, checked on every start. Fails when either can't
# be done.
ensure_d3dx9() {
  local dst="$PREFIX/drive_c/windows/system32/d3dx9_31.dll" cache="$CACHES/d3dx9/d3dx9_31.dll"
  if [ "$(sha256_of "$dst")" != "$D3DX9_31_SHA256" ]; then
    if [ "$(sha256_of "$cache")" != "$D3DX9_31_SHA256" ]; then
      [ "${1:-}" = --prepare ] || swgl_notify "Downloading a part of DirectX the game needs, this takes a moment…"
      mkdir -p "${cache%/*}" && fetch_d3dx9 "$cache" || return 1
    fi
    cp "$cache" "$dst" || return 1
    echo "Installed Microsoft's d3dx9_31 (64-bit) into the prefix"
  fi
  d3dx9_override_set && return 0
  wine_cmd reg add "$D3DX9_OVERRIDE_KEY" /v d3dx9_31 /t REG_SZ /d native,builtin /f >/dev/null || return 1
  echo "Set the game to prefer Microsoft's d3dx9_31"
}

apply_prefix_settings() {
  # Registry writes start Wine, so only redo them when the settings changed.
  local want="retina=$RETINA baseline=d9mt-1 mouse=$MOUSE_SPEED"
  [ "$(cat "$APPLIED" 2>/dev/null)" = "$want" ] && [ ! -e "$RETINA_RECORD" ] && return 0
  # One start at a time. The lock is the open file's, so it goes with the process however that
  # ends (wine_cmd keeps it from Wine).
  {
    perl -e 'open(my $f, ">&=", 9) or die "$!\n"; alarm 120; flock($f, 2) or die "$!\n"' &&
      apply_changed_settings "$want"
  } 9>"$SUPPORT/.swgl-settings.lock" && return 0
  echo "Could not apply the settings (RETINA=$RETINA MOUSE_SPEED=$MOUSE_SPEED); the next start tries again"
  return 1
}

# The stamp's "retina=" is what options.cfg is scaled for. The rest matches the settings only once
# all of them are applied.
write_applied() { echo "$1" >"$APPLIED.tmp" && mv -f "$APPLIED.tmp" "$APPLIED"; }

apply_changed_settings() { # <stamp>
  local want=$1 had
  rm -f "$GAME/options.cfg.swgl-tmp".*  # of a start that was killed
  if [ -e "$RETINA_RECORD" ]; then resume_retina_transition || return 1; fi
  had="$(cat "$APPLIED" 2>/dev/null)"
  [ "$had" = "$want" ] && return 0  # another start did it meanwhile
  # Without this, going back to the former settings after a failure would look already applied.
  case "$had" in
    "retina=on "*|"retina=off "*) write_applied "${had%% *} pending" || return 1 ;;
  esac
  apply_mac_driver_settings || return 1
  case "$had" in
    "retina=$RETINA "*) ;;
    "retina=on "*|"retina=off "*) scale_game_resolution || return 1 ;;
  esac
  write_applied "$want" || return 1
  rm -f "$RETINA_RECORD"
  return 0
}

resume_retina_transition() {
  # A start ended between replacing options.cfg and the stamp: tell from the file which of the
  # two settings it is scaled for, and put that in the stamp.
  local cfg="$GAME/options.cfg" from to before after now state=$RETINA
  read -r from to before after <"$RETINA_RECORD"
  case "$(cat "$APPLIED" 2>/dev/null)" in
    "retina=$to "*) rm -f "$RETINA_RECORD"; return ;;  # it was complete
  esac
  if [ -f "$cfg" ]; then
    now="$(sha256_of "$cfg")"
    [ -n "$now" ] || { echo "Could not read options.cfg"; return 1; }
    case "$now" in
      "$before") state=$from ;;
      "$after") state=$to ;;
      *)
        echo "options.cfg was edited while the change to RETINA=$to was incomplete: kept as it is for RETINA=$RETINA"
        swgl_notify "Your edited options.cfg was kept. If the game's picture has the wrong size, set the resolution in the game's options." ;;
    esac
  fi
  write_applied "retina=$state pending" && rm -f "$RETINA_RECORD"
}

display_scale() { # the main display's backing scale factor; fails when macOS doesn't give one
  local scale
  scale="$(osascript -l JavaScript -e 'ObjC.import("AppKit"); $.NSScreen.mainScreen.backingScaleFactor' 2>/dev/null)" &&
    LC_ALL=C awk -v s="$scale" 'BEGIN { exit !(s ~ /^[0-9]+(\.[0-9]+)?$/ && s + 0 > 0) }' && echo "$scale"
}

scale_game_resolution() {
  # Retina mode changes what a screen pixel is to the game (device pixels vs points), so the
  # resolution and UI scale saved in options.cfg would no longer fit the display: scale them
  # by the display's backing scale factor to keep the same picture size.
  local cfg="$GAME/options.cfg" scale tmp before after mode up=0 from=on
  [ "$RETINA" = on ] && up=1 from=off
  [ -f "$cfg" ] || return 0
  scale="$(display_scale)" || { echo "Could not read the display's scale factor"; return 1; }
  case "$scale" in 1|1.0) return 0 ;; esac
  tmp="$(mktemp "$cfg.swgl-tmp.XXXXXX")" || return 1
  # The record is there before the new file is, for resume_retina_transition.
  if before="$(sha256_of "$cfg")" && [ -n "$before" ] &&
     LC_ALL=C awk -v f="$scale" -v up="$up" '
    BEGIN { if (!up) f = 1 / f }
    {
      line = $0; cr = sub(/\r$/, "", line)
      if (line ~ /^[ \t]*(screenWidth|screenHeight)=[0-9]+$/) {
        split(line, kv, "="); line = kv[1] "=" int(kv[2] * f + 0.5)
      } else if (line ~ /^[ \t]*uiScalingFactor=[0-9.]+$/) {
        split(line, kv, "="); line = sprintf("%s=%f", kv[1], kv[2] * f)
      }
      printf "%s%s\n", line, (cr ? "\r" : "")
    }' "$cfg" >"$tmp" &&
     mode="$(stat -c %a "$cfg" 2>/dev/null || stat -f %Lp "$cfg")" && chmod "$mode" "$tmp" &&
     after="$(sha256_of "$tmp")" && [ -n "$after" ] &&
     echo "$from $RETINA $before $after" >"$RETINA_RECORD.tmp" && mv -f "$RETINA_RECORD.tmp" "$RETINA_RECORD" &&
     mv -f "$tmp" "$cfg"; then
    echo "Scaled the game resolution in options.cfg for RETINA=$RETINA (x$scale)"
  else
    rm -f "$tmp" "$RETINA_RECORD.tmp"
    echo "Could not scale the game resolution in options.cfg for RETINA=$RETINA"
    return 1
  fi
}

fix_game_password() {
  # The game reads its saved password from legends.cfg (loginClientEncHashedPassword) with
  # Windows DPAPI. On macOS the launcher cannot encrypt it: it writes plain base64, and it
  # loads the setting back from a different key, so the next save writes it empty. Encrypt
  # the password with DPAPI in this prefix instead (Resources/tools/swgl-dpapi.exe), taking
  # it from the launcher's Settings or, if that is empty, from its "Remember me" login for
  # the same account.
  local cfg="$GAME/legends.cfg" ini="$GAME/launchersettings.ini"
  local dpapi="$RES/tools/swgl-dpapi.exe" marker start i stored id pw enc
  [ -f "$cfg" ] && [ -f "$dpapi" ] || return 0

  # Play saves legends.cfg while the game is being started: let that write land first.
  marker="$(mktemp)"; start="$(stat -f %Fm "$marker")"; rm -f "$marker"
  for i in $(seq 20); do
    awk -v a="$(stat -f %Fm "$cfg")" -v b="$start" 'BEGIN { exit !(a >= b) }' && break
    sleep 0.1
  done

  cfg_value() { awk -v k="$1" '{ sub(/\r$/, "") } $0 ~ "^[ \t]*" k "=" { sub(/^[^=]*=/, ""); print; exit }' "$cfg"; }
  ini_value() { awk -v s="[$1]" -v k="$2" '
    { sub(/\r$/, "") } /^\[/ { in_s = ($0 == s); next }
    in_s && $0 ~ "^[ \t]*" k "[ \t]*=" { sub(/^[^=]*=[ \t]*/, ""); print; exit }' "$ini" |
    sed 's/\\\(.\)/\1/g'; }  # ini4j escapes "=" (base64 padding) as "\="
  dpapi() { "$WINE_HOME/bin/wine" "$dpapi" "$1" 2>/dev/null; }

  stored="$(cfg_value loginClientEncHashedPassword)"
  [ -n "$stored" ] && printf %s "$stored" | dpapi check && return 0
  id="$(cfg_value loginClientID)"
  [ -n "$id" ] || return 0
  # Plain base64 from the launcher's Settings; anything else (a blob from an older prefix) is unusable.
  pw="$(printf %s "$stored" | base64 -D 2>/dev/null)"
  if [ -z "$pw" ] || [ "$(printf %s "$pw" | base64)" != "$stored" ] || printf %s "$pw" | LC_ALL=C grep -q '[[:cntrl:]]'; then
    pw=""
    if [ -f "$ini" ] && [ "$(ini_value login remember)" = true ] &&
       [ "$(printf %s "$(ini_value login username)" | tr '[:upper:]' '[:lower:]')" = "$(printf %s "$id" | tr '[:upper:]' '[:lower:]')" ]; then
      pw="$(ini_value login password | base64 -D 2>/dev/null)"
    fi
  fi
  [ -n "$pw" ] || return 0
  enc="$(printf %s "$pw" | dpapi protect)" && [ -n "$enc" ] || { echo "Could not encrypt the game password"; return 0; }
  awk -v v="$enc" '{ cr = sub(/\r$/, "") }
    /^[ \t]*loginClientEncHashedPassword=/ { sub(/=.*/, "=" v) }
    { printf "%s%s\n", $0, (cr ? "\r" : "") }' "$cfg" >"$cfg.swgl-tmp" && mv "$cfg.swgl-tmp" "$cfg"
  echo "Saved the game password in legends.cfg (DPAPI)"
}

game_bundle_plist() { # <exe>
  sed "s/@EXE@/$1/; s/@ID@/$GAME_APP_ID/; s/@NAME@/$GAME_APP_NAME/" "$RES/gamemode/Info.plist"
}

game_bundle_ok() { # <Contents folder> <exe> <Wine's unix libraries> <source stamp>: complete, and this app's
  [ "$(cat "$1/.source" 2>/dev/null)" = "$4" ] && [ -x "$1/MacOS/$2" ] &&
    [ "$(readlink "$1/MacOS/ntdll.so")" = "$3/ntdll.so" ] && [ -f "$1/MacOS/ntdll.so" ] && [ -r "$1/MacOS/ntdll.so" ] &&
    cmp -s "$GAME_APP_ICON" "$1/Resources/app.icns" && game_bundle_plist "$2" | cmp -s - "$1/Info.plist"
}

ensure_game_bundle() {
  # The Game Mode bundle: a game bundle with a clone of Wine's loader, which macOS gives Game Mode
  # (enable_game_mode) and takes the game's name and icon from (game_app_identity), so it is made
  # with Game Mode off too. Fails when there is none.
  #
  # The loader finds ntdll.so next to its resolved path, so the bundle needs an ntdll.so link
  # to the app's Wine. A signed app cannot contain a link leaving a bundle, so the bundle is
  # assembled here, outside the app, and refreshed whenever the app's Wine changes or moves, or
  # its icon, Info.plist or ntdll.so link is not the app's.
  # The loader copy is unsigned, like Wine's loader as released: in the signed app it carries
  # the app's signature and entitlements, which macOS rejects inside a bundle they were not
  # made for (the process is killed with "Code Signature Invalid").
  local exe="$1" lib="$WINE_HOME/lib/wine/x86_64-unix" c="$GAME_APP/Contents" new="$SUPPORT/GameMode/.new.$$" src
  # SwgClient_r.exe, or the 64-bit test client SwgClient_Latest-x64.exe; the bundle's
  # executable takes the client's name (Info.plist template: @EXE@).
  case "$exe" in SwgClient_*.exe) ;; *) return 1 ;; esac
  src="$(stat -f '%i-%z-%m' "$lib/wine") $lib $exe $GAME_APP"
  if ! game_bundle_ok "$c" "$exe" "$lib" "$src"; then
    [ -f "$lib/ntdll.so" ] && [ -r "$lib/ntdll.so" ] ||
      { echo "Game Mode bundle not created: $lib/ntdll.so is missing or unreadable"; return 1; }
    # Complete before it gets its name: macOS must never see it without its icon.
    rm -rf "$new" && mkdir -p "$new/Contents/MacOS" "$new/Contents/Resources" &&
      cp "$GAME_APP_ICON" "$new/Contents/Resources/app.icns" &&
      cp -c "$lib/wine" "$new/Contents/MacOS/$exe" &&
      { codesign --remove-signature "$new/Contents/MacOS/$exe" 2>/dev/null || true; } &&
      ln -s "$lib/ntdll.so" "$new/Contents/MacOS/ntdll.so" && game_bundle_plist "$exe" >"$new/Contents/Info.plist" &&
      echo "$src" >"$new/Contents/.source" && game_bundle_ok "$new/Contents" "$exe" "$lib" "$src" &&
      rm -rf "$GAME_APP" && mv "$new" "$GAME_APP" ||
      { rm -rf "$new"; echo "Game Mode bundle not created"; return 1; }
    echo "Assembled the Game Mode bundle in $GAME_APP"
    # The Game Mode banner looks the icon up by the bundle identifier in LaunchServices.
    if [ -x "$LSREGISTER" ] && ! "$LSREGISTER" -f "$GAME_APP"; then
      echo "Could not register the Game Mode bundle; the next game start tries again"
      rm -f "$c/.source"
    fi
  fi
  if [ -e "$GAME_APP_OLD" ]; then
    [ ! -x "$LSREGISTER" ] || "$LSREGISTER" -u "$GAME_APP_OLD"
    rm -rf "$GAME_APP_OLD" && echo "Removed the former Game Mode bundle $GAME_APP_OLD"
  fi
  return 0
}

enable_game_mode() {
  # macOS turns Game Mode on only for a process whose executable is the executable of a bundle
  # declaring itself a game (LSSupportsGameMode). Wine runs every process from its loader, but
  # it can start one from a link in $TMPDIR/winetemp-<loader ino>-<size>-<mtime s>-<mtime ns>/
  # (CrossOver hack 22144, active when WINEDLLPATH is set) and reuses whatever exists there.
  # The program a `wine` command starts (the game, here) gets the link named "wine"; pointing
  # it at the Game Mode bundle's clone of the loader runs the game from that bundle.
  local exe="$1" lib="$WINE_HOME/lib/wine/x86_64-unix" m dir
  [ "$GAME_MODE" = on ] || return 0
  export WINEDLLPATH="$WINE_HOME/lib/wine"
  m="$(stat -f %Fm "$lib/wine")" || return 0
  dir="$(getconf DARWIN_USER_TEMP_DIR)winetemp-$(stat -f '%i-%z' "$lib/wine")-${m%.*}-$((10#${m#*.}))"
  # shellcheck disable=SC2174 # only winetemp-… is new; its parent is the user temp dir
  mkdir -p -m 700 "$dir" && ln -sfn "$GAME_APP/Contents/MacOS/$exe" "$dir/wine"
}

game_app_identity() {
  # The game's name and icon in the Dock, Cmd+Tab and the menu bar, for the Mac driver
  # (patches/winemac-app-icon.patch); otherwise the Dock says "wine", with an icon made from the
  # exe's that has no margin. The Dock takes the name from the bundle the process says it belongs
  # to. That doesn't turn Game Mode on: macOS goes by the path of the program itself.
  export SWGL_APP_NAME="$GAME_APP_NAME"
  if [ -r "$GAME_APP_ICON" ]; then export SWGL_APP_ICON="$GAME_APP_ICON"; fi
  if [ -f "$GAME_APP/Contents/Info.plist" ]; then
    export SWGL_APP_BUNDLE="$GAME_APP" SWGL_APP_BUNDLE_ID="$GAME_APP_ID"
  fi
}

# Diagnostics for app.log and Collect Logs (Resources/collect-logs.sh). All cheap, and none of
# it runs while the game plays.
DISPLAYS_CACHE="$CACHES/displays.txt"  # swgl_displays at app start, for the game start blocks

swgl_versions() {  # "wine cx-26.3.0-8 jre … d9mt d0629b7 app 0.0.1"
  tr -s '\n ' '  ' <"$RES/VERSIONS" | sed 's/ $//'
}

# Whether this Mac runs x86_64 code, i.e. Wine (Rosetta installed and supported). For tests,
# SWGL_TEST_NO_ROSETTA=1 makes it fail.
swgl_x86_ok() {
  [ -z "${SWGL_TEST_NO_ROSETTA:-}" ] && /usr/bin/arch -x86_64 /usr/bin/true 2>/dev/null
}

swgl_system_info() {  # the Mac, power and settings, one line each (sysctl and pmset are fast)
  local mode
  echo "Mac: $(sysctl -n hw.model), $(sysctl -n machdep.cpu.brand_string)" \
    "($(sysctl -n hw.perflevel0.physicalcpu 2>/dev/null)+$(sysctl -n hw.perflevel1.physicalcpu 2>/dev/null) cores)," \
    "$(($(sysctl -n hw.memsize) / 1073741824)) GB, macOS $(sw_vers -productVersion) ($(sw_vers -buildVersion))"
  mode="$(pmset -g 2>/dev/null | awk '
    $1 == "lowpowermode" && $2 == 1 { print "Low Power Mode" }
    $1 == "powermode" { print ($2 == 1 ? "Low Power Mode" : $2 == 2 ? "High Power Mode" : "power mode automatic") }' | head -1)"
  echo "Power: $(pmset -g ps 2>/dev/null | sed -n "1s/.*'\(.*\)'.*/\1/p")${mode:+, $mode};" \
    "Rosetta $([ -e /Library/Apple/usr/libexec/oah/libRosettaRuntime ] && echo installed || echo "not installed")," \
    "x86 translation $(swgl_x86_ok && echo works || echo fails)"
  echo "Settings: $(swgl_settings | tr '\n' ' ')"
}

swgl_displays() {  # one "Display:" line per screen; system_profiler takes a moment
  system_profiler SPDisplaysDataType 2>/dev/null | awk '
    function out() {
      if (name != "") {
        s = "Display: " name (type != "" ? " (" type ")" : "") ", " res
        if (ui != "") {
          split(res, r, " "); split(ui, u, " ")
          s = s ", looks like " ui (u[1] > 0 ? sprintf(" (scale %g)", r[1] / u[1]) : "")
        }
        print s (main ? ", main" : "") (mirror ? ", mirrored" : "")
      }
      name = type = res = ui = ""; main = mirror = 0
    }
    /^ *$/ { next }
    { i = match($0, /[^ ]/); line = substr($0, i) }
    line == "Displays:" { out(); d = i; next }
    d && i <= d { out(); d = 0 }
    d && line ~ /:$/ { out(); name = substr(line, 1, length(line) - 1); next }
    d && sub(/^Display Type: /, "", line) { type = line }
    d && sub(/^Resolution: /, "", line) { sub(/ \(.*\)$/, "", line); res = line }
    d && sub(/^UI Looks like: /, "", line) { ui = line }
    d && line == "Main Display: Yes" { main = 1 }
    d && line == "Mirror: On" { mirror = 1 }
    END { out() }'
}

# Crash reports macOS wrote for this app's processes, newest first (find tests narrow them
# down, e.g. -newer FILE or -mtime -7): the game, and Wine, Java and Metal's shader compiler
# when they ran for SWGL on Mac (other apps' reports stay out).
swgl_crash_reports() {
  local f
  find "$HOME/Library/Logs/DiagnosticReports" -maxdepth 1 -type f \( -name 'SwgClient*' -o -name '*wine*' \
    -o -name '*java*' -o -name 'SWGLonMac*' -o -name 'MTLCompilerService*' \) "$@" -print0 2>/dev/null |
    xargs -0 ls -t 2>/dev/null | while IFS= read -r f; do
      case "${f##*/}" in
        SwgClient*) ;;
        MTLCompilerService*) LC_ALL=C grep -q -E '"responsibleProc" : "(SwgClient|wine)' "$f" || continue ;;
        *) LC_ALL=C grep -q -i -E 'swglonmac|SWGL on Mac' "$f" || continue ;;
      esac
      echo "$f"
    done
}

game_exit_note() {
  # After the game: how long it ran, its exit status, and any crash report macOS or the game
  # (a minidump) wrote since it started. macOS writes its report shortly after the process is
  # gone, so after an abnormal exit look again for a few seconds.
  local exe=$1 status=$2 since=$3 secs=$4 how reports i
  how="status $status"
  [ "$status" -gt 128 ] && how+=" (signal $(kill -l $((status - 128)) 2>/dev/null), unless the game's own exit code)"
  for i in 1 2 3 4 5 6 7 8 9 10; do
    reports="$(swgl_crash_reports -newer "$since"; find "$GAME" -maxdepth 1 -name '*.mdmp' -newer "$since" 2>/dev/null)"
    [ -n "$reports" ] || [ "$status" = 0 ] || [ "$i" = 10 ] || { sleep 1; continue; }
    break
  done
  echo "=== $(date '+%F %T') game exit: $exe, $how after $((secs / 3600))h$(printf '%02dm%02ds' $((secs / 60 % 60)) $((secs % 60)))"
  if [ -n "$reports" ]; then
    printf '%s\n' "$reports" | sed 's|.*/||' |
      awk 'NR <= 5 { print "Crash report: " $0 } END { if (NR > 5) print "Crash report: and " NR - 5 " more" }'
  else
    echo "No new crash report"
  fi
}

swgl_notify() {
  osascript -e "display notification \"$1\" with title \"SWGL on Mac\"" >/dev/null 2>&1 || true
}

swgl_alert() {
  osascript -e "display alert \"SWGL on Mac\" message \"$1\" as critical" >/dev/null 2>&1 || true
}
