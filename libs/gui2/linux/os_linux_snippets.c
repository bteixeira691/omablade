// Linux global snippet auto-expansion: opt-in evdev listener + wtype/ydotool/xdotool injection.
// The host only detects keywords and applies already-expanded text from Blood; templates expand
// through src/snippets/snippet_format.blood so Linux shares the same placeholder grammar.
#define _GNU_SOURCE
#include "os_linux_internal.h"
#include "os_linux_paste.h"
#include "os_linux_snippets_core.h"
#include <linux/input.h>
#include <sys/ioctl.h>
#include <xkbcommon/xkbcommon.h>

#define SNIP_MAX_DEVICES     16u
#define SNIP_PENDING_TTL_MS  2000uLL
#define SNIP_IDLE_MS         5000uLL

extern uint64_t switchblade_mac_ax_paste_back(uint64_t h, const uint8_t *b, uint64_t l, uint64_t cursor_back);
extern bool gui2_linux_shell_is_visible(uint64_t host);

static pthread_mutex_t g_snip_mu = PTHREAD_MUTEX_INITIALIZER;
static OsLinSnipRule  g_snip_rules[OS_LIN_SNIP_MAX_RULES];
static size_t         g_snip_rule_count = 0u;
static uint64_t       g_snip_host = 0uLL;
static pthread_t      g_snip_thread;
static bool           g_snip_thread_valid = false;
static int            g_snip_stop[2] = { -1, -1 };
static char           g_snip_ring[OS_LIN_SNIP_RING_CAP + 1u];
static size_t         g_snip_ring_len = 0u;
static bool           g_snip_boundary_before = true;
static uint64_t       g_snip_last_key_ms = 0uLL;
static bool           g_snip_pending_active = false;
static char          *g_snip_pending_tpl = NULL;
static size_t         g_snip_pending_len = 0u;
static uint32_t       g_snip_pending_kw_utf16 = 0u;
static uint64_t       g_snip_pending_at_ms = 0uLL;
static bool           g_snip_in_flight = false;
static uint32_t       g_snip_in_flight_kw_utf16 = 0u;

static uint64_t snip_now_ms(void) {
    return os_lin_mono_ns() / 1000000uLL;
}

static bool snip_pm_match(const char *id) {
    if (!id || !id[0]) return false;
    static const char *const exact[] = {
        "1password", "1password7", "1password8", "1password-beta", "com.1password", "com.agilebits",
        "bitwarden", "com.bitwarden", "keepass", "keepass2", "keepassxc", "keepassxc-proxy",
        "org.keepassxc", "deadbolt", "protonpass", "proton-pass", "me.proton.pass",
        "enpass", "dashlane", "lastpass", "nordpass", "keeper", "keepersecurity",
        "roboform", "stickypassword", "sticky_password", "passwords", "buttercup", "pass",
        "seahorse", "org.gnome.seahorse.application", "kwalletmanager", "kwalletmanager5",
    };
    static const char *const prefix[] = {
        "com.1password.", "com.agilebits.", "com.bitwarden.", "org.keepassxc.",
        "com.dashlane.", "com.lastpass.", "com.keepersecurity.", "com.nordsec.nordpass.",
        "me.proton.pass.", "in.sinew.enpass.", "pw.buttercup.",
    };
    size_t len = strlen(id);
    for (size_t i = 0; i < sizeof(exact) / sizeof(exact[0]); i++) {
        size_t n = strlen(exact[i]);
        if (len >= n && strncasecmp(id, exact[i], n) == 0 && (len == n || exact[i][n - 1u] == '.')) return true;
    }
    for (size_t i = 0; i < sizeof(prefix) / sizeof(prefix[0]); i++) {
        size_t n = strlen(prefix[i]);
        if (len >= n && strncasecmp(id, prefix[i], n) == 0) return true;
    }
    return false;
}

static bool snip_target_safe(uint64_t host) {
    if (!host || gui2_linux_shell_is_visible(host)) return false;
    char id[128] = { 0 }, name[128] = { 0 };
    if (!os_lin_active_app(id, sizeof(id), name, sizeof(name))) return false;
    if (strstr(id, "switchblade") || strstr(id, "omablade") ||
        strstr(name, "switchblade") || strstr(name, "omablade")) return false;
    if (snip_pm_match(id) || snip_pm_match(name)) return false;
    return true;
}

