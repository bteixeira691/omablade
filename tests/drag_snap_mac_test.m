// Standalone headless unit test for macOS launcher drag snapping and alignment guides
// in libs/switchblade_host/mac/drag_snap_mac.h (#1662).
// Never orders a window onto the screen.
//
// Compile & run:
//   xcrun clang -std=c23 -fobjc-arc -O2 -Wall -Wextra -Werror -mmacosx-version-min=15.0 \
//     -Ilibs/switchblade_host/mac -Ilibs/ui/mac \
//     -framework Cocoa -framework Carbon \
//     tests/drag_snap_mac_test.m -o /tmp/sb_drag_snap_mac_test && /tmp/sb_drag_snap_mac_test
#import <Cocoa/Cocoa.h>
#import <objc/runtime.h>
#include <assert.h>
#include <math.h>
#include <stdatomic.h>
#include <stdio.h>

#include "drag_snap_mac.h"

_Atomic(SwitchbladeDesktop *) g_desktop = NULL;
_Atomic uint64_t g_active_host = 0;
_Atomic bool g_ax_perm_prompt_active = false;
_Atomic uint64_t g_ax_perm_prompt_gen = 0;

static int g_knobs_sync_calls = 0;
static NSRect g_knobs_last_rect;
static int g_cancel_summon_calls = 0;

void *blood_mac_nswindow(uint64_t host) { (void)host; return NULL; }
uint64_t blood_ui_post_event(uint64_t host, uint64_t kind, uint64_t mods, int64_t a, int64_t b) {
    (void)host; (void)kind; (void)mods; (void)a; (void)b; return 0;
}
void gui2_knobs_set_visible(void *handle, bool visible, NSRect rect) {
    (void)handle; (void)visible;
    g_knobs_sync_calls++;
    g_knobs_last_rect = rect;
}
void desktop_cancel_summon_motion(NSWindow *win, bool reset_alpha) {
    (void)win; (void)reset_alpha;
    g_cancel_summon_calls++;
    SwitchbladeDesktop *d = desktop_current();
    if (d && !atomic_load(&d->visible)) sb_drag_snap_cancel();
}

@interface FakeLauncherWindow : NSObject
@property (nonatomic, assign) NSRect frame;
@property (nonatomic, assign) NSWindowLevel level;
@property (nonatomic, assign) NSInteger windowNumber;
@property (nonatomic, assign, getter=isVisible) BOOL visible;
@property (nonatomic, strong) id screen;
@property (nonatomic, assign) int setOriginCalls;
@property (nonatomic, assign) int invalidateShadowCalls;
@end

@implementation FakeLauncherWindow
- (void)setFrameOrigin:(NSPoint)pt {
    NSRect f = self.frame;
    f.origin = pt;
    self.frame = f;
    self.setOriginCalls++;
}
- (void)invalidateShadow {
    self.invalidateShadowCalls++;
}
@end

@interface FakeSnapEvent : NSObject
@property (nonatomic, assign) NSEventType type;
@property (nonatomic, assign) unsigned short keyCode;
@end
@implementation FakeSnapEvent
@end

static int g_order_front_calls = 0;
static int g_order_below_calls = 0;
static NSInteger g_order_below_rel = 0;
static int g_order_out_calls = 0;

@interface SBDragSnapGuidePanel (TestHooks)
- (void)sb_test_orderFrontRegardless;
- (void)sb_test_orderWindow:(NSWindowOrderingMode)place relativeTo:(NSInteger)otherWin;
- (void)sb_test_orderOut:(id)sender;
@end

@implementation SBDragSnapGuidePanel (TestHooks)
- (void)sb_test_orderFrontRegardless {
    g_order_front_calls++;
}
- (void)sb_test_orderWindow:(NSWindowOrderingMode)place relativeTo:(NSInteger)otherWin {
    assert(place == NSWindowBelow);
    g_order_below_calls++;
    g_order_below_rel = otherWin;
}
- (void)sb_test_orderOut:(id)sender {
    (void)sender;
    g_order_out_calls++;
}
@end

static void swizzle(Class cls, SEL orig, SEL repl) {
    Method m1 = class_getInstanceMethod(cls, orig);
    Method m2 = class_getInstanceMethod(cls, repl);
    assert(m1 && m2);
    method_exchangeImplementations(m1, m2);
}

