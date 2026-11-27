# Developing TotA for iPhone

Notes for coders who want to change or fix the port. Players want [BUILDING.md](../BUILDING.md) instead.

The code is ordinary C++ and Objective-C++. The parts that need special knowledge are the game hooks: changing those
means reading the game's MIPS code and its memory, the same skills as writing PCSX2 patches.

## How the pieces fit

```
your disc ──▶ scripts/port.sh ──▶ generated/toa/*.cpp ─┐   (the game's code, translated; never committed)
              (eerecomp, probes)                       │
ports/ios/toa/probes.txt ──────────────────────────────┤
runtime/ (PS2 hardware, frame_interp.cpp) ─────────────┼──▶ Xcode ──▶ the app
ports/ios/ (app shell, touch, settings) ───────────────┤
PCSX2's GS (downloaded + ports/ios/patches) ───────────┘
```

1. **Translation.** `scripts/port.sh` (from ps2-native-recomp) reads the game's executable from the disc, and
   `recomp/` (eerecomp) turns its MIPS code into C++ in `generated/toa/`. The code is split into "units" named
   by address. It's machine output, not meant to be read: use a disassembler or PCSX2's debugger to understand the game.
2. **Exploration.** port.sh also runs the game headless on the Mac to find code the static pass missed. That gives
   `games/toa/entries.txt` (code addresses), the overlays and the vector-unit programs. `ports/ios/toa/entries.txt` is a
   saved list of addresses, so new builds converge in a few rounds.
3. **Runtime.** `runtime/` emulates the rest of the PS2: the vector units, DMA, sound (IOP/SPU2), disc, timers and
   vblank. Code the build missed runs in `runtime/src/interp.cpp`, because iOS can't compile code at runtime.
4. **Graphics.** The GS commands stream to PCSX2's GS, which runs as a library on a thread inside the app
   (`ports/ios/gt4/`, from the GT4 iOS port, hence the `GT4_` names). It draws with Metal into the view from
   `ports/ios/gs_host.mm`.

## Where things live

| Path | What it is |
|---|---|
| `runtime/src/frame_interp.cpp` | The 60/120 fps interpolation. Its header comment is the best description of the game's frame loop. |
| `runtime/src/system.cpp` | The vblank. `set_fast_vblank` and `half_vblank` implement the doubled refresh for 120, with `watch_fast_vblank` falling back to 60. |
| `runtime/src/dispatch.cpp` | `probe()`, where translated code calls hooks. It forwards to `frame_hook()`. |
| `ports/ios/toa/probes.txt` | The hooked addresses, one hex address per line, passed to the translator (`--probes`). |
| `ports/ios/ios_main.mm` | App start: Documents folder, `env.txt`/`check.txt`, default GS settings (resolution per phone), the command line. |
| `ports/ios/gs_host.mm` | The Metal view, the display link (keeps the screen at 60/120 Hz), the present interval. |
| `ports/ios/touch_controls.mm` | On-screen controls, merged into pad port 1. |
| `ports/ios/settings_panel.mm` | The gear panel: writes `env.txt` (frame rate, touch) and `pcsx2-gs.ini` (resolution, textures). |
| `host/window_sdl3.cpp` | The SDL3 host: window, controllers, the game thread, pacing (`pace()`), the panel's hold. |
| `ports/ios/patches/gt4recomp-gs-ios.patch` | Everything changed in PCSX2's GS for iOS (GPL-3.0). |
| `make_ipa.sh`, `ports/ios/build_deps.sh` | The player's build. |

## How the 60/120 hooks work

Read the comment at the top of `frame_interp.cpp` first. In short:

- The translator places a `probe()` call at each address in `probes.txt`. `frame_hook(c, pc)` sees the CPU state there
  and can return true to skip the rest of that function. That's how a draw-only pass skips the game's update, pad read and
  timers. The skip list is `kSkips` (function plus caller's return address, so other callers stay untouched).
- **Logic pass:** the game runs normally. At `0x18BAF0` (the 4×4 matrix multiply that computes a node's world matrix)
  the previous step's matrix is recorded. At `0x194944` (the scene's matrices are ready, drawing follows) every recorded
  matrix is overwritten with the blend between the previous step and this one. The exact ones go back at the end of the
  pass (`restore_exact`).
- **Hold pass:** after the frame function returns (`0x119278`), the main loop is sent through it again with the
  advancing calls skipped, and the blended matrices are written for that pass's `t`.
- **Vblank:** at `0x1A3D70` the vblank handler's interval register is forced to 1, so each pass gets its own refresh.
- **Camera:** `0x1948B0` (view setup done) blends the view matrix the same way.
- **Exact values:** `last_exact` keeps every matrix's value at the end of each step, because some code writes matrices
  before `0x18BAF0` recomputes them. Without it, attached objects such as swords jumped a whole step.

All addresses are for the US executable (CRC `045D77E9`, retail and Partial Undub alike). Another region needs them
found again.

## Checking a change

Everything below goes in `env.txt` or `check.txt` on the phone (or the simulator), or in the environment on the Mac.

| Switch | Does |
|---|---|
| `PS2_FRAME_INTERP=0/1/2` | 30 / 60 / 120 (the settings panel writes this) |
| `PS2_FRAME_INTERP_AUDIT=1` | Every 60 steps, reports any matrix the game draws that moved but wasn't blended. Should report none. |
| `PS2_FRAME_INTERP_LOG=1` | Counts per report: logic and hold passes, blended, still, jumped, dropped holds |
| `PS2_FRAME_INTERP_TRACE=1` | One line per pass: pass type, t, refreshes missed |
| `PS2_FRAME_INTERP_BLEND=0` | Keep the hooks and the extra pictures but don't blend (shows what's interpolated) |
| `PS2_FRAME_INTERP_JUMP=<units>` | A node moving further than this in one step is drawn as is (a teleport, not motion). Default 300. |
| `PS2_FRAME_INTERP_MULLOG=1` | Logs calls of the matrix multiply, to find new call sites |
| `PS2_PROBE_LOG=1` | One line per probe call (very verbose; that's why it's off on iOS) |
| `PS2_TEST_FAST_VBLANK_SLEEP=<ms>` | Makes each doubled vblank that slow, to test the 120 → 60 fallback |
| `PS2_IOS_CHECK_FRAMES=<n>` | Stop after n frames (unattended checks) |
| `PS2_IOS_SETTINGS_OPEN=<s>` | Open the settings panel after s seconds (screenshots) |
| `PS2_IOS_TOUCH=1` | Always show the touch controls (the simulator reports the Mac keyboard as a controller) |
| `PS2_IOS_CARD=check.ps2` | Use another memory card: **always set this in checks** so a player's save is never touched |

`check.txt` is read once and deleted, while `env.txt` stays. The log of the last run is `Documents/game.log`.

**On the Mac:** port.sh also builds a native Mac runner (`build/native-toa/ps2run`) with its own renderer. It's the
fastest way to test hooks: `PS2_FRAME_INTERP=1 PS2_FRAME_INTERP_AUDIT=1 build/native-toa/ps2run games/toa/disc/SLUS_213.86
--disc your.iso --frames 18000`. After editing `ports/ios/toa/probes.txt`, copy it to `games/toa/` and re-translate
with `scripts/port.sh toa your.iso --native-only --no-explore` (make_ipa.sh does the copy itself).

**In the simulator:** the simulator has no BC texture compression (so no HD textures) and no framebuffer fetch: add
`DisableFramebufferFetch = true` under `[EmuCore/GS]` in the app's `pcsx2-gs.ini`. Copy the disc into the app's
Documents folder with `cp -c` (an instant clone on APFS).

## Known rough edges

- The GS comes from [vgs499p/gt4recomp-gs](https://github.com/vgs499p/gt4recomp-gs) (a macOS fork of
  [moesuito/gt4recomp-gs](https://github.com/moesuito/gt4recomp-gs)) at one commit, checked by a SHA-256 over all its
  files, plus `ports/ios/patches`. If that repository goes away, the deps archive (`make_deps_archive.sh`, below) still
  builds: it carries the same source.
- Every download is pinned in `ports/ios/pins.sh` and `ports/ios/build_deps.sh`. `./make_deps_archive.sh` bundles them all
  into `dist/tota-deps-v1.tar` (for a release; never commit it). `make_ipa.sh` uses that archive first and downloads only
  when it's missing, checking the same SHA-256 either way.
- Names from the GT4 port (`GT4_RENDERER`, `GT4_GS_CONFIG`, `gt4gs_*`) are the GS library's own and were kept.
- Particle effects aren't interpolated: they don't use the node matrices. That's the next thing to hook.
- The repository's history is one commit per change. ps2-native-recomp's own history is in
  [its repository](https://github.com/exoteric33/ps2-native-recomp).