static bool snip_probe_keyboards(void) {
    for (int i = 0; i < 64; i++) {
        char path[64];
        snprintf(path, sizeof(path), "/dev/input/event%d", i);
        int fd = open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC);
        if (fd < 0) continue;
        uint8_t evbits[(EV_MAX + 7) / 8] = { 0 };
        uint8_t keybits[(KEY_MAX + 7) / 8] = { 0 };
        bool ok = ioctl(fd, EVIOCGBIT(0, sizeof(evbits)), evbits) >= 0 &&
                  (evbits[EV_KEY / 8] & (1u << (EV_KEY % 8))) != 0 &&
                  ioctl(fd, EVIOCGBIT(EV_KEY, sizeof(keybits)), keybits) >= 0 &&
                  (keybits[KEY_A / 8] & (1u << (KEY_A % 8))) != 0 &&
                  (keybits[KEY_Z / 8] & (1u << (KEY_Z % 8))) != 0;
        close(fd);
        if (ok) return true;
    }
    return false;
}

static size_t snip_open_keyboards(int *fds, size_t max_fds) {
    size_t n = 0u;
    for (int i = 0; i < 64 && n < max_fds; i++) {
        char path[64];
        snprintf(path, sizeof(path), "/dev/input/event%d", i);
        int fd = open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC);
        if (fd < 0) continue;
        uint8_t evbits[(EV_MAX + 7) / 8] = { 0 };
        uint8_t keybits[(KEY_MAX + 7) / 8] = { 0 };
        bool ok = ioctl(fd, EVIOCGBIT(0, sizeof(evbits)), evbits) >= 0 &&
                  (evbits[EV_KEY / 8] & (1u << (EV_KEY % 8))) != 0 &&
                  ioctl(fd, EVIOCGBIT(EV_KEY, sizeof(keybits)), keybits) >= 0 &&
                  (keybits[KEY_A / 8] & (1u << (KEY_A % 8))) != 0 &&
                  (keybits[KEY_Z / 8] & (1u << (KEY_Z % 8))) != 0;
        if (ok) fds[n++] = fd;
        else close(fd);
    }
    return n;
}

static void snip_clear_pending_locked(void) {
    if (g_snip_pending_tpl) {
        memset(g_snip_pending_tpl, 0, g_snip_pending_len);
        free(g_snip_pending_tpl);
    }
    g_snip_pending_tpl = NULL;
    g_snip_pending_len = 0u;
    g_snip_pending_kw_utf16 = 0u;
    g_snip_pending_active = false;
    g_snip_pending_at_ms = 0uLL;
    g_snip_in_flight = false;
    g_snip_in_flight_kw_utf16 = 0u;
}

static void snip_clear_ring(void) {
    memset(g_snip_ring, 0, sizeof(g_snip_ring));
    g_snip_ring_len = 0u;
    g_snip_boundary_before = true;
    g_snip_last_key_ms = 0uLL;
}

static void snip_reset_idle_locked(uint64_t now_ms) {
    if (g_snip_last_key_ms != 0uLL && now_ms > g_snip_last_key_ms &&
        (now_ms - g_snip_last_key_ms) > SNIP_IDLE_MS) {
        bool boundary = g_snip_ring_len > 0u ? !os_lin_snip_utf8_last_word(g_snip_ring, g_snip_ring_len) : g_snip_boundary_before;
        snip_clear_ring();
        g_snip_boundary_before = boundary;
    }
}

