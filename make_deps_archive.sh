#!/usr/bin/env bash
# Bundles every build dependency of the iPhone app into one file, dist/tota-deps-v1.tar, to attach to a release of this
# repository. With that file next to make_ipa.sh (or in dist/), make_ipa.sh builds without downloading anything.
#
#   ./make_deps_archive.sh
#
# It holds no game data: only the open-source libraries the build uses, each downloaded from its official place at
# the pinned version and checked against its SHA-256 (ports/ios/pins.sh, ports/ios/build_deps.sh):
#   sources/                        SDL3, freetype, zstd, lz4, libpng (+ APNG patch), libjpeg-turbo, libwebp, plutovg,
#                                   plutosvg, rapidyaml (the iOS libraries' source archives)
#   wgpu-ios-aarch64-release.zip    wgpu-native for the app
#   wgpu-macos-aarch64-release.zip  wgpu-native for the Mac runner that translates the disc
#   gt4recomp-gs.tar.xz             PCSX2's GS source at the pinned commit (GPL-3.0; COPYING.GPLv3 is inside)
#   SHA256SUMS                      the SHA-256 of each of these files
# make_ipa.sh checks the same hashes when it uses the archive as when it downloads.
if [ -z "${BASH_VERSION:-}" ] || [ "${BASH_VERSINFO:-0}" -lt 4 ]; then
  for b in /opt/homebrew/bin/bash /usr/local/bin/bash; do [ -x "$b" ] && exec "$b" "$0" "$@"; done
  echo "this script needs a newer bash: brew install bash" >&2; exit 1
fi
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"
. ports/ios/pins.sh
fail() { printf 'error: %s\n' "$*" >&2; exit 1; }

WORK="$ROOT/build/deps-archive"
OUT="$WORK/tota-deps"
rm -rf "$OUT"
mkdir -p "$OUT" "$WORK" dist

echo "== library sources"
ports/ios/build_deps.sh --fetch-only "$WORK/libs" > "$WORK/libs.log" 2>&1 || { tail -20 "$WORK/libs.log" >&2; fail "see $WORK/libs.log"; }
mkdir -p "$OUT/sources"
cp "$WORK/libs/sources/"* "$OUT/sources/"
rm -f "$OUT/sources/SHASUMS"

echo "== wgpu-native"
for pair in "$WGPU_IOS_URL $WGPU_IOS_SHA" "$WGPU_MAC_URL $WGPU_MAC_SHA"; do
  read -r url sha <<< "$pair"
  file="$WORK/${url##*/}"
  file_sha256_ok "$file" "$sha" || curl -fsSL -o "$file" "$url"
  file_sha256_ok "$file" "$sha" || fail "${url##*/} did not match its SHA-256"
  cp "$file" "$OUT/"
done

echo "== PCSX2's GS source at $GS_COMMIT"
GS="$WORK/gt4recomp-gs"
if [ ! -d "$GS/.git" ] || [ "$(git -C "$GS" rev-parse HEAD 2> /dev/null)" != "$GS_COMMIT" ]; then
  rm -rf "$GS"
  git clone -q --filter=blob:none --no-checkout "$GS_REPO" "$GS"
  git -C "$GS" checkout -q --detach "$GS_COMMIT"
fi
[ -z "$(git -C "$GS" status --porcelain)" ] || fail "$GS has changes; delete it and run this again"
[ "$(tree_sha256 "$GS")" = "$GS_SHA" ] || fail "PCSX2's GS source did not match its SHA-256"
COPYFILE_DISABLE=1 tar -C "$GS" --exclude .git --no-mac-metadata -cJf "$OUT/gt4recomp-gs.tar.xz" .

(cd "$OUT" && find . -type f ! -name SHA256SUMS | sed 's|^\./||' | LC_ALL=C sort | tr '\n' '\0' | xargs -0 shasum -a 256 > SHA256SUMS)
rm -f "dist/$DEPS_ARCHIVE"
COPYFILE_DISABLE=1 tar -C "$WORK" --no-mac-metadata -cf "dist/$DEPS_ARCHIVE" tota-deps
echo
echo "Done: dist/$DEPS_ARCHIVE ($(du -h "dist/$DEPS_ARCHIVE" | cut -f1)), SHA-256 $(shasum -a 256 "dist/$DEPS_ARCHIVE" | cut -d' ' -f1)"
echo "Attach it to a release of this repository. make_ipa.sh uses it when it is in dist/ or next to make_ipa.sh."
