#!/usr/bin/env bash
# Tales of the Abyss for iPhone: turns YOUR OWN disc image into an app (.ipa) you can sideload.
#
#   ./make_ipa.sh <Tales of the Abyss (USA).iso> [options]
#
# options:
#   --undub FILE       apply the Partial Undub xdelta (lifebottle/Tales-of-the-Abyss-Undub) to the disc first
#   --textures DIR     your PCSX2 HD texture pack for SLUS-21386: only used to make the home screen icon from its
#                      title logo (the textures themselves go onto the phone, see BUILDING.md)
#   --name NAME        name under the icon (default TotA)
#   --bundle-id ID     app identifier (default com.example.tota; sideloading tools usually replace it)
#   --deps FILE        the deps archive (tota-deps-v1.tar from this repository's releases, or make_deps_archive.sh):
#                      every build dependency, so nothing is downloaded. Found by itself in dist/ or next to this script.
#   --clean            start over (deletes build/ios-release)
#
# Needs a Mac with Apple silicon, Xcode (from the App Store, opened once) and Homebrew:
#   brew install bash cmake ninja python xdelta sdl2
# The first run builds everything it needs (about 30-60 minutes; later runs reuse it). Without the deps archive it
# downloads the libraries from their official places, each pinned and checked by SHA-256 (ports/ios/pins.sh).
# Nothing from the game is downloaded or stored anywhere but this folder; the .ipa holds code translated from YOUR
# disc, so it is yours alone: do not share it.
if [ -z "${BASH_VERSION:-}" ] || [ "${BASH_VERSINFO:-0}" -lt 4 ]; then
  for b in /opt/homebrew/bin/bash /usr/local/bin/bash; do [ -x "$b" ] && exec "$b" "$0" "$@"; done
  echo "this script needs a newer bash: brew install bash" >&2; exit 1
fi
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

# --- what we accept ------------------------------------------------------------------------------------------------
RETAIL_MD5=7629b262da685bc46fcb1e6d5fc831e0       # Tales of the Abyss (USA), Redump
UNDUB_XDELTA_MD5=ce08a2c763b8fbc4e6618628e6cc8760 # Partial Undub v1.0 patch
UNDUB_MD5=f0501248e4f35d0254a1eeab84ac0ce2        # the retail disc with that patch applied
# The pinned downloads and their SHA-256 (PCSX2's GS, wgpu-native) and the deps archive's name
. ports/ios/pins.sh

usage() { sed -n '2,23p' "$0" | sed 's/^# \{0,1\}//'; }
[ $# -ge 1 ] || { usage; exit 2; }
case "$1" in -h|--help) usage; exit 0 ;; esac
iso_in="$1"; shift
undub=""; textures=""; name="TotA"; bundle_id="com.example.tota"; clean=0; deps_file=""
while [ $# -gt 0 ]; do
  case "$1" in
    --undub) undub="$2"; shift ;;
    --textures) textures="$2"; shift ;;
    --name) name="$2"; shift ;;
    --bundle-id) bundle_id="$2"; shift ;;
    --deps) deps_file="$2"; shift ;;
    --clean) clean=1 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown option $1 (see ./make_ipa.sh --help)" >&2; exit 2 ;;
  esac
  shift
done

WORK="$ROOT/build/ios-release"
DEPS="$WORK/deps"
LOG="$WORK/logs"
step() { printf '\n== %s\n' "$*"; }
fail() { printf '\nerror: %s\n' "$*" >&2; exit 1; }
# runs a long step quietly into a log file; on failure shows its end
quiet() { local log="$LOG/$1.log"; shift; if ! "$@" > "$log" 2>&1; then tail -30 "$log" >&2; fail "see $log"; fi; }

# --- 1. this Mac ---------------------------------------------------------------------------------------------------
step "1/7 checking this Mac"
[[ "$ROOT" != *" "* ]] || fail "move this folder somewhere without spaces in its path (now: $ROOT)"
[ "$(uname -m)" = arm64 ] || fail "this needs a Mac with Apple silicon"
if ! xcrun --sdk iphoneos --show-sdk-path > /dev/null 2>&1; then
  [ -d /Applications/Xcode.app ] || fail "install Xcode from the App Store and open it once"
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
  xcrun --sdk iphoneos --show-sdk-path > /dev/null 2>&1 || fail "Xcode has no iOS SDK: open Xcode > Settings > Components"
