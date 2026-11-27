// On-screen controls over the game picture (iOS), for a PS2 RPG: a floating left stick where the left thumb lands, a D-pad,
// the four face buttons, L1/L2/R1/R2, Select and Start. One view tracks every finger; a touch that is on no control falls
// through. The controls show while no controller is connected. Their state is read by host/window_sdl3.cpp (poll_port) and
// merged into pad port 1, so the game sees one controller. After the GT4 iOS port's touch_controls.mm (racing layout).
#import <UIKit/UIKit.h>

#include "touch_controls.h"

#include <SDL3/SDL.h>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdio>
#include <cstdlib>

namespace {

// PS2 pad bits (host/window_sdl3.cpp)
enum : std::uint16_t {
    kSelect = 1u << 0, kStart = 1u << 3,
    kUp = 1u << 4, kRight = 1u << 5, kDown = 1u << 6, kLeft = 1u << 7,
    kL2 = 1u << 8, kR2 = 1u << 9, kL1 = 1u << 10, kR1 = 1u << 11,
    kTriangle = 1u << 12, kCircle = 1u << 13, kCross = 1u << 14, kSquare = 1u << 15,
};

std::atomic<std::uint32_t> g_buttons{0};
std::atomic<std::uint32_t> g_stick{(128u << 8) | 128u};  // lx | ly << 8, bit 16 = held
std::atomic<bool> g_controller{false};

// PS2_IOS_TOUCH (env.txt, the settings panel): 1 = always show the controls, 0 = never, unset or -1 = only while no controller
// is connected.
std::atomic<int> g_touch_mode{-2};  // -2: not read yet

int touch_mode() {
    int mode = g_touch_mode.load();
    if (mode == -2) {
        const char *v = std::getenv("PS2_IOS_TOUCH");
        const int n = v && *v ? std::atoi(v) : -1;
        mode = n > 0 ? 1 : n == 0 ? 0 : -1;
        g_touch_mode.store(mode);
    }
    return mode;
}

bool controls_hidden() {
    const int mode = touch_mode();
    return mode == 0 || (mode < 0 && g_controller.load());
}

struct Button {
    std::uint16_t bit;
    NSString *label;
    CGPoint centre;          // in units of the view's width (x) and height (y)
    CGFloat width, height;   // points (a circle when equal, a pill for Select/Start)
    CGFloat font;            // points
    CALayer *layer;          // the shape
    CATextLayer *text;       // its label, centred in it
};

}  // namespace

@interface PS2TouchView : UIView
@end

