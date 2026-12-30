// System light/dark preference for Linux (included only by os_linux.c).
// On Omarchy, `~/.local/state/omarchy/current/theme/colors.toml` is authoritative and read
// synchronously (so System follows the chosen Omarchy theme immediately). Elsewhere it asks the
// XDG desktop portal, then GSettings, on a detached thread so the frame thread never waits.
// The last answer is cached; Dark stands until one arrives and when the desktop has no preference.
#pragma once

#include "os_linux_motion.h"

#define OS_LIN_THEME_TIMEOUT_MS 700

static _Atomic bool g_theme_dark = true;
static _Atomic bool g_theme_told = true; // what the app last heard
static _Atomic bool g_theme_busy = false;
static _Atomic uint64_t g_theme_host = 0; // set by the first summon; a launch probe still running then reports to it

// Resolve the current Omarchy theme mode without spawning anything. Mirrors omarchy-theme-color:
// `mode` -> `theme_type` -> `light.mode` marker -> background luminance (dark when unknown).
static bool os_lin_theme_omarchy(bool *dark) {
    const char *home = getenv("HOME");
    if (!home || !home[0]) return false;
    char dir[1024];
    int n = snprintf(dir, sizeof(dir), "%s/.local/state/omarchy/current/theme", home);
    if (n <= 0 || (size_t)n >= sizeof(dir)) return false;
    char path[1200];
    n = snprintf(path, sizeof(path), "%s/colors.toml", dir);
    if (n <= 0 || (size_t)n >= sizeof(path)) return false;
    FILE *f = fopen(path, "r");
    if (!f) return false;
    bool has_mode = false, mode_dark = true, light_marker = false;
    bool has_bg = false;
    unsigned bg_r = 0, bg_g = 0, bg_b = 0;
    char line[512];
    while (fgets(line, sizeof(line), f)) {
        char *p = line;
        while (*p == ' ' || *p == '\t') p++;
        if (*p == '#' || *p == '[' || *p == '\0') continue;
        char *eq = strchr(p, '=');
        if (!eq) continue;
        *eq = '\0';
        char *k = p;
        char *k_end = eq;
        while (k_end > k && (k_end[-1] == ' ' || k_end[-1] == '\t')) k_end--;
        *k_end = '\0';
        char *v = eq + 1;
        while (*v == ' ' || *v == '\t') v++;
        char val[64];
        size_t vl = 0;
        while (v[vl] && v[vl] != '\n' && v[vl] != '\r' && v[vl] != '#' && v[vl] != ' ' && v[vl] != '\t' && vl + 1 < sizeof(val)) {
            val[vl] = v[vl];
            vl++;
        }
        val[vl] = '\0';
        if (val[0] == '"' || val[0] == '\'') {
            char q = val[0];
            memmove(val, val + 1, vl);
            size_t l = strlen(val);
            if (l > 0 && val[l - 1] == q) val[l - 1] = '\0';
        }
        if (strcmp(k, "mode") == 0 && val[0]) {
            if (strcmp(val, "light") == 0) { mode_dark = false; has_mode = true; }
            else if (strcmp(val, "dark") == 0) { mode_dark = true; has_mode = true; }
        } else if (strcmp(k, "theme_type") == 0 && val[0] && !has_mode) {
            if (strcmp(val, "light") == 0) { mode_dark = false; has_mode = true; }
            else if (strcmp(val, "dark") == 0) { mode_dark = true; has_mode = true; }
        } else if (strcmp(k, "background") == 0 && strlen(val) == 7 && val[0] == '#') {
            char hex[7];
            memcpy(hex, val + 1, 6);
            hex[6] = '\0';
            char *end = NULL;
            unsigned long rgb = strtoul(hex, &end, 16);
            if (end && *end == '\0') {
                bg_r = (unsigned)((rgb >> 16) & 0xff);
                bg_g = (unsigned)((rgb >> 8) & 0xff);
                bg_b = (unsigned)(rgb & 0xff);
                has_bg = true;
            }
        }
    }
    fclose(f);
    char marker[1200];
    n = snprintf(marker, sizeof(marker), "%s/light.mode", dir);
    if (n > 0 && (size_t)n < sizeof(marker) && access(marker, F_OK) == 0) light_marker = true;
    if (has_mode) {
        *dark = mode_dark;
    } else if (light_marker) {
        *dark = false;
    } else if (has_bg) {
        *dark = !((bg_r + bg_g + bg_b) > 382u);
    } else {
        *dark = true;
    }
    return true;
}