fi
missing=()
for tool in cmake ninja python3 git curl; do command -v "$tool" > /dev/null || missing+=("$tool"); done
[ -z "$undub" ] || command -v xdelta3 > /dev/null || missing+=(xdelta)
[ ${#missing[@]} -eq 0 ] || fail "missing tools: ${missing[*]} (brew install ${missing[*]/python3/python})"
[ -f "$iso_in" ] || fail "no such disc image: $iso_in"
[ "$clean" = 0 ] || rm -rf "$WORK"
mkdir -p "$WORK" "$DEPS" "$LOG"
echo "Xcode $(xcodebuild -version | head -1 | cut -d' ' -f2), $(cmake --version | head -1)"
# The deps archive: unpacked once; each file in it is still checked against its pinned SHA-256 where it is used.
if [ -z "$deps_file" ]; then
  for candidate in "$ROOT/dist/$DEPS_ARCHIVE" "$ROOT/$DEPS_ARCHIVE"; do [ -f "$candidate" ] && deps_file="$candidate" && break; done
fi
AR=""
if [ -n "$deps_file" ]; then
  [ -f "$deps_file" ] || fail "no such deps archive: $deps_file"
  AR="$WORK/deps-archive/tota-deps"
  stamp="$WORK/deps-archive/$(shasum -a 256 "$deps_file" | cut -d' ' -f1)"
  if [ ! -f "$stamp" ]; then
    rm -rf "$WORK/deps-archive"; mkdir -p "$WORK/deps-archive"
    tar -C "$WORK/deps-archive" -xf "$deps_file" || fail "could not unpack $deps_file"
    touch "$stamp"
  fi
  echo "using the deps archive $(basename "$deps_file"): nothing is downloaded"
fi

# --- 2. the disc ---------------------------------------------------------------------------------------------------
step "2/7 checking your disc"
echo "reading $(basename "$iso_in") (a minute)"
md5=$(md5 -q "$iso_in")
iso="$iso_in"
if [ -n "$undub" ]; then
  [ "$md5" = "$RETAIL_MD5" ] || fail "the undub patch needs the clean US disc (Redump, md5 $RETAIL_MD5); yours is $md5"
  [ "$(md5 -q "$undub")" = "$UNDUB_XDELTA_MD5" ] || echo "warning: this is not the Partial Undub v1.0 patch this was tested with"
  iso="$WORK/TotA-undub.iso"
  if [ ! -f "$iso" ] || [ "$(md5 -q "$iso")" != "$UNDUB_MD5" ]; then
    echo "applying the undub"
    xdelta3 -d -f -s "$iso_in" "$undub" "$iso" || fail "the undub patch did not apply"
  fi
  md5=$(md5 -q "$iso")
fi
case "$md5" in
  "$RETAIL_MD5") echo "Tales of the Abyss (USA), retail" ;;
  "$UNDUB_MD5") echo "Tales of the Abyss (USA) with the Partial Undub" ;;
  *) echo "warning: this disc ($md5) is not one this was tested with (US retail or Partial Undub); trying anyway" ;;
esac
echo "$iso" > "$WORK/disc-used.txt"

# --- 3. the game's code, translated from your disc -----------------------------------------------------------------
step "3/7 translating the game from your disc (10-30 minutes the first time)"
# Our own files: code addresses found while porting and the hooks of the 60/120 fps interpolation. No game data.
mkdir -p games/toa
cp ports/ios/toa/entries.txt ports/ios/toa/probes.txt games/toa/
# The translator's Mac runner needs wgpu-native; scripts/fetch_lib.sh takes it from downloads/ when its SHA-256 matches.
if [ -n "$AR" ]; then mkdir -p downloads && cp "$AR/${WGPU_MAC_URL##*/}" downloads/; fi
if [ ! -f "$WORK/port.$md5" ]; then
  # Each exploring run stops at the first code it hasn't met, adds it and runs again: about 25 runs of half a minute
  # get into the game. It stops by itself once a run reaches the frame limit.
  quiet port scripts/port.sh toa "$iso" --native-only --frames 18000 --rounds 60
  if ! grep -q "frame limit reached" "$LOG/port.log"; then
    echo "warning: the exploring runs did not get all the way in; code they missed runs in the slower interpreter"
  fi
  touch "$WORK/port.$md5"
