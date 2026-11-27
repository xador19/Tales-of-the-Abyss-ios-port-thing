# Notices

## What this repository contains

Source code and build scripts only. **No part of Tales of the Abyss is included:** no disc image, executable, game code,
textures, audio, logos or other assets. `make_ipa.sh` reads the player's own disc on their own Mac. The address lists in
`ports/ios/toa/` (code entry points and hook addresses found while porting) are this project's own notes about where
things are in the program, not data copied from it.

HD texture packs and the Partial Undub patch are third-party works and are **not** included. The player supplies them.
The home screen icon made from a texture pack's title logo is generated on the player's Mac from their own copy.

## Licenses

| Part | License | Where |
|---|---|---|
| ps2-native-recomp (recompiler, runtime, host), built on ps2-web-recomp | MIT | [LICENSE](LICENSE) |
| iOS app and 60/120 fps interpolation added here (`ports/ios`, `runtime/src/frame_interp.cpp`, `make_ipa.sh`) | MIT | [LICENSE](LICENSE) |
| GS stream client from the GT4 iOS port (`ports/ios/gt4`), from gt4-staticrecomp | MIT | file headers |
| Changes to PCSX2's GS for iOS (`ports/ios/patches/gt4recomp-gs-ios.patch`) | GPL-3.0-or-later | [`ports/ios/patches/COPYING.GPLv3`](ports/ios/patches/COPYING.GPLv3) |
| PCSX2's GS ([gt4recomp-gs](https://github.com/moesuito/gt4recomp-gs), PCSX2 v2.8.2 based; through vgs499p's macOS fork [vgs499p/gt4recomp-gs](https://github.com/vgs499p/gt4recomp-gs), which `make_ipa.sh` uses at one pinned commit; the deps archive (`make_deps_archive.sh`) carries the same source with its COPYING.GPLv3) | GPL-3.0-or-later | its repository |
| SDL3 and the libraries built by `ports/ios/build_deps.sh`, wgpu-native | their own (zlib, MIT, BSD, FTL, Apache-2.0) | their sources |

Because a built app links PCSX2's GS, **the app as a whole is distributed under the GPL-3.0**. Its complete source is
this repository plus the GS fork at the commit `make_ipa.sh` names.

## Trademarks

Tales of the Abyss is © Bandai Namco Entertainment Inc. PlayStation 2 is a trademark of Sony Interactive
Entertainment. This project isn't affiliated with or endorsed by either.
