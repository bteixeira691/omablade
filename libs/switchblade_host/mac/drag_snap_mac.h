// Launcher panel drag alignment guides and gentle axis-independent snapping (macOS).
// Included only by desktop_chrome_mac.m (and its standalone unit test) because it defines
// the lightweight SBDragSnapGuidePanel and SBDragSnapGuideView classes.
#pragma once
#import <Cocoa/Cocoa.h>
#import <Carbon/Carbon.h>
#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include "desktop_internal.h"
#include "panel_placement.h"

#define SB_DRAG_SNAP_START_PT     2.0
#define SB_DRAG_SNAP_ENTER_PT     8.0
#define SB_DRAG_SNAP_RELEASE_PT   12.0
#define SB_DRAG_SNAP_WAKE_SUBTYPE 0x5342

typedef enum {
    SBDragSnapYNone = 0,
    SBDragSnapYThird = 1,
    SBDragSnapYHalf = 2,
} SBDragSnapYKind;

typedef struct {
    NSPoint         start_mouse;
    NSRect          start_frame;
    bool            moved;
    bool            snapped_x;
    SBDragSnapYKind snapped_y;
    NSRect          last_visible_frame;
} SBDragSnapState;

typedef struct {
    NSPoint         unsnapped_origin;
    NSPoint         origin;
    bool            moved;
    bool            show_x;
    bool            show_y;
    SBDragSnapYKind y_kind;
    CGFloat         guide_x;
    CGFloat         guide_y;
} SBDragSnapResult;

static inline SBDragSnapState sb_drag_snap_begin(NSRect start_frame, NSPoint start_mouse) {
    SBDragSnapState st = {
        .start_mouse = start_mouse,
        .start_frame = start_frame,
        .moved = false,
        .snapped_x = false,
        .snapped_y = SBDragSnapYNone,
        .last_visible_frame = NSZeroRect,
    };
    return st;
}

// Track the unsnapped rect from the drag start delta (never from the already-snapped
// window frame) so dragging past a guide always releases cleanly. Anchor the top edge
// so a mid-drag height change keeps the search bar pinned under the pointer.
static inline NSRect sb_drag_snap_unsnapped_rect(
    const SBDragSnapState *st, NSPoint mouse, NSSize panel_size
) {
    CGFloat dx = mouse.x - st->start_mouse.x;
    CGFloat dy = mouse.y - st->start_mouse.y;
    CGFloat x = st->start_frame.origin.x + dx;
    CGFloat top = NSMaxY(st->start_frame) + dy;
    return NSMakeRect(x, top - panel_size.height, panel_size.width, panel_size.height);
}

static inline CGFloat sb_drag_snap_y_target(SBDragSnapYKind kind, NSRect visible_frame) {
    if (kind == SBDragSnapYThird) {
        return NSMaxY(visible_frame) - NSHeight(visible_frame) / 3.0;
    }
    return NSMidY(visible_frame);
}

// Never snap a tall panel so high that its top drag bar slides behind the menu bar.
static inline bool sb_drag_snap_y_fits(CGFloat target_y, CGFloat panel_h, NSRect visible_frame) {
    CGFloat origin_y = round(target_y - panel_h * 0.5);
    return (origin_y + panel_h) <= NSMaxY(visible_frame);
}