static void reset_order_counters(void) {
    g_order_front_calls = 0;
    g_order_below_calls = 0;
    g_order_below_rel = 0;
    g_order_out_calls = 0;
}

static void test_click_deadzone(void) {
    NSRect vf = NSMakeRect(0, 0, 1440, 900);
    // Start already centered horizontally so a plain click must not flash the guide.
    NSRect start = NSMakeRect(345, 668, 750, 56);
    SBDragSnapState st = sb_drag_snap_begin(start, NSMakePoint(500, 690));

    SBDragSnapResult r = sb_drag_snap_step(&st, NSMakePoint(500, 690), start.size, vf);
    assert(!r.moved && !r.show_x && !r.show_y);
    assert(NSEqualPoints(r.origin, start.origin));

    r = sb_drag_snap_step(&st, NSMakePoint(501.0, 691.0), start.size, vf); // hypot = 1.41 < 2
    assert(!r.moved && !r.show_x && !r.show_y);

    r = sb_drag_snap_step(&st, NSMakePoint(500.0, 688.0), start.size, vf); // dy = -2.0
    assert(r.moved && r.show_x && !r.show_y);
    assert(r.origin.x == 345.0 && r.origin.y == 666.0);
    assert(r.guide_x == 720.0);
}

static void test_horizontal_center_and_rounding(void) {
    NSRect vf = NSMakeRect(0, 0, 1440, 900); // midX = 720, centered 750 -> x = 345
    NSRect start = NSMakeRect(200, 700, 750, 56);
    SBDragSnapState st = sb_drag_snap_begin(start, NSMakePoint(300, 720));

    // Approach from left: unsnapped x = 336 (mid 711, dist 9 > 8) -> no snap.
    SBDragSnapResult r = sb_drag_snap_step(&st, NSMakePoint(436, 720), start.size, vf);
    assert(r.moved && !r.show_x && r.origin.x == 336.0);

    // Move 1 pt right: unsnapped x = 337 (mid 712, dist 8 <= 8) -> snaps to 345.
    r = sb_drag_snap_step(&st, NSMakePoint(437, 720), start.size, vf);
    assert(r.show_x && r.origin.x == 345.0 && r.guide_x == 720.0);

    // Approach from right on a fresh drag with odd usable width (1441 -> midX = 720.5).
    NSRect odd_vf = NSMakeRect(0, 0, 1441, 900);
    SBDragSnapState st2 = sb_drag_snap_begin(NSMakeRect(500, 700, 750, 56), NSMakePoint(600, 720));
    r = sb_drag_snap_step(&st2, NSMakePoint(450, 720), start.size, odd_vf); // x = 350, mid = 725, dist 4.5
    assert(r.show_x);
    assert(r.origin.x == round(720.5 - 375.0)); // 346, integer point
    assert(r.origin.x == floor(r.origin.x));
    assert(fabs(r.guide_x - 720.5) < 1e-6);

    // Fractional unsnapped mouse deltas still round to integer points.
    r = sb_drag_snap_step(&st2, NSMakePoint(550.6, 710.3), start.size, odd_vf);
    assert(!r.show_x && r.origin.x == 451.0 && r.origin.y == 690.0);
}

