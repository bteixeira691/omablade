// Headless regression tests for libs/ui/mac/shell_mac.m and metal_mac.m:
//   - #1383: applicationShouldHandleReopen always posts summon hotkey id 1
//   - #1384: NSTextInputClient replacementRange deletes replaced text before preedit/commit
//   - #1385: Control chords reach the IME while composing, and the app when not composing
//   - #1386: color emoji glyphs in text runs preserve luminance polarity in light appearance
#import <Carbon/Carbon.h>
#import <Cocoa/Cocoa.h>
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static OSStatus test_register_hotkey(UInt32 k, UInt32 m, EventHotKeyID id,
                                     EventTargetRef t, OptionBits o, EventHotKeyRef *r) {
    (void)k; (void)m; (void)t; (void)o;
    *r = (EventHotKeyRef)(uintptr_t)(0x1000u + id.id);
    return noErr;
}
static OSStatus test_unregister_hotkey(EventHotKeyRef r) {
    (void)r;
    return noErr;
}

#define RegisterEventHotKey test_register_hotkey
#define UnregisterEventHotKey test_unregister_hotkey
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wnullability-completeness"
#include "shell_mac.m"
#pragma clang diagnostic pop
#undef RegisterEventHotKey
#undef UnregisterEventHotKey

static MacShell *shell_for_handle(uint64_t h) {
    uint32_t slot = (uint32_t)(h & 0xFFFFFFFFu) - 1u;
    return g_shells[slot];
}

static int32_t reopen_hotkey_id(uint64_t h) {
    HostEvent ev[16];
    while (blood_ui_poll(h, 0, ev, 16) > 0) {}
    BOOL handled = [[UiAppDelegate new] applicationShouldHandleReopen:NSApp hasVisibleWindows:NO];
    assert(handled == YES);
    int32_t got = -1;
    uint64_t n = blood_ui_poll(h, 0, ev, 16);
    for (uint64_t i = 0; i < n; i++) {
        if (ev[i].kind == UI_EV_HOTKEY) {
            assert(got == -1);
            got = ev[i].a;
        }
    }
    return got;
}

static void test_reopen_summon_hotkey(void) {
    uint64_t h = blood_ui_open(120, 60, (const uint8_t *)"reopen", 6,
                               UI_WINDOW_HEADLESS_DAEMON | UI_WINDOW_SCALE_1X);
    assert(h != 0);
    MacShell *s = shell_for_handle(h);
    s->headless = false;
    s->is_panel = true;
    s->visible = false;

    // Summon (1) + custom (100).
    assert(blood_ui_register_hotkey(h, 1, kVK_Space, UI_MOD_OPT) == 1);
    assert(blood_ui_register_hotkey(h, 100, kVK_ANSI_Q, UI_MOD_OPT) == 1);
    assert(reopen_hotkey_id(h) == 1);

    // Double-tap summon unregisters id 1, leaving only custom hotkey 100.
    assert(blood_ui_unregister_hotkey(h, 1) == 1);
    assert(reopen_hotkey_id(h) == 1);

    // Custom hotkey 100 in slot 0 before summon 1 in slot 1.
    assert(blood_ui_unregister_hotkey(h, 100) == 1);
    assert(blood_ui_register_hotkey(h, 100, kVK_ANSI_Q, UI_MOD_OPT) == 1);
    assert(blood_ui_register_hotkey(h, 1, kVK_Space, UI_MOD_OPT) == 1);
    assert(reopen_hotkey_id(h) == 1);

    s->headless = true;
    blood_ui_close(h);
}

static void drain_into_text(uint64_t h, NSMutableString *out, int *out_backspaces) {
    HostEvent ev[16];
    for (uint64_t n; (n = blood_ui_poll(h, 0, ev, 16)) > 0;) {
        for (uint64_t i = 0; i < n; i++) {
            if (ev[i].kind == 7u && ev[i].a == UI_KEY_BACKSPACE) {
                if (out_backspaces) (*out_backspaces)++;
                if (out.length > 0) {
                    NSRange last = [out rangeOfComposedCharacterSequenceAtIndex:out.length - 1];
                    [out deleteCharactersInRange:last];
                }
            } else if (ev[i].kind == UI_EV_COMMIT) {
                uint8_t buf[64] = { 0 };
                uint64_t len = blood_ui_ime_commit(h, buf, sizeof(buf) - 1u);
                if (len > 0) {
                    NSString *s = [[NSString alloc] initWithBytes:buf length:(NSUInteger)len encoding:NSUTF8StringEncoding];
                    if (s) [out appendString:s];
                }
            }
        }
    }
}

