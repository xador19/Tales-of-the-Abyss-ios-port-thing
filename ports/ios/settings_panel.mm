// The in-game settings panel (see settings_panel.h). A gear button sits faintly at the top of the picture; the panel is a dark card
// with one row per setting, each a segmented control, usable by touch or with a controller's D-pad (up/down picks the row,
// left/right changes it, Circle/B, Start or the Guide button closes it).
//
// Where the settings live (Documents):
//   env.txt        PS2_FRAME_INTERP (0 = the game's 30, 1 = 60, 2 = 120) and PS2_IOS_TOUCH (-1 auto, 1 on, 0 off)
//   pcsx2-gs.ini   upscale_multiplier and LoadTextureReplacements (read by PCSX2's GS when the game starts)
#import <UIKit/UIKit.h>

#include "settings_panel.h"
#include "touch_controls.h"

#include <SDL3/SDL.h>

#include <algorithm>
#include <atomic>
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <sstream>
#include <string>
#include <vector>

namespace ps2 {
void set_frame_interp_mode(int mode);
int frame_interp_mode();
bool fast_vblank_failed();
}

namespace {

std::atomic<bool> g_open{false};

NSString *documents() {
    return NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
}

std::vector<std::string> read_lines(NSString *path) {
    std::vector<std::string> lines;
    std::ifstream in(path.UTF8String);
    for (std::string line; std::getline(in, line);) lines.push_back(line);
    return lines;
}

void write_lines(NSString *path, const std::vector<std::string> &lines) {
    std::ofstream out(path.UTF8String, std::ios::trunc);
    for (const std::string &line : lines) out << line << "\n";
}

// NAME=value in env.txt: the line replaced, or added.
void set_env_line(const std::string &name, const std::string &value) {
    NSString *path = [documents() stringByAppendingPathComponent:@"env.txt"];
    std::vector<std::string> lines = read_lines(path);
    bool found = false;
    for (std::string &line : lines)
        if (line.rfind(name + "=", 0) == 0) {
            line = name + "=" + value;
            found = true;
        }
    if (!found) lines.push_back(name + "=" + value);
    write_lines(path, lines);
    setenv(name.c_str(), value.c_str(), 1);
}

// "key = value" in pcsx2-gs.ini's [EmuCore/GS]: the line replaced, or added after the section header.
void set_ini_line(const std::string &key, const std::string &value) {
    NSString *path = [documents() stringByAppendingPathComponent:@"pcsx2-gs.ini"];
    std::vector<std::string> lines = read_lines(path);
    bool found = false;
    for (std::string &line : lines)
        if (line.rfind(key + " =", 0) == 0 || line.rfind(key + "=", 0) == 0) {
            line = key + " = " + value;
            found = true;
        }
    if (!found) {
        for (std::size_t i = 0; i < lines.size(); ++i)
            if (lines[i] == "[EmuCore/GS]") {
                lines.insert(lines.begin() + static_cast<std::ptrdiff_t>(i) + 1, key + " = " + value);
                found = true;
                break;
            }
        if (!found) lines.push_back(key + " = " + value);
    }
    write_lines(path, lines);
}

std::string ini_value(const std::string &key) {
    for (const std::string &line : read_lines([documents() stringByAppendingPathComponent:@"pcsx2-gs.ini"]))
        if (line.rfind(key + " =", 0) == 0 || line.rfind(key + "=", 0) == 0) {
            std::string v = line.substr(line.find('=') + 1);
            while (!v.empty() && v.front() == ' ') v.erase(v.begin());
            return v;
        }
    return {};
}

}  // namespace

@interface PS2SettingsView : UIView
- (void)toggle;
- (void)pad:(int)command;
@end