static void test_vertical_third_and_half(void) {
    // 1440x900: 1/3 from top = 900 - 300 = 600; 1/2 = 450.
    NSRect vf = NSMakeRect(0, 0, 1440, 900);
    NSSize compact = NSMakeSize(750, 56); // half-height = 28
    SBDragSnapState st = sb_drag_snap_begin(NSMakeRect(100, 700, 750, 56), NSMakePoint(200, 728));

    // Move compact bar center to 606 (dist 6 from 600) -> snaps to 1/3 (origin.y = 572).
    SBDragSnapResult r = sb_drag_snap_step(&st, NSMakePoint(200, 606), compact, vf);
    assert(r.show_y && r.y_kind == SBDragSnapYThird);
    assert(r.origin.y == 572.0 && r.guide_y == 600.0);
    assert(r.origin.y + compact.height * 0.5 == 600.0);

    // Move compact bar center to 520 (between 1/3 and 1/2) -> unsnapped.
    r = sb_drag_snap_step(&st, NSMakePoint(200, 520), compact, vf);
    assert(!r.show_y && r.y_kind == SBDragSnapYNone && r.origin.y == 492.0);

    // Move compact bar center to 444 (dist 6 from 450) -> snaps to 1/2 (origin.y = 422).
    r = sb_drag_snap_step(&st, NSMakePoint(200, 444), compact, vf);
    assert(r.show_y && r.y_kind == SBDragSnapYHalf);
    assert(r.origin.y == 422.0 && r.guide_y == 450.0);

    // Fractional 1/3 on 1280x800: 800 - 800/3 = 533.333... -> guide_y = 533, origin.y = 505.
    NSRect vf2 = NSMakeRect(0, 0, 1280, 800);
    SBDragSnapState st2 = sb_drag_snap_begin(NSMakeRect(100, 650, 750, 56), NSMakePoint(200, 678));
    r = sb_drag_snap_step(&st2, NSMakePoint(200, 535), compact, vf2);
    assert(r.show_y && r.y_kind == SBDragSnapYThird);
    assert(r.guide_y == 533.0 && r.origin.y == 505.0);

    // Short display (height 600): 1/3 from top is 400. An expanded 460 pt panel centered at 400
    // would have top = 630 > 600 (under the menu bar), so 1/3 is skipped while 1/2 (300) works.
    NSRect short_vf = NSMakeRect(0, 0, 1280, 600);
    NSSize full = NSMakeSize(750, 460);
    SBDragSnapState st3 = sb_drag_snap_begin(NSMakeRect(100, 100, 750, 460), NSMakePoint(200, 330));
    r = sb_drag_snap_step(&st3, NSMakePoint(200, 400), full, short_vf);
    assert(!r.show_y && r.origin.y == 170.0);
    r = sb_drag_snap_step(&st3, NSMakePoint(200, 302), full, short_vf);
    assert(r.show_y && r.y_kind == SBDragSnapYHalf && r.origin.y == 70.0);

    // Compact bar on the same short display still snaps to 1/3 (top = 428 <= 600).
    SBDragSnapState st4 = sb_drag_snap_begin(NSMakeRect(100, 500, 750, 56), NSMakePoint(200, 528));
    r = sb_drag_snap_step(&st4, NSMakePoint(200, 400), compact, short_vf);
    assert(r.show_y && r.y_kind == SBDragSnapYThird && r.origin.y == 372.0);
}

static void test_independent_axes(void) {
    NSRect vf = NSMakeRect(0, 0, 1440, 900);
    NSSize compact = NSMakeSize(750, 56);
    SBDragSnapState st = sb_drag_snap_begin(NSMakeRect(100, 700, 750, 56), NSMakePoint(475, 728));

    // Snap X only while keeping a custom Y (center 710, away from 600 and 450).
    SBDragSnapResult r = sb_drag_snap_step(&st, NSMakePoint(716, 710), compact, vf);
    assert(r.show_x && !r.show_y);
    assert(r.origin.x == 345.0 && r.origin.y == 682.0);

    // Slide straight down to 1/3 while staying snapped on X -> both guides active.
    r = sb_drag_snap_step(&st, NSMakePoint(716, 597), compact, vf);
    assert(r.show_x && r.show_y && r.y_kind == SBDragSnapYThird);
    assert(r.origin.x == 345.0 && r.origin.y == 572.0);

    // Pull X past release threshold while holding Y -> X releases, Y stays snapped.
    r = sb_drag_snap_step(&st, NSMakePoint(760, 597), compact, vf);
    assert(!r.show_x && r.show_y && r.y_kind == SBDragSnapYThird);
    assert(r.origin.x == 385.0 && r.origin.y == 572.0);
}

