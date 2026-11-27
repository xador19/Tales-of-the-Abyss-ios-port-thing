# How 60 and 120 fps work

Tales of the Abyss updates its world 30 times a second on the PS2. This port shows it at 60 or 120 pictures a second
**without speeding the game up and without making pictures out of pictures**. Every picture is drawn by the game's own
renderer. It's the same idea as the 60 fps modes of some official remasters: the game logic stays at 30 and the
renderer draws the moments between two logic steps.

## Not a cheat code

A common way to get 60 fps on an emulator is a *pnach* (cheat-code patch) that sets the game's frame limit to 60.
That makes the game run its logic twice as often, which in many games, this one included, means double speed, broken
physics or wrong timers.

This port doesn't do that. Because the game is recompiled, the translator can put calls into Claude's own C++ code at
chosen addresses in the game's program. These are *probes*, listed in
[`ports/ios/toa/probes.txt`](../ports/ios/toa/probes.txt). The interpolation is about 500 lines of C++ in
[`runtime/src/frame_interp.cpp`](../runtime/src/frame_interp.cpp) that run inside the game's own frame loop.

## The 60 fps mode, step by step

The game's frame function runs four stages: **update** (logic), **wait**, **draw** and **end**. Everything in the 3D
scene (characters, their weapons, the camera, the world) is a tree of nodes, each with a world matrix (position,
rotation, scale) that the game recomputes when the node moves.

For every logic step the port does two passes:

1. **The logic pass** runs the game normally. Each time a node's world matrix is recomputed, the port remembers the
   matrix it had at the end of the previous step. When the scene is about to be drawn, it writes the matrix **halfway**
   between the previous step and this one into the game's memory, lets the game draw, and puts the exact matrices back.
2. **The hold pass** sends the game through its frame function once more, with every call that would advance the game
   skipped: pad reading, timers, the update, menus, counters, fades. So it only draws, this time the exact step.

The camera's view matrix is blended the same way. The vblank handler is told to show a finished picture at **every**
refresh instead of every second one, so each pass gets its own refresh.

The game still makes exactly 30 logic steps a second, and its memory is the same at the end of every step as it would
be on a PS2. Claude checked this by comparing runs: the logic steps and matrices are identical at 60 and 120.

## The 120 fps mode

At 120 the emulated vblank runs twice as fast while the field is drawn, and the sound processor keeps its normal 60, so
sound and timing are untouched. Each logic step then gets **four** pictures, at 1/4, 2/4, 3/4 and 4/4 of the way from
the previous step.

If the phone can't keep 120 (Low Power Mode, *Limit Frame Rate*, or a slow scene), the port measures it and falls back
to 60 by itself. The settings panel tells you when that happened.

## Pacing

Smooth motion needs pictures at even intervals, not just enough of them:

- each picture is presented no sooner than one refresh after the previous one (`presentAfterMinimumDuration`), so
  pictures don't bunch up;
- the screen is kept at 60 or 120 Hz. Adaptive-refresh screens otherwise drop to 30 Hz on still scenes;
- if a logic step runs late, the in-between pictures that no longer fit are dropped instead of delaying the next step,
  so the game never slows down. You just miss one in-between picture.

## The sword fix

Early builds showed characters' swords (and other attached parts) juddering while their bodies moved smoothly. The
game writes some matrices earlier in its update, before the point where the port records the previous step's value, so
by then the "previous" matrix was already the new one, and those parts jumped a full step at a time. Now the port keeps
every matrix's exact value at the end of each step and blends from that, whenever the game rewrites it. A debug check
(`PS2_FRAME_INTERP_AUDIT=1`) compares every matrix the game draws over a step and reports any moving one that wasn't
blended. It reports none.

## What isn't interpolated (yet)

- Particle effects and some 2D effects, which don't use the node matrices.
- FMVs, which play at their own rate.
