# TotA for iPhone: Tales of the Abyss, recompiled

A native iPhone port of **Tales of the Abyss** (PS2, US release SLUS-21386), made by *static recompilation*: the game's
PS2 program is translated to C++ and compiled into a real iOS app, instead of being emulated instruction by instruction.
On top of that it runs at **60 or 120 frames per second** through the game's own drawing code, with **HD textures**,
a sharp **4:3 picture at up to 4× resolution**, **touch controls**, **controller support** and an in-game **settings panel**.

> **This is a hobby project, released as is.** It was built and tested on one iPhone. It may not work on yours, and
> there's no guaranteed support. Claude built it with xador19, and it's shared because a lot of work went into it and it's cool that it exists.
> Issues and pull requests are welcome, but answers may be slow.
> 
>But like for real I really just wanted to run TotA on my duo without jit, I'll try to help but I am not a coder.

**No game files are included or downloaded by anything here.** You build the app yourself from **your own disc**. The
resulting `.ipa` contains code translated from that disc, so it's yours alone. Please don't share it.

**Unofficial:** this project isn't affiliated with or endorsed by Bandai Namco or Sony. Game files, ROMs, ISOs, texture
packs and built `.ipa` files will never be shared here, and issues asking for them will be closed without an answer.

## What you get

- **Native speed.** The game's main processor code runs as compiled ARM code. The rest of the PS2 (vector units,
  sound, disc) is emulated, and the graphics go through [PCSX2](https://github.com/PCSX2/pcsx2)'s GS renderer on Metal.
- **60 or 120 fps** with real frames drawn by the game itself, not generated ones. See
  [60 and 120 fps: real frames, not generated ones](#60-and-120-fps-real-frames-not-generated-ones) below.
- **HD textures:** any PCSX2-format texture pack for SLUS-21386 works. Drop it into the app's folder and turn it on in
  settings. Not included; bring your own.
- **4:3 at 2×, 3× or 4×** the PS2's resolution (4× is 2560×1792).
- **Partial Undub support:** the build script can apply the
  [Partial Undub](https://github.com/lifebottle/Tales-of-the-Abyss-Undub) patch to your disc (Japanese voices in
  skits). The patch isn't included; download it yourself.
- **Touch controls** (shown when no controller is connected) and **controllers** (Xbox, PlayStation, MFi).
- **Settings panel:** tap the gear at the top, or press Select + Start (or the PS/Home button). Set the frame rate
  30/60/120, resolution, touch controls and HD textures there.
- Even frame pacing on ProMotion screens. 120 fps falls back to 60 by itself if the phone can't keep up.

## 60 and 120 fps: real frames, not generated ones

The PS2 game moves its world 30 times a second. Between two of those steps, this port has the game **draw the 3D scene
again** with every character, weapon and the camera placed partway between the two steps: halfway at 60 fps, at
quarters at 120 fps. Every extra frame is rendered by the game, from real positions. The game's logic still runs exactly
30 steps a second, as on PS2. This is called game-level interpolation, and it's how many official remasters do 60 fps.

It is **not** either of the two things that usually get called "60 fps":

- **Frame generation or motion smoothing** (TV motion smoothing, Lossless Scaling, AFMF, DLSS/FSR frame generation)
  *guesses* a new image from two finished ones. That smears and warps edges, text and menus, and it adds at least a
  whole frame of delay. Nothing here is guessed.
- **A 60 fps cheat patch** makes the game *run its logic twice as fast*, which in this game means double speed and
  broken timing. Here the game runs at its normal speed.

The cost: what you see is about 1/60 of a second behind the game, and particle effects still move at 30. The full
comparison and how it's built: [how 60 and 120 fps work](docs/HOW-60-120-FPS-WORKS.md).

## What you need

- **A Mac with Apple silicon** and **Xcode** (free, from the App Store). The build has to happen on a Mac: iOS doesn't
  allow apps to compile code, so your disc is translated and compiled before the app is made.
- **Your own copy** of Tales of the Abyss (USA) as an `.iso`, ideally a clean dump (Redump md5
  `7629b262da685bc46fcb1e6d5fc831e0`).
- **An iPhone on iOS 17 or later.** A recent iPhone is recommended. The picture, touch controls and settings fit any
  iPhone screen, and the first start picks a resolution for your phone (3× on a regular iPhone, 4× on the iPhone Duo's
  big screen, 2× on phones with 4 GB of memory or less).
- **A way to sideload:** [Sideloadly](https://sideloadly.io) or [AltStore](https://altstore.io) with a free Apple ID,
  or Xcode with a developer account.

## Quick start

```bash
brew install bash cmake ninja python xdelta sdl2
./make_ipa.sh "Tales of the Abyss (USA).iso"
```

That builds `dist/TotA.ipa`. The first run takes about an hour; later runs are much faster. To build without
downloading anything, put the deps archive (`tota-deps-v1.tar`, from this repository's releases when there is one, or
made with `./make_deps_archive.sh`) in `dist/` first: it holds every library the build needs, checked by the same hashes.
Then:

1. Install `TotA.ipa` with Sideloadly or AltStore.
2. Copy the same `.iso` onto the phone: Finder → your iPhone → **Files** → **TotA**.
3. Optionally, copy your HD texture pack's `SLUS-21386` folder into `TotA/pcsx2-gs/textures/`.
4. Open TotA.

**[BUILDING.md](BUILDING.md)** walks through every step: the undub, textures, saves, settings and troubleshooting.
Coders who want to change the port: see **[docs/DEVELOPING.md](docs/DEVELOPING.md)**.

## Known issues

- Played on one real phone so far (an iPhone Duo). The layout on regular iPhones was checked in the iPhone simulator,
  not on a real one. Phones with less memory may close the app, because a free Apple ID can't grant iOS's larger
  memory limit.
- Particle effects and some 2D effects still move at 30 fps. The 3D scene (characters, camera, world) runs at 60/120.
- 60/120 applies where the game runs at 30 on PS2 (the field, towns, dungeons). Screens that already ran at 60 stay
  at 60, and FMVs play at their own rate.
- HD textures need a GPU that supports BC texture compression (recent iPhones do).
- Free Apple ID installs expire after 7 days. Sideloadly or AltStore can refresh them, and your save stays.

## How it works, briefly

1. **Translate.** [ps2-native-recomp](https://github.com/exoteric33/ps2-native-recomp) reads the game's program from
   your disc and translates the PS2's MIPS code to C++. A short headless run finds code the static pass missed.
2. **Hook.** A small list of addresses ([`ports/ios/toa/probes.txt`](ports/ios/toa/probes.txt)) tells the translator
   where to call Claude's code inside the game: around its frame function, its vblank handler and the spot where its scene's
   matrices are ready. That's how 60/120 fps works: real code changes in the game's own loop, not a cheat-code patch.
3. **Draw.** Graphics commands stream to PCSX2's GS, which runs inside the app on Metal. That's what makes PCSX2
   texture packs and upscaling work.
4. **Build.** Everything is compiled with Xcode into one app, with no JIT and no emulator core at runtime.

## What Claude added

On top of ps2-native-recomp:

- the iOS app: SDL3 window, Metal, scene lifecycle, Files-app folder, memory card, settings panel, touch controls, icon
- PCSX2's GS inside the app, via the GS stream from the GT4 iOS port, with iOS fixes (BC texture detection, present timing)
- the 60/120 fps interpolation (`runtime/src/frame_interp.cpp`) and the doubled vblank for 120 (`runtime/src/system.cpp`)
- frame pacing fixes: presents spaced by the screen's refresh, and the display kept at 60/120 on adaptive-refresh screens
- `make_ipa.sh`: from your disc to an installable app in one command

## Credits

- [ps2-native-recomp](https://github.com/exoteric33/ps2-native-recomp) by exoteric33, built on
  [ps2-web-recomp](https://github.com/snuri00/ps2-web-recomp) by Samir Nuri: the recompiler and PS2 runtime (MIT).
  Their README is kept in [docs/ps2-native-recomp-README.md](docs/ps2-native-recomp-README.md).
- [PCSX2](https://github.com/PCSX2/pcsx2): the GS renderer (GPL-3.0), through
  [gt4recomp-gs](https://github.com/moesuito/gt4recomp-gs) (the GS fork made for
  [gt4-staticrecomp](https://github.com/moesuito/gt4-staticrecomp)) and vgs499p's macOS fork of it,
  [vgs499p/gt4recomp-gs](https://github.com/vgs499p/gt4recomp-gs), which `make_ipa.sh` uses at one pinned commit.
- [lifebottle](https://github.com/lifebottle/Tales-of-the-Abyss-Undub): the Partial Undub (not included).
- The authors of the Tales of the Abyss HD texture pack for PCSX2 (not included).
- [SDL](https://github.com/libsdl-org/SDL), [wgpu-native](https://github.com/gfx-rs/wgpu-native) and the libraries
  in `ports/ios/build_deps.sh`.

Tales of the Abyss is © Bandai Namco Entertainment. This project isn't affiliated with or endorsed by Bandai Namco.

## License

The recompiler and runtime are MIT ([LICENSE](LICENSE)). The iOS app links PCSX2's GS, so **a built app is under the
GPL-3.0**. The PCSX2 changes are in [`ports/ios/patches`](ports/ios/patches) under the GPL-3.0, like PCSX2, with the
licence's full text next to them ([COPYING.GPLv3](ports/ios/patches/COPYING.GPLv3)). See [NOTICE.md](NOTICE.md).