static void test_hysteresis_no_trapping(void) {
    NSRect vf = NSMakeRect(0, 0, 1440, 900); // midX = 720, centered x = 345
    NSSize compact = NSMakeSize(750, 56);
    // Start at center 690 (30 pt left of 720) and step 1 pt at a time to 750.
    SBDragSnapState st = sb_drag_snap_begin(NSMakeRect(315, 700, 750, 56), NSMakePoint(690, 728));

    for (int cx = 692; cx <= 750; cx++) {
        SBDragSnapResult r = sb_drag_snap_step(&st, NSMakePoint(cx, 728), compact, vf);
        if (cx < 712) {
            assert(!r.show_x && r.origin.x == (CGFloat)(cx - 375));
        } else if (cx <= 732) {
            // Entered at 712 (dist 8), stays latched through 732 (dist 12).
            assert(r.show_x && r.origin.x == 345.0);
        } else {
            // Released cleanly at 733 (dist 13 > 12), never trapped at 345.
            assert(!r.show_x && r.origin.x == (CGFloat)(cx - 375));
        }
    }

    // Reverse back from 750: must NOT re-enter at 730 (dist 10), only at 728 (dist 8).
    SBDragSnapResult r = sb_drag_snap_step(&st, NSMakePoint(730, 728), compact, vf);
    assert(!r.show_x && r.origin.x == 355.0);
    r = sb_drag_snap_step(&st, NSMakePoint(728, 728), compact, vf);
    assert(r.show_x && r.origin.x == 345.0);
    // Now stays latched moving left through 708 (dist 12), releases at 707 (dist 13).
    r = sb_drag_snap_step(&st, NSMakePoint(708, 728), compact, vf);
    assert(r.show_x && r.origin.x == 345.0);
    r = sb_drag_snap_step(&st, NSMakePoint(707, 728), compact, vf);
    assert(!r.show_x && r.origin.x == 332.0);
}

static void test_compact_expand_and_reset(void) {
    NSRect vf = NSMakeRect(0, 0, 1440, 900);
    NSSize compact = NSMakeSize(750, 56);
    NSSize full = NSMakeSize(750, 460);
    NSRect automatic = NSZeroRect;

    // Initial default compact placement: top = 724, x = 345.
    NSRect initial = panel_placement(vf, compact, 1.0, NSZeroRect, &automatic);
    assert(NSEqualRects(initial, NSMakeRect(345, 668, 750, 56)));

    // Drag compact bar to horizontal center + 1/3 down (center 600 -> y = 572, top = 628).
    SBDragSnapState st = sb_drag_snap_begin(initial, NSMakePoint(720, 696));
    SBDragSnapResult r = sb_drag_snap_step(&st, NSMakePoint(723, 602), compact, vf);
    assert(r.show_x && r.show_y && r.y_kind == SBDragSnapYThird);
    NSRect placed = NSMakeRect(r.origin.x, r.origin.y, compact.width, compact.height);
    assert(NSEqualRects(placed, NSMakeRect(345, 572, 750, 56)));
    CGFloat placed_top = NSMaxY(placed); // 628

    // Expanding in place (as switchblade_mac_set_panel_height does) preserves the top edge.
    NSRect expanded_live = NSMakeRect(placed.origin.x, placed_top - full.height, full.width, full.height);
    assert(NSMaxY(expanded_live) == placed_top && expanded_live.origin.x == 345.0);

    // Re-summoning via panel_placement preserves the snapped center X and custom top edge.
    NSRect expanded_summon = panel_placement(vf, full, 1.0, placed, &automatic);
    assert(NSEqualRects(expanded_summon, NSMakeRect(345, 168, 750, 460)));
    assert(NSMaxY(expanded_summon) == placed_top);

    // Same for halfway down (center 450 -> y = 422, top = 478 >= 460).
    r = sb_drag_snap_step(&st, NSMakePoint(720, 450), compact, vf);
    NSRect half_placed = NSMakeRect(r.origin.x, r.origin.y, compact.width, compact.height);
    assert(NSEqualRects(half_placed, NSMakeRect(345, 422, 750, 56)));
    NSRect half_expanded = panel_placement(vf, full, 1.0, half_placed, &automatic);
    assert(NSMaxY(half_expanded) == NSMaxY(half_placed));

    // Reset Switchblade Window Position (#496) returns to the default anchor.
    panel_placement_reset(&automatic);
    NSRect reset = panel_placement(vf, compact, 1.0, half_placed, &automatic);
    assert(NSEqualRects(reset, initial));

    // Mid-drag height change keeps the unsnapped top edge pinned to the pointer.
    SBDragSnapState st2 = sb_drag_snap_begin(NSMakeRect(100, 600, 750, 56), NSMakePoint(200, 628));
    NSRect u = sb_drag_snap_unsnapped_rect(&st2, NSMakePoint(210, 618), full);
    assert(u.origin.x == 110.0 && NSMaxY(u) == 646.0 && u.origin.y == 186.0);
}

