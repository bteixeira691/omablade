// Off-thread Fontconfig refresh and icon-atlas font sync for LinuxShell.
#pragma once

#include "shell_linux_internal.h"
#include "text_linux_family.h"
#include <stdatomic.h>

static _Atomic bool     g_font_refresh_busy = false;
static _Atomic bool     g_font_refresh_again = false;
static _Atomic uint64_t g_font_refresh_host = 0;

static void *font_refresh_thread(void *arg) {
    (void)arg;
    do {
        while (atomic_exchange(&g_font_refresh_again, false)) {
            if (sb_text_family_refresh()) {
                uint64_t host = atomic_load(&g_font_refresh_host);
                if (host) gui2_linux_shell_post_menu(host, SWITCHBLADE_MENU_FONT_CHANGED, 0);
            }
        }
        atomic_store(&g_font_refresh_busy, false);
    } while (atomic_load(&g_font_refresh_again) && !atomic_exchange(&g_font_refresh_busy, true));
    return NULL;
}

static void sb_sh_font_refresh(LinuxShell *s, uint64_t host) {
    if (!s || (s->headless && !s->headless_daemon)) return;
    atomic_store(&g_font_refresh_host, host);
    atomic_store(&g_font_refresh_again, true);
    if (atomic_exchange(&g_font_refresh_busy, true)) return;
    pthread_t th;
    if (pthread_create(&th, NULL, font_refresh_thread, NULL) != 0) {
        atomic_store(&g_font_refresh_busy, false);
        return;
    }
    pthread_detach(th);
}

static void sb_sh_font_sync(LinuxShell *s) {
    if (!s || !s->gpu) return;
    uint32_t gen = sb_text_family_gen();
    if (s->family_gen == gen) return;
    // Letter tiles are drawn in the interface font: load it, then draw them again.
    float m[4];
    (void)gui2_linux_gpu_metrics(s->gpu, 16u * 16u, 0, m);
    if (s->family_gen != 0u) gui2_linux_gpu_invalidate_all_icons(s->gpu);
    s->family_gen = gen;
}
