// Standalone regression harness for Linux Search Screenshots discovery, metadata, OCR cache, and cancellation.
// Compiled and run by the Blood test in src/clipboard/screenshots_tests.blood.
#include "os_linux_screenshots.h"

static atomic_int g_ocr_calls = 0;
static atomic_int g_ocr_started = 0;
static atomic_int g_have_tess = 1;

static void fail(const char *msg, int line) {
    fprintf(stderr, "FAIL screenshots_linux_test.c:%d: %s\n", line, msg);
    exit(1);
}
#define CHECK(cond) do { if (!(cond)) fail(#cond, __LINE__); } while (0)

bool gui2_linux_has_cmd(const char *cmd) {
    return cmd && strcmp(cmd, "tesseract") == 0 && atomic_load(&g_have_tess) != 0;
}

size_t gui2_linux_run_child(char *const argv[], const Gui2LinuxChildOpts *opts, char *out, size_t cap, int *out_exit_code) {
    (void)opts;
    if (out && cap > 0) out[0] = 0;
    if (out_exit_code) *out_exit_code = 127;
    if (!argv || !argv[0] || !out || cap == 0) return 0;
    if (strcmp(argv[0], "tesseract") != 0) return 0;
    if (argv[1] && strcmp(argv[1], "--list-langs") == 0) {
        const char *listing = "List of available languages (1):\neng\n";
        size_t n = strlen(listing);
        if (n >= cap) n = cap - 1u;
        memcpy(out, listing, n);
        out[n] = 0;
        if (out_exit_code) *out_exit_code = 0;
        return n;
    }
    atomic_fetch_add(&g_ocr_calls, 1);
    const char *image = argv[1] ? argv[1] : "";
    atomic_fetch_add(&g_ocr_started, 1);
    if (strstr(image, "slow-cancel")) {
        struct timespec ts = { .tv_sec = 0, .tv_nsec = 250000000L };
        nanosleep(&ts, NULL);
    }
    char sidecar[2048];
    int sn = snprintf(sidecar, sizeof(sidecar), "%s.ocr", image);
    if (sn <= 0 || (size_t)sn >= sizeof(sidecar)) { if (out_exit_code) *out_exit_code = 0; return 0; }
    int fd = open(sidecar, O_RDONLY | O_CLOEXEC);
    if (fd < 0) { if (out_exit_code) *out_exit_code = 0; return 0; }
    ssize_t r = read(fd, out, cap - 1u);
    close(fd);
    if (r < 0) r = 0;
    out[r] = 0;
    if (out_exit_code) *out_exit_code = 0;
    return (size_t)r;
}

static bool mkdir_p(const char *path, mode_t mode) {
    char tmp[1024];
    snprintf(tmp, sizeof(tmp), "%s", path);
    for (char *p = tmp + 1; *p; p++) {
        if (*p == '/') {
            *p = 0;
            if (mkdir(tmp, mode) != 0 && errno != EEXIST) return false;
            *p = '/';
        }
    }
    if (mkdir(tmp, mode) != 0 && errno != EEXIST) return false;
    (void)chmod(tmp, mode);
    return true;
}

bool gui2_linux_write_private_bytes(const char *path, const uint8_t *data, size_t data_len) {
    if (!path || !path[0]) return false;
    char dir[1024];
    snprintf(dir, sizeof(dir), "%s", path);
    char *sl = strrchr(dir, '/');
    if (sl && sl != dir) {
        *sl = 0;
        if (!mkdir_p(dir, 0700)) return false;
    }
    int fd = open(path, O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW | O_CLOEXEC, 0600);
    if (fd < 0) return false;
    (void)fchmod(fd, 0600);
    size_t off = 0;
    while (off < data_len) {
        ssize_t w = write(fd, data + off, data_len - off);
        if (w <= 0) { close(fd); return false; }
        off += (size_t)w;
    }
    return close(fd) == 0;
}

static void write_bytes(const char *path, const unsigned char *data, size_t len) {
    int fd = open(path, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0644);
    CHECK(fd >= 0);
    size_t off = 0;
    while (off < len) {
        ssize_t w = write(fd, data + off, len - off);
        CHECK(w > 0);
        off += (size_t)w;
    }
    close(fd);
}