static void test_multi_display_and_offsets(void) {
    // Primary: 1440x900 with 60 pt bottom Dock and 25 pt menu bar -> visible (0, 60, 1440, 815).
    // Secondary (left): 1920x1080 at (-1920, -180) with 70 pt left Dock and 24 pt menu bar
    //   -> visible (-1850, -180, 1850, 1056).
    NSRect frames[2] = {
        NSMakeRect(0, 0, 1440, 900),
        NSMakeRect(-1920, -180, 1920, 1080),
    };
    NSRect vf_main = NSMakeRect(0, 60, 1440, 815);
    NSRect vf_left = NSMakeRect(-1850, -180, 1850, 1056);

    // Screen selection prefers unsnapped panel center.
    assert(sb_drag_snap_pick_screen(frames, 2, NSMakeRect(100, 400, 750, 56), NSMakePoint(-10, 420)) == 0);
    assert(sb_drag_snap_pick_screen(frames, 2, NSMakeRect(-1000, 400, 750, 56), NSMakePoint(10, 420)) == 1);
    // Center in the gap below primary (y = -100, x = 200) falls back to mouse, including top row.
    assert(sb_drag_snap_pick_screen(frames, 2, NSMakeRect(-100, -120, 750, 56), NSMakePoint(200, 900)) == 0);
    assert(sb_drag_snap_pick_screen(frames, 2, NSMakeRect(-100, -120, 750, 56), NSMakePoint(-50, -100)) == 1);
    // Neither matches -> NSNotFound.
    assert(sb_drag_snap_pick_screen(frames, 2, NSMakeRect(3000, 3000, 750, 56), NSMakePoint(3000, 3000)) == NSNotFound);

    // Snap on secondary display respects negative origin, left Dock, and menu bar.
    // midX = -1850 + 925 = -925; 1/3 from top = 876 - 352 = 524; 1/2 = -180 + 528 = 348.
    NSSize compact = NSMakeSize(750, 56);
    SBDragSnapState st = sb_drag_snap_begin(NSMakeRect(-1400, 600, 750, 56), NSMakePoint(-1025, 628));
    SBDragSnapResult r = sb_drag_snap_step(&st, NSMakePoint(-922, 520), compact, vf_left);
    assert(r.show_x && r.guide_x == -925.0 && r.origin.x == -1300.0);
    assert(r.show_y && r.y_kind == SBDragSnapYThird && r.guide_y == 524.0 && r.origin.y == 496.0);

    // Crossing from vf_left (where X was latched) to vf_main at dist 10 (between 8 and 12)
    // must reset the hysteresis latch and NOT snap using the old display's release band.
    r = sb_drag_snap_step(&st, NSMakePoint(730, 700), compact, vf_main);
    assert(!r.show_x && r.origin.x == 355.0);
}