@implementation PS2TouchView {
    Button _buttons[14];
    int _count;
    UITouch *_stickTouch;
    CGPoint _stickOrigin;
    CAShapeLayer *_stickBase, *_stickKnob;
    NSMapTable<UITouch *, NSNumber *> *_touchBits;  // touch -> bits it holds
    NSTimer *_visibility;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.multipleTouchEnabled = YES;
    self.backgroundColor = UIColor.clearColor;
    _touchBits = [NSMapTable strongToStrongObjectsMapTable];
    // U+FE0E after the arrows: draw them as text, not as emoji
    const struct { std::uint16_t bit; const char *label; CGFloat x, y, w, h, font; } layout[] = {
        {kTriangle, "△", 0.86, 0.50, 58, 58, 28}, {kCircle, "○", 0.93, 0.64, 58, 58, 28},
        {kCross, "✕", 0.86, 0.78, 58, 58, 26},    {kSquare, "□", 0.79, 0.64, 58, 58, 28},
        {kUp, "▲︎", 0.10, 0.30, 46, 46, 18},  {kDown, "▼︎", 0.10, 0.52, 46, 46, 18},
        {kLeft, "◀︎", 0.05, 0.41, 46, 46, 18}, {kRight, "▶︎", 0.15, 0.41, 46, 46, 18},
        {kL2, "L2", 0.07, 0.12, 50, 36, 16},       {kL1, "L1", 0.16, 0.12, 50, 36, 16},
        {kR1, "R1", 0.84, 0.12, 50, 36, 16},       {kR2, "R2", 0.93, 0.12, 50, 36, 16},
        {kSelect, "SELECT", 0.42, 0.93, 78, 30, 12}, {kStart, "START", 0.58, 0.93, 78, 30, 12},
    };
    _count = static_cast<int>(sizeof layout / sizeof layout[0]);
    for (int i = 0; i < _count; ++i) {
        Button &b = _buttons[i];
        b.bit = layout[i].bit;
        b.label = [NSString stringWithUTF8String:layout[i].label];
        b.centre = CGPointMake(layout[i].x, layout[i].y);
        b.width = layout[i].w;
        b.height = layout[i].h;
        b.font = layout[i].font;
        CALayer *shape = [CALayer layer];
        shape.backgroundColor = [UIColor colorWithWhite:0 alpha:0.30].CGColor;
        shape.borderColor = [UIColor colorWithWhite:1 alpha:0.45].CGColor;
        shape.borderWidth = 1.5;
        CATextLayer *text = [CATextLayer layer];
        text.string = b.label;
        // the font itself (UIFont is a CTFont): a name like ".SFUI-Semibold" does not resolve and falls back to a serif face
        text.font = (__bridge CFTypeRef)[UIFont systemFontOfSize:b.font weight:UIFontWeightSemibold];
        text.fontSize = b.font;
        text.alignmentMode = kCAAlignmentCenter;
        text.foregroundColor = [UIColor colorWithWhite:1 alpha:0.9].CGColor;
        text.contentsScale = UIScreen.mainScreen.scale;
        [shape addSublayer:text];
        b.layer = shape;
        b.text = text;
        [self.layer addSublayer:shape];
    }
    _stickBase = [CAShapeLayer layer];
    _stickBase.fillColor = [UIColor colorWithWhite:0 alpha:0.25].CGColor;
    _stickBase.strokeColor = [UIColor colorWithWhite:1 alpha:0.4].CGColor;
    _stickBase.lineWidth = 1.5;
    _stickKnob = [CAShapeLayer layer];
    _stickKnob.fillColor = [UIColor colorWithWhite:1 alpha:0.45].CGColor;
    _stickBase.hidden = _stickKnob.hidden = YES;
    [self.layer addSublayer:_stickBase];
    [self.layer addSublayer:_stickKnob];
    // The controls follow controllers coming and going; checked twice a second.
    __weak PS2TouchView *weak = self;
    _visibility = [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *) {
        PS2TouchView *view = weak;
        if (view) view.hidden = controls_hidden();
    }];
    return self;
}

// Laid out in the safe area, so no control sits under the camera cutout or in a rounded corner. The layout was drawn for a
// screen about 1.42 times as wide as it is tall (the iPhone Duo's inner screen): on a wider phone the left and right clusters
// keep that spacing from their own edge, so they sit in the bars beside the 4:3 picture instead of spreading over it, and on
// a shorter screen every control shrinks (down to 3/4, 44 points for the face buttons).
- (CGFloat)controlScale {
    return std::clamp<CGFloat>(self.safeAreaLayoutGuide.layoutFrame.size.height / 560, 0.75, 1.0);
}

- (CGRect)frameOf:(const Button &)b {
    const CGRect area = self.safeAreaLayoutGuide.layoutFrame;
    const CGFloat scale = [self controlScale];
    const CGFloat w = b.width * scale, h = b.height * scale;
    const CGFloat reference = std::min(area.size.width, area.size.height * 1.42);
    CGFloat x;
    if (b.bit == kSelect || b.bit == kStart) x = area.origin.x + b.centre.x * area.size.width;  // under the picture's middle
    else if (b.centre.x < 0.5) x = area.origin.x + b.centre.x * reference;
    else x = CGRectGetMaxX(area) - (1 - b.centre.x) * reference;
    return CGRectMake(x - w / 2, area.origin.y + b.centre.y * area.size.height - h / 2, w, h);
}

- (void)safeAreaInsetsDidChange {
    [super safeAreaInsetsDidChange];
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    const CGFloat scale = [self controlScale];
    for (int i = 0; i < _count; ++i) {
        Button &b = _buttons[i];
        const CGRect frame = [self frameOf:b];
        b.layer.frame = frame;
        b.layer.cornerRadius = std::min(frame.size.width, frame.size.height) / 2;
        b.text.fontSize = b.font * scale;
        // CATextLayer draws from its top: a layer one line tall, placed in the middle, centres the label
        const CGFloat line = std::ceil(b.font * scale * 1.25);
        b.text.frame = CGRectMake(0, (frame.size.height - line) / 2, frame.size.width, line);
    }
    [CATransaction commit];
}

// The left half below the D-pad is the stick's area; a touch there starts the stick where it lands.
- (BOOL)inStickArea:(CGPoint)p {
    const CGSize s = self.bounds.size;
    return p.x < s.width * 0.45 && p.y > s.height * 0.62;
}