static void write_text(const char *path, const char *text) {
    write_bytes(path, (const unsigned char *)text, strlen(text));
}

static void set_mtime(const char *path, time_t sec, long nsec) {
    struct timespec ts[2] = { { .tv_sec = sec, .tv_nsec = nsec }, { .tv_sec = sec, .tv_nsec = nsec } };
    CHECK(utimensat(AT_FDCWD, path, ts, 0) == 0);
}

static void write_png_fixture(const char *path, uint32_t w, uint32_t h, size_t extra) {
    size_t total = 32u + extra;
    unsigned char *b = (unsigned char *)calloc(1, total);
    CHECK(b != NULL);
    b[0] = 0x89u; b[1] = 'P'; b[2] = 'N'; b[3] = 'G';
    b[4] = 0x0Du; b[5] = 0x0Au; b[6] = 0x1Au; b[7] = 0x0Au;
    memcpy(b + 12, "IHDR", 4u);
    b[16] = (unsigned char)(w >> 24); b[17] = (unsigned char)(w >> 16);
    b[18] = (unsigned char)(w >> 8); b[19] = (unsigned char)w;
    b[20] = (unsigned char)(h >> 24); b[21] = (unsigned char)(h >> 16);
    b[22] = (unsigned char)(h >> 8); b[23] = (unsigned char)h;
    write_bytes(path, b, total);
    free(b);
}

static void write_jpeg_fixture(const char *path, uint16_t w, uint16_t h) {
    unsigned char b[32] = { 0 };
    b[0] = 0xFFu; b[1] = 0xD8u;
    b[2] = 0xFFu; b[3] = 0xC0u;
    b[4] = 0x00u; b[5] = 0x11u;
    b[6] = 0x08u;
    b[7] = (unsigned char)(h >> 8); b[8] = (unsigned char)h;
    b[9] = (unsigned char)(w >> 8); b[10] = (unsigned char)w;
    write_bytes(path, b, sizeof(b));
}

static void write_webp_fixture(const char *path, uint32_t w, uint32_t h) {
    unsigned char b[32] = { 0 };
    memcpy(b, "RIFF", 4u);
    memcpy(b + 8, "WEBP", 4u);
    memcpy(b + 12, "VP8X", 4u);
    uint32_t wm = w - 1u, hm = h - 1u;
    b[24] = (unsigned char)wm; b[25] = (unsigned char)(wm >> 8); b[26] = (unsigned char)(wm >> 16);
    b[27] = (unsigned char)hm; b[28] = (unsigned char)(hm >> 8); b[29] = (unsigned char)(hm >> 16);
    write_bytes(path, b, sizeof(b));
}

static void write_heic_fixture(const char *path, uint32_t w, uint32_t h) {
    unsigned char b[48] = { 0 };
    b[4] = 'f'; b[5] = 't'; b[6] = 'y'; b[7] = 'p';
    b[8] = 'h'; b[9] = 'e'; b[10] = 'i'; b[11] = 'c';
    memcpy(b + 24, "ispe", 4u);
    b[32] = (unsigned char)(w >> 24); b[33] = (unsigned char)(w >> 16); b[34] = (unsigned char)(w >> 8); b[35] = (unsigned char)w;
    b[36] = (unsigned char)(h >> 24); b[37] = (unsigned char)(h >> 16); b[38] = (unsigned char)(h >> 8); b[39] = (unsigned char)h;
    write_bytes(path, b, sizeof(b));
}

static bool wait_result(uint64_t seq, char *buf, size_t cap, int timeout_ms) {
    for (int i = 0; i < timeout_ms / 10; i++) {
        uint64_t n = switchblade_mac_screenshots_read(1, (uint8_t *)buf, cap - 1u);
        if (n > 0) {
            buf[n] = 0;
            char prefix[64];
            snprintf(prefix, sizeof(prefix), "OK\t%llu\t", (unsigned long long)seq);
            char errpre[64];
            snprintf(errpre, sizeof(errpre), "ERR\t%llu\t", (unsigned long long)seq);
            if (strncmp(buf, prefix, strlen(prefix)) == 0 || strncmp(buf, errpre, strlen(errpre)) == 0) return true;
            fprintf(stderr, "unexpected payload for seq %llu: %s\n", (unsigned long long)seq, buf);
            return false;
        }
        struct timespec ts = { .tv_sec = 0, .tv_nsec = 10000000L };
        nanosleep(&ts, NULL);
    }
    return false;
}