static inline SBDragSnapResult sb_drag_snap_step(
    SBDragSnapState *st, NSPoint mouse, NSSize panel_size, NSRect visible_frame
) {
    CGFloat dx = mouse.x - st->start_mouse.x;
    CGFloat dy = mouse.y - st->start_mouse.y;
    NSRect unsnapped = sb_drag_snap_unsnapped_rect(st, mouse, panel_size);
    SBDragSnapResult out = {
        .unsnapped_origin = unsnapped.origin,
        .origin = st->start_frame.origin,
        .moved = false,
        .show_x = false,
        .show_y = false,
        .y_kind = SBDragSnapYNone,
        .guide_x = 0.0,
        .guide_y = 0.0,
    };

    if (!st->moved) {
        if ((dx * dx + dy * dy) < (SB_DRAG_SNAP_START_PT * SB_DRAG_SNAP_START_PT)) {
            return out;
        }
        st->moved = true;
    }
    out.moved = true;

    if (NSIsEmptyRect(visible_frame) || panel_size.width <= 0.0 || panel_size.height <= 0.0) {
        st->snapped_x = false;
        st->snapped_y = SBDragSnapYNone;
        st->last_visible_frame = NSZeroRect;
        out.origin = NSMakePoint(round(unsnapped.origin.x), round(unsnapped.origin.y));
        return out;
    }

    if (!NSEqualRects(st->last_visible_frame, visible_frame)) {
        st->snapped_x = false;
        st->snapped_y = SBDragSnapYNone;
        st->last_visible_frame = visible_frame;
    }

    // Horizontal axis: panel center snaps to usable display center.
    CGFloat target_x = NSMidX(visible_frame);
    CGFloat mid_x = unsnapped.origin.x + panel_size.width * 0.5;
    CGFloat thresh_x = st->snapped_x ? SB_DRAG_SNAP_RELEASE_PT : SB_DRAG_SNAP_ENTER_PT;
    if (fabs(mid_x - target_x) <= thresh_x) {
        st->snapped_x = true;
        out.origin.x = round(target_x - panel_size.width * 0.5);
        out.show_x = true;
        out.guide_x = target_x;
    } else {
        st->snapped_x = false;
        out.origin.x = round(unsnapped.origin.x);
    }

    // Vertical axis: visible panel center snaps to 1/3 from top or 1/2 of usable display.
    // The launcher window resizes directly to the compact bar height (56 pt), so panel_size
    // is the exact visible card with no transparent padding.
    CGFloat mid_y = unsnapped.origin.y + panel_size.height * 0.5;
    if (st->snapped_y != SBDragSnapYNone) {
        CGFloat latched = sb_drag_snap_y_target(st->snapped_y, visible_frame);
        if (!sb_drag_snap_y_fits(latched, panel_size.height, visible_frame) ||
            fabs(mid_y - latched) > SB_DRAG_SNAP_RELEASE_PT) {
            st->snapped_y = SBDragSnapYNone;
        }
    }
    if (st->snapped_y == SBDragSnapYNone) {
        const SBDragSnapYKind kinds[2] = { SBDragSnapYThird, SBDragSnapYHalf };
        CGFloat best_dist = SB_DRAG_SNAP_ENTER_PT + 1.0;
        SBDragSnapYKind best_kind = SBDragSnapYNone;
        for (int i = 0; i < 2; i++) {
            CGFloat ty = sb_drag_snap_y_target(kinds[i], visible_frame);
            if (!sb_drag_snap_y_fits(ty, panel_size.height, visible_frame)) continue;
            CGFloat dist = fabs(mid_y - ty);
            if (dist <= SB_DRAG_SNAP_ENTER_PT && dist < best_dist) {
                best_dist = dist;
                best_kind = kinds[i];
            }
        }
        st->snapped_y = best_kind;
    }
    if (st->snapped_y != SBDragSnapYNone) {
        CGFloat chosen = sb_drag_snap_y_target(st->snapped_y, visible_frame);
        out.origin.y = round(chosen - panel_size.height * 0.5);
        out.show_y = true;
        out.y_kind = st->snapped_y;
        out.guide_y = round(chosen);
    } else {
        out.origin.y = round(unsnapped.origin.y);
    }

    return out;
}

// Pick the display owning the unsnapped panel center (matching panel_placement.h),
// falling back to the display under the pointer when the center sits in a gap.
static inline NSInteger sb_drag_snap_pick_screen(
    const NSRect *screen_frames, NSUInteger count, NSRect unsnapped_frame, NSPoint mouse
) {
    if (!screen_frames || count == 0) return NSNotFound;
    NSPoint center = NSMakePoint(NSMidX(unsnapped_frame), NSMidY(unsnapped_frame));
    for (NSUInteger i = 0; i < count; i++) {
        if (NSPointInRect(center, screen_frames[i])) return (NSInteger)i;
    }
    for (NSUInteger i = 0; i < count; i++) {
        if (panel_screen_contains_mouse(mouse, screen_frames[i])) return (NSInteger)i;
    }
    return NSNotFound;
}