static void snip_process_key(struct xkb_state *state, uint32_t keycode, uint32_t value, uint64_t host) {
    uint32_t xkb_kc = keycode + 8u;
    if (state) {
        enum xkb_key_direction dir = value == 0u ? XKB_KEY_UP : XKB_KEY_DOWN;
        xkb_state_update_key(state, xkb_kc, dir);
    }
    if (value != 1u) return; // ignore key releases and auto-repeat
    bool ctrl = state && xkb_state_mod_name_is_active(state, XKB_MOD_NAME_CTRL, XKB_STATE_MODS_EFFECTIVE) > 0;
    bool alt = state && xkb_state_mod_name_is_active(state, XKB_MOD_NAME_ALT, XKB_STATE_MODS_EFFECTIVE) > 0;
    bool logo = state && xkb_state_mod_name_is_active(state, XKB_MOD_NAME_LOGO, XKB_STATE_MODS_EFFECTIVE) > 0;
    if (ctrl || alt || logo) {
        pthread_mutex_lock(&g_snip_mu);
        snip_clear_ring();
        snip_clear_pending_locked();
        pthread_mutex_unlock(&g_snip_mu);
        return;
    }

    if (keycode == KEY_BACKSPACE) {
        bool shift = state && xkb_state_mod_name_is_active(state, XKB_MOD_NAME_SHIFT, XKB_STATE_MODS_EFFECTIVE) > 0;
        pthread_mutex_lock(&g_snip_mu);
        if (shift) snip_clear_ring();
        else os_lin_snip_ring_backspace(g_snip_ring, &g_snip_ring_len, &g_snip_boundary_before);
        g_snip_last_key_ms = snip_now_ms();
        snip_clear_pending_locked();
        pthread_mutex_unlock(&g_snip_mu);
        return;
    }
    if (keycode == KEY_ESC || keycode == KEY_ENTER || keycode == KEY_KPENTER || keycode == KEY_TAB ||
        keycode == KEY_DELETE || keycode == KEY_HOME || keycode == KEY_END || keycode == KEY_PAGEUP ||
        keycode == KEY_PAGEDOWN || keycode == KEY_UP || keycode == KEY_DOWN || keycode == KEY_LEFT ||
        keycode == KEY_RIGHT) {
        pthread_mutex_lock(&g_snip_mu);
        snip_clear_ring();
        snip_clear_pending_locked();
        pthread_mutex_unlock(&g_snip_mu);
        return;
    }

    char typed[32] = { 0 };
    int n = state ? xkb_state_key_get_utf8(state, xkb_kc, typed, sizeof(typed)) : 0;
    if (n <= 0) return;
    if ((unsigned char)typed[0] < 0x20u || (unsigned char)typed[0] == 0x7fu) {
        pthread_mutex_lock(&g_snip_mu);
        snip_clear_ring();
        snip_clear_pending_locked();
        pthread_mutex_unlock(&g_snip_mu);
        return;
    }

    pthread_mutex_lock(&g_snip_mu);
    uint64_t now_ms = snip_now_ms();
    snip_reset_idle_locked(now_ms);
    g_snip_last_key_ms = now_ms;
    os_lin_snip_ring_append(g_snip_ring, OS_LIN_SNIP_RING_CAP, &g_snip_ring_len, &g_snip_boundary_before, typed, (size_t)n);
    bool matched = false;
    for (size_t i = 0; i < g_snip_rule_count; i++) {
        if (os_lin_snip_rule_matches(&g_snip_rules[i], g_snip_ring, g_snip_ring_len, g_snip_boundary_before)) {
            matched = true;
            break;
        }
    }
    if (!matched) snip_clear_pending_locked();
    pthread_mutex_unlock(&g_snip_mu);

    if (matched) {
        if (!snip_target_safe(host)) {
            pthread_mutex_lock(&g_snip_mu);
            snip_clear_ring();
            pthread_mutex_unlock(&g_snip_mu);
            return;
        }
        pthread_mutex_lock(&g_snip_mu);
        const OsLinSnipRule *rule = NULL;
        for (size_t i = 0; i < g_snip_rule_count; i++) {
            if (os_lin_snip_rule_matches(&g_snip_rules[i], g_snip_ring, g_snip_ring_len, g_snip_boundary_before)) {
                rule = &g_snip_rules[i];
                break;
            }
        }
        if (rule) {
            size_t tlen = rule->tpl_len;
            uint32_t kw_u16 = rule->kw_utf16;
            char *copy = (char *)malloc(tlen + 1u);
            if (copy) {
                memcpy(copy, rule->tpl, tlen);
                copy[tlen] = '\0';
                snip_clear_ring();
                snip_clear_pending_locked();
                g_snip_pending_tpl = copy;
                g_snip_pending_len = tlen;
                g_snip_pending_kw_utf16 = kw_u16;
                g_snip_pending_at_ms = snip_now_ms();
                g_snip_pending_active = true;
                        }
        } else {
            snip_clear_ring();
        }
        bool queued = g_snip_pending_active;
        pthread_mutex_unlock(&g_snip_mu);
        if (queued && host) gui2_linux_shell_post_menu(host, 0, 0);
    }
}