static void reset_env(const char *root) {
    char sb[512], cfg[512], pics[512];
    snprintf(sb, sizeof(sb), "%s/sbhome", root);
    snprintf(cfg, sizeof(cfg), "%s/config", root);
    snprintf(pics, sizeof(pics), "%s/Pictures", root);
    setenv("HOME", root, 1);
    setenv("SWITCHBLADE_HOME", sb, 1);
    setenv("XDG_CONFIG_HOME", cfg, 1);
    setenv("XDG_PICTURES_DIR", pics, 1);
    setenv("LC_ALL", "C", 1);
}

static void test_discovery_and_shape(const char *root) {
    reset_env(root);
    char shots[512], pics[512], desk[512];
    snprintf(shots, sizeof(shots), "%s/Pictures/Screenshots", root);
    snprintf(pics, sizeof(pics), "%s/Pictures", root);
    snprintf(desk, sizeof(desk), "%s/Desktop", root);
    CHECK(mkdir_p(shots, 0700) && mkdir_p(pics, 0700) && mkdir_p(desk, 0700));

    char p1[1024], p2[1024], p3[1024], p4[1024];
    snprintf(p1, sizeof(p1), "%s/Screenshot from 2026-12-31 10-00-00.png", shots);
    snprintf(p2, sizeof(p2), "%s/Screenshot_2026-12-30_09-00-00.webp", shots);
    snprintf(p3, sizeof(p3), "%s/Screenshot 2026-12-29 at 12.00.00.jpg", pics);
    snprintf(p4, sizeof(p4), "%s/Screenshot_2026-12-28_11-00-00.heic", desk);
    write_png_fixture(p1, 1920, 1080, 7);
    write_webp_fixture(p2, 1280, 720);
    write_jpeg_fixture(p3, 800, 600);
    write_heic_fixture(p4, 2560, 1440);
    set_mtime(p1, 1700000300, 0);
    set_mtime(p2, 1700000200, 0);
    set_mtime(p3, 1700000100, 0);
    set_mtime(p4, 1700000050, 0);

    char hidden[1024], txt[1024], photo[1024], random[1024];
    snprintf(hidden, sizeof(hidden), "%s/.hidden.png", shots);
    snprintf(txt, sizeof(txt), "%s/notes.txt", shots);
    snprintf(photo, sizeof(photo), "%s/vacation.jpg", pics);
    snprintf(random, sizeof(random), "%s/random.png", desk);
    write_png_fixture(hidden, 100, 100, 0);
    write_text(txt, "not an image");
    write_jpeg_fixture(photo, 100, 100);
    write_png_fixture(random, 200, 200, 0);
    set_mtime(hidden, 1700000400, 0);
    set_mtime(photo, 1700000400, 0);
    set_mtime(random, 1700000400, 0);

    char out[131072];
    CHECK(switchblade_mac_screenshots_search(1, 1, (const uint8_t *)"", 0) == 1u);
    CHECK(wait_result(1, out, sizeof(out), 3000));
    CHECK(strstr(out, "OK\t1\trecent\t4\n") != NULL);
    const char *r1 = strstr(out, "1920\t1080\t");
    const char *r2 = strstr(out, "1280\t720\t");
    const char *r3 = strstr(out, "800\t600\t");
    const char *r4 = strstr(out, "2560\t1440\t");
    CHECK(r1 && r2 && r3 && r4);
    CHECK(r1 < r2 && r2 < r3 && r3 < r4);
    CHECK(strstr(out, hidden) == NULL && strstr(out, "notes.txt") == NULL);
    CHECK(strstr(out, photo) == NULL && strstr(out, random) == NULL);

    // XDG user-dirs.dirs supplies the Pictures directory when the env override is absent.
    unsetenv("XDG_PICTURES_DIR");
    char cfgdir[512], ud[600];
    snprintf(cfgdir, sizeof(cfgdir), "%s/config", root);
    CHECK(mkdir_p(cfgdir, 0700));
    snprintf(ud, sizeof(ud), "%s/user-dirs.dirs", cfgdir);
    write_text(ud, "XDG_PICTURES_DIR=\"$HOME/Pictures\"\n");
    CHECK(switchblade_mac_screenshots_search(1, 2, (const uint8_t *)"", 0) == 1u);
    CHECK(wait_result(2, out, sizeof(out), 3000));
    CHECK(strstr(out, "OK\t2\trecent\t4\n") != NULL);

    // Listing Pictures under Desktop (and Desktop itself) still returns the shared screenshot once.
    setenv("XDG_PICTURES_DIR", desk, 1);
    CHECK(switchblade_mac_screenshots_search(1, 3, (const uint8_t *)"", 0) == 1u);
    CHECK(wait_result(3, out, sizeof(out), 3000));
    CHECK(strstr(out, "OK\t3\trecent\t1\n") != NULL);
    CHECK(strstr(out, "Screenshot_2026-12-28_11-00-00.heic") != NULL);
}

