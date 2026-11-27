#pragma once

// The in-game settings panel of the iOS app (ports/ios/settings_panel.mm): frame rate, resolution, touch controls, HD textures.
// Opened by the gear button over the picture, or by Select + Start / the Guide (PS, Home) button on a controller; the game waits
// while it is open. Frame rate and touch controls change at once; resolution and HD textures the next time the game starts.

struct SDL_Window;

// Puts the gear button and the panel over the game picture (main thread, once the window exists).
void ps2_ios_install_settings(SDL_Window *window);
// Any thread.
bool ps2_ios_settings_is_open();
void ps2_ios_settings_toggle();
// A controller while the panel is open (any thread): 0 up, 1 down, 2 left, 3 right, 4 close.
void ps2_ios_settings_pad(int command);

// host/window_sdl3.cpp: holds the game at the end of its frame while the panel is open (main thread).
void ps2_ios_hold_game(bool hold);