static void snip_handle_device_event(struct xkb_state *state, uint64_t host, const struct input_event *ev) {
    if (ev->type == EV_KEY) snip_process_key(state, ev->code, ev->value, host);
}

static void *snip_thread(void *arg) {
    (void)arg;
    int fds[SNIP_MAX_DEVICES];
    size_t nfds = snip_open_keyboards(fds, SNIP_MAX_DEVICES);
    struct xkb_context *ctx = xkb_context_new(XKB_CONTEXT_NO_FLAGS);
    struct xkb_keymap *map = ctx ? xkb_keymap_new_from_names(ctx, NULL, XKB_KEYMAP_COMPILE_NO_FLAGS) : NULL;
    struct xkb_state *state = map ? xkb_state_new(map) : NULL;
    while (nfds > 0u) {
        struct pollfd pfds[SNIP_MAX_DEVICES + 1u];
        for (size_t i = 0; i < nfds; i++) {
            pfds[i].fd = fds[i];
            pfds[i].events = POLLIN;
            pfds[i].revents = 0;
        }
        int stop_i = -1;
        if (g_snip_stop[0] >= 0) {
            stop_i = (int)nfds;
            pfds[stop_i].fd = g_snip_stop[0];
            pfds[stop_i].events = POLLIN;
            pfds[stop_i].revents = 0;
        }
        int pr = poll(pfds, (nfds_t)(nfds + (stop_i >= 0 ? 1u : 0u)), 200);
        if (stop_i >= 0 && (pfds[stop_i].revents & (POLLIN | POLLHUP | POLLERR))) break;
        if (pr <= 0) continue;
        uint64_t host = 0uLL;
        pthread_mutex_lock(&g_snip_mu);
        host = g_snip_host;
        pthread_mutex_unlock(&g_snip_mu);
        for (size_t i = 0; i < nfds; i++) {
            if (!(pfds[i].revents & POLLIN)) continue;
            struct input_event ev;
            while (read(fds[i], &ev, sizeof(ev)) == (ssize_t)sizeof(ev)) {
                snip_handle_device_event(state, host, &ev);
            }
        }
    }
    if (state) xkb_state_unref(state);
    if (map) xkb_keymap_unref(map);
    if (ctx) xkb_context_unref(ctx);
    for (size_t i = 0; i < nfds; i++) close(fds[i]);
    return NULL;
}

static bool snip_start_thread(void) {
    if (g_snip_thread_valid) return true;
    if (pipe2(g_snip_stop, O_CLOEXEC) != 0) return false;
    if (pthread_create(&g_snip_thread, NULL, snip_thread, NULL) != 0) {
        close(g_snip_stop[0]); close(g_snip_stop[1]);
        g_snip_stop[0] = g_snip_stop[1] = -1;
        return false;
    }
    g_snip_thread_valid = true;
    return true;
}

static void snip_stop_thread(void) {
    if (!g_snip_thread_valid) return;
    if (g_snip_stop[1] >= 0) {
        uint8_t b = 1u;
        ssize_t ignored = write(g_snip_stop[1], &b, 1u);
        (void)ignored;
    }
    pthread_join(g_snip_thread, NULL);
    if (g_snip_stop[0] >= 0) close(g_snip_stop[0]);
    if (g_snip_stop[1] >= 0) close(g_snip_stop[1]);
    g_snip_stop[0] = g_snip_stop[1] = -1;
    g_snip_thread_valid = false;
}

uint64_t switchblade_mac_snippets_sync(uint64_t host, const uint8_t *tsv, uint64_t tsv_len) {
    OsLinSnipRule next[OS_LIN_SNIP_MAX_RULES];
    memset(next, 0, sizeof(next));
    size_t n = 0u;
    if (tsv && tsv_len > 0u) n = os_lin_snip_rules_parse((const char *)tsv, (size_t)tsv_len, next, OS_LIN_SNIP_MAX_RULES);
    if (n > 0u && (!snip_probe_keyboards() || pick_paste_tool() == PASTE_TOOL_NONE)) {
        os_lin_snip_rules_free(next, n);
        return 0u;
    }
    pthread_mutex_lock(&g_snip_mu);
    os_lin_snip_rules_free(g_snip_rules, g_snip_rule_count);
    memcpy(g_snip_rules, next, n * sizeof(OsLinSnipRule));
    g_snip_rule_count = n;
    g_snip_host = host;
    snip_clear_pending_locked();
    snip_clear_ring();
    pthread_mutex_unlock(&g_snip_mu);
    if (n == 0u) {
        snip_stop_thread();
        return 1u;
    }
    return snip_start_thread() ? 1u : 0u;
}

