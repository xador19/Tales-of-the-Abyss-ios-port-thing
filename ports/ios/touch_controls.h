#pragma once

// On-screen controls for the iOS app (ports/ios/touch_controls.mm): what host/window_sdl3.cpp reads into PS2 pad port 1.
// Every function here may be called from any thread.

#include <cstdint>

struct SDL_Window;

struct PS2IosTouch {
    std::uint16_t buttons = 0;        // PS2 pad bits, as host/window_sdl3.cpp's kSelect..kSquare
    std::uint8_t lx = 128, ly = 128;  // left stick, PS2 bytes (128 = centre)
    bool stick = false;               // a finger is on the stick
};

// The controls' state now.
PS2IosTouch ps2_ios_touch_read();
// Hides the controls while a controller is connected (they come back when it goes).
void ps2_ios_touch_set_controller_connected(bool connected);
// -1 = shown only while no controller is connected, 1 = always, 0 = never (PS2_IOS_TOUCH; the settings panel changes it).
int ps2_ios_touch_mode();
void ps2_ios_touch_set_mode(int mode);
// Puts the controls over the game picture (main thread, once the window exists).
void ps2_ios_install_touch_controls(SDL_Window *window);