static inline NSScreen *sb_drag_snap_screen_for(
    NSWindow *win, NSRect unsnapped_frame, NSPoint mouse
) {
    NSArray<NSScreen *> *screens = [NSScreen screens];
    NSUInteger n = screens.count;
    if (n > 0) {
        NSRect stack_frames[16];
        NSRect *frames = (n <= 16) ? stack_frames : (NSRect *)malloc(n * sizeof(NSRect));
        if (frames) {
            for (NSUInteger i = 0; i < n; i++) frames[i] = screens[i].frame;
            NSInteger idx = sb_drag_snap_pick_screen(frames, n, unsnapped_frame, mouse);
            if (frames != stack_frames) free(frames);
            if (idx != NSNotFound && (NSUInteger)idx < n) return screens[(NSUInteger)idx];
        }
    }
    return (win && win.screen) ? win.screen : [NSScreen mainScreen];
}

@interface SBDragSnapGuidePanel : NSPanel
@end

@implementation SBDragSnapGuidePanel
- (BOOL)canBecomeKeyWindow { return NO; }
- (BOOL)canBecomeMainWindow { return NO; }
@end

@interface SBDragSnapGuideView : NSView
@property (nonatomic, assign) BOOL showX;
@property (nonatomic, assign) BOOL showY;
@property (nonatomic, assign) CGFloat localX;
@property (nonatomic, assign) CGFloat localY;
@end

@implementation SBDragSnapGuideView
- (BOOL)isFlipped { return NO; }
- (BOOL)isOpaque { return NO; }

- (void)drawRect:(NSRect)dirtyRect {
    (void)dirtyRect;
    if (!self.showX && !self.showY) return;
    NSRect b = self.bounds;
    if (NSIsEmptyRect(b)) return;
    CGFloat sc = (self.window && self.window.backingScaleFactor >= 1.0)
        ? self.window.backingScaleFactor : 2.0;
    CGFloat px = 1.0 / sc;
    CGFloat core = 1.0;
    CGFloat halo = core + 2.0 * px;
    CGFloat x0 = round((self.localX - core * 0.5) * sc) / sc;
    CGFloat y0 = round((self.localY - core * 0.5) * sc) / sc;

    // Subtle dark flank behind a crisp translucent white 1 pt line so guides stay
    // legible on both light and dark wallpapers. Draw halos before cores so crossings
    // stay clean.
    [[NSColor colorWithWhite:0.0 alpha:0.28] setFill];
    if (self.showX) {
        NSRectFillUsingOperation(NSMakeRect(x0 - px, 0.0, halo, b.size.height),
                                 NSCompositingOperationSourceOver);
    }
    if (self.showY) {
        NSRectFillUsingOperation(NSMakeRect(0.0, y0 - px, b.size.width, halo),
                                 NSCompositingOperationSourceOver);
    }
    [[NSColor colorWithWhite:1.0 alpha:0.65] setFill];
    if (self.showX) {
        NSRectFillUsingOperation(NSMakeRect(x0, 0.0, core, b.size.height),
                                 NSCompositingOperationSourceOver);
    }
    if (self.showY) {
        NSRectFillUsingOperation(NSMakeRect(0.0, y0, b.size.width, core),
                                 NSCompositingOperationSourceOver);
    }
}
@end

static SBDragSnapGuidePanel *g_snap_guide_panel = nil;
static SBDragSnapGuideView  *g_snap_guide_view = nil;
static bool                  g_snap_guide_ordered_in = false;
static bool                  g_snap_drag_active = false;
static bool                  g_snap_drag_cancelled = false;

static inline void sb_drag_snap_guide_release(void) {
    if (g_snap_guide_panel) {
        SBDragSnapGuidePanel *p = g_snap_guide_panel;
        g_snap_guide_panel = nil;
        g_snap_guide_view = nil;
        g_snap_guide_ordered_in = false;
        [p orderOut:nil];
        p.contentView = nil;
    } else {
        g_snap_guide_view = nil;
        g_snap_guide_ordered_in = false;
    }
}