else
  echo "already done for this disc"
fi
[ -f games/toa/disc/SLUS_213.86 ] && [ -d generated/toa ] || fail "the translation did not finish (see $LOG/port.log)"

# --- 4. libraries for iOS ------------------------------------------------------------------------------------------
step "4/7 libraries for iOS (first time only)"
if [ ! -f "$DEPS/lib/libSDL3.a" ]; then
  echo "SDL3, freetype, zstd, lz4, libpng, libjpeg-turbo, libwebp, plutovg, plutosvg, rapidyaml"
  if [ -n "$AR" ]; then mkdir -p "$WORK/deps-work/sources" && cp "$AR/sources/"* "$WORK/deps-work/sources/"; fi
  quiet deps ports/ios/build_deps.sh "$DEPS" "$WORK/deps-work"
fi
if [ ! -f "$WORK/wgpu-ios/lib/libwgpu_native.a" ]; then
  echo "wgpu-native"
  if [ -n "$AR" ]; then cp "$AR/${WGPU_IOS_URL##*/}" "$WORK/wgpu-ios.zip"; else curl -fsSL -o "$WORK/wgpu-ios.zip" "$WGPU_IOS_URL"; fi
  file_sha256_ok "$WORK/wgpu-ios.zip" "$WGPU_IOS_SHA" || fail "wgpu-native for iOS did not match its SHA-256"
  rm -rf "$WORK/wgpu-ios"; mkdir -p "$WORK/wgpu-ios"
  (cd "$WORK/wgpu-ios" && unzip -q ../wgpu-ios.zip)
fi
echo "ready"

# --- 5. PCSX2's GS (graphics) with the iOS changes ------------------------------------------------------------------
step "5/7 PCSX2's graphics core for iOS (first time: 10-20 minutes)"
GS="$WORK/gt4recomp-gs"
GSB="$WORK/gs-build"
if [ ! -f "$GS/.tota-patched" ]; then
  rm -rf "$GS"
  if [ -n "$AR" ]; then
    mkdir -p "$GS" && tar -C "$GS" -xJf "$AR/gt4recomp-gs.tar.xz" || fail "could not unpack PCSX2's GS from the deps archive"
  else
    quiet gs-clone git clone --filter=blob:none --no-checkout "$GS_REPO" "$GS"
    quiet gs-checkout git -C "$GS" checkout --detach "$GS_COMMIT"
  fi
  got=$(tree_sha256 "$GS")
  [ "$got" = "$GS_SHA" ] || fail "PCSX2's GS source did not match its SHA-256 (got $got): not building with it"
  # from the archive it is a plain folder inside this repository's checkout: its own git folder keeps git apply in it
  [ -d "$GS/.git" ] || git -C "$GS" init -q
  git -C "$GS" apply --whitespace=nowarn "$ROOT/ports/ios/patches/gt4recomp-gs-ios.patch" || fail "the iOS patch did not apply"
  touch "$GS/.tota-patched"
fi
if [ ! -f "$GSB/pcsx2-gt4gs/libgt4-gs.a" ]; then
  quiet gs-configure cmake -G Ninja -S "$GS" -B "$GSB" -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT=iphoneos -DCMAKE_SYSTEM_PROCESSOR=aarch64 -DCMAKE_OSX_ARCHITECTURES=arm64 \
    -DCMAKE_OSX_DEPLOYMENT_TARGET=17.0 -DCMAKE_PREFIX_PATH="$DEPS" -DCMAKE_FIND_ROOT_PATH="$DEPS" \
    -DCMAKE_FIND_ROOT_PATH_MODE_INCLUDE=BOTH -DCMAKE_FIND_ROOT_PATH_MODE_LIBRARY=BOTH -DCMAKE_FIND_ROOT_PATH_MODE_PACKAGE=BOTH \
    -DENABLE_GT4GS=ON -DGT4GS_ONLY=ON -DENABLE_QT_UI=OFF -DENABLE_TESTS=OFF -DENABLE_GSRUNNER=OFF -DUSE_VULKAN=OFF
  quiet gs-build ninja -C "$GSB"
