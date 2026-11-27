// Frame interpolation for Tales of the Abyss (SLUS-21386, executable CRC 045D77E9): 60 pictures a second in the field while the
// game's logic stays at its own 30 steps a second. Every picture is drawn by the game itself; nothing is made from pictures.
//
// The game's frame function (0x11A270, called from the main loop at 0x119270) runs four callbacks that the current mode set in the
// game object (gp-0x5CE8, +0x39C..+0x3A8): update, wait for the previous picture, draw, end. In the field they are 0x215A30
// (update), 0x215A00, 0x215910 (draw) and 0x2158B0. Around them sit the pad read, menu screens, counters and fades.
//
// Everything in the 3D scene hangs in a tree of nodes (+0x03 flags, +0x04 parent, +0x10 local matrix, +0x50 world matrix,
// +0x90 attached objects, +0x98 first child, +0x9C next sibling; changed roots are queued in the list at 0x5E8CE4). "Render a
// view" (0x194920) first brings every world matrix up to date (0x19A840, which empties that queue) and then draws (0x194944 on).
// The camera is a node as well (the view's +0x04, read by the view setup 0x193658).
//
// With PS2_FRAME_INTERP=1 and the field running at 30 (system block gp-0x54C4, byte +0x68 = 1):
//  - after each normal ("logic") pass the main loop is sent through the frame function once more, as a "hold" pass, with every
//    call that advances the game skipped (pad, timing, menu screens, update, counters, pad motors, fades), so it only draws;
//  - the vblank handler (0x1A3D48) shows a finished picture at every vblank instead of every second one (interval byte read at
//    0x1A3D6C taken as 1), so the two passes of a logic step each get one refresh;
//  - a node's world matrix only changes when the game recomputes it (0x18BAF0 with a0 = node + 0x50, a1 = node + 0x10, from the
//    update or from the world matrix pass). On a logic pass the matrix each node had before its first recomputation (the step
//    before, exactly) is kept; once the view's world matrices are up to date, every such node gets the matrix halfway between
//    the step before and this one, written in place, and the exact matrices go back at the end of that pass, before the hold
//    pass and before any logic runs again. So the logic pass shows the in-between picture and the hold pass the step itself.
//
// 120 pictures a second (mode 2): the refresh is doubled while the field is drawn (system.cpp set_fast_vblank; the IOP keeps 60), and
// each logic step gets three hold passes, so its four pictures are 1/4, 2/4, 3/4 and 4/4 of the way from the step before to it.
// The matrices of the step before and of the step are kept through the hold passes, which write the in-between ones the same way.
//
// Pacing: a step's passes are fitted into the refreshes the step has (2 at 60, 4 at 120). A logic pass that ends late does not make
// the step longer (which slows the game and makes the frame times bounce): the hold pictures that no longer fit are left out, so
// the game keeps its speed and only an in-between picture is missed.
//
// The hooks are probes the translator puts at the addresses below (games/toa/probes.txt, eerecomp --probes).

#include "ps2/cpu.hpp"
#include "ps2/memory.hpp"
#include "ps2/system.hpp"

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <unordered_map>
#include <unordered_set>
#include <vector>