static void test_accent_replacement_range(void) {
    const NSRange none = NSMakeRange(NSNotFound, 0);
    uint64_t h = blood_ui_open(120, 60, (const uint8_t *)"accent", 6,
                               UI_WINDOW_HEADLESS_DAEMON | UI_WINDOW_SCALE_1X);
    assert(h != 0);
    UiMetalView *v = [[UiMetalView alloc] initWithFrame:NSMakeRect(0, 0, 120, 60)];
    v.shellHandle = h;
    UiImeCursor cur = { .w = 1.0f, .h = 16.0f, .active = 1u };

    // Case 1: number key in accent menu (insertText with replacementRange).
    NSMutableString *t1 = [NSMutableString string];
    int bs1 = 0;
    blood_ui_set_ime_cursor(h, &cur, 1);
    [v insertText:@"o" replacementRange:none];
    cur.sel_start = cur.sel_end = 1u;
    blood_ui_set_ime_cursor(h, &cur, 1);
    [v insertText:@"ò" replacementRange:NSMakeRange(0, 1)];
    drain_into_text(h, t1, &bs1);
    assert(bs1 == 1 && [t1 isEqualToString:@"ò"]);

    // Case 2: arrow keys then Return (setMarkedText with replacementRange, step, then insertText).
    NSMutableString *t2 = [NSMutableString string];
    int bs2 = 0;
    cur.sel_start = cur.sel_end = 0u;
    blood_ui_set_ime_cursor(h, &cur, 1);
    [v insertText:@"o" replacementRange:none];
    cur.sel_start = cur.sel_end = 1u;
    blood_ui_set_ime_cursor(h, &cur, 1);
    [v setMarkedText:@"ò" selectedRange:NSMakeRange(1, 0) replacementRange:NSMakeRange(0, 1)];
    assert([v markedRange].location == 0u && [v markedRange].length == 1u);
    // Stepping to a second candidate while marked must not emit another Backspace.
    [v setMarkedText:@"ó" selectedRange:NSMakeRange(1, 0) replacementRange:NSMakeRange(0, 1)];
    [v insertText:@"ó" replacementRange:none];
    drain_into_text(h, t2, &bs2);
    assert(bs2 == 1 && [t2 isEqualToString:@"ó"]);

    // Case 3: end of a longer word ("hello" -> "hellò").
    NSMutableString *t3 = [NSMutableString stringWithString:@"hello"];
    int bs3 = 0;
    cur.sel_start = cur.sel_end = 5u;
    blood_ui_set_ime_cursor(h, &cur, 1);
    [v insertText:@"ò" replacementRange:NSMakeRange(4, 1)];
    drain_into_text(h, t3, &bs3);
    assert(bs3 == 1 && [t3 isEqualToString:@"hellò"]);

    // Case 4: dead key (Option-E then e) passes NSNotFound and emits no Backspace.
    NSMutableString *t4 = [NSMutableString stringWithString:@"caf"];
    int bs4 = 0;
    cur.sel_start = cur.sel_end = 3u;
    blood_ui_set_ime_cursor(h, &cur, 1);
    [v setMarkedText:@"´" selectedRange:NSMakeRange(0, 1) replacementRange:none];
    [v insertText:@"é" replacementRange:none];
    drain_into_text(h, t4, &bs4);
    assert(bs4 == 0 && [t4 isEqualToString:@"café"]);

    // Case 5: active non-empty selection and empty-field caret do not emit Backspace.
    NSMutableString *t5 = [NSMutableString string];
    int bs5 = 0;
    cur.sel_start = 0u; cur.sel_end = 1u;
    blood_ui_set_ime_cursor(h, &cur, 1);
    [v insertText:@"ò" replacementRange:NSMakeRange(0, 1)];
    cur.sel_start = 0u; cur.sel_end = 0u;
    blood_ui_set_ime_cursor(h, &cur, 1);
    [v insertText:@"à" replacementRange:NSMakeRange(0, 1)];
    drain_into_text(h, t5, &bs5);
    assert(bs5 == 0 && [t5 isEqualToString:@"òà"]);

    blood_ui_close(h);
}

@interface TestRecMetalView : UiMetalView
@property (nonatomic, strong) NSMutableArray<NSString *> *seen;
@end
@implementation TestRecMetalView
- (void)interpretKeyEvents:(NSArray<NSEvent *> *)events {
    for (NSEvent *e in events) {
        [self.seen addObject:(e.charactersIgnoringModifiers ?: @"")];
    }
}
@end

