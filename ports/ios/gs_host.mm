// The view PCSX2's GS draws into (PS2_GS_STREAM builds), after the GT4 iOS port's ports/ios/gs_view.mm. It lies over SDL's
// view, fills it and takes no touches. The Metal layer is made here, on the main thread, and handed to the in-app GS library
// (gt4gs_ios_set_host) before the GS thread starts; the GS then draws from its own thread and never needs the main thread.
#include <SDL3/SDL.h>

#include <cstdio>

#import <QuartzCore/QuartzCore.h>
#import <UIKit/UIKit.h>

extern "C" void gt4gs_ios_set_host(void *view, void *layer, float scale);
extern "C" void gt4gs_ios_set_present_interval(double seconds);

namespace ps2 {
extern void (*g_refresh_rate_hook)(unsigned hz);
}

namespace {
CADisplayLink *s_rate = nil;

// The game's refresh rate changed (60, or 120 while frame interpolation draws 120 pictures a second; emulation thread). Each
// picture is held on screen for one refresh of that rate (a little less, so a 120 Hz screen shows a 60 Hz picture for exactly two
// of its refreshes and not three), and the screen is asked for that rate.
void refresh_rate_changed(unsigned hz) {
    gt4gs_ios_set_present_interval(0.95 / static_cast<double>(hz));
    dispatch_async(dispatch_get_main_queue(), ^{
        if (s_rate)
            s_rate.preferredFrameRateRange = hz >= 120 ? CAFrameRateRangeMake(80.0f, 120.0f, 120.0f) : CAFrameRateRangeMake(60.0f, 120.0f, 60.0f);
    });
    std::fprintf(stderr, "[ios] refresh %u Hz\n", hz);
}
}  // namespace

// Keeps the Metal layer the size of the view (rotation, the Duo's fold). The drawable size is the GS's business.
@interface PS2GSHostView : UIView
@property(nonatomic, strong) CAMetalLayer *metalLayer;
@end

@implementation PS2GSHostView
// Nothing to do per refresh: the display link exists to tell iOS the frame rate this app needs (see ps2_ios_prepare_gs_view).
// It also notes, once per change of the requested rate, how fast the screen really refreshes (the game's speed depends on it).
- (void)displayRefresh:(CADisplayLink *)link {
    static CFTimeInterval first = 0;
    static int count = 0;
    static float wanted = 0;
    if (link.preferredFrameRateRange.preferred != wanted) {
        wanted = link.preferredFrameRateRange.preferred;
        count = 0;
    }
    if (count < 0) return;
    if (count++ == 30) first = link.timestamp;  // after the change has settled
    if (count == 30 + 121) {
        std::fprintf(stderr, "[ios] screen refreshes %.1f times a second (asked for %.0f; Low Power Mode %s)\n", 120.0 / (link.timestamp - first),
                     wanted, NSProcessInfo.processInfo.lowPowerModeEnabled ? "on" : "off");
        count = -1;
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.metalLayer.frame = self.bounds;
    [CATransaction commit];
}
@end

// Called by host/window_sdl3.cpp once the game window exists, on the main thread.
void ps2_ios_prepare_gs_view(SDL_Window *window) {
    UIWindow *ui_window = (__bridge UIWindow *)SDL_GetPointerProperty(SDL_GetWindowProperties(window),
                                                                      SDL_PROP_WINDOW_UIKIT_WINDOW_POINTER, nullptr);
    UIView *root = ui_window.rootViewController.view;
    if (!root) {
        std::fprintf(stderr, "[ios] no root view for the GS picture\n");
        return;
    }
    PS2GSHostView *view = [[PS2GSHostView alloc] initWithFrame:root.bounds];
    view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    view.userInteractionEnabled = NO;
    view.backgroundColor = UIColor.blackColor;
    CAMetalLayer *layer = [CAMetalLayer layer];
    layer.frame = view.bounds;
    layer.contentsScale = ui_window.screen.nativeScale;
    layer.opaque = YES;
    layer.maximumDrawableCount = 3;
    [view.layer addSublayer:layer];
    view.metalLayer = layer;
    [root addSubview:view];
    // iOS lowers an adaptive-refresh screen to about 30 Hz while a picture changes little (logos, menus). A drawable comes back
    // only once the screen has shown it, so PCSX2's GS then waited in nextDrawable for each frame and, through the stream, the
    // game ran at half speed (a System Trace on the Duo: GS thread in -[CAMetalLayer nextDrawable], 37 ms per call). A display
    // link that asks for 60 Hz keeps the screen at the game's rate. Info.plist allows more than 60 (CADisableMinimumFrameDurationOnPhone).
    if (!s_rate) {
        s_rate = [CADisplayLink displayLinkWithTarget:view selector:@selector(displayRefresh:)];
        s_rate.preferredFrameRateRange = CAFrameRateRangeMake(60.0f, 120.0f, 60.0f);
        [s_rate addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    }
    ps2::g_refresh_rate_hook = refresh_rate_changed;
    gt4gs_ios_set_present_interval(0.95 / 60.0);
    gt4gs_ios_set_host((__bridge void *)view, (__bridge void *)layer, static_cast<float>(ui_window.screen.nativeScale));
    std::fprintf(stderr, "[ios] screen up to %ld refreshes a second, Low Power Mode %s\n", static_cast<long>(ui_window.screen.maximumFramesPerSecond),
                 NSProcessInfo.processInfo.lowPowerModeEnabled ? "on" : "off");
    std::fprintf(stderr, "[ios] GS picture view %.0fx%.0f points, scale %.1f\n", root.bounds.size.width, root.bounds.size.height,
                 ui_window.screen.nativeScale);
}
