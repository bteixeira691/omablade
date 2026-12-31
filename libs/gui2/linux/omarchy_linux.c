// Linux corner radius support: applies the requested corner limit and queries Hyprland's
// `decoration:rounding` off the frame thread when following the compositor.
#include "shell_linux_internal.h"
#include "omarchy_linux.h"
#include <stdatomic.h>

static _Atomic int      g_rounding = -1;      // Hyprland's last answer; -1 before one or elsewhere
static _Atomic bool     g_follow_wm = false;
static _Atomic bool     g_refresh_busy = false;
static _Atomic bool     g_refresh_again = false; // asked for while one was running
static _Atomic uint64_t g_look_host = 0;

static void spawn_detached(void *(*fn)(void *), _Atomic bool *busy) {
    if (atomic_exchange(busy, true)) return;
    pthread_t th;
    if (pthread_create(&th, NULL, fn, NULL) != 0) {
        atomic_store(busy, false);
        return;
    }
    pthread_detach(th);
}

static void refresh_once(void) {
    if (!atomic_load(&g_follow_wm)) return;
    char out[512] = { 0 };
    size_t n = gui2_linux_hypr_request("j/getoption decoration:rounding", out, sizeof(out) - 1u);
    // A request that failed says nothing new: keep the last answer.
    int rounding = n > 0 ? sb_omarchy_parse_rounding(out) : -1;
    if (rounding >= 0 && atomic_exchange(&g_rounding, rounding) != rounding) {
        uint64_t h = atomic_load(&g_look_host);
        if (h) (void)blood_ui_post_event(h, SWITCHBLADE_EV_TICK, 0u, SWITCHBLADE_TICK_ANIMATION, 0);
    }
}

static void *refresh_thread(void *arg) {
    (void)arg;
    do {
        while (atomic_exchange(&g_refresh_again, false)) refresh_once();
        atomic_store(&g_refresh_busy, false);
        // Asked again between the last look and letting go: take the turn back unless someone has.
    } while (atomic_load(&g_refresh_again) && !atomic_exchange(&g_refresh_busy, true));
    return NULL;
}

void sb_sh_look_visible(LinuxShell *s, uint64_t host) {
    gui2_linux_theme_refresh(host);
    sb_sh_look_refresh(s, host);
}

// Off the frame thread, and nothing to do unless following the compositor.
void sb_sh_look_refresh(LinuxShell *s, uint64_t host) {
    if (!s || (s->headless && !s->headless_daemon)) return;
    if (!atomic_load(&g_follow_wm)) return;
    if (host) atomic_store(&g_look_host, host);
    atomic_store(&g_refresh_again, true);
    spawn_detached(refresh_thread, &g_refresh_busy);
}

void sb_sh_look_apply(LinuxShell *s) {
    if (!s || !s->gpu || !s->has_glass) return;
    float limit = sb_style_corner_limit(s->glass.corner_radius, atomic_load(&g_rounding), s->ui_scale);
    gui2_linux_gpu_set_corner_limit(s->gpu, limit);
}

void sb_sh_look_set(LinuxShell *s, uint64_t host, const GlassKnobs *k) {
    bool follow = k->corner_radius < 0.0f;
    bool was = atomic_exchange(&g_follow_wm, follow);
    bool first = !s->has_glass;
    s->glass = *k;
    s->has_glass = true;
    sb_sh_look_apply(s);
    if (follow && (first || !was)) sb_sh_look_refresh(s, host);
}