static int32_t send_key(uint64_t h, NSWindow *w, NSEventModifierFlags mods,
                        unsigned short code, NSString *ch, NSString *plain,
                        uint32_t *out_mods, int32_t *out_kc) {
    NSEvent *ev = [NSEvent keyEventWithType:NSEventTypeKeyDown
                                   location:NSZeroPoint
                              modifierFlags:mods
                                  timestamp:0
                               windowNumber:w.windowNumber
                                    context:nil
                                 characters:ch
                charactersIgnoringModifiers:plain
                                  isARepeat:NO
                                    keyCode:code];
    [NSApp postEvent:ev atStart:YES];
    HostEvent buf[16];
    int32_t got = 0;
    if (out_kc) *out_kc = -1;
    for (int k = 0; k < 4; k++) {
        uint64_t n = blood_ui_poll(h, 0, buf, 16);
        for (uint64_t i = 0; i < n; i++) {
            if (buf[i].kind == 7u) {
                got = buf[i].a;
                if (out_mods) *out_mods = buf[i].mods;
                if (out_kc) *out_kc = buf[i].b;
            }
        }
    }
    return got;
}

static void test_ime_ctrl_while_composing(void) {
    uint64_t h = blood_ui_open(120, 60, (const uint8_t *)"imectrl", 7,
                               UI_WINDOW_HEADLESS_DAEMON | UI_WINDOW_SCALE_1X);
    assert(h != 0);
    MacShell *s = shell_for_handle(h);
    NSPanel *p = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 120, 60)
                                            styleMask:NSWindowStyleMaskBorderless
                                              backing:NSBackingStoreBuffered
                                                defer:NO];
    p.releasedWhenClosed = NO;
    TestRecMetalView *v = [[TestRecMetalView alloc] initWithFrame:NSMakeRect(0, 0, 120, 60)];
    v.seen = [NSMutableArray array];
    v.shellHandle = h;
    [p.contentView addSubview:v];
    s->headless = false;
    s->is_panel = true;
    s->window = p;
    s->metal_view = v;

    UiImeCursor cur = { .w = 1.0f, .h = 16.0f, .active = 1u };
    blood_ui_set_ime_cursor(h, &cur, 1);

    // Not composing: Ctrl+V goes to the app, not the IME. Check the hardware keycode rather than
    // a hardcoded ASCII letter so the test passes under non-QWERTY host layouts (such as Dvorak).
    uint32_t mods = 0;
    int32_t kc = -1;
    assert(send_key(h, p, NSEventModifierFlagControl, kVK_ANSI_V, @"\x16", @"v", &mods, &kc) != 0);
    assert(kc == kVK_ANSI_V && (mods & UI_MOD_CTRL) != 0u && v.seen.count == 0u);

    // Composing: plain key and Ctrl+V / Ctrl+K go to the IME; Cmd+V still goes to the app.
    [v setMarkedText:@"かんじ" selectedRange:NSMakeRange(0, 3) replacementRange:NSMakeRange(NSNotFound, 0)];
    HostEvent drain[8];
    while (blood_ui_poll(h, 0, drain, 8) > 0) {}

    assert(send_key(h, p, 0, kVK_ANSI_V, @"v", @"v", &mods, &kc) == 0);
    assert(send_key(h, p, NSEventModifierFlagControl, kVK_ANSI_V, @"\x16", @"v", &mods, &kc) == 0);
    assert(send_key(h, p, NSEventModifierFlagControl, kVK_ANSI_K, @"\x0b", @"k", &mods, &kc) == 0);
    assert(v.seen.count == 3u);
    assert([v.seen[0] isEqualToString:@"v"]);
    assert([v.seen[1] isEqualToString:@"v"]);
    assert([v.seen[2] isEqualToString:@"k"]);

    mods = 0;
    kc = -1;
    assert(send_key(h, p, NSEventModifierFlagCommand, kVK_ANSI_V, @"v", @"v", &mods, &kc) != 0);
    assert(kc == kVK_ANSI_V && (mods & UI_MOD_CMD) != 0u && v.seen.count == 3u);

    s->window = nil;
    s->metal_view = nil;
    s->headless = true;
    [v removeFromSuperview];
    blood_ui_close(h);
}