@implementation PS2SettingsView {
    UIButton *_gear;
    UIView *_dim, *_card;
    NSMutableArray<UISegmentedControl *> *_rows;
    NSMutableArray<UIView *> *_rowViews;
    UILabel *_note;
    int _focus;
    // the values the game started with, for the "next start" note
    NSInteger _startScale, _startTextures;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = UIColor.clearColor;
    _rows = [NSMutableArray array];
    _rowViews = [NSMutableArray array];

    _gear = [UIButton buttonWithType:UIButtonTypeSystem];
    UIImage *gear = [UIImage systemImageNamed:@"gearshape.fill"
                            withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightSemibold]];
    [_gear setImage:gear forState:UIControlStateNormal];
    _gear.tintColor = [UIColor colorWithWhite:1 alpha:0.75];
    _gear.backgroundColor = [UIColor colorWithWhite:0 alpha:0.30];
    _gear.layer.cornerRadius = 18;
    _gear.alpha = 0.55;
    [_gear addTarget:self action:@selector(toggle) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:_gear];

    _dim = [[UIView alloc] init];
    _dim.backgroundColor = [UIColor colorWithWhite:0 alpha:0.45];
    _dim.hidden = YES;
    [_dim addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dimTapped:)]];
    [self addSubview:_dim];

    _card = [[UIView alloc] init];
    _card.backgroundColor = [UIColor colorWithRed:0.08 green:0.09 blue:0.11 alpha:0.94];
    _card.layer.cornerRadius = 18;
    _card.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.12].CGColor;
    _card.layer.borderWidth = 1;
    _card.hidden = YES;
    [self addSubview:_card];

    UILabel *title = [[UILabel alloc] init];
    title.text = @"Settings";
    title.font = [UIFont systemFontOfSize:22 weight:UIFontWeightBold];
    title.textColor = UIColor.whiteColor;
    title.tag = 100;
    [_card addSubview:title];

    UIButton *done = [UIButton buttonWithType:UIButtonTypeSystem];
    [done setTitle:@"Done" forState:UIControlStateNormal];
    done.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    done.tintColor = [UIColor colorWithRed:0.45 green:0.72 blue:1 alpha:1];
    done.tag = 101;
    [done addTarget:self action:@selector(toggle) forControlEvents:UIControlEventTouchUpInside];
    [_card addSubview:done];

    // frame rate
    const int fps = ps2::frame_interp_mode();
    [self addRow:@"Frame rate" items:@[ @"30", @"60", @"120" ] selected:fps];
    // resolution: PCSX2's upscale multiplier, as the height of the picture it draws (the PS2's 448 lines times it)
    const int scale = std::atoi(ini_value("upscale_multiplier").c_str());
    _startScale = scale <= 2 ? 0 : scale == 3 ? 1 : 2;
    [self addRow:@"Resolution" items:@[ @"2× · 896p", @"3× · 1344p", @"4× · 1792p" ] selected:_startScale];
    // touch controls
    const int touch = ps2_ios_touch_mode();
    [self addRow:@"Touch controls" items:@[ @"Auto", @"On", @"Off" ] selected:touch == 1 ? 1 : touch == 0 ? 2 : 0];
    // HD textures
    _startTextures = ini_value("LoadTextureReplacements") == "false" ? 1 : 0;
    [self addRow:@"HD textures" items:@[ @"On", @"Off" ] selected:_startTextures];

    _note = [[UILabel alloc] init];
    _note.numberOfLines = 0;
    _note.font = [UIFont systemFontOfSize:13];
    _note.textColor = [UIColor colorWithWhite:1 alpha:0.6];
    [_card addSubview:_note];
    [self updateNote];
    return self;
}

