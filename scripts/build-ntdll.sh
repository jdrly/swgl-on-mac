#!/bin/bash
# Rebuilds prebuilt/ntdll: the unix side of Wine's ntdll (x86_64) from the exact athei/wine commit
# of the bundled Wine, with these patches in this order (see the patch comments):
#   ntdll-msync-alert-fd.patch         an exiting thread no longer closes an unrelated file under msync
#   ntdll-foreign-thread-faults.patch  a fault on a thread Wine didn't create ends the process
#                                      instead of hanging it
# Outputs in prebuilt/ntdll/:
#   ntdll.so               ad-hoc signed (release.sh signs the app's copy)
#   wine-tag, VERSION      the Wine it is for; the sources and patches with their SHA-256, which
#                          build.sh checks
#   COPYING.LIB, LICENSE   Wine's license texts (LGPL-2.1-or-later), from the same sources
#
# Configured as athei's build-wine.sh, with the macOS 26.5 SDK (a newer one has pipe2, which the
# bundled ntdll.so does not use). The unpatched ntdll.so is built too, and scripts/ntdll-compare.py
# checks it against the bundled one, and the patched one against it.
#
#   scripts/build-ntdll.sh       work dir: $NTDLL_WORK (default swgl-on-mac-ntdll in $TMPDIR)
#
# Needs Xcode, the Command Line Tools with the macOS 26.5 SDK, Rosetta and Homebrew bison
# (brew install bison).
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
OUT="$ROOT/prebuilt/ntdll"
PATCHES="ntdll-msync-alert-fd ntdll-foreign-thread-faults"
ENGINE_NTDLL_SHA256=f1ca0f092c9435299bb06f2e6e9c92b52b4b0ab5016a42c1a4ce01ccc18c9f4a  # the ntdll.so in WINE_URL
tmp="${TMPDIR:-/tmp}"
W="${NTDLL_WORK:-${tmp%/}/swgl-on-mac-ntdll}"
case "$W" in *" "*) echo "NTDLL_WORK must not contain spaces (Wine's makefiles break on them)" >&2; exit 1 ;; esac
SDK=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
[ -d "$SDK" ] || { echo "Needs the macOS 26.5 SDK at $SDK (Command Line Tools)" >&2; exit 1; }

# The pins of the bundled Wine (build.sh) and of its sources (scripts/build-winemac.sh).
pin() { sed -n "s/^$2=\([^ ]*\).*/\1/p" "$1"; }
WINE_TAG="$(pin build.sh WINE_TAG)"
WINE_URL="$(pin build.sh WINE_URL)"
WINE_SHA256="$(pin build.sh WINE_SHA256)"
WINE_COMMIT="$(pin scripts/build-winemac.sh WINE_COMMIT)"
WINE_SRC_URL="$(pin scripts/build-winemac.sh WINE_SRC_URL)"
WINE_SRC_SHA256="$(pin scripts/build-winemac.sh WINE_SRC_SHA256)"
MINGW_URL="$(pin scripts/build-winemac.sh MINGW_URL)"
MINGW_SHA256="$(pin scripts/build-winemac.sh MINGW_SHA256)"
for v in WINE_TAG WINE_URL WINE_SHA256 WINE_COMMIT WINE_SRC_URL WINE_SRC_SHA256 MINGW_URL MINGW_SHA256; do
  [ -n "${!v}" ] || { echo "No $v in build.sh or scripts/build-winemac.sh" >&2; exit 1; }
done
[ "$(pin scripts/build-winemac.sh WINE_TAG)" = "$WINE_TAG" ] ||
  { echo "scripts/build-winemac.sh has the sources of another Wine than build.sh's $WINE_TAG" >&2; exit 1; }
WINE_URL="${WINE_URL//\$WINE_TAG/$WINE_TAG}"
WINE_SRC_URL="${WINE_SRC_URL//\$WINE_TAG/$WINE_TAG}"
WINE_SRC_URL="${WINE_SRC_URL//\$WINE_COMMIT/$WINE_COMMIT}"

# prints path of the verified download (build.sh's cache); bash drops set -e inside $(…)
fetch() { # url sha256
  local url=$1 sha=$2 dir="$ROOT/.cache/$2" file
  file="$dir/$(basename "$url")"
  if [ ! -f "$file" ]; then
    mkdir -p "$dir"
    echo "Downloading $url" >&2
    curl -fL --progress-bar -o "$file.part" "$url" && mv "$file.part" "$file" || return 1
  fi
  echo "$sha  $file" | shasum -a 256 -c --quiet >&2 || return 1
  echo "$file"
}
sha256_of() { shasum -a 256 "$1" | cut -d' ' -f1; }

src_tgz=$(fetch "$WINE_SRC_URL" "$WINE_SRC_SHA256")
mingw_txz=$(fetch "$MINGW_URL" "$MINGW_SHA256")
wine_txz=$(fetch "$WINE_URL" "$WINE_SHA256")

