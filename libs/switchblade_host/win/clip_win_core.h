// Pure Windows clipboard read-policy helpers (strict history/background reads vs explicit Ctrl+V paste).
// No Win32 headers so unit tests run on any host.
#pragma once

#include <stdbool.h>
#include <stddef.h>

static inline char sb_win_clip_ascii_lower(char c) {
    return (c >= 'A' && c <= 'Z') ? (char)(c - 'A' + 'a') : c;
}

static inline bool sb_win_clip_ascii_ieq(const char *a, const char *b) {
    if (!a || !b) return false;
    while (*a && *b) {
        if (sb_win_clip_ascii_lower(*a) != sb_win_clip_ascii_lower(*b)) return false;
        a++;
        b++;
    }
    return *a == '\0' && *b == '\0';
}

static inline bool sb_win_clip_ascii_istarts_with(const char *s, const char *prefix) {
    if (!s || !prefix) return false;
    while (*prefix) {
        if (*s == '\0') return false;
        if (sb_win_clip_ascii_lower(*s) != sb_win_clip_ascii_lower(*prefix)) return false;
        s++;
        prefix++;
    }
    return true;
}

// Registered clipboard format names blocked even on explicit user Ctrl+V into Switchblade's own
// fields. Mirrors g2_pasteboard_type_blocks_paste in libs/switchblade_host/mac/switchblade_mac_util.h
// for concealed, restored, and password-manager markers (case-insensitive ASCII).
static inline bool sb_win_clip_format_blocks_paste(const char *name) {
    if (!name || !name[0]) return false;
    return sb_win_clip_ascii_ieq(name, "org.nspasteboard.ConcealedType")
        || sb_win_clip_ascii_ieq(name, "org.nspasteboard.RestoredType")
        || sb_win_clip_ascii_ieq(name, "org.keepassxc.ClipboardEntry")
        || sb_win_clip_ascii_ieq(name, "com.agilebits.onepassword")
        || sb_win_clip_ascii_istarts_with(name, "com.agilebits.onepassword.")
        || sb_win_clip_ascii_istarts_with(name, "com.lastpass.");
}

// Registered clipboard format names that opt out of clipboard history and background reads, while
// remaining allowed on explicit user Ctrl+V when no paste-blocking marker or password-manager owner
// is present (for example, transient pastes from dictation and text-expander apps).
static inline bool sb_win_clip_format_excludes_monitor(const char *name) {
    if (!name || !name[0]) return false;
    return sb_win_clip_ascii_ieq(name, "ExcludeClipboardContentFromMonitorProcessing")
        || sb_win_clip_ascii_ieq(name, "Clipboard Viewer Ignore")
        || sb_win_clip_ascii_ieq(name, "org.nspasteboard.TransientType");
}

typedef struct {
    bool has_paste_block_format;
    bool has_monitor_exclude_format;
    bool history_allows;
    bool owner_is_self;
    bool owner_is_password_manager;
} SbWinClipSignals;

// Returns true when a clipboard read must be refused.
// - Strict reads (for_paste == false) refuse paste-blocking formats, monitor-exclusion formats,
//   CanIncludeInClipboardHistory == 0 (or malformed/unreadable), and foreign password-manager owners.
// - Explicit user paste (for_paste == true) allows monitor-exclusion / transient formats and
//   CanIncludeInClipboardHistory == 0, while still refusing paste-blocking formats (even when owned
//   by the current process, so Switchblade's own secret writes stay blocked) and foreign
//   password-manager owners.
static inline bool sb_win_clip_should_block(SbWinClipSignals s, bool for_paste) {
    if (s.has_paste_block_format) return true;
    if (!for_paste) {
        if (s.has_monitor_exclude_format) return true;
        if (!s.history_allows) return true;
    }
    if (!s.owner_is_self && s.owner_is_password_manager) return true;
    return false;
}
