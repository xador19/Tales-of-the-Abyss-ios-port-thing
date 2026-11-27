#pragma once
// host/keymap.cpp includes <SDL.h> (SDL2): in the SDL3 build it gets SDL3 with SDL2's names (SDL_NUM_SCANCODES and the like).
#ifndef SDL_ENABLE_OLD_NAMES
#define SDL_ENABLE_OLD_NAMES
#endif
#include <SDL3/SDL.h>
#include <SDL3/SDL_oldnames.h>
