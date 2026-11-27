# Every download the iPhone build needs besides the iOS libraries' sources (those are pinned in ports/ios/build_deps.sh):
# an exact version or commit and its SHA-256. Sourced by make_ipa.sh and make_deps_archive.sh, so both check the same hashes.

# PCSX2's GS (gt4recomp-gs, based on PCSX2 v2.8.2): vgs499p's macOS fork of moesuito/gt4recomp-gs, at one commit.
# GS_SHA is a SHA-256 over every file of that commit (each file's SHA-256, sorted by path, then of that list); it is
# checked whether the source came from git or from the deps archive. ports/ios/patches adds the iOS changes.
GS_REPO=https://github.com/vgs499p/gt4recomp-gs.git
GS_COMMIT=ec8eb8b1694cc02bd914629d18baae55e96397df
GS_SHA=56b8a0831e9038c0589794e9e275298b763ae384462f0b0d2b796e5e3cbda676
# (The GT4 port checks the same source with its own method, scripts/tree_sha256.py: 9289a35f951ad41e41dd579bc72dd8a630168e135cc77878ff4c6c146db48eb7.)

# wgpu-native v29.0.1.1: the iOS library for the app, and the macOS one for the runner that translates the disc
# (scripts/fetch_wgpu.sh, which pins the same file and hash).
WGPU_IOS_URL=https://github.com/gfx-rs/wgpu-native/releases/download/v29.0.1.1/wgpu-ios-aarch64-release.zip
WGPU_IOS_SHA=e36c9913b9e5095a530fa9121c50b16a4e3dd020e1eebf601f2f47ce24d56941
WGPU_MAC_URL=https://github.com/gfx-rs/wgpu-native/releases/download/v29.0.1.1/wgpu-macos-aarch64-release.zip
WGPU_MAC_SHA=a5797a37b1adf720bcd5dcffb291edbbd5b7b14be0a3874c28e6393a655a7a3e

# The deps archive (make_deps_archive.sh) holds all of the above plus the library sources, so a build needs no network.
DEPS_ARCHIVE=tota-deps-v1.tar

# SHA-256 of a source tree: every file except .git, each file's SHA-256, sorted by path, then the SHA-256 of that list.
tree_sha256() {
  (cd "$1" && find . -type f -not -path './.git/*' | sed 's|^\./||' | LC_ALL=C sort | tr '\n' '\0' |
    xargs -0 shasum -a 256 | shasum -a 256 | cut -d' ' -f1)
}

# file_sha256_ok <file> <sha256>: 0 when the file is there and has that SHA-256
file_sha256_ok() { [ -f "$1" ] && [ "$(shasum -a 256 "$1" | cut -d' ' -f1)" = "$2" ]; }