uint64_t switchblade_mac_snippets_pending(uint64_t host) {
    if (!host) return 0u;
    uint64_t now = snip_now_ms();
    uint64_t ok = 0u;
    pthread_mutex_lock(&g_snip_mu);
    if (g_snip_host == host && g_snip_pending_active && g_snip_pending_tpl &&
        now >= g_snip_pending_at_ms && (now - g_snip_pending_at_ms) <= SNIP_PENDING_TTL_MS) ok = 1u;
    pthread_mutex_unlock(&g_snip_mu);
    return ok;
}

uint64_t switchblade_mac_snippets_take(uint64_t host, uint8_t *buf, uint64_t cap) {
    if (!host || !buf || cap == 0u) return 0u;
    uint64_t now = snip_now_ms();
    uint64_t out_n = 0u;
    pthread_mutex_lock(&g_snip_mu);
    if (g_snip_host == host && g_snip_pending_active && g_snip_pending_tpl &&
        now >= g_snip_pending_at_ms && (now - g_snip_pending_at_ms) <= SNIP_PENDING_TTL_MS) {
        char hdr[16];
        int hn = snprintf(hdr, sizeof(hdr), "%u\n", (unsigned)g_snip_pending_kw_utf16);
        uint64_t need = hn > 0 ? (uint64_t)hn + (uint64_t)g_snip_pending_len : 0u;
        if (need > 0u && need <= cap) {
            uint32_t kw_u16 = g_snip_pending_kw_utf16;
            memcpy(buf, hdr, (size_t)hn);
            memcpy(buf + hn, g_snip_pending_tpl, g_snip_pending_len);
            out_n = need;
            snip_clear_pending_locked();
            g_snip_in_flight = true;
            g_snip_in_flight_kw_utf16 = kw_u16;
                }
    }
    pthread_mutex_unlock(&g_snip_mu);
    return out_n;
}

static bool snip_send_backspaces(PasteTool tool, uint32_t count) {
    if (count == 0u) return true;
    while (count > 0u) {
        uint32_t chunk = count > 24u ? 24u : count;
        char *argv[160];
        size_t k = 0u;
        if (tool == PASTE_TOOL_WTYPE) {
            argv[k++] = (char *)"wtype";
            for (uint32_t i = 0; i < chunk; i++) { argv[k++] = (char *)"-k"; argv[k++] = (char *)"BackSpace"; }
        } else if (tool == PASTE_TOOL_YDOTOOL) {
            argv[k++] = (char *)"ydotool";
            argv[k++] = (char *)"key";
            for (uint32_t i = 0; i < chunk; i++) { argv[k++] = (char *)"14:1"; argv[k++] = (char *)"14:0"; }
        } else if (tool == PASTE_TOOL_XDOTOOL) {
            argv[k++] = (char *)"xdotool";
            argv[k++] = (char *)"key";
            argv[k++] = (char *)"--clearmodifiers";
            for (uint32_t i = 0; i < chunk; i++) argv[k++] = (char *)"BackSpace";
        } else {
            return false;
        }
        argv[k] = NULL;
        if (!os_lin_run_paste_cmd(argv)) return false;
        count -= chunk;
    }
    return true;
}

uint64_t switchblade_mac_snippets_apply(uint64_t host, const uint8_t *text, uint64_t text_len, uint64_t cursor_back) {
    if (!host || !text) return 0u;
    uint32_t kw_chars = 0u;
    pthread_mutex_lock(&g_snip_mu);
    if (g_snip_in_flight && g_snip_in_flight_kw_utf16 > 0u) {
        kw_chars = g_snip_in_flight_kw_utf16;
        g_snip_in_flight = false;
        g_snip_in_flight_kw_utf16 = 0u;
        }
    pthread_mutex_unlock(&g_snip_mu);
    if (kw_chars == 0u) return 0u;
    PasteTool tool = pick_paste_tool();
    if (tool == PASTE_TOOL_NONE || !snip_send_backspaces(tool, kw_chars)) return 0u;
    return switchblade_mac_ax_paste_back(host, text, text_len, cursor_back);
}