namespace ps2 {

namespace {

constexpr std::uint32_t kGp = 0x005DD4F0u;
constexpr std::uint32_t kGameObject = kGp - 0x5CE8u;   // pointer: callbacks at +0x39C..+0x3A8
constexpr std::uint32_t kSystem = kGp - 0x54C4u;       // pointer: +0x68 = vblanks per step - 1
constexpr std::uint32_t kFieldUpdate = 0x00215A30u;

constexpr std::uint32_t kFrameFunction = 0x0011A270u;
constexpr std::uint32_t kAfterFrame = 0x00119278u;     // main loop, after the frame function returns
constexpr std::uint32_t kFadesAt = 0x0011A478u;        // the fade timers in the frame function's tail
constexpr std::uint32_t kAfterFades = 0x0011A5B4u;     // ... and the first entry after them
constexpr std::uint32_t kVblankInterval = 0x001A3D70u; // vblank handler, the interval byte is in r3 here
constexpr std::uint32_t kSceneUpdated = 0x00194944u;   // render a view: world matrices are up to date, drawing follows
constexpr std::uint32_t kViewComputed = 0x001948B0u;   // view setup (0x194858) done: r16 = view, its view matrix at +0x20
constexpr std::uint32_t kStackArea = 0x01F00000u;      // threads' stacks from here up: a result there is a temporary
constexpr std::uint32_t kBoneSite = 0x0011DE84u;       // return address of the multiply that computes a skeleton bone
constexpr std::uint32_t kMultiply = 0x0018BAF0u;       // a0 = a1 x a2 (4x4); a node's world matrix: a0 = node + 0x50, a1 = node + 0x10

// Calls a hold pass skips: function, and the frame function's return address for it (other callers are left alone).
struct Skip {
    std::uint32_t function, ra;
};
constexpr Skip kSkips[] = {
    {0x00330490u, 0x0011A280u},  // pad read
    {0x0032E140u, 0x0011A288u},  // step timing (dt, interval)
    {0x00341500u, 0x0011A294u},  // menu screens' state machines
    {kFieldUpdate, 0x0011A2ACu}, // the field's update
    {0x0033F750u, 0x0011A2B8u},  // frame counter, blink
    {0x00330350u, 0x0011A460u},  // pad motors
    {0x002E0860u, 0x0011A46Cu},  // (an object of 0x615300's per-frame call)
};

enum class Pass { Logic, Hold };

struct Mat {
    float m[16];
};

std::atomic<int> g_mode{-1};  // 0 off, 1 = 60 pictures a second, 2 = 120; -1 until read from PS2_FRAME_INTERP

struct State {
    bool enabled = false;
    bool log = false;
    bool blend = true;
    float threshold = 300.0f;   // a node that moved further than this between two steps is drawn as it is (a jump, not motion)
    bool active = false;        // interpolating: the field at 30, enabled
    Pass pass = Pass::Logic;
    int passes = 2;             // pictures per logic step (2 at 60, 4 at 120)
    float t = 1.0f;             // how far this pass's picture is from the step before (1/passes ... 1)
    int done = 0;               // passes of this step finished (the logic pass is the first)
    int missed = 0;             // refreshes of this step that had no new picture (a pass was late): that many holds are left out
    bool blended_this_pass = false;
    // the step's node matrices: where, the step before, and the step (taken by the logic pass, kept through its hold passes)
    struct Step {
        std::uint32_t at;
        Mat was, now;
    };
    std::vector<Step> step;
    // each recomputed matrix's exact value at the end of the step that computed it, and that step's number: some matrices are
    // written by other code earlier in the logic pass before 0x18BAF0 computes them again, so the value found there is the new one
    struct Exact {
        Mat m;
        std::uint64_t step;
    };
    std::unordered_map<std::uint32_t, Exact> last_exact;
    std::unordered_map<std::uint32_t, Mat> views_prev, views_cur;  // per view, its view matrix of the step before / of this step
    // the world matrices of the step before, of every node the current logic pass recomputes (taken just before the game
    // recomputes it the first time in the pass), in the order they were first recomputed
    std::unordered_map<std::uint32_t, std::size_t> index;
    std::vector<std::pair<std::uint32_t, Mat>> before;
    struct Changed {
        std::uint32_t at;
        Mat exact, blended;
    };
    std::vector<Changed> exact;  // matrices changed for the in-between picture: the exact one, and what was written
    // statistics for the log
    std::uint64_t logic_passes = 0, hold_passes = 0, holds_dropped = 0, blended = 0, jumped = 0, still = 0, views = 0, recomputed = 0, not_affine = 0, overwritten = 0;
    std::unordered_set<std::uint32_t> blended_at;  // matrices blended in this pass already (the camera, ahead of the rest)
    std::uint64_t last_report = 0, multiply_logged = 0;
    bool log_multiply = false;
    bool audit = false;
    std::unordered_map<std::uint64_t, int> audit_index;      // per call site: calls so far in this pass
    std::unordered_map<std::uint64_t, Mat> audit_logic, audit_hold, audit_hold_before;  // (site << 32 | order) -> matrix a
    std::unordered_map<std::uint64_t, std::uint64_t> audit_missed, audit_moving;
    std::unordered_map<std::uint64_t, std::uint32_t> audit_at;
} g;

void init() {
    static bool done = false;
    if (done) return;
    done = true;
    const char *e = std::getenv("PS2_FRAME_INTERP");
    int mode = g_mode.load();
    if (mode < 0) {
        mode = e && *e ? std::clamp(std::atoi(e), 0, 2) : 0;
        g_mode.store(mode);
    }
    // The hooks stay in place while the mode is 0 when PS2_FRAME_INTERP was set at all, so the mode can be changed later.
    g.enabled = (e && *e) || mode > 0;
    g.log = std::getenv("PS2_FRAME_INTERP_LOG") != nullptr;
    g.log_multiply = std::getenv("PS2_FRAME_INTERP_MULLOG") != nullptr;
    g.audit = std::getenv("PS2_FRAME_INTERP_AUDIT") != nullptr;
    if (const char *b = std::getenv("PS2_FRAME_INTERP_BLEND")) g.blend = *b != '0';
    if (const char *t = std::getenv("PS2_FRAME_INTERP_JUMP")) g.threshold = static_cast<float>(std::atof(t));
    if (g.enabled) std::fprintf(stderr, "[interp] frame interpolation: %s (blend %s)\n", mode == 2 ? "120 a second" : mode == 1 ? "60 a second" : "off for now", g.blend ? "on" : "off");
}

Mat read_mat(std::uint32_t a);
bool same(const Mat &a, const Mat &b);

void audit_draw(const Cpu &c) {
    const std::uint32_t site = c.r[31].w[0], a = c.r[5].w[0];
    if (a & 15u || a >= kRamSize - 64) return;
    const std::uint64_t key = (static_cast<std::uint64_t>(site) << 32) | static_cast<std::uint32_t>(g.audit_index[site]++);
    g.audit_at[key] = a;
    (g.pass == Pass::Logic ? g.audit_logic : g.audit_hold)[key] = read_mat(a);
}

float pos_dist(const Mat &a, const Mat &b) {
    const float dx = a.m[12] - b.m[12], dy = a.m[13] - b.m[13], dz = a.m[14] - b.m[14];
    return std::sqrt(dx * dx + dy * dy + dz * dz);
}

// After the last pass of a step (60 only: the hold is the step itself). logic: the in-between picture of this step; hold: the step.
void audit_step() {
    for (const auto &[key, now] : g.audit_hold) {
        const auto before = g.audit_hold_before.find(key);
        const auto logic = g.audit_logic.find(key);
        if (before == g.audit_hold_before.end() || logic == g.audit_logic.end()) continue;
        if (pos_dist(before->second, now) < 0.05f) continue;  // still
        ++g.audit_moving[key];
        if (same(logic->second, now)) ++g.audit_missed[key];
    }
    g.audit_hold_before = g.audit_hold;
    g.audit_hold.clear();
    g.audit_logic.clear();
    static int steps = 0;
    if (++steps % 60) return;
    for (const auto &[key, n] : g.audit_missed)
        std::fprintf(stderr, "[interp-audit] site %08X call %u (a %08X): moving %llu steps, drawn unblended in %llu\n", static_cast<unsigned>(key >> 32),
                     static_cast<unsigned>(key & 0xFFFFFFFFu), g.audit_at[key], static_cast<unsigned long long>(g.audit_moving[key]), static_cast<unsigned long long>(n));
    std::uint64_t moving = 0;
    for (const auto &[key, n] : g.audit_moving) moving += n;
    std::fprintf(stderr, "[interp-audit] %zu draw matrices moved (%llu times), %zu of them unblended at least once\n", g.audit_moving.size(),
                 static_cast<unsigned long long>(moving), g.audit_missed.size());
    g.audit_missed.clear();
    g.audit_moving.clear();
}

bool in_ram(std::uint32_t a) { return a >= 0x00100000u && a < kRamSize - 0x100u; }

bool field_at_30() {
    const std::uint32_t game = ld32(kGameObject);
    const std::uint32_t sys = ld32(kSystem);
    if (!in_ram(game) || !in_ram(sys)) return false;
    return ld32(game + 0x39Cu) == kFieldUpdate && ld8(sys + 0x68u) == 1u;
}

Mat read_mat(std::uint32_t a) {
    Mat m;
    std::memcpy(m.m, g_ram + a, 64);
    return m;
}

void write_mat(std::uint32_t a, const Mat &m) { std::memcpy(g_ram + a, m.m, 64); }

bool same(const Mat &a, const Mat &b) { return std::memcmp(a.m, b.m, 64) == 0; }

float len3(const float *r) { return std::sqrt(r[0] * r[0] + r[1] * r[1] + r[2] * r[2]); }

// t of the way from one affine matrix to another (rows 0-2 the axes, row 3 the position): the axes are mixed and given the mixed
// length (no shrinking where they turn), the position mixed.
Mat between(const Mat &a, const Mat &b, float t) {
    Mat r;
    for (int i = 0; i < 16; ++i) r.m[i] = a.m[i] + t * (b.m[i] - a.m[i]);
    for (int row = 0; row < 3; ++row) {
        float *v = r.m + row * 4;
        const float la = len3(a.m + row * 4), lb = len3(b.m + row * 4);
        const float want = la + t * (lb - la);
        const float have = len3(v);
        if (have > 1e-6f && want > 0.0f) {
            const float k = want / have;
            v[0] *= k;
            v[1] *= k;
            v[2] *= k;
        }
    }
    return r;
}

bool finite(const Mat &m) {
    for (float f : m.m)
        if (!std::isfinite(f)) return false;
    return true;
}

void report() {
    if (!g.log) return;
    const std::uint64_t f = frame_count();
    if (f < g.last_report + 120) return;
    g.last_report = f;
    std::fprintf(stderr, "[interp] frame %llu: %s, passes logic %llu hold %llu (left out %llu), views %llu, node matrices recomputed %llu, blended %llu, "
                 "unchanged %llu, jumped %llu, not affine %llu, overwritten before restoring %llu\n", static_cast<unsigned long long>(f), g.active ? "active" : "idle",
                 static_cast<unsigned long long>(g.logic_passes), static_cast<unsigned long long>(g.hold_passes), static_cast<unsigned long long>(g.holds_dropped),
                 static_cast<unsigned long long>(g.views), static_cast<unsigned long long>(g.recomputed),
                 static_cast<unsigned long long>(g.blended), static_cast<unsigned long long>(g.still),
                 static_cast<unsigned long long>(g.jumped), static_cast<unsigned long long>(g.not_affine),
                 static_cast<unsigned long long>(g.overwritten));
}

// The exact matrices back, where the halfway one is still there (the game may have reused the memory since).
void restore_exact() {
    for (auto it = g.exact.rbegin(); it != g.exact.rend(); ++it) {
        if (same(read_mat(it->at), it->blended)) write_mat(it->at, it->exact);
        else ++g.overwritten;
    }
    g.exact.clear();
}

// three axes and a position (the bones keep 0 where the node matrices keep 1)
bool affine(const Mat &m) { return m.m[3] == 0.0f && m.m[7] == 0.0f && m.m[11] == 0.0f && (m.m[15] == 1.0f || m.m[15] == 0.0f); }

// A matrix the logic pass computes (0x18BAF0's result): node world matrices (a0 = node + 0x50) and skeleton bones (arrays of
// matrices the update fills); keep what was there before the first time in this pass, i.e. the step before.
void matrix_computed(const Cpu &c) {
    const std::uint32_t out = c.r[4].w[0];
    if (out < 0x00100000u || out >= kStackArea || (out & 15u)) return;
    // a node's world matrix, or a skeleton's bone (0x11DE7C: bone = local x parent bone, into the model's bone array)
    if (out != c.r[5].w[0] + 0x40u && c.r[31].w[0] != kBoneSite) return;
    if (g.index.count(out)) return;
    g.index.emplace(out, g.before.size());
    g.before.emplace_back(out, read_mat(out));
    ++g.recomputed;
}

// The picture of this pass: t of the way from `was` (the step before) to what is at `at` now (the step).
void blend_in_place(std::uint32_t at, const Mat &was) {
    const Mat now = read_mat(at);
    if (g.t >= 1.0f) return;  // the step itself
    if (same(now, was)) {
        ++g.still;
        return;
    }
    if (!affine(now) || !affine(was)) {
        static int shown = 0;
        if (g.log && shown++ < 12)
            std::fprintf(stderr, "[interp] not affine at %08X: %g %g %g %g / %g %g %g %g / %g %g %g %g / %g %g %g %g\n", at, now.m[0], now.m[1],
                         now.m[2], now.m[3], now.m[4], now.m[5], now.m[6], now.m[7], now.m[8], now.m[9], now.m[10], now.m[11], now.m[12],
                         now.m[13], now.m[14], now.m[15]);
        ++g.not_affine;
        return;
    }
    const float dx = now.m[12] - was.m[12], dy = now.m[13] - was.m[13], dz = now.m[14] - was.m[14];
    if (dx * dx + dy * dy + dz * dz > g.threshold * g.threshold) {
        ++g.jumped;
        return;
    }
    const Mat h = between(was, now, g.t);
    if (!finite(h)) return;
    g.exact.push_back({at, now, h});
    g.blended_at.insert(at);
    write_mat(at, h);
    ++g.blended;
}

void scene_updated() {
    ++g.views;
    if (!g.blend) return;
    // the first view of a pass blends the matrices; a later view finds them blended already
    if (g.blended_this_pass) return;
    g.blended_this_pass = true;
    if (g.pass == Pass::Logic) {
        // the step's matrices, for this pass and its hold passes
        g.step.clear();
        for (auto &[at, was] : g.before) {
            // the step before's exact value, when it was recomputed then too (the value found at the multiply may already be new)
            if (const auto it = g.last_exact.find(at); it != g.last_exact.end() && it->second.step + 1 == g.logic_passes) was = it->second.m;
            const Mat now = read_mat(at);
            g.step.push_back({at, was, now});
            g.last_exact[at] = {now, g.logic_passes};
        }
        if (g.last_exact.size() > 4 * g.before.size() + 4096)  // matrices of scenes left behind
            for (auto it = g.last_exact.begin(); it != g.last_exact.end();) it = it->second.step + 1 < g.logic_passes ? g.last_exact.erase(it) : std::next(it);
        for (const auto &[at, was] : g.before)
            if (!g.blended_at.count(at)) blend_in_place(at, was);
        return;
    }
    // a hold pass: where the matrix is still the step's (nothing changed it since), the picture of this pass
    for (const State::Step &st : g.step)
        if (!g.blended_at.count(st.at) && same(read_mat(st.at), st.now)) blend_in_place(st.at, st.was);
}

// After a pass: what the next one is. A step has `passes` refreshes, one picture each: the logic pass's, then the hold passes'.
// A refresh that found no picture ready (a pass was late) is one of the step's refreshes gone, so a hold pass is left out for it
// and the game keeps its speed. Returns true for a hold pass and sets its picture's t.
bool plan_next(bool logic_ended) {
    if (logic_ended) g.done = 0;
    ++g.done;
    const int slot = g.done + g.missed;  // the refreshes of this step used so far
    if (slot < g.passes) {
        g.t = static_cast<float>(slot + 1) / static_cast<float>(g.passes);
        return true;
    }
    if (slot > g.passes) g.holds_dropped += static_cast<std::uint64_t>(slot - g.passes);
    g.missed = 0;  // the next step starts
    g.t = 1.0f / static_cast<float>(g.passes);
    return false;
}

}  // namespace

void set_frame_interp_mode(int mode) {
    if (mode == 2) retry_fast_vblank();  // not thread-safe in theory, a bool the emulation thread reads: fine for a retry
    g_mode.store(std::clamp(mode, 0, 2));
    std::fprintf(stderr, "[interp] mode %d\n", std::clamp(mode, 0, 2));
}

int frame_interp_mode() {
    const int mode = g_mode.load();
    if (mode >= 0) return mode;
    const char *e = std::getenv("PS2_FRAME_INTERP");
    return e && *e ? std::clamp(std::atoi(e), 0, 2) : 0;
}

bool frame_hook(Cpu &c, std::uint32_t pc) {
    init();
    if (!g.enabled) return false;
    switch (pc) {
    case kAfterFrame: {
        report();
        restore_exact();
        g.audit_index.clear();
        if (g.audit && g.pass == Pass::Hold) audit_step();
        g.blended_this_pass = false;
        g.before.clear();
        g.index.clear();
        g.blended_at.clear();
        const bool was_active = g.active;
        const bool logic_ended = g.pass == Pass::Logic;
        const int mode = g_mode.load(std::memory_order_relaxed);
        g.active = mode > 0 && field_at_30();
        set_fast_vblank(g.active && mode == 2);
        if (!g.active) {
            g.pass = Pass::Logic;
            g.t = 0.5f;
            g.missed = 0;
            g.step.clear();
            if (was_active) {
                g.last_exact.clear();
                g.views_prev.clear();
                g.views_cur.clear();
                if (g.log) std::fprintf(stderr, "[interp] frame %llu: off (%s)\n", static_cast<unsigned long long>(frame_count()), mode ? "not the field at 30" : "turned off");
            }
            if (logic_ended) ++g.logic_passes;
            return false;
        }
        if (!was_active && g.log) std::fprintf(stderr, "[interp] frame %llu: on, %d pictures a step\n", static_cast<unsigned long long>(frame_count()), mode == 2 ? 4 : 2);
        if (!was_active) g.missed = 0;
        g.passes = fast_vblank() ? 4 : 2;  // 120 only while the doubled refresh is on (it can be given up, system.cpp)
        const bool hold = plan_next(logic_ended);
        static const bool trace = std::getenv("PS2_FRAME_INTERP_TRACE") != nullptr;
        if (trace)
            std::fprintf(stderr, "[interp-pass] frame %llu: %s pass ended, passes %d, missed %d, next %s t %.2f\n", static_cast<unsigned long long>(frame_count()),
                         logic_ended ? "logic" : "hold", g.done, g.missed, hold ? "hold" : "logic", g.t);
        if (logic_ended) ++g.logic_passes;
        if (!hold) {
            // the next pass is the next logic step: this step's view matrices become the step before
            g.views_prev = g.views_cur;
            g.pass = Pass::Logic;
            return false;
        }
        g.pass = Pass::Hold;
        ++g.hold_passes;
        c.r[31].sd[0] = static_cast<std::int32_t>(kAfterFrame);
        c.pc = kFrameFunction | kUnwind;
        return true;
    }
    case kFadesAt:
        if (g.active && g.pass == Pass::Hold) {
            c.pc = kAfterFades | kUnwind;
            return true;
        }
        return false;
    case kVblankInterval:
        if (g.active) {
            c.r[3].d[0] = 1;
            // a vblank start (a0 = 2) with a picture shown for a refresh already (r5 = refreshes since the last flip) and none
            // ready (gp-23377, set when the game has finished one): this refresh shows the old picture again
            if (c.r[4].w[0] == 2u && c.r[5].w[0] >= 1u && ld8(kGp - 23377u) == 0u) ++g.missed;
        }
        return false;
    case kSceneUpdated:
        if (g.active) scene_updated();
        return false;
    case kViewComputed:
        // the view's world-to-camera matrix (view + 0x20) was just made, the step's own: every pass of the step gets the one t of
        // the way from the step before's
        if (g.active && g.blend) {
            const std::uint32_t view = c.r[16].w[0];
            if (!in_ram(view)) return false;
            g.views_cur[view] = read_mat(view + 0x20u);
            if (const auto it = g.views_prev.find(view); it != g.views_prev.end()) blend_in_place(view + 0x20u, it->second);
        }
        return false;
    case kMultiply:
        if (g.log_multiply && g.multiply_logged < 4000) {
            ++g.multiply_logged;
            std::fprintf(stderr, "[interp-mul] frame %llu %s %s out %08X a %08X b %08X ra %08X\n", static_cast<unsigned long long>(frame_count()),
                         g.pass == Pass::Hold ? "hold" : "logic", g.blended_this_pass ? "draw" : "pre", c.r[4].w[0], c.r[5].w[0], c.r[6].w[0], c.r[31].w[0]);
        }
        // PS2_FRAME_INTERP_AUDIT: the matrices drawing multiplies by (draw stage), per call site and order, to find moving ones that
        // are not blended: on a logic pass a blended one lies between the step before's and the step's; a missed one is the step's
        if (g.audit && g.blended_this_pass) audit_draw(c);
        // the logic pass's recomputed nodes, before the in-between picture is made (the first pass after the field starts
        // running at 30 is a logic pass too: g.active only says whether a hold pass follows, so take them whenever)
        if (g.pass == Pass::Logic && !g.blended_this_pass && g.blend) matrix_computed(c);
        return false;
    default:
        break;
    }
    if (g.active && g.pass == Pass::Hold) {
        for (const Skip &s : kSkips)
            if (pc == s.function && c.r[31].w[0] == s.ra) {
                c.pc = s.ra;  // as if the function returned at once
                return true;
            }
    }
    return false;
}

}  // namespace ps2
