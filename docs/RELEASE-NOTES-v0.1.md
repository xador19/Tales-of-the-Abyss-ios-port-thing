# TotA for iPhone v0.1: first release

Tales of the Abyss (PS2), **statically recompiled into a native iPhone app**, running at **60 or 120 fps** with HD
textures, a sharp 4:3 picture, touch and controller support.

> **A hobby project, released as is.** It was built and tested on a single iPhone, with no guaranteed support. Claude
> built it with xador19, and it's out because a lot of work went into it and people should know a port like this is possible.

### No game here: you build it from your own disc

There's no app to download. The game's code ends up inside the app, so each player builds their own from their own
disc on a Mac:

```bash
brew install bash cmake ninja python xdelta sdl2
./make_ipa.sh "Tales of the Abyss (USA).iso"
```

Then install `dist/TotA.ipa` with Sideloadly or AltStore. The full guide is **[BUILDING.md](../BUILDING.md)**.

### What's in it

- **60 / 120 fps with real frames.** Between two of the game's 30 logic steps, the game itself draws the 3D scene again
  with everything placed partway between them. That's not frame generation (which guesses images from other images
  and smears edges and text) and not a cheat patch (which runs the game twice as fast). The game keeps its normal
  speed, at a cost of about 1/60 s of delay. **[How it works, compared](HOW-60-120-FPS-WORKS.md)**
- **PCSX2's GS on Metal** inside the app: PCSX2-format HD texture packs (bring your own) and 2×/3×/4× resolution
- **4:3** at up to 2560×1792
- **Partial Undub**: the script applies lifebottle's patch for you (bring your own patch)
- **Touch controls**, **controllers**, an in-game **settings panel** (gear button, or Select + Start)
- Even frame pacing on ProMotion screens, with a fallback from 120 to 60 when the phone can't keep up

### Known issues

- Played on one real phone so far (iPhone Duo); regular iPhones were checked in the simulator. Phones with less memory may close the app.
- Particles and some 2D effects still move at 30.
- Free Apple ID installs need refreshing every 7 days.

### Thanks

[ps2-native-recomp](https://github.com/exoteric33/ps2-native-recomp) and
[ps2-web-recomp](https://github.com/snuri00/ps2-web-recomp) for the recompiler, [PCSX2](https://github.com/PCSX2/pcsx2)
and [gt4recomp-gs](https://github.com/moesuito/gt4recomp-gs) for the GS, [lifebottle](https://github.com/lifebottle) for
the undub, and the HD texture pack's authors.