static double render_glyph_mean_luma(uint64_t h, const char *utf8, bool light_bg, uint8_t pol_flag,
                                     uint32_t *out_changed_px) {
    const uint32_t W = 48u, H = 48u;
    float bg = light_bg ? 1.0f : 0.0f;
    QuadInst q;
    memset(&q, 0, sizeof(q));
    q.rect = (blood_f32x4){ 0.0f, 0.0f, (float)W, (float)H };
    q.clip = q.rect;
    q.fill = (blood_f16x4){ (_Float16)bg, (_Float16)bg, (_Float16)bg, (_Float16)1.0f };

    TextRun tr;
    memset(&tr, 0, sizeof(tr));
    tr.rect = (blood_f32x4){ 8.0f, 8.0f, 32.0f, 32.0f };
    tr.clip = q.rect;
    tr.byte_off = 0u;
    tr.byte_len = (uint32_t)strlen(utf8);
    tr.size_milli = 24u * 16u;
    tr.align = pol_flag;
    uint8_t ink = light_bg ? 0x10u : 0xF0u;
    tr.rgba[0] = ink; tr.rgba[1] = ink; tr.rgba[2] = ink; tr.rgba[3] = 0xFFu;

    uint64_t ok = blood_ui_present_frame(
        h, &q, 1, NULL, 0, NULL, 0, &tr, 1,
        (const uint8_t *)utf8, tr.byte_len,
        NULL, 0, NULL, 0, NULL, 0, UI_PRESENT_OFFSCREEN, 0);
    assert(ok != 0);

    uint8_t px[48 * 48 * 4];
    memset(px, 0, sizeof(px));
    uint64_t got = blood_ui_read_pixels(h, px, sizeof(px));
    assert(got == sizeof(px));

    uint8_t bg_u8 = light_bg ? 255u : 0u;
    double sum = 0.0;
    uint32_t changed = 0u;
    for (uint32_t i = 0; i < W * H; i++) {
        uint8_t r = px[i * 4u + 0u];
        uint8_t g = px[i * 4u + 1u];
        uint8_t b = px[i * 4u + 2u];
        double l = 0.2126 * r + 0.7152 * g + 0.0722 * b;
        sum += l;
        if (abs((int)g - (int)bg_u8) > 4) changed++;
    }
    if (out_changed_px) *out_changed_px = changed;
    return sum / (double)(W * H);
}

static void test_emoji_text_polarity(void) {
    uint64_t h = blood_ui_open(48, 48, (const uint8_t *)"emoji", 5,
                               UI_WINDOW_HEADLESS_DAEMON | UI_WINDOW_SCALE_1X);
    assert(h != 0);

    // Light appearance (explicit UI_RUN_ON_LIGHT): white emoji stay lighter than black emoji,
    // and all four remain visible against the white background.
    uint32_t ch_wc = 0, ch_wh = 0, ch_bc = 0, ch_bh = 0;
    double l_wc = render_glyph_mean_luma(h, "\xE2\x9A\xAA", true, UI_RUN_ON_LIGHT, &ch_wc); // U+26AA
    double l_wh = render_glyph_mean_luma(h, "\xF0\x9F\xA4\x8D", true, UI_RUN_ON_LIGHT, &ch_wh); // U+1F90D
    double l_bc = render_glyph_mean_luma(h, "\xE2\x9A\xAB", true, UI_RUN_ON_LIGHT, &ch_bc); // U+26AB
    double l_bh = render_glyph_mean_luma(h, "\xF0\x9F\x96\xA4", true, UI_RUN_ON_LIGHT, &ch_bh); // U+1F5A4
    assert(ch_wc > 0u && ch_wh > 0u && ch_bc > 0u && ch_bh > 0u);
    assert(l_wc > l_bc + 10.0);
    assert(l_wh > l_bh + 10.0);

    // Auto polarity (0) with dark ink on light background also preserves polarity.
    double a_wc = render_glyph_mean_luma(h, "\xE2\x9A\xAA", true, 0u, NULL);
    double a_bc = render_glyph_mean_luma(h, "\xE2\x9A\xAB", true, 0u, NULL);
    assert(a_wc > a_bc + 10.0);

    // Dark appearance on the same shell (separate cache key bit): white emoji stay lighter than black.
    double d_wc = render_glyph_mean_luma(h, "\xE2\x9A\xAA", false, UI_RUN_ON_DARK, NULL);
    double d_wh = render_glyph_mean_luma(h, "\xF0\x9F\xA4\x8D", false, UI_RUN_ON_DARK, NULL);
    double d_bc = render_glyph_mean_luma(h, "\xE2\x9A\xAB", false, UI_RUN_ON_DARK, NULL);
    double d_bh = render_glyph_mean_luma(h, "\xF0\x9F\x96\xA4", false, UI_RUN_ON_DARK, NULL);
    assert(d_wc > d_bc + 10.0);
    assert(d_wh > d_bh + 10.0);

    // Ordinary non-color letter glyphs are unaffected in both appearances.
    uint32_t ch_al = 0, ch_ad = 0;
    double l_a = render_glyph_mean_luma(h, "A", true, UI_RUN_ON_LIGHT, &ch_al);
    double d_a = render_glyph_mean_luma(h, "A", false, UI_RUN_ON_DARK, &ch_ad);
    assert(ch_al > 10u && l_a < 254.0);
    assert(ch_ad > 10u && d_a > 1.0);

    blood_ui_close(h);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication].activationPolicy = NSApplicationActivationPolicyProhibited;
        test_reopen_summon_hotkey();
        test_accent_replacement_range();
        test_ime_ctrl_while_composing();
        test_emoji_text_polarity();
        printf("shell_mac_test: ok\n");
    }
    return 0;
}