static void set_ocr(const char *image, const char *text) {
    char sidecar[2048];
    snprintf(sidecar, sizeof(sidecar), "%s.ocr", image);
    write_text(sidecar, text);
}

static void test_ocr_cache_and_invalidation(const char *root) {
    reset_env(root);
    atomic_store(&g_have_tess, 1);
    char shots[512], alpha[1024], beta[1024];
    snprintf(shots, sizeof(shots), "%s/Pictures/Screenshots", root);
    CHECK(mkdir_p(shots, 0700));
    snprintf(alpha, sizeof(alpha), "%s/Screenshot alpha.png", shots);
    snprintf(beta, sizeof(beta), "%s/Screenshot beta.png", shots);
    write_png_fixture(alpha, 800, 600, 0);
    write_png_fixture(beta, 800, 600, 0);
    set_mtime(alpha, 1700001000, 0);
    set_mtime(beta, 1700000900, 0);
    set_ocr(alpha, "Invoice 4021 total due");
    set_ocr(beta, "Deploy checklist staging");

    char out[131072];
    atomic_store(&g_ocr_calls, 0);
    CHECK(switchblade_mac_screenshots_search(1, 10, (const uint8_t *)"invoice", 7) == 1u);
    CHECK(wait_result(10, out, sizeof(out), 3000));
    CHECK(strstr(out, "OK\t10\tsearch\t1\n") != NULL);
    CHECK(strstr(out, "Screenshot alpha.png") != NULL);
    CHECK(strstr(out, "Screenshot beta.png") == NULL);
    CHECK(atomic_load(&g_ocr_calls) == 2);

    char cache_path[1024];
    snprintf(cache_path, sizeof(cache_path), "%s/sbhome/cache/screenshots-ocr.tsv", root);
    struct stat cs;
    CHECK(stat(cache_path, &cs) == 0);
    CHECK((cs.st_mode & 0777) == 0600);

    // Cached OCR satisfies repeated searches without re-running tesseract.
    set_ocr(alpha, "Changed sidecar only");
    CHECK(switchblade_mac_screenshots_search(1, 11, (const uint8_t *)"invoice", 7) == 1u);
    CHECK(wait_result(11, out, sizeof(out), 3000));
    CHECK(strstr(out, "Screenshot alpha.png") != NULL);
    CHECK(atomic_load(&g_ocr_calls) == 2);

    // Size change invalidates the cache entry even with the same mtime; the other file stays cached.
    write_png_fixture(alpha, 800, 600, 16);
    set_mtime(alpha, 1700001000, 0);
    set_ocr(alpha, "Quarterly report ready");
    CHECK(switchblade_mac_screenshots_search(1, 12, (const uint8_t *)"quarterly", 9) == 1u);
    CHECK(wait_result(12, out, sizeof(out), 3000));
    CHECK(strstr(out, "Screenshot alpha.png") != NULL);
    CHECK(atomic_load(&g_ocr_calls) == 3);

    // mtime change alone also invalidates.
    set_mtime(alpha, 1700002000, 0);
    set_ocr(alpha, "Monthly summary attached");
    CHECK(switchblade_mac_screenshots_search(1, 13, (const uint8_t *)"monthly", 7) == 1u);
    CHECK(wait_result(13, out, sizeof(out), 3000));
    CHECK(strstr(out, "Screenshot alpha.png") != NULL);
    CHECK(atomic_load(&g_ocr_calls) == 4);

    // Missing tesseract: filename matches still work, OCR-only queries degrade to empty cleanly.
    atomic_store(&g_have_tess, 0);
    char gamma[1024];
    snprintf(gamma, sizeof(gamma), "%s/Screenshot gamma.png", shots);
    write_png_fixture(gamma, 640, 480, 0);
    set_mtime(gamma, 1700003000, 0);
    set_ocr(gamma, "Hidden by missing tesseract");
    CHECK(switchblade_mac_screenshots_search(1, 14, (const uint8_t *)"gamma", 5) == 1u);
    CHECK(wait_result(14, out, sizeof(out), 3000));
    CHECK(strstr(out, "OK\t14\tsearch\t1\n") != NULL);
    CHECK(strstr(out, "Screenshot gamma.png") != NULL);
    CHECK(switchblade_mac_screenshots_search(1, 15, (const uint8_t *)"hiddenterm", 10) == 1u);
    CHECK(wait_result(15, out, sizeof(out), 3000));
    CHECK(strstr(out, "OK\t15\tsearch\t0\n") != NULL);
}