static void test_overlay_lifecycle_and_headless(void) {
    reset_order_counters();
    g_knobs_sync_calls = 0;

    SwitchbladeDesktop d = { 0 };
    d.host = 7;
    d.headless = false;
    atomic_init(&d.visible, true);
    int dummy_knobs = 1;
    d.knobs_ctrl = &dummy_knobs;
    d.knobs_want_open = true;
    atomic_store(&g_desktop, &d);

    FakeLauncherWindow *win = [[FakeLauncherWindow alloc] init];
    win.frame = NSMakeRect(200, 700, 750, 56);
    win.level = NSStatusWindowLevel;
    win.windowNumber = 42;
    win.visible = YES;

    NSRect vf1 = NSMakeRect(0, 60, 1440, 815);
    NSRect vf2 = NSMakeRect(1440, 0, 1920, 1056);

    __weak SBDragSnapGuidePanel *weak_panel = nil;
    __weak SBDragSnapGuideView *weak_view = nil;

    @autoreleasepool {
        SBDragSnapState st = sb_drag_snap_begin(win.frame, NSMakePoint(575, 728));

        // Unsnapped move: window moves, knobs sync, NO guide panel allocated.
        SBDragSnapResult r = sb_drag_snap_apply_step(&d, (NSWindow *)win, &st, NSMakePoint(600, 728), vf1);
        assert(r.moved && !r.show_x && !r.show_y);
        assert(win.frame.origin.x == 225.0);
        assert(g_knobs_sync_calls == 1 && g_knobs_last_rect.origin.x == 225.0);
        assert(g_snap_guide_panel == nil && g_order_front_calls == 0);

        // Snap X: guide panel lazily created with exact window properties, strictly below panel.
        r = sb_drag_snap_apply_step(&d, (NSWindow *)win, &st, NSMakePoint(718, 728), vf1);
        assert(r.show_x && win.frame.origin.x == 345.0);
        assert(g_snap_guide_panel != nil && g_snap_guide_view != nil);
        weak_panel = g_snap_guide_panel;
        weak_view = g_snap_guide_view;

        assert(NSEqualRects(g_snap_guide_panel.frame, vf1));
        assert(g_snap_guide_panel.level == NSStatusWindowLevel - 1);
        assert(g_snap_guide_panel.ignoresMouseEvents == YES);
        assert(g_snap_guide_panel.hasShadow == NO);
        assert(g_snap_guide_panel.isOpaque == NO);
        assert(g_snap_guide_panel.sharingType == NSWindowSharingNone);
        assert(g_snap_guide_panel.canBecomeKeyWindow == NO);
        assert(g_snap_guide_panel.canBecomeMainWindow == NO);
        assert((g_snap_guide_panel.styleMask & NSWindowStyleMaskNonactivatingPanel) != 0);
        assert((g_snap_guide_panel.collectionBehavior & NSWindowCollectionBehaviorTransient) != 0);
        assert((g_snap_guide_panel.collectionBehavior & NSWindowCollectionBehaviorIgnoresCycle) != 0);
        assert((g_snap_guide_panel.collectionBehavior & NSWindowCollectionBehaviorStationary) == 0);
        assert(g_snap_guide_view.showX == YES && g_snap_guide_view.showY == NO);
        assert(fabs(g_snap_guide_view.localX - 720.0) < 0.01);
        assert(g_order_front_calls == 1);

        // Move away from guide: ordered out immediately.
        r = sb_drag_snap_apply_step(&d, (NSWindow *)win, &st, NSMakePoint(800, 728), vf1);
        assert(!r.show_x && g_order_out_calls == 1 && !g_snap_guide_ordered_in);

        // Cross to second display and snap to its center (1440 + 960 = 2400): frame updates.
        r = sb_drag_snap_apply_step(&d, (NSWindow *)win, &st, NSMakePoint(2400, 528), vf2);
        assert(r.show_x && r.show_y && r.y_kind == SBDragSnapYHalf);
        assert(NSEqualRects(g_snap_guide_panel.frame, vf2));
        assert(fabs(g_snap_guide_view.localX - 960.0) < 0.01);
        assert(fabs(g_snap_guide_view.localY - 528.0) < 0.01);
        assert(g_order_front_calls == 2);

        // Normal-level panel orders directly below via windowNumber.
        win.level = NSNormalWindowLevel;
        sb_drag_snap_guide_update((NSWindow *)win, vf2, &r, false);
        assert(g_snap_guide_panel.level == NSNormalWindowLevel);
        assert(g_order_below_calls == 1 && g_order_below_rel == 42);

        // Panel hide path (visible -> false, then desktop_cancel_summon_motion) releases overlay.
        atomic_store(&d.visible, false);
        desktop_cancel_summon_motion((NSWindow *)win, false);
        assert(g_snap_guide_panel == nil && g_snap_guide_view == nil);
        assert(!g_snap_guide_ordered_in && g_order_out_calls == 2);
    }
    assert(weak_panel == nil && weak_view == nil);

    // Headless mode is a strict no-op: no window move, no guide panel.
    reset_order_counters();
    d.headless = true;
    atomic_store(&d.visible, true);
    win.frame = NSMakeRect(200, 700, 750, 56);
    win.setOriginCalls = 0;
    SBDragSnapState st_h = sb_drag_snap_begin(win.frame, NSMakePoint(575, 728));
    SBDragSnapResult rh = sb_drag_snap_apply_step(&d, (NSWindow *)win, &st_h, NSMakePoint(720, 728), vf1);
    assert(!rh.moved && win.setOriginCalls == 0 && g_snap_guide_panel == nil);
    SBDragSnapResult fake_snap = { .moved = true, .show_x = true, .guide_x = 720.0 };
    sb_drag_snap_guide_update((NSWindow *)win, vf1, &fake_snap, true);
    assert(g_snap_guide_panel == nil && g_order_front_calls == 0);

    // sb_drag_snap_run rejects headless, hidden, nil, and non-drag events cleanly.
    FakeSnapEvent *ev = [[FakeSnapEvent alloc] init];
    ev.type = NSEventTypeLeftMouseDown;
    assert(!sb_drag_snap_run(&d, (NSWindow *)win, (NSEvent *)ev));
    d.headless = false;
    atomic_store(&d.visible, false);
    assert(!sb_drag_snap_run(&d, (NSWindow *)win, (NSEvent *)ev));
    atomic_store(&d.visible, true);
    win.visible = NO;
    assert(!sb_drag_snap_run(&d, (NSWindow *)win, (NSEvent *)ev));
    win.visible = YES;
    ev.type = NSEventTypeLeftMouseUp;
    assert(!sb_drag_snap_run(&d, (NSWindow *)win, (NSEvent *)ev));
    assert(!sb_drag_snap_run(&d, (NSWindow *)win, nil));
    assert(g_snap_guide_panel == nil);

    atomic_store(&g_desktop, NULL);
}