- (std::uint16_t)bitsAt:(CGPoint)p {
    std::uint16_t bits = 0;
    for (int i = 0; i < _count; ++i)
        if (CGRectContainsPoint(CGRectInset([self frameOf:_buttons[i]], -8, -8), p)) bits |= _buttons[i].bit;
    return bits;
}

// Touches that are on no control go to the views below.
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (self.hidden) return nil;
    return ([self bitsAt:point] || [self inStickArea:point]) ? self : nil;
}

- (void)publish {
    std::uint32_t bits = 0;
    for (UITouch *t in _touchBits) bits |= [[_touchBits objectForKey:t] unsignedIntValue];
    g_buttons.store(bits);
}

- (void)moveStick:(CGPoint)p {
    const CGFloat radius = 60;
    CGFloat dx = p.x - _stickOrigin.x, dy = p.y - _stickOrigin.y;
    const CGFloat len = std::hypot(dx, dy);
    if (len > radius) {
        dx *= radius / len;
        dy *= radius / len;
    }
    const auto byte = [](CGFloat v) { return static_cast<std::uint32_t>(std::clamp(128.0 + v * 127.0, 0.0, 255.0)); };
    g_stick.store(byte(dx / radius) | (byte(dy / radius) << 8) | (1u << 16));
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _stickBase.path = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(_stickOrigin.x - radius, _stickOrigin.y - radius, 2 * radius, 2 * radius)].CGPath;
    _stickKnob.path = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(_stickOrigin.x + dx - 26, _stickOrigin.y + dy - 26, 52, 52)].CGPath;
    _stickBase.hidden = _stickKnob.hidden = NO;
    [CATransaction commit];
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    for (UITouch *t in touches) {
        const CGPoint p = [t locationInView:self];
        const std::uint16_t bits = [self bitsAt:p];
        if (!bits && !_stickTouch && [self inStickArea:p]) {
            _stickTouch = t;
            _stickOrigin = p;
            [self moveStick:p];
        } else {
            [_touchBits setObject:@(bits) forKey:t];
        }
    }
    [self publish];
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    for (UITouch *t in touches) {
        if (t == _stickTouch) [self moveStick:[t locationInView:self]];
        else if ([_touchBits objectForKey:t]) [_touchBits setObject:@([self bitsAt:[t locationInView:self]]) forKey:t];  // slide between buttons
    }
    [self publish];
}

- (void)endTouches:(NSSet<UITouch *> *)touches {
    for (UITouch *t in touches) {
        if (t == _stickTouch) {
            _stickTouch = nil;
            g_stick.store((128u << 8) | 128u);
            _stickBase.hidden = _stickKnob.hidden = YES;
        }
        [_touchBits removeObjectForKey:t];
    }
    [self publish];
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self endTouches:touches]; }
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self endTouches:touches]; }

@end

PS2IosTouch ps2_ios_touch_read() {
    PS2IosTouch t;
    t.buttons = static_cast<std::uint16_t>(g_buttons.load());
    const std::uint32_t s = g_stick.load();
    t.lx = static_cast<std::uint8_t>(s & 0xFFu);
    t.ly = static_cast<std::uint8_t>((s >> 8) & 0xFFu);
    t.stick = (s >> 16) & 1u;
    return t;
}

void ps2_ios_touch_set_controller_connected(bool connected) { g_controller.store(connected); }

int ps2_ios_touch_mode() { return touch_mode(); }

void ps2_ios_touch_set_mode(int mode) { g_touch_mode.store(mode > 0 ? 1 : mode == 0 ? 0 : -1); }

void ps2_ios_install_touch_controls(SDL_Window *window) {
    UIWindow *ui_window = (__bridge UIWindow *)SDL_GetPointerProperty(SDL_GetWindowProperties(window), SDL_PROP_WINDOW_UIKIT_WINDOW_POINTER, nullptr);
    UIView *root = ui_window.rootViewController.view;
    if (!root) {
        std::fprintf(stderr, "[ios] no root view for the touch controls\n");
        return;
    }
    PS2TouchView *view = [[PS2TouchView alloc] initWithFrame:root.bounds];
    view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    view.hidden = controls_hidden();
    [root addSubview:view];  // over the GS picture view (gs_host.mm)
    std::fprintf(stderr, "[ios] touch controls installed\n");
}