static void test_cancellation(const char *root) {
    reset_env(root);
    atomic_store(&g_have_tess, 1);
    char shots[512], slow[1024], fast[1024];
    snprintf(shots, sizeof(shots), "%s/Pictures/Screenshots", root);
    CHECK(mkdir_p(shots, 0700));
    snprintf(slow, sizeof(slow), "%s/Screenshot slow-cancel.png", shots);
    snprintf(fast, sizeof(fast), "%s/Screenshot fast.png", shots);
    write_png_fixture(slow, 400, 300, 0);
    write_png_fixture(fast, 400, 300, 0);
    set_mtime(slow, 1700004000, 0);
    set_mtime(fast, 1700003900, 0);
    set_ocr(slow, "alpha text");
    set_ocr(fast, "beta text");

    atomic_store(&g_ocr_started, 0);
    CHECK(switchblade_mac_screenshots_search(1, 20, (const uint8_t *)"alpha", 5) == 1u);
    for (int i = 0; i < 200 && atomic_load(&g_ocr_started) == 0; i++) {
        struct timespec ts = { .tv_sec = 0, .tv_nsec = 5000000L };
        nanosleep(&ts, NULL);
    }
    CHECK(atomic_load(&g_ocr_started) > 0);
    // A newer query supersedes the in-flight one; stale OCR work is discarded.
    CHECK(switchblade_mac_screenshots_search(1, 21, (const uint8_t *)"beta", 4) == 1u);
    char out[131072];
    CHECK(wait_result(21, out, sizeof(out), 3000));
    CHECK(strstr(out, "OK\t21\tsearch\t1\n") != NULL);
    CHECK(strstr(out, "Screenshot fast.png") != NULL);
    CHECK(strstr(out, "Screenshot slow-cancel.png") == NULL);

    // Cancel (seq 0) clears pending work and results without storing a stale payload.
    CHECK(switchblade_mac_screenshots_search(1, 22, (const uint8_t *)"alpha", 5) == 1u);
    CHECK(switchblade_mac_screenshots_search(1, 0, NULL, 0) == 1u);
    struct timespec ts = { .tv_sec = 0, .tv_nsec = 300000000L };
    nanosleep(&ts, NULL);
    uint8_t buf[64];
    CHECK(switchblade_mac_screenshots_read(1, buf, sizeof(buf)) == 0u);
}

static void cleanup_root(const char *root) {
    char cmd[1200];
    snprintf(cmd, sizeof(cmd), "rm -rf '%s'", root);
    (void)system(cmd);
}

int main(void) {
    char r1[] = "/tmp/sb-lss-disc-XXXXXX";
    char r2[] = "/tmp/sb-lss-ocr-XXXXXX";
    char r3[] = "/tmp/sb-lss-cancel-XXXXXX";
    CHECK(mkdtemp(r1) != NULL && mkdtemp(r2) != NULL && mkdtemp(r3) != NULL);
    test_discovery_and_shape(r1);
    test_ocr_cache_and_invalidation(r2);
    test_cancellation(r3);
    cleanup_root(r1);
    cleanup_root(r2);
    cleanup_root(r3);
    printf("PASS screenshots_linux_test\n");
    return 0;
}
