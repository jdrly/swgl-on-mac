# SWGL on Mac

A native macOS app for playing [SWG Legends](https://swglegends.com) on Apple Silicon Macs.

> **SWGL on Mac is an unofficial community project.** It is not made, endorsed or supported
> by the SWG Legends team. SWG Legends does not officially support mods or clients that don't
> come directly from them, so using SWGL on Mac is at your own risk, and the SWG Legends team
> can't help with problems it causes. It runs their official launcher and game client
> unchanged.
>
> **All support for SWGL on Mac comes from its developer, Jan Drlý (Pharaphobia).** Please send
> questions, bug reports and logs to Pharaphobia on Discord or as a
> [GitHub issue](https://github.com/jdrly/swgl-on-mac/issues), never to the SWG Legends team.

The official Java launcher runs natively (Zulu 8 + JavaFX, arm64). The 64-bit DirectX 9 game
client runs in a bundled Wine (CrossOver 26.3 based, WoW64, with x87 acceleration for 32-bit
clients) on
[d9mt](https://github.com/jdrly/d9mt), a Direct3D 9 to Metal driver.

## Install

**Requirements:** a Mac with Apple Silicon, macOS 26 or 27 (developed on macOS 27), Rosetta,
an internet connection, and about 10 GB of free space for the game. The game runs in an Intel
(x86_64) Wine, so it depends on Rosetta, which Apple keeps only for certain older games from
macOS 28 on. A version for macOS 28 is planned
([#20](https://github.com/jdrly/swgl-on-mac/issues/20)); until it is announced, don't upgrade
a Mac you play on to macOS 28.

1. Download `SWGL-on-Mac-<version>.dmg` from
   [Releases](https://github.com/jdrly/swgl-on-mac/releases), open it and drag
   **SWGL on Mac** into Applications.
2. Open SWGL on Mac. On first start a welcome window downloads the official SWG Legends
   launcher from swglegends.com and prepares everything (about a minute). If Rosetta is not
   installed (updating to macOS 27 removes it), SWGL on Mac installs it, which accepts
   Apple's Rosetta licence.
3. Log in to the launcher. It installs the game and keeps it up to date, as on Windows.

The app is signed and notarized by Apple. It checks for updates once a day and offers new
versions with a click (see [Updates](#updates)).

## Using it

- **SWGL on Mac menu:** *About SWGL on Mac*, *Check for Updates…*, *Settings…* (⌘,), *Open
  SWGL in Finder*, which opens the game folder (where mods and `custom.cfg` go), and *Collect
  Logs…* (see [Reporting problems](#reporting-problems)).
- **Settings:** *Retina Mode* (full-resolution rendering, on by default), *Show Metal HUD*
  (frame rate overlay), *Game Mode* (macOS Game Mode in full screen, on by default),
  *Mouse-Look Speed* (how fast the camera turns, 0.25× to 4×; 1× is the same as on Windows),
  *Debug Mode* (much more detailed game logs, at some cost in performance; off by default).
  Changes apply the next time the game starts. *Check for updates automatically* (on by
  default) is the daily update check. A Retina Mode change also scales the resolution and UI
  scale saved in the game's `options.cfg`, once, even if a start fails halfway: the game
  doesn't start until the settings are applied completely, and an `options.cfg` you edited
  meanwhile stays as it is (`scripts/test-retina.sh` checks this in a sandbox).
- **Maintenance menu:** hold Option while opening the app for logs, Collect Logs and Debug
  Mode (also when the launcher does not start), the renderer fallback (wined3d), Wine
  configuration and a Wine reset that keeps the game files.
- The launcher's saved password is handed to the game, so the login screen is filled in.
- Game files, the Wine prefix and settings live in `~/Library/Application Support/SWGLonMac`,
  logs in `~/Library/Logs/SWGLonMac`.

## Updates

SWGL on Mac updates itself with [Sparkle](https://sparkle-project.org). It looks for a new
version once a day (Settings → *Check for updates automatically*) or when you choose
*Check for Updates…*, shows what changed, and installs it only when you click *Install*: it
downloads just the changed files where it can, replaces the app and relaunches it. Your game
files and settings are not touched. While the game is running nothing interrupts it: the daily
check waits, and an update you start is installed once you quit the game.

Version 0.0.1 has no updater; install the next version once by hand from
[Releases](https://github.com/jdrly/swgl-on-mac/releases).

## Reporting problems

1. Choose **SWGL on Mac → Collect Logs…** (in the launcher's menu bar). It saves
   `SWGL-on-Mac-logs-<date>.zip` to your Desktop and shows it in Finder.
2. Send that zip with a short description of what happened and when to **Pharaphobia on
   Discord** or attach it to a [GitHub issue](https://github.com/jdrly/swgl-on-mac/issues).
   Please don't send it to the SWG Legends team: they don't support SWGL on Mac.

The zip holds the app's logs, settings, system details (Mac model, macOS, displays) and
recent crash reports. Your account password, account name, e-mail address, user name and
serial numbers are left out or replaced. Turn on **Settings → Debug Mode** only when asked:
it makes the logs much more detailed for the next game start, but costs some performance and
disk space, so turn it off again afterwards.

## Known limitations (0.1.3, early beta)

- **Short hitches when entering new areas.** The game loads new content on its main thread,
  and on a Mac that code runs translated (Rosetta). Profiling shows the time is the game's own
  work, not the graphics driver or Wine, so it can't be fixed from outside the game (#4).
- **The chase camera pulls in at every wall.** That is the game's camera collision. The
  in-game option *Simple Camera Collision*, or `cameraSimpleCollision=1` under
  `[ClientGame/FreeChaseCamera]` in `custom.cfg`, makes it calmer.
- Apple Silicon only.

## How it works

### First run

The app does not ship SWG Legends' launcher. On first start a welcome window
(`src/native/Setup.swift`, SwiftUI) downloads it from SWG Legends' own URL
(`LAUNCHER_ZIP_URL` in `src/common.sh`), unpacks it into the game folder (without its Windows
Java runtime) and prepares the Wine prefix. Once the launcher is there, the window never shows
again, and the launcher updates itself. macOS only waits a moment for a launched app to check
in, so when setup took longer the app relaunches itself once (`src/main.sh`); otherwise the
launcher would run as an anonymous `java` process without the app's menus.

### Launcher and menus

The official launcher runs unchanged. Its Java process owns the menu bar while the launcher is
in front, so `src/java/Launcher.java` starts it in that JVM and loads
`src/native/swglmenus.m`, which adds the native menus. *Settings…* opens
`src/native/Settings.swift`, a SwiftUI window in a helper app of its own: the launcher's Java is
linked against the macOS 11 SDK, so a window in its process would get the old design. It
writes the same `settings.conf` as the maintenance menu, through `Resources/settings.sh`.

### Updates

Sparkle 2 runs inside the launcher's Java process, beside the menus
(`src/native/swglupdates.m`), with the app bundle as the bundle to update (the process's own
main bundle is the Java runtime's). It only starts when the process is registered as the app
(`io.github.jdrly.swglonmac`), since Sparkle quits and relaunches it. Updates are EdDSA-signed;
the feed is `appcast.xml` of the latest GitHub release, with delta updates from the five
previous versions. Info.plist turns automatic checks on without Sparkle's permission prompt and
keeps installing a user decision. The update window is the app's own, in SwiftUI
(`src/native/UpdateWindow.swift`, driven by the user driver in `swglupdates.m`), and the Settings
window switches automatic checks (`SUEnableAutomaticChecks` in the app's defaults).

Sparkle cannot see the game, which runs in Wine processes from inside the app (or from the
Game Mode bundle), so the app checks for those itself: background checks wait until the game
has quit, an install started while it runs is held until it quits, and quitting the launcher
with an update ready keeps the process waiting for the game, so the app is never replaced under
a running game.

For testing, `defaults write io.github.jdrly.swglonmac SWGLUpdateFeedURL <url>` replaces the
feed; `scripts/test-update.sh` builds two versions and serves a local feed.

### Game Mode

macOS enables Game Mode only for a full-screen process whose executable is the executable of
a bundle declaring itself a game, while every Wine process runs Wine's loader. Right before the
client starts, the wine shim (`ensure_game_bundle` in `src/common.sh`) assembles
`~/Library/Application Support/SWGLonMac/GameMode/SWG Legends.app`: an unsigned copy of Wine's
loader as `SwgClient_r.exe`, an `ntdll.so` link back to the app's Wine, the app's icon, and an
Info.plist with `LSSupportsGameMode`. With Game Mode on, `enable_game_mode` then sets
`WINEDLLPATH`, which makes Wine start the program from a link in
`$TMPDIR/winetemp-<loader inode>-…/`, and points that link at the bundle, so the game runs as
`SWG Legends.app`. The bundle lives outside the app because a signed app cannot contain a link
that leaves a bundle, and the loader copy is unsigned because macOS rejects the app's signature
inside a bundle it was not made for.

macOS looks up the icon of its Game Mode banner by the bundle's identifier in LaunchServices, so a
new bundle is registered there (`lsregister -f`) once it is complete. macOS keeps "no icon" for an
identifier it once saw without one, which `SWGLGame.app` of 0.1.1 and older was. So the bundle has
an identifier of its own (`io.github.jdrly.swglonmac.swglegends`), and the first game start after
the update unregisters and removes the old one. The bundle is made again when the app's Wine, icon
or version changes, or its `ntdll.so` link doesn't lead to the app's Wine. When it can't be made
complete, the game starts from Wine's own loader, without Game Mode.

### The game's icon and name

Wine makes the game's Dock and Cmd+Tab icon from the client's Windows icon, without the margin
macOS icons have, so it looks larger than other apps', and the Dock names the game after Wine's
loader, *wine*. For the game only, with Game Mode on or off, the wine shim (`game_app_identity`)
sets `SWGL_APP_ICON`, `SWGL_APP_NAME`, `SWGL_APP_BUNDLE` and `SWGL_APP_BUNDLE_ID`, and the patched
Mac driver (`patches/winemac-app-icon.patch`):

- loads that icon, the app's own, which has the margin; if it can't, Wine's stays;
- gives LaunchServices the name (*SWG Legends*), the Game Mode bundle and its identifier right
  before the game becomes a foreground app, the only moment the Dock reads them (it shows the
  bundle's file name), and names the Hide and Quit menu items after it.

Belonging to the bundle this way doesn't turn Game Mode on: macOS goes by the path of the program
itself. `scripts/test-game-app.sh` checks the bundle and these variables in a sandbox, and
`scripts/test-winemac-app-icon.sh` the driver's part.

### msync

Wine's threads normally wait for each other through its server process. With msync
(`WINEMSYNC=1`) they do it in shared memory, which is faster, but in this Wine a thread that exits
then closes a file, pipe or queue of another one. `patches/ntdll-msync-alert-fd.patch` fixes that
in Wine's `ntdll.so`, and `patches/ntdll-foreign-thread-faults.patch` lets a crash on a thread that
isn't Wine's end the game instead of hanging it. An app built with that `ntdll.so` has a marker
beside it (`ntdll.patched`), and only then `swgl_msync_env` (`src/common.sh`) turns msync on, for
every Wine program the app starts. `WINEMSYNC=0` in the environment, or in a
`debug.env` in `~/Library/Application Support/SWGLonMac`, turns it off.
Programs of one prefix must agree, so while some still run, the app keeps to the mode they were
started with; a change applies once they have all ended. `scripts/test-ntdll-msync.sh` checks this
in a sandbox.

### Saved password

The game reads its saved password from `legends.cfg` (`loginClientEncHashedPassword`) with
Windows DPAPI. On macOS the official launcher cannot encrypt it (it writes plain base64, and
reads the setting back from a different key, so the next save writes it empty). Right before
the client starts, the wine shim encrypts the password with DPAPI inside the app's Wine
(`swgl-dpapi.exe`, built by `scripts/build-wintools.sh` from `src/win`). The password comes
from the launcher's Settings or, if that is empty, from its "Remember me" login when the
account names match.

### Mouse

SWG re-centres or re-asserts the cursor with `SetCursorPos` every frame and reads DirectInput.
Wine's stock Mac driver warps the real cursor each time and drops the queued mouse moves, so
camera turning stutters and the cursor jitters (macOS even magnifies it as if shaken). The
patched driver (`patches/winemac-swg.patch`):

- delivers raw device deltas while the game hides the cursor (mouse-look), with the macOS
  cursor frozen;
- subtracts the displacement of its own cursor warps from the next device delta (macOS folds
  it into that event), so entering combat mode with the pointer in a corner does not spin the
  camera;
- treats a `SetCursorPos` to a position the cursor just had as a no-op, as on Windows, and
  keeps the server cursor where it is so DirectInput does not count the move twice.

A second patch (`patches/winemac-input.patch`) makes mouse-look smooth at any frame rate. Stock
Wine queues mouse moves for the game's thread, which picks them up once per frame, and AppKit
itself coalesces mouse moves to one event per display refresh and delivers it about a refresh
late. Since SWG reads DirectInput once per frame, each frame then got zero, one or two
refreshes' worth of motion, so turning juddered and changed with every ⌘-Tab. With the patch:

- while mouse-look is active, the driver takes the mouse's raw deltas from GameController's
  `GCMouse` (around 1000 per second for a typical mouse) instead of from AppKit's events;
- an input thread of the driver sends them to the Wine server as they arrive, as on Windows,
  so the game sees all motion up to the moment it reads input.

`GCMouse` reports device counts, like Windows raw input, so the macOS pointer speed setting
does not affect mouse-look; *Settings → Mouse-Look Speed* (`MOUSE_SPEED`, the driver's
`RawMouseGameControllerScale`) and the in-game mouse sensitivity do.

Mouse acceleration is off in the prefix (`MouseSpeed=0`): SWG applies Windows acceleration per
input event, which Wine batches differently. Smooth camera also needs d9mt's display-paced
presentation (`d3d9.presentInterval = 1` in `src/d9mt.conf`).

### d9mt

d9mt (D3D9 → Metal) is maintained by Jan Drlý at https://github.com/jdrly/d9mt, a fork of
neo773's d9mt, which was archived upstream. `scripts/build-d9mt.sh` builds it at a pinned
commit with that repo's own build recipe and strips the binaries; the app ships d9mt's
licenses and third-party notices in `Resources/licenses/d9mt`. Fixes SWG needed:

- `6a7473c`: varyings are declared with their real type instead of a hardcoded `float4`. The
  scalar D3D9 fog varying of SM1.x/2.0 shaders made Apple's GPU compiler crash (macOS 27), so
  every SWG pixel shader failed and the screen stayed black.
- `02e7a66`: the occlusion-query buffer uses VirtualAlloc'd memory, which a 32-bit process can
  address.
- `fd76b39` (jdrly/d9mt#1): SWG's 60 Hz fullscreen request no longer becomes a hard frame limit
  of exactly one refresh on top of vsync, which made presentation latch at 30 fps after a hitch
  on 60 Hz displays.
- `159bec7` (jdrly/d9mt#2): the embedded fixed-function and blit metallibs come in two builds,
  the SDK's newest Metal language (MSL 4.1) and a Compat one for macOS 26.0, which the driver
  falls back to where Metal rejects MSL 4.1; before, macOS 26 showed a black screen (#25).
- `c9ae56d` (pinned in SWGL on Mac 0.1.0): texture views are kept alive until the GPU retires
  them (jdrly/d9mt#24), 4K GPU cost is lower (jdrly/d9mt#18), and the 64-bit build
  (`d3d9-x64.dll`, `winemetal64.dll`) is the one SWG Legends' 64-bit client uses.
- `73511be` (pinned in SWGL on Mac 0.1.1; SWTOR on Mac 0.1.6 ships the same build):
  - The macOS 26 black screen after the first loading screen (#40, jdrly/d9mt#110). `c9ae56d`
    tagged every metallib its AIR compiler writes as AIR 2.9, and Metal reads that `VERS` tag as
    the library's deployment target: macOS 26 supports up to AIR 2.8, so it rejected every game
    shader. Before macOS 27 each metallib carried its bitcode's own version, AIR 2.7; on
    macOS 27 and later it stayed 2.9, byte-identical to before.
  - The AIR cache is keyed on the shader codegen (jdrly/d9mt#122). Its lineage names `c9ae56d`'s
    bridge (LC_UUID `2BBB585C`), so on macOS 27 players keep the shaders 0.1.0 compiled; on
    macOS 26 that cache has 2.9 tags and starts cold.
  - A draw whose vertex range runs past a buffer's end no longer reads past the buffer's copy,
    which crashed when it crossed into an unmapped page (jdrly/d9mt#57).
  - A texture sampled before its first write reads zero, as on Windows, instead of undefined
    memory, which an M4 showed as magenta icons (jdrly/d9mt#105).
  - An MSAA resolve of part of a surface lands at its offset instead of resolving the whole
    surface into (0,0) (jdrly/d9mt#125).
- `80b9fd2` (pinned in SWGL on Mac 0.1.2):
  - The AIR compiler writes Apple's own versions for each macOS, in the bitcode as well as the
    `VERS` tag (jdrly/d9mt#167): AIR 2.8 / Metal 4.0 before macOS 27, AIR 2.9 / Metal 4.1 on
    macOS 27 and later. The target comes from `kern.osproductversion` (`D9MT_AIR_MACOS=<major>`
    overrides it), and `wine.log` names it: `d9mt: AIR target macOS 26: AIR 2.8 / Metal 4.0`.
    `scripts/test-d9mt-air.sh` checks the prebuilt bridge.
  - The shader codegen is new and continues no earlier AIR cache, so the game's shaders compile
    once more after the update.
  - d9mt recognises `SwgClient_r.exe` and gives it its own `swg` app profile (jdrly/d9mt#294),
    which starts at the defaults every other game gets.
- `d032085` (pinned in SWGL on Mac 0.1.3):
  - The `swg` app profile now draws partial depth clears inside the open render pass instead of
    splitting it (jdrly/d9mt#319).
  - Independent staged vertex and index buffer uploads are encoded ahead of deferred render
    passes instead of splitting them (jdrly/d9mt#325).
  - The frame-rate limiter learns how late macOS sleeps wake instead of busy-waiting for a
    fixed window, cutting idle CPU and heat while capped (jdrly/d9mt#320).
  - Out-of-memory guards return `D3DERR_OUTOFVIDEOMEMORY` cleanly on buffer allocation,
    `DISCARD` renames, staging uploads and map buffers instead of crashing.
  - The pipeline state cache keeps entries eligible for prewarming across 1024 sessions instead
    of 32. The AIR codegen id changed, so shaders compile once more after updating.

d9mt's caches are the app's own, in `~/Library/Caches/SWGLonMac/d9mt`: compiled shaders
(`air-cache.sqlite3`), Metal's pipeline archives (`pso`) and the pipeline state cache (`state`),
the list of pipelines the game used, which d9mt rebuilds in the background in later sessions.
0.1.2 and older left that list in `~/Library/Caches/d9mt/state`, which every d9mt app shares; the
first game start after updating copies the game's file and its journal from there, once, and leaves
the originals alone (`migrate_state_cache` in `src/common.sh`). It copies nothing when d9mt's crash
guard (`.prewarm`, `.trips`) is beside them, because one of those pipelines may have crashed the
game. `.state-cache-migrated` in Application Support records that it is done, so a list d9mt drops
after repeated crashes doesn't come back. The app keeps up to 2048 pipelines instead of d9mt's 1024,
which SWG exceeds across planets and settings. `D9MT_STATE_CACHE` and `D9MT_STATE_CACHE_MAX` in the
environment override both. `scripts/test-state-cache.sh` checks this in a sandbox.

### Microsoft's D3DX

SWG Legends' 64-bit client compiles its HLSL shaders while it loads, with D3DX
(`d3dx9_31.dll`). Wine's own d3dx9_31 compiles HLSL with vkd3d-shader, which rejects them (a
variable named `point` is a keyword to it). The app doesn't ship Microsoft's DLL: on the first
start after installing or updating, `ensure_d3dx9` (`src/common.sh`) downloads Microsoft's DirectX
End-User Runtime redistributable from Microsoft, or winetricks' mirror of it, takes the 64-bit
`d3dx9_31.dll` out of it (checked against a pinned SHA-256), keeps it in
`~/Library/Caches/SWGLonMac/d3dx9` and copies it into the prefix's `system32`. On every start it
checks that DLL and the override `d3dx9_31=native,builtin` for `SwgClient_r.exe` (read from the
prefix's `user.reg`, without starting Wine) and repairs either; without them the app says so and
doesn't start the launcher. `scripts/test-d3dx9.sh` checks this in a sandbox.

## Building

- `scripts/build-d9mt.sh` builds d9mt into `prebuilt/d9mt` (Homebrew bash, mingw-w64, cmake,
  ninja and Xcode; LLVM 15 is built once, or reused via `D9MT_LLVM`).
- `scripts/build-wintools.sh` builds the small Windows helpers into `prebuilt/wintools`.
- `scripts/build-winemac.sh` builds Wine's Mac driver from the exact source of the bundled Wine
  with `patches/winemac-swg.patch`, `patches/winemac-input.patch` and
  `patches/winemac-app-icon.patch` into `prebuilt/winemac`.
- `scripts/build-ntdll.sh` builds Wine's `ntdll.so` from the same source with
  `patches/ntdll-msync-alert-fd.patch` and `patches/ntdll-foreign-thread-faults.patch` into
  `prebuilt/ntdll`, and checks that only the patched functions differ from the bundled Wine's.
  Without `prebuilt/ntdll`, `build.sh` keeps Wine's own `ntdll.so` and msync stays off;
  `SWGL_REQUIRE_NTDLL=1` makes it an error.
- `build.sh` assembles `dist/SWGL on Mac.app` from pinned, checksummed downloads plus those
  pieces (`--install` also copies it to /Applications). It needs a JDK 9+ (`javac` and
  `jni.h`; Homebrew `openjdk` is found automatically, or set `JAVAC`), Xcode's Swift, and
  Homebrew `mingw-w64` (to strip debug info from Wine's Windows modules).
- `scripts/release.sh` signs the app with a Developer ID (hardened runtime, entitlements in
  `src/entitlements`), builds the DMG, notarizes and staples it, generates the update feed
  (`appcast.xml` and delta updates, signed with the EdDSA key from Sparkle's `generate_keys`
  in the login keychain, notes from `release-notes/<version>.md`), checks every delta, and
  creates a draft GitHub release; publishing it releases the update. `IDENTITY` and
  `NOTARY_PROFILE` override the defaults; `--sign-only` stops after signing, `--no-notarize`
  skips notarization and the GitHub release (dry runs).
- Or from GitHub Actions (`.github/workflows/release.yml`): pushing a tag `v<version>` builds,
  signs and notarizes the app and creates the draft release with the DMG. Then
  `scripts/release.sh --feed <version>`, on the Mac with the EdDSA key, adds `appcast.xml` and
  the deltas to the draft. A manual run of the workflow does the same build without a release.

`prebuilt/` holds the outputs of these scripts, so `build.sh` works from a fresh clone.

## Credits and licenses

- SWG Legends, its launcher and game files belong to the SWG Legends team; Star Wars Galaxies
  and related marks belong to their owners.
- [Wine](https://www.winehq.org) (LGPL-2.1+), built by athei
  ([athei/mach9](https://github.com/athei/mach9), formerly athei/wine-build) from CodeWeavers'
  CrossOver 26.3 sources with athei's patches. `build.sh` downloads that build from
  [jdrly/wine-engine](https://github.com/jdrly/wine-engine), which also keeps the Wine source it
  was built from; this repository's changes to it are in `patches/`. The bundled Wine includes Apple's
  `libd3dshared.dylib` from the Game Porting Toolkit, under Apple's license (shipped beside it);
  Apple's D3DMetal is removed, since SWG does not use it.
- [d9mt](https://github.com/jdrly/d9mt) (zlib, bridge LGPL-2.1+), with DXVK and DXMT code.
- Microsoft's `d3dx9_31.dll` (64-bit), which the 64-bit game client compiles its shaders with,
  is not part of the app: each Mac downloads it from Microsoft's DirectX End-User Runtime
  redistributable (or winetricks' mirror of it) on first start.
- [Azul Zulu](https://www.azul.com/downloads/) 8 with JavaFX (GPLv2 with Classpath Exception).
  The build changes one thing in it: the SDK version recorded in `bin/java`'s header
  (`vtool -set-build-version`), so macOS gives the launcher's windows the current design.
- [Sparkle](https://sparkle-project.org) 2 for updates (MIT, with bsdiff and other notices;
  shipped in `Resources/licenses/sparkle`).
- [llvm-mingw](https://github.com/mstorsjo/llvm-mingw) for the Windows helpers.

## License

The code in this repository is under the [zlib license](LICENSE), except
the files in `patches/`, which modify Wine and are under Wine's LGPL-2.1+. The files in
`prebuilt/` and everything the build downloads keep their own licenses (see above; d9mt's are
in `prebuilt/d9mt`).
