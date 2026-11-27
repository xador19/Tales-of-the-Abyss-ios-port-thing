// iOS entry point (modelled on the GT4 iOS port's ports/ios/ios_main.mm). SDL2main starts UIKit and calls SDL_main here; this
// builds the command line a player would type on the Mac and calls host/main.cpp's main(), compiled as ps2_host_main.
//
// The app's Documents folder (Files app > On My iPhone > the app) holds what the player owns:
//   *.iso        the player's own disc image (the first .iso found is used)
//   memcards/    the memory card
//   env.txt      optional NAME=value lines (PS2_* switches, for example PS2_SCALE=2)
//   game.log     the log of the last session
// The translated game is the app's own code; its ELF and patch list are in the bundle's game/ folder.
#if defined(PS2_GS_STREAM)
#include <SDL3/SDL.h>
#include <SDL3/SDL_main.h>
#else
#include <SDL.h>
#include <SDL_main.h>
#endif

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <string>
#include <unistd.h>
#include <vector>

int ps2_host_main(int argc, char **argv);

namespace {

namespace fs = std::filesystem;

fs::path documents_folder() {
    NSArray<NSString *> *paths = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    return fs::path(paths.firstObject.UTF8String);
}

fs::path bundle_folder() { return fs::path(NSBundle.mainBundle.resourcePath.UTF8String); }

// NAME=value per line; blank lines and lines starting with # are ignored. Values never override the environment.
void apply_env_file(const fs::path &file) {
    std::ifstream input(file);
    std::string line;
    while (std::getline(input, line)) {
        if (line.empty() || line[0] == '#') continue;
        const auto equals = line.find('=');
        if (equals == std::string::npos) continue;
        setenv(line.substr(0, equals).c_str(), line.substr(equals + 1).c_str(), 0);
    }
}

fs::path find_disc(const fs::path &documents) {
    std::error_code error;
    for (const auto &entry : fs::directory_iterator(documents, error)) {
        std::string ext = entry.path().extension().string();
        for (char &ch : ext) ch = static_cast<char>(std::tolower(static_cast<unsigned char>(ch)));
        if (entry.is_regular_file(error) && ext == ".iso") return entry.path();
    }
    return {};
}

fs::path find_game_file(const char *name) {
    const fs::path file = bundle_folder() / "game" / name;
    return fs::exists(file) ? file : fs::path();
}

#if defined(PS2_GS_STREAM)
// PCSX2's GS settings (PS2_GS_STREAM builds, after the GT4 iOS port's write_default_gs_config). The texture pack goes in
// Documents/pcsx2-gs/textures/SLUS-21386/replacements, PCSX2's own layout. Written once; afterwards only the folder lines
// are pointed at the current container (iOS moves it on every install) and the player's other edits stay.
constexpr const char *kDefaultsMarker = "; defaults 3";  // 2: 4x (the Duo's inner screen is 2663x1873 in landscape); 3: 4:3

// The first start's resolution, from this phone: enough of PCSX2's upscale for the 4:3 picture to fill the screen's height
// (the PS2 draws 448 lines), 2x to 4x. The iPhone Duo's inner screen (1873 pixels tall in landscape) gets 4x, a 6.1-6.9 inch
// iPhone (1170-1320) 3x; a phone with 4 GB of memory or less 2x, so the picture's buffers leave room for the game.
int default_upscale() {
    const CGRect pixels = UIScreen.mainScreen.nativeBounds;
    const double height = std::min(pixels.size.width, pixels.size.height);
    int scale = std::clamp(static_cast<int>(std::ceil(height / 448.0)), 2, 4);
    const unsigned long long memory = NSProcessInfo.processInfo.physicalMemory;
    if (memory < 5ull * 1024 * 1024 * 1024) scale = 2;
    std::fprintf(stderr, "[ios] screen %.0fx%.0f pixels, %.1f GB: first-start resolution %dx\n", pixels.size.width,
                 pixels.size.height, static_cast<double>(memory) / (1024.0 * 1024 * 1024), scale);
    return scale;
}

fs::path write_default_gs_config(const fs::path &documents) {
    const fs::path data = documents / "pcsx2-gs";
    const fs::path config = documents / "pcsx2-gs.ini";
    fs::create_directories(data / "cache");
    fs::create_directories(data / "textures");
    fs::create_directories(documents.parent_path() / "Library" / "Application Support");
    if (fs::exists(config)) {
        std::ifstream input(config);
        std::string text, line;
        bool current = false;
        while (std::getline(input, line)) {
            if (line == kDefaultsMarker) current = true;
            else if (line.rfind("Cache =", 0) == 0) line = "Cache = " + (data / "cache").string();
            else if (line.rfind("Textures =", 0) == 0) line = "Textures = " + (data / "textures").string();
            else if (line.rfind("DataRoot =", 0) == 0) line = "DataRoot = " + data.string();
            text += line + "\n";
        }
        input.close();
        if (current) {
            std::ofstream(config) << text;
            return config;
        }
    }
    std::ofstream output(config);
    output << "; PCSX2 GS settings (iOS). Delete this file to get the defaults back.\n"
           << kDefaultsMarker << "\n"
              "[EmuCore/GS]\n"
              "Renderer = 14\n"
              "upscale_multiplier = " << default_upscale() << "\n"
              "accurate_blending_unit = 3\n"
              "MaxAnisotropy = 16\n"
              "hw_mipmap = true\n"
              "deinterlace_mode = 0\n"
              "AspectRatio = Auto 4:3/3:2\n"
              "VsyncEnable = true\n"
              "HWDownloadMode = 0\n"
              "LoadTextureReplacements = true\n"
              "LoadTextureReplacementsAsync = true\n"
              "PrecacheTextureReplacements = false\n"
              "\n"
              "[Folders]\n"
              "Cache = " << (data / "cache").string() << "\n"
              "Textures = " << (data / "textures").string() << "\n"
              "\n"
              "[GT4GS]\n"
              "DataRoot = " << data.string() << "\n";
    std::fprintf(stderr, "[ios] wrote the default GS settings %s\n", config.c_str());
    return config;
}
#endif

// Unattended checks. On a phone, the settings of a launch from the Mac (devicectl --environment-variables) came back when
// the player opened the app from the home screen, which then ran as a check (no controller, closed after N frames). So a
// device check is a one-shot file the Mac copies in, Documents/check.txt with NAME=value lines (PS2_IOS_CHECK_FRAMES,
// PS2_IOS_EXTRA_ARGS, PS2_HITCH_LOG, ...), deleted as soon as it is read. The simulator keeps the per-launch environment
// (SIMCTL_CHILD_*), which does not come back.
void take_check_file(const fs::path &documents) {
#if !TARGET_OS_SIMULATOR
    unsetenv("PS2_IOS_CHECK_FRAMES");
    unsetenv("PS2_IOS_EXTRA_ARGS");
#endif
    const fs::path file = documents / "check.txt";
    std::error_code error;
    if (!fs::exists(file, error)) return;
    std::ifstream input(file);
    std::string line;
    while (std::getline(input, line)) {
        if (line.empty() || line[0] == '#') continue;
        const auto equals = line.find('=');
        if (equals != std::string::npos) setenv(line.substr(0, equals).c_str(), line.substr(equals + 1).c_str(), 1);
    }
    input.close();
    fs::remove(file, error);
    std::fprintf(stderr, "[ios] check run from %s (removed)\n", file.c_str());
}

int show_problem(const char *text) {
    std::fprintf(stderr, "[ios] %s\n", text);
    SDL_ShowSimpleMessageBox(SDL_MESSAGEBOX_ERROR, "PS2 Native", text, nullptr);
    return 1;
}

} // namespace