mkdir -p "$W"
unpack() { # <archive> <folder>: once per folder name
  [ ! -d "$2" ] || return 0
  rm -rf "$2.part" && mkdir "$2.part"
  tar -xf "$1" -C "$2.part" --strip-components 1
  mv "$2.part" "$2"
}
PRISTINE="$W/src-$WINE_COMMIT"
MINGW="$W/mingw-$MINGW_SHA256"
unpack "$src_tgz" "$PRISTINE"
unpack "$mingw_txz" "$MINGW"
tar -xOf "$wine_txz" wine/lib/wine/x86_64-unix/ntdll.so >"$W/ntdll-engine.so"
engine_sha="$(sha256_of "$W/ntdll-engine.so")"
[ "$engine_sha" = "$ENGINE_NTDLL_SHA256" ] ||
  { echo "The bundled Wine's ntdll.so is not the expected one (ENGINE_NTDLL_SHA256)" >&2; exit 1; }

for v in stock patched; do
  rm -rf "$W/src-$v" && cp -c -R "$PRISTINE" "$W/src-$v"
done
for p in $PATCHES; do
  patch -d "$W/src-patched" -p1 --quiet --posix <"patches/$p.patch"
done

export MACOSX_DEPLOYMENT_TARGET=26.0 SDKROOT="$SDK"
export ZERO_AR_DATE=1 SOURCE_DATE_EPOCH=0
rm -rf "$W/cross-bin" && mkdir "$W/cross-bin"
for t in "$MINGW/bin/"x86_64-w64-mingw32-* "$MINGW/bin/"i686-w64-mingw32-*; do
  printf '#!/bin/sh\nexec "%s" "$@"\n' "$t" >"$W/cross-bin/${t##*/}"
  chmod 755 "$W/cross-bin/${t##*/}"
done
PATH="$W/cross-bin:$(brew --prefix bison)/bin:$PATH:$MINGW/bin"
export PATH
NCPU="$(sysctl -n hw.ncpu)"
opts="--enable-archs=i386,x86_64 --with-coreaudio --with-mingw --with-opencl --with-unwind
  --without-gnutls --without-sdl --without-freetype
  --without-alsa --without-capi --without-cups --without-dbus --without-ffmpeg --without-fontconfig
  --without-gettext --without-gphoto --without-gssapi --without-gstreamer --without-hwloc
  --without-inotify --without-krb5 --without-netapi --without-oss --without-pcap --without-pcsclite
  --without-pulse --without-sane --without-udev --without-usb --without-v4l2 --without-vulkan
  --without-wayland --without-x"
for v in stock patched; do
  echo "Building the $v ntdll.so (log: $W/build-$v/make.log)"
  rm -rf "$W/build-$v" && mkdir "$W/build-$v"
  # shellcheck disable=SC2086 # $opts: word splitting on purpose
  ( cd "$W/build-$v" &&
    arch -x86_64 "$W/src-$v/configure" $opts --host=x86_64-apple-darwin \
      CC="clang -arch x86_64" CROSSCC="clang -arch x86_64" CFLAGS="" \
      x86_64_CC="$MINGW/bin/x86_64-w64-mingw32-clang" i386_CC="$MINGW/bin/i686-w64-mingw32-clang" \
      >configure.log 2>&1 &&
    grep -qx '#define HAVE_LIBUNWIND 1' include/config.h && grep -qx '/\* #undef HAVE_PIPE2 \*/' include/config.h &&
    make -j"$NCPU" dlls/ntdll/ntdll.so >make.log 2>&1 ) ||
    { tail -30 "$W/build-$v/configure.log" "$W/build-$v/make.log" 2>/dev/null; exit 1; }
  install -m 755 "$W/build-$v/dlls/ntdll/ntdll.so" "$W/ntdll-$v.so"
done

python3 -I scripts/ntdll-compare.py "$W/ntdll-engine.so" "$W/ntdll-stock.so" "$W/ntdll-patched.so"

unsigned_sha="$(sha256_of "$W/ntdll-patched.so")"
rm -rf "$OUT" "$W/out" && mkdir -p "$W/out"
# With its symbols, like the bundled one: crash reports name the functions.
install -m 755 "$W/ntdll-patched.so" "$W/out/ntdll.so"
codesign --force --sign - "$W/out/ntdll.so"
cp "$PRISTINE/COPYING.LIB" "$PRISTINE/LICENSE" "$W/out/"
echo "$WINE_TAG" >"$W/out/wine-tag"
{
  echo "ntdll.so: Wine's ntdll (x86_64 unix side) for $WINE_TAG"
  echo "sources: athei/wine $WINE_COMMIT (tar.gz sha256 $WINE_SRC_SHA256)"
  echo "built with the macOS 26.5 SDK, unsigned sha256 $unsigned_sha"
  echo "patches, in this order:"
  for p in $PATCHES; do
    patch_sha="$(sha256_of "patches/$p.patch")"
    echo "  patches/$p.patch sha256 $patch_sha"
  done
} >"$W/out/VERSION"
cp -R "$W/out" "$OUT"
echo "Built prebuilt/ntdll for $WINE_TAG"