fi
# Its Metal shaders: the GS build makes them for macOS only, so they are compiled for iOS here (Metal 2.3).
if [ ! -f "$GSB/metal-ios/Metal23.metallib" ]; then
  mkdir -p "$GSB/metal-ios"
  for shader in cas convert present merge misc interlace tfx fxaa; do
    quiet "metal-$shader" xcrun -sdk iphoneos metal -ffast-math -std=ios-metal2.3 -target air64-apple-ios17.0 \
      -o "$GSB/metal-ios/$shader.air" -c "$GS/pcsx2/GS/Renderers/Metal/$shader.metal"
  done
  quiet metallib xcrun -sdk iphoneos metallib -o "$GSB/metal-ios/Metal23.metallib" "$GSB"/metal-ios/*.air
fi
echo "ready"

# --- 6. the app ----------------------------------------------------------------------------------------------------
step "6/7 building the app (10-20 minutes the first time)"
python3 ports/ios/make_icon.py "$WORK/AppIcon.xcassets" ${textures:+"$textures"}
APP_BUILD="$WORK/app"
quiet app-configure cmake -G Xcode -S "$ROOT" -B "$APP_BUILD" \
  -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT=iphoneos -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=17.0 \
  -DPS2_GENERATED="$ROOT/generated/toa" -DPS2_GS_STREAM=ON \
  -DPS2_IOS_GS_CORE="$GSB" -DPS2_IOS_GS_DEPS="$DEPS" -DPS2_IOS_GS_METALLIB="$GSB/metal-ios/Metal23.metallib" \
  -DPS2_IOS_GS_RESOURCES="$GS/bin/resources" -DPS2_WGPU_DIR="$WORK/wgpu-ios" \
  "-DPS2_IOS_GAME_FILES=$ROOT/games/toa/disc/SLUS_213.86;$ROOT/ports/ios/toa/fps60.txt" \
  -DPS2_IOS_NAME="$name" -DPS2_IOS_BUNDLE_ID="$bundle_id" -DPS2_IOS_MEMORY_ENTITLEMENT=OFF \
  -DPS2_IOS_APPICON="$WORK/AppIcon.xcassets"
quiet app-build xcodebuild -project "$APP_BUILD/ps2-native-recomp.xcodeproj" -target ps2run -configuration Release \
  -sdk iphoneos -jobs "$(sysctl -n hw.ncpu)" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO
app="$APP_BUILD/Release-iphoneos/ps2native.app"
[ -x "$app/ps2native" ] || fail "the app was not built (see $LOG/app-build.log)"

# --- 7. the .ipa ---------------------------------------------------------------------------------------------------
step "7/7 packing the .ipa"
mkdir -p dist
rm -rf "$WORK/ipa"; mkdir -p "$WORK/ipa/Payload"
cp -R "$app" "$WORK/ipa/Payload/"
rm -f "dist/$name.ipa"
(cd "$WORK/ipa" && zip -qry "$ROOT/dist/$name.ipa" Payload)
cat <<EOF

Done: dist/$name.ipa ($(du -h "dist/$name.ipa" | cut -f1))

Next (BUILDING.md has the details):
  1. Install it with Sideloadly or AltStore (they sign it with your Apple ID).
  2. Copy the same disc you built from onto the phone: Finder > your iPhone > Files > $name
       $(basename "$iso")
  3. Optional HD textures: copy your pack's SLUS-21386 folder to $name/pcsx2-gs/textures/
This .ipa contains code translated from your disc. Keep it to yourself.
EOF