- (void)addRow:(NSString *)name items:(NSArray<NSString *> *)items selected:(NSInteger)selected {
    UIView *row = [[UIView alloc] init];
    row.layer.cornerRadius = 10;
    UILabel *label = [[UILabel alloc] init];
    label.text = name;
    label.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
    label.textColor = UIColor.whiteColor;
    label.tag = 1;
    [row addSubview:label];
    UISegmentedControl *seg = [[UISegmentedControl alloc] initWithItems:items];
    seg.selectedSegmentIndex = selected;
    seg.selectedSegmentTintColor = [UIColor colorWithRed:0.30 green:0.55 blue:0.95 alpha:1];
    [seg setTitleTextAttributes:@{NSForegroundColorAttributeName : UIColor.whiteColor} forState:UIControlStateNormal];
    [seg setTitleTextAttributes:@{NSForegroundColorAttributeName : UIColor.whiteColor} forState:UIControlStateSelected];
    seg.tag = static_cast<NSInteger>(_rows.count);
    [seg addTarget:self action:@selector(changed:) forControlEvents:UIControlEventValueChanged];
    [row addSubview:seg];
    [_card addSubview:row];
    [_rows addObject:seg];
    [_rowViews addObject:row];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    const CGRect area = self.safeAreaLayoutGuide.layoutFrame;
    _gear.frame = CGRectMake(CGRectGetMidX(area) - 18, area.origin.y + 6, 36, 36);
    _dim.frame = self.bounds;
    const CGFloat w = std::min<CGFloat>(560, area.size.width - 40);
    // On a short screen (a phone in landscape, about 370 points of safe area) the rows and margins tighten to fit.
    const CGFloat rows = static_cast<CGFloat>(_rows.count);
    const bool tight = 20 + 34 + 10 + 52 * rows + 8 + 54 + 20 > area.size.height - 8;
    const CGFloat rowH = tight ? 46 : 52, pad = tight ? 12 : 20;
    const CGFloat h = pad + 34 + 10 + rowH * rows + 8 + 54 + pad;
    _card.frame = CGRectMake(CGRectGetMidX(area) - w / 2, CGRectGetMidY(area) - h / 2, w, h);
    [_card viewWithTag:100].frame = CGRectMake(pad, pad, w - 2 * pad - 80, 34);
    [_card viewWithTag:101].frame = CGRectMake(w - pad - 70, pad, 70, 34);
    CGFloat y = pad + 34 + 10;
    for (NSUInteger i = 0; i < _rows.count; ++i) {
        UIView *row = _rowViews[i];
        row.frame = CGRectMake(pad - 8, y, w - 2 * pad + 16, rowH - 6);
        [row viewWithTag:1].frame = CGRectMake(8, 0, 140, rowH - 6);
        const CGFloat sx = 156, sw = row.bounds.size.width - sx - 8;
        _rows[i].frame = CGRectMake(sx, (rowH - 6 - 32) / 2, sw, 32);
        y += rowH;
    }
    _note.frame = CGRectMake(pad, y + 4, w - 2 * pad, 54);
}

- (void)updateNote {
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    if (_rows[1].selectedSegmentIndex != _startScale || _rows[3].selectedSegmentIndex != _startTextures)
        [lines addObject:@"Resolution and HD textures change the next time the game starts."];
    else
        [lines addObject:@"Resolution and HD textures apply when the game starts."];
    if (_rows[0].selectedSegmentIndex == 2 && ps2::fast_vblank_failed())
        [lines addObject:NSProcessInfo.processInfo.lowPowerModeEnabled
                             ? @"120 didn't reach the screen (Low Power Mode is on), so it's running 60. Pick 60, then 120, to try again."
                             : @"120 didn't reach the screen, so it's running 60 to keep the game's speed. Pick 60, then 120, to try again."];
    else if (_rows[0].selectedSegmentIndex == 2) [lines addObject:@"120 fps doubles the graphics work: 3× or 2× keeps it smooth."];
    else if (_rows[0].selectedSegmentIndex == 0) [lines addObject:@"30 is the game's own frame rate in the field."];
    _note.text = [lines componentsJoinedByString:@"\n"];
}