static inline void sb_drag_snap_guide_update(
    NSWindow *panel, NSRect visible_frame, const SBDragSnapResult *res, bool headless
) {
    if (headless || !panel || !res || NSIsEmptyRect(visible_frame) || (!res->show_x && !res->show_y)) {
        if (g_snap_guide_panel && g_snap_guide_ordered_in) {
            [g_snap_guide_panel orderOut:nil];
            g_snap_guide_ordered_in = false;
        }
        if (g_snap_guide_view) {
            g_snap_guide_view.showX = NO;
            g_snap_guide_view.showY = NO;
        }
        return;
    }

    NSWindowLevel guide_level = panel.level > NSNormalWindowLevel ? (panel.level - 1) : panel.level;
    if (!g_snap_guide_panel) {
        NSWindowStyleMask mask = NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel;
        SBDragSnapGuidePanel *p = [[SBDragSnapGuidePanel alloc] initWithContentRect:visible_frame
                                                                          styleMask:mask
                                                                            backing:NSBackingStoreBuffered
                                                                              defer:YES];
        if (!p) return;
        g2_hud_panel_configure(p, guide_level, YES);
        // Transient and Stationary are mutually exclusive in AppKit; replace Stationary
        // so the guide stays out of Mission Control and the window cycle.
        p.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces |
                               NSWindowCollectionBehaviorFullScreenAuxiliary |
                               NSWindowCollectionBehaviorTransient |
                               NSWindowCollectionBehaviorIgnoresCycle;
        p.hasShadow = NO;
        p.ignoresMouseEvents = YES;
        p.movable = NO;
        p.movableByWindowBackground = NO;
        p.restorable = NO;
        p.sharingType = NSWindowSharingNone;

        SBDragSnapGuideView *v = [[SBDragSnapGuideView alloc]
            initWithFrame:NSMakeRect(0.0, 0.0, visible_frame.size.width, visible_frame.size.height)];
        v.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        p.contentView = v;
        g_snap_guide_panel = p;
        g_snap_guide_view = v;
        g_snap_guide_ordered_in = false;
    }

    SBDragSnapGuidePanel *p = g_snap_guide_panel;
    SBDragSnapGuideView *v = g_snap_guide_view;
    bool level_changed = (p.level != guide_level);
    if (level_changed) p.level = guide_level;

    bool frame_changed = !NSEqualRects(p.frame, visible_frame);
    if (frame_changed) {
        [p setFrame:visible_frame display:NO];
    }

    CGFloat lx = res->guide_x - visible_frame.origin.x;
    CGFloat ly = res->guide_y - visible_frame.origin.y;
    BOOL sx = res->show_x ? YES : NO;
    BOOL sy = res->show_y ? YES : NO;
    if (frame_changed || v.showX != sx || v.showY != sy ||
        fabs(v.localX - lx) > 0.01 || fabs(v.localY - ly) > 0.01) {
        v.showX = sx;
        v.showY = sy;
        v.localX = lx;
        v.localY = ly;
        v.needsDisplay = YES;
    }

    if (!g_snap_guide_ordered_in || level_changed || frame_changed) {
        if (guide_level == panel.level && panel.windowNumber > 0) {
            [p orderWindow:NSWindowBelow relativeTo:panel.windowNumber];
        } else {
            [p orderFrontRegardless];
        }
        g_snap_guide_ordered_in = true;
    }
}

static inline SBDragSnapResult sb_drag_snap_apply_step(
    SwitchbladeDesktop *d, NSWindow *win, SBDragSnapState *st,
    NSPoint mouse, NSRect visible_frame
) {
    if (!d || d->headless || !win || !st) {
        SBDragSnapResult empty = { 0 };
        return empty;
    }
    SBDragSnapResult res = sb_drag_snap_step(st, mouse, win.frame.size, visible_frame);
    if (!res.moved) return res;
    if (!NSEqualPoints(win.frame.origin, res.origin)) {
        [win setFrameOrigin:res.origin];
        if (d->knobs_want_open && d->knobs_ctrl) {
            gui2_knobs_set_visible(d->knobs_ctrl, true, win.frame);
        }
    }
    sb_drag_snap_guide_update(win, visible_frame, &res, d->headless);
    return res;
}

static inline void sb_drag_snap_cancel(void) {
    void (^teardown)(void) = ^{
        bool was_active = g_snap_drag_active;
        if (was_active) g_snap_drag_cancelled = true;
        sb_drag_snap_guide_release();
        if (was_active && NSApp) {
            NSEvent *wake = [NSEvent otherEventWithType:NSEventTypeApplicationDefined
                                               location:NSZeroPoint
                                          modifierFlags:0
                                              timestamp:0
                                           windowNumber:0
                                                context:nil
                                                subtype:SB_DRAG_SNAP_WAKE_SUBTYPE
                                                  data1:0
                                                  data2:0];
            if (wake) [NSApp postEvent:wake atStart:YES];
        }
    };
    if ([NSThread isMainThread]) {
        teardown();
    } else {
        dispatch_async(dispatch_get_main_queue(), teardown);
    }
}