// The portal answers 1 for dark and 2 for light; 0 is no preference.
static bool os_lin_theme_portal(bool *dark) {
    if (!os_lin_motion_has_session_bus()) return false;
    Gui2LinuxChildOpts opts = { .timeout_ms = OS_LIN_THEME_TIMEOUT_MS, .force_c_locale = true };
    char out[128] = { 0 };
    int code = 127;
    size_t n = os_lin_portal_appearance_read("color-scheme", &opts, out, sizeof(out), &code);
    uint32_t v = 0;
    if (code != 0 || n == 0 || !os_lin_motion_parse_portal_u32(out, &v) || (v != 1u && v != 2u)) return false;
    *dark = v == 1u;
    return true;
}

static bool os_lin_theme_gsettings(bool *dark) {
    if (!os_lin_has_cmd("gsettings")) return false;
    char *argv[] = { (char *)"gsettings", (char *)"get", (char *)"org.gnome.desktop.interface", (char *)"color-scheme", NULL };
    Gui2LinuxChildOpts opts = { .timeout_ms = OS_LIN_THEME_TIMEOUT_MS, .force_c_locale = true };
    char out[128] = { 0 };
    int code = 127;
    (void)gui2_linux_run_child(argv, &opts, out, sizeof(out), &code);
    if (code != 0) return false;
    if (strstr(out, "prefer-light")) { *dark = false; return true; }
    if (strstr(out, "prefer-dark")) { *dark = true; return true; }
    return false;
}

static void os_lin_theme_tell(void) {
    uint64_t host = atomic_load(&g_theme_host);
    bool dark = atomic_load(&g_theme_dark);
    if (host && atomic_exchange(&g_theme_told, dark) != dark) {
        gui2_linux_shell_post_menu(host, SWITCHBLADE_MENU_APPEARANCE_CHANGED, dark ? 1 : 0);
    }
}

static void *os_lin_theme_thread(void *arg) {
    (void)arg;
    bool dark = true;
    if (!os_lin_theme_portal(&dark)) (void)os_lin_theme_gsettings(&dark);
    // An Omarchy theme change while the probe was in flight wins over the desktop portal.
    bool omarchy_dark = true;
    if (!os_lin_theme_omarchy(&omarchy_dark)) atomic_store(&g_theme_dark, dark);
    os_lin_theme_tell();
    atomic_store(&g_theme_busy, false);
    return NULL;
}

static void os_lin_theme_probe(void) {
    if (atomic_exchange(&g_theme_busy, true)) return;
    pthread_t th;
    if (pthread_create(&th, NULL, os_lin_theme_thread, NULL) != 0) {
        atomic_store(&g_theme_busy, false);
        return;
    }
    pthread_detach(th);
}

// Each summon hands over the latest answer at once, then asks again for the next change.
void gui2_linux_theme_refresh(uint64_t host) {
    atomic_store(&g_theme_host, host);
    bool omarchy_dark = true;
    if (os_lin_theme_omarchy(&omarchy_dark)) {
        atomic_store(&g_theme_dark, omarchy_dark);
        os_lin_theme_tell();
        return;
    }
    os_lin_theme_tell();
    os_lin_theme_probe();
}

// Called once at launch, before the host exists: the first summon delivers what this probe finds.
static bool os_lin_theme_at_launch(void) {
    bool dark = true;
    if (os_lin_theme_omarchy(&dark)) {
        atomic_store(&g_theme_dark, dark);
        atomic_store(&g_theme_told, dark);
        return dark;
    }
    os_lin_theme_probe();
    dark = atomic_load(&g_theme_dark);
    atomic_store(&g_theme_told, dark);
    return dark;
}