- (void)changed:(UISegmentedControl *)seg {
    const NSInteger v = seg.selectedSegmentIndex;
    switch (seg.tag) {
    case 0:
        ps2::set_frame_interp_mode(static_cast<int>(v));
        set_env_line("PS2_FRAME_INTERP", std::to_string(v));
        break;
    case 1:
        set_ini_line("upscale_multiplier", std::to_string(v + 2));
        break;
    case 2: {
        const int mode = v == 1 ? 1 : v == 2 ? 0 : -1;
        ps2_ios_touch_set_mode(mode);
        set_env_line("PS2_IOS_TOUCH", std::to_string(mode));
        break;
    }
    case 3:
        set_ini_line("LoadTextureReplacements", v == 0 ? "true" : "false");
        break;
    default:
        break;
    }
    std::fprintf(stderr, "[settings] row %ld -> %ld\n", static_cast<long>(seg.tag), static_cast<long>(v));
    [self updateNote];
}

- (void)showFocus {
    for (NSUInteger i = 0; i < _rowViews.count; ++i)
        _rowViews[i].backgroundColor = static_cast<int>(i) == _focus ? [UIColor colorWithWhite:1 alpha:0.10] : UIColor.clearColor;
}

- (void)toggle {
    const bool open = _card.hidden;
    _card.hidden = _dim.hidden = !open;
    _gear.hidden = open;
    g_open.store(open);
    ps2_ios_hold_game(open);
    if (open) {
        [self updateNote];
        _focus = 0;
        [self showFocus];
        [self setNeedsLayout];
    }
    std::fprintf(stderr, "[settings] panel %s\n", open ? "opened (the game waits)" : "closed");
}

- (void)dimTapped:(UITapGestureRecognizer *)tap {
    if (!CGRectContainsPoint(_card.frame, [tap locationInView:self])) [self toggle];
}

- (void)pad:(int)command {
    if (_card.hidden) return;
    const int n = static_cast<int>(_rows.count);
    switch (command) {
    case 0: _focus = (_focus + n - 1) % n; break;
    case 1: _focus = (_focus + 1) % n; break;
    case 2:
    case 3: {
        UISegmentedControl *seg = _rows[_focus];
        const NSInteger count = static_cast<NSInteger>(seg.numberOfSegments);
        const NSInteger next = std::clamp<NSInteger>(seg.selectedSegmentIndex + (command == 2 ? -1 : 1), 0, count - 1);
        if (next != seg.selectedSegmentIndex) {
            seg.selectedSegmentIndex = next;
            [self changed:seg];
        }
        break;
    }
    case 4: [self toggle]; return;
    default: break;
    }
    [self showFocus];
}

// Touches go to the gear button and, while it is open, the panel; everything else falls through to the controls and the game.
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    if (hit == self) return nil;
    return hit;
}

@end

namespace {
PS2SettingsView *g_view = nil;
}

void ps2_ios_install_settings(SDL_Window *window) {
    UIWindow *ui_window = (__bridge UIWindow *)SDL_GetPointerProperty(SDL_GetWindowProperties(window), SDL_PROP_WINDOW_UIKIT_WINDOW_POINTER, nullptr);
    UIView *root = ui_window.rootViewController.view;
    if (!root) {
        std::fprintf(stderr, "[ios] no root view for the settings\n");
        return;
    }
    g_view = [[PS2SettingsView alloc] initWithFrame:root.bounds];
    g_view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [root addSubview:g_view];  // over the picture and the touch controls
    std::fprintf(stderr, "[ios] settings panel installed\n");
    // Checks: PS2_IOS_SETTINGS_OPEN=<seconds> opens the panel by itself that long after the start (no taps in a check run).
    if (const char *open = std::getenv("PS2_IOS_SETTINGS_OPEN"); open && *open)
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, static_cast<int64_t>(std::atof(open) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [g_view toggle];
        });
}

bool ps2_ios_settings_is_open() { return g_open.load(); }

void ps2_ios_settings_toggle() {
    dispatch_async(dispatch_get_main_queue(), ^{
        [g_view toggle];
    });
}

void ps2_ios_settings_pad(int command) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [g_view pad:command];
    });
}