static void test_guide_view_draws_hairlines(void) {
    @autoreleasepool {
        SBDragSnapGuideView *v = [[SBDragSnapGuideView alloc] initWithFrame:NSMakeRect(0, 0, 100, 80)];
        v.showX = YES;
        v.showY = YES;
        v.localX = 50.0;
        v.localY = 40.0;

        NSBitmapImageRep *rep = [[NSBitmapImageRep alloc]
            initWithBitmapDataPlanes:NULL
                          pixelsWide:200
                          pixelsHigh:160
                       bitsPerSample:8
                     samplesPerPixel:4
                            hasAlpha:YES
                            isPlanar:NO
                      colorSpaceName:NSCalibratedRGBColorSpace
                         bytesPerRow:0
                        bitsPerPixel:0];
        assert(rep != nil);
        rep.size = NSMakeSize(100, 80);

        NSGraphicsContext *ctx = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext:ctx];
        [v drawRect:v.bounds];
        [NSGraphicsContext restoreGraphicsState];

        // Corner stays fully transparent; vertical and horizontal lines have visible alpha.
        assert([rep colorAtX:10 y:10].alphaComponent == 0.0);
        assert([rep colorAtX:100 y:20].alphaComponent > 0.4);
        assert([rep colorAtX:20 y:80].alphaComponent > 0.4);
        // Crossing is bright (core painted after halo, not notched dark).
        NSColor *cross = [rep colorAtX:100 y:80];
        assert(cross.alphaComponent > 0.4 && cross.redComponent > 0.6);
    }
}

int main(void) {
    @autoreleasepool {
        (void)[NSApplication sharedApplication];
        swizzle([SBDragSnapGuidePanel class], @selector(orderFrontRegardless),
                @selector(sb_test_orderFrontRegardless));
        swizzle([SBDragSnapGuidePanel class], @selector(orderWindow:relativeTo:),
                @selector(sb_test_orderWindow:relativeTo:));
        swizzle([SBDragSnapGuidePanel class], @selector(orderOut:),
                @selector(sb_test_orderOut:));

        test_click_deadzone();
        test_horizontal_center_and_rounding();
        test_vertical_third_and_half();
        test_independent_axes();
        test_hysteresis_no_trapping();
        test_compact_expand_and_reset();
        test_multi_display_and_offsets();
        test_overlay_lifecycle_and_headless();
        test_guide_view_draws_hairlines();
        printf("drag_snap_mac_test: all checks passed\n");
    }
    return 0;
}