// Some PS2_* switches are read once by the runtime's static initializers (load_stats.hpp's PS2_IOP_LOAD, gpu.cpp's
// PS2_BATCH_LOG), which run before main. A constructor of priority 101 runs before those default-priority ones, so
// the one-shot check file and env.txt are in the environment by then.
__attribute__((constructor(101))) static void ps2_ios_early_env() {
    @autoreleasepool {
        const fs::path documents = documents_folder();
        take_check_file(documents);
        apply_env_file(documents / "env.txt");
    }
}

int main(int, char **) {  // SDL_main.h renames this to SDL_main
    const fs::path documents = documents_folder();
    std::freopen((documents / "game.log").c_str(), "w", stderr);
    std::setvbuf(stderr, nullptr, _IOLBF, 0);
    dup2(fileno(stderr), fileno(stdout));
    std::setvbuf(stdout, nullptr, _IOLBF, 0);
    fs::current_path(documents);
    // check.txt and env.txt were applied by ps2_ios_early_env (below), before the runtime's static initializers.
    // No compiler on iOS and no loading of new code: code the build lacks runs in the interpreter (runtime/src/interp.cpp).
    setenv("PS2_EE_LIVE", "0", 1);
    setenv("PS2_VU_LIVE", "0", 0);
#if defined(PS2_GS_STREAM)
    // PCSX2's GS inside the app draws (gs_host.mm, ports/ios/gt4/gs_stream_ipc.cpp runs it on a thread); PS2_GS_STREAM=0 in
    // env.txt keeps the WebGPU renderer instead.
    if (const char *wanted = std::getenv("PS2_GS_STREAM"); !wanted || std::strcmp(wanted, "0") != 0) {
        setenv("GT4_RENDERER", "pcsx2", 0);
        setenv("GT4_GS_CONFIG", write_default_gs_config(documents).c_str(), 0);
        setenv("GT4_GS_FRAMES_IN_FLIGHT", "1", 0);  // the game waits for one frame, not two: less input lag
    }
#endif

    SDL_SetHint(SDL_HINT_ORIENTATIONS, "LandscapeLeft LandscapeRight");
    SDL_SetHint(SDL_HINT_IOS_HIDE_HOME_INDICATOR, "2");

    const fs::path elf = find_game_file("SLUS_213.86");
    if (elf.empty()) return show_problem("The translated game is missing from the app (game/SLUS_213.86). Rebuild it.");
    const fs::path disc = find_disc(documents);
    if (disc.empty())
        return show_problem("Copy your own disc image (.iso) into this app's folder in the Files app (On My iPhone), then open "
                            "the app again.");
    const fs::path game_dir = documents / "game";
    fs::create_directories(game_dir);
    fs::create_directories(documents / "memcards");
    // Checks run from the Mac set PS2_IOS_CARD (check.txt) so they never touch the player's own card.
    const char *card_name = std::getenv("PS2_IOS_CARD");
    const fs::path card = documents / "memcards" / (card_name && *card_name ? card_name : "card.ps2");
    std::fprintf(stderr, "[ios] elf %s\n[ios] disc %s\n[ios] card %s\n", elf.c_str(), disc.c_str(), card.c_str());

    std::vector<std::string> arguments = {"ps2native", elf.string(), "--disc", disc.string(), "--memcard", card.string(),
                                          "--game-dir", game_dir.string(), "--window", "--fullscreen"};
    if (const fs::path patches = find_game_file("patches.txt"); !patches.empty())
        arguments.insert(arguments.end(), {"--patches", patches.string()});
    // 60 fps in the field by frame interpolation (runtime/src/frame_interp.cpp): the logic stays at the game's 30 steps a second
    // and every second picture is drawn halfway between two steps. On unless env.txt says PS2_FRAME_INTERP=0.
    if (!std::getenv("PS2_FRAME_INTERP")) setenv("PS2_FRAME_INTERP", "1", 1);
    // The older experiment, the vblank interval byte (0x5D650C) pinned at 1 by game/fps60.txt, runs the field's logic too fast:
    // only with PS2_60FPS=1 (and never together with the interpolation).
    if (const char *fps = std::getenv("PS2_60FPS"); fps && std::strcmp(fps, "1") == 0) {
        setenv("PS2_FRAME_INTERP", "0", 1);
        if (const fs::path fps60 = find_game_file("fps60.txt"); !fps60.empty())
            arguments.insert(arguments.end(), {"--patches", fps60.string()});
    }
    // 4:3 by default (the Duo's inner screen is close to it); PS2_IOS_WIDESCREEN=1 in env.txt asks for 16:9 (the build must have
    // been translated with the widescreen patch for the picture to fill it).
    if (const char *wide = std::getenv("PS2_IOS_WIDESCREEN"); wide && *wide && std::strcmp(wide, "0") != 0) arguments.emplace_back("--widescreen");
    // Unattended checks: stop after N frames and save every 300th frame into Documents/frames.
    if (const char *frames = std::getenv("PS2_IOS_CHECK_FRAMES"); frames && *frames) {
        arguments.insert(arguments.end(), {"--frames", frames});
#if !defined(PS2_GS_STREAM)
        // Saved frames come from the local GS only. --frames-dir also runs the game on the window thread (host/window.cpp),
        // so a PCSX2 GS check leaves it out and runs the way a player's session does (threads, events pumped each frame).
        fs::create_directories(documents / "frames");
        arguments.insert(arguments.end(), {"--frames-dir", (documents / "frames").string(), "--frame-every", "300"});
#endif
    }
    // More arguments for unattended checks, separated by spaces (for example the explore runs' "--press 300:start ...").
    if (const char *extra = std::getenv("PS2_IOS_EXTRA_ARGS"); extra && *extra) {
        std::string word;
        for (const char *p = extra;; ++p) {
            if (*p == ' ' || *p == '\0') {
                if (!word.empty()) arguments.push_back(word);
                word.clear();
                if (*p == '\0') break;
            } else {
                word += *p;
            }
        }
    }
    std::vector<char *> argv;
    for (std::string &argument : arguments) argv.push_back(argument.data());
    argv.push_back(nullptr);
    const int result = ps2_host_main(static_cast<int>(arguments.size()), argv.data());
    std::fprintf(stderr, "[ios] game exited with %d\n", result);
    return result;
}