// Track the drag synchronously in NSEventTrackingRunLoopMode instead of calling
// performWindowDragWithEvent:, because WindowServer-owned drags cannot be snapped
// cleanly with setFrameOrigin:.
static inline bool sb_drag_snap_run(SwitchbladeDesktop *d, NSWindow *win, NSEvent *start_event) {
    if (!d || d->headless || !win || !start_event) return false;
    if (![NSThread isMainThread]) return false;
    if (!atomic_load(&d->visible) || !win.isVisible) return false;
    if (start_event.type != NSEventTypeLeftMouseDown &&
        start_event.type != NSEventTypeLeftMouseDragged) {
        return false;
    }
    if (([NSEvent pressedMouseButtons] & 1u) == 0u) return false;
    if (g_snap_drag_active) return false;

    desktop_cancel_summon_motion(win, true);

    uint64_t host_id = d->host;
    g_snap_drag_active = true;
    g_snap_drag_cancelled = false;
    SBDragSnapState st = sb_drag_snap_begin(win.frame, [NSEvent mouseLocation]);

    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    id close_obs = [nc addObserverForName:NSWindowWillCloseNotification
                                   object:win
                                    queue:nil
                               usingBlock:^(NSNotification *note) {
        (void)note;
        sb_drag_snap_cancel();
    }];
    id resign_obs = [nc addObserverForName:NSWindowDidResignKeyNotification
                                    object:win
                                     queue:nil
                                usingBlock:^(NSNotification *note) {
        (void)note;
        sb_drag_snap_cancel();
    }];

    NSEventMask mask = NSEventMaskLeftMouseDragged |
                       NSEventMaskLeftMouseUp |
                       NSEventMaskKeyDown |
                       NSEventMaskApplicationDefined;
    NSEvent *repost = nil;

    while (!g_snap_drag_cancelled) {
        SwitchbladeDesktop *cur = desktop_for(host_id);
        if (!cur || cur != d || cur->headless || !atomic_load(&cur->visible) || !win.isVisible) break;
        if (([NSEvent pressedMouseButtons] & 1u) == 0u) break;

        @autoreleasepool {
            NSEvent *ev = [NSApp nextEventMatchingMask:mask
                                             untilDate:[NSDate dateWithTimeIntervalSinceNow:0.25]
                                                inMode:NSEventTrackingRunLoopMode
                                               dequeue:YES];
            if (g_snap_drag_cancelled) break;
            if (!ev) continue;

            if (ev.type == NSEventTypeLeftMouseUp) {
                repost = ev;
                break;
            }
            if (ev.type == NSEventTypeKeyDown) {
                if (ev.keyCode == kVK_Escape) {
                    repost = ev;
                    break;
                }
                continue;
            }
            if (ev.type == NSEventTypeApplicationDefined) {
                continue;
            }
            if (ev.type == NSEventTypeLeftMouseDragged) {
                cur = desktop_for(host_id);
                if (!cur || cur != d || cur->headless || !atomic_load(&cur->visible) || !win.isVisible) {
                    break;
                }
                NSPoint mouse = [NSEvent mouseLocation];
                NSRect unsnapped = sb_drag_snap_unsnapped_rect(&st, mouse, win.frame.size);
                NSScreen *scr = sb_drag_snap_screen_for(win, unsnapped, mouse);
                NSRect vf = scr ? scr.visibleFrame : NSZeroRect;
                (void)sb_drag_snap_apply_step(cur, win, &st, mouse, vf);
            }
        }
    }

    [nc removeObserver:close_obs];
    [nc removeObserver:resign_obs];
    sb_drag_snap_guide_release();
    g_snap_drag_active = false;
    g_snap_drag_cancelled = false;

    if (st.moved) {
        SwitchbladeDesktop *cur = desktop_for(host_id);
        if (cur && cur == d && !cur->headless && win.isVisible) {
            [win invalidateShadow];
        }
    }
    if (repost && NSApp) {
        [NSApp postEvent:repost atStart:YES];
    }
    return true;
}
