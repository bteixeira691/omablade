// Linux screenshot discovery, metadata parsing, and shared TSV/cache buffers.
// Included by os_linux_screenshots.h (and the standalone Linux screenshot test harness).
#pragma once

#include "os_linux_internal.h"
#include "os_linux_ocr.h"

#define LSS_PATH_CAP          1024u
#define LSS_NAME_CAP          256u
#define LSS_QUERY_MAX         256u
#define LSS_BUF_CAP           131072u
#define LSS_OUT_LIMIT         120u
#define LSS_DISCOVER_MAX      1024u
#define LSS_OCR_MAX_FILES     120u
#define LSS_OCR_TOTAL_MS      8000
#define LSS_OCR_FILE_MS       4000
#define LSS_OCR_TEXT_CAP      8192u
#define LSS_CACHE_MAX_ENTRIES 2048u
#define LSS_CACHE_MAX_BYTES   (8u * 1024u * 1024u)

typedef struct {
    char     path[LSS_PATH_CAP];
    char     name[LSS_NAME_CAP];
    uint64_t mtime_s;
    uint64_t mtime_ns;
    uint64_t size;
    uint32_t width;
    uint32_t height;
} LssFile;

typedef struct {
    char     *path;
    char     *text;
    uint64_t  mtime_s;
    uint64_t  mtime_ns;
    uint64_t  size;
} LssCacheEntry;

typedef struct {
    LssCacheEntry *items;
    size_t         len;
    size_t         cap;
} LssCache;

typedef struct {
    char  *data;
    size_t len;
    size_t cap;
    bool   oom;
} LssBuf;

// ---- Result slot + worker scheduling ---------------------------------------

static pthread_mutex_t       g_lss_mu = PTHREAD_MUTEX_INITIALIZER;
static char                  g_lss_buf[LSS_BUF_CAP];
static size_t                g_lss_len = 0;
static atomic_uint_fast64_t  g_lss_active_seq = 0uLL;
static bool                  g_lss_worker_running = false;
static bool                  g_lss_have_req = false;
static uint64_t              g_lss_req_seq = 0uLL;
static char                  g_lss_req_query[LSS_QUERY_MAX + 1u];

static void lss_buf_free(LssBuf *b) {
    free(b->data);
    b->data = NULL;
    b->len = 0;
    b->cap = 0;
}

static bool lss_buf_reserve(LssBuf *b, size_t extra) {
    if (b->oom) return false;
    if (b->len + extra + 1u <= b->cap) return true;
    size_t want = b->cap ? b->cap : 256u;
    while (want < b->len + extra + 1u) {
        if (want > (SIZE_MAX / 2u)) { b->oom = true; return false; }
        want *= 2u;
    }
    char *next = (char *)realloc(b->data, want);
    if (!next) { b->oom = true; return false; }
    b->data = next;
    b->cap = want;
    return true;
}

static void lss_buf_append(LssBuf *b, const char *s, size_t n) {
    if (!lss_buf_reserve(b, n)) return;
    if (n > 0) memcpy(b->data + b->len, s, n);
    b->len += n;
    b->data[b->len] = 0;
}

static void lss_buf_puts(LssBuf *b, const char *s) {
    lss_buf_append(b, s, strlen(s));
}

static void lss_buf_u64(LssBuf *b, uint64_t v) {
    char tmp[32];
    int n = snprintf(tmp, sizeof(tmp), "%llu", (unsigned long long)v);
    if (n > 0) lss_buf_append(b, tmp, (size_t)n);
}

static void lss_buf_field(LssBuf *b, const char *s) {
    for (const unsigned char *p = (const unsigned char *)s; p && *p; p++) {
        unsigned char c = *p;
        if (c == '\t' || c == '\n' || c == '\r' || c < 0x20u || c == 0x7fu) c = ' ';
        lss_buf_append(b, (const char *)&c, 1u);
    }
}

static void lss_buf_escape(LssBuf *b, const char *s) {
    for (const unsigned char *p = (const unsigned char *)s; p && *p; p++) {
        unsigned char c = *p;
        switch (c) {
            case '\\': lss_buf_puts(b, "\\\\"); break;
            case '\t': lss_buf_puts(b, "\\t"); break;
            case '\n': lss_buf_puts(b, "\\n"); break;
            case '\r': lss_buf_puts(b, "\\r"); break;
            default:
                if (c < 0x20u || c == 0x7fu) c = ' ';
                lss_buf_append(b, (const char *)&c, 1u);
                break;
        }
    }
}

static unsigned char lss_fold(unsigned char c) {
    return (c >= 'A' && c <= 'Z') ? (unsigned char)(c - 'A' + 'a') : c;
}

static bool lss_ci_has(const char *hay, const char *needle) {
    if (!hay || !needle) return false;
    if (!needle[0]) return true;
    for (const char *p = hay; *p; p++) {
        const char *h = p;
        const char *n = needle;
        while (*h && *n && lss_fold((unsigned char)*h) == lss_fold((unsigned char)*n)) { h++; n++; }
        if (!*n) return true;
    }
    return false;
}

static bool lss_has_ext(const char *name) {
    const char *dot = strrchr(name, '.');
    if (!dot || !dot[1]) return false;
    const char *ext = dot + 1;
    return strcasecmp(ext, "png") == 0 || strcasecmp(ext, "jpg") == 0 || strcasecmp(ext, "jpeg") == 0
        || strcasecmp(ext, "webp") == 0 || strcasecmp(ext, "heic") == 0 || strcasecmp(ext, "heif") == 0
        || strcasecmp(ext, "tif") == 0 || strcasecmp(ext, "tiff") == 0 || strcasecmp(ext, "gif") == 0
        || strcasecmp(ext, "bmp") == 0;
}

static bool lss_name_is_screenshot(const char *name) {
    static const char *const kPrefixes[] = {
        "screenshot", "screen shot", "screen_shot", "screen-shot", "screencapture",
        "screen capture", "screen_capture", "screen-capture", "snip", "bildschirmfoto",
        "schermata", "captura",
    };
    for (size_t i = 0; i < sizeof(kPrefixes) / sizeof(kPrefixes[0]); i++) {
        size_t n = strlen(kPrefixes[i]);
        size_t j = 0;
        while (j < n && name[j] && lss_fold((unsigned char)name[j]) == lss_fold((unsigned char)kPrefixes[i][j])) j++;
        if (j == n) return true;
    }
    return lss_ci_has(name, "screenshot");
}

static uint16_t lss_be16(const unsigned char *p) {
    return (uint16_t)(((uint16_t)p[0] << 8) | (uint16_t)p[1]);
}

static uint32_t lss_be32(const unsigned char *p) {
    return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) | ((uint32_t)p[2] << 8) | (uint32_t)p[3];
}

static uint32_t lss_le32(const unsigned char *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

static void lss_dimensions(const char *path, uint32_t *w_out, uint32_t *h_out) {
    uint32_t w = 0, h = 0;
    int fd = open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW);
    if (fd < 0) return;
    unsigned char buf[65536];
    size_t n = 0;
    while (n < sizeof(buf)) {
        ssize_t r = read(fd, buf + n, sizeof(buf) - n);
        if (r < 0) {
            if (errno == EINTR) continue;
            break;
        }
        if (r == 0) break;
        n += (size_t)r;
    }
    close(fd);
    if (n < 16u) return;

    if (n >= 24u && buf[0] == 0x89u && buf[1] == 'P' && buf[2] == 'N' && buf[3] == 'G'
        && memcmp(buf + 12, "IHDR", 4u) == 0) {
        w = lss_be32(buf + 16);
        h = lss_be32(buf + 20);
    } else if (buf[0] == 0xFFu && buf[1] == 0xD8u) {
        size_t i = 2u;
        while (i + 3u < n) {
            if (buf[i] != 0xFFu) { i++; continue; }
            while (i < n && buf[i] == 0xFFu) i++;
            if (i >= n) break;
            unsigned char m = buf[i++];
            if (m == 0x01u || m == 0xD8u || (m >= 0xD0u && m <= 0xD7u)) continue;
            if (m == 0xD9u || m == 0xDAu) break;
            if (i + 1u >= n) break;
            size_t seg = ((size_t)buf[i] << 8) | (size_t)buf[i + 1u];
            if (seg < 2u || i + seg > n) break;
            bool sof = (m >= 0xC0u && m <= 0xC3u) || (m >= 0xC5u && m <= 0xC7u)
                    || (m >= 0xC9u && m <= 0xCBu) || (m >= 0xCDu && m <= 0xCFu);
            if (sof && seg >= 7u) {
                h = lss_be16(buf + i + 3u);
                w = lss_be16(buf + i + 5u);
                break;
            }
            i += seg;
        }
    } else if (n >= 30u && memcmp(buf, "RIFF", 4u) == 0 && memcmp(buf + 8, "WEBP", 4u) == 0) {
        if (memcmp(buf + 12, "VP8 ", 4u) == 0 && buf[23] == 0x9du && buf[24] == 0x01u && buf[25] == 0x2au) {
            w = (uint32_t)(lss_be16(buf + 26) & 0x3fffu);
            h = (uint32_t)(lss_be16(buf + 28) & 0x3fffu);
        } else if (memcmp(buf + 12, "VP8L", 4u) == 0 && buf[20] == 0x2fu) {
            uint32_t bits = lss_le32(buf + 21);
            w = (bits & 0x3fffu) + 1u;
            h = ((bits >> 14) & 0x3fffu) + 1u;
        } else if (memcmp(buf + 12, "VP8X", 4u) == 0) {
            w = ((uint32_t)buf[24] | ((uint32_t)buf[25] << 8) | ((uint32_t)buf[26] << 16)) + 1u;
            h = ((uint32_t)buf[27] | ((uint32_t)buf[28] << 8) | ((uint32_t)buf[29] << 16)) + 1u;
        }
    } else if (memcmp(buf, "GIF87a", 6u) == 0 || memcmp(buf, "GIF89a", 6u) == 0) {
        w = (uint32_t)buf[6] | ((uint32_t)buf[7] << 8);
        h = (uint32_t)buf[8] | ((uint32_t)buf[9] << 8);
    } else if (buf[0] == 'B' && buf[1] == 'M' && n >= 26u) {
        uint32_t hdr = lss_le32(buf + 14);
        if (hdr >= 40u) {
            int32_t bw = (int32_t)lss_le32(buf + 18);
            int32_t bh = (int32_t)lss_le32(buf + 22);
            if (bw > 0) w = (uint32_t)bw;
            if (bh < 0) bh = -bh;
            if (bh > 0) h = (uint32_t)bh;
        }
    } else if (buf[4] == 'f' && buf[5] == 't' && buf[6] == 'y' && buf[7] == 'p') {
        for (size_t i = 0; i + 16u <= n; i++) {
            if (buf[i] == 'i' && buf[i + 1] == 's' && buf[i + 2] == 'p' && buf[i + 3] == 'e') {
                uint32_t bw = lss_be32(buf + i + 8u);
                uint32_t bh = lss_be32(buf + i + 12u);
                if (bw > 0u && bh > 0u && bw < 100000u && bh < 100000u) {
                    w = bw;
                    h = bh;
                    break;
                }
            }
        }
    }
    if (w > 0u && h > 0u) {
        *w_out = w;
        *h_out = h;
    }
}

static char *lss_read_small_file(const char *path, size_t max_bytes, size_t *out_len) {
    if (out_len) *out_len = 0;
    int fd = open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW);
    if (fd < 0) return NULL;
    struct stat st;
    if (fstat(fd, &st) != 0 || !S_ISREG(st.st_mode) || st.st_size < 0 || (uint64_t)st.st_size > max_bytes) {
        close(fd);
        return NULL;
    }
    size_t sz = (size_t)st.st_size;
    char *buf = (char *)malloc(sz + 1u);
    if (!buf) { close(fd); return NULL; }
    size_t got = 0;
    while (got < sz) {
        ssize_t r = read(fd, buf + got, sz - got);
        if (r < 0) {
            if (errno == EINTR) continue;
            break;
        }
        if (r == 0) break;
        got += (size_t)r;
    }
    close(fd);
    buf[got] = 0;
    if (out_len) *out_len = got;
    return buf;
}

static bool lss_pictures_dir(const char *home, char *out, size_t cap) {
    const char *env_pic = getenv("XDG_PICTURES_DIR");
    if (env_pic && env_pic[0] == '/' && strlen(env_pic) < cap) {
        snprintf(out, cap, "%s", env_pic);
        return true;
    }
    const char *cfg = getenv("XDG_CONFIG_HOME");
    char path[1024];
    if (cfg && cfg[0] == '/') snprintf(path, sizeof(path), "%s/user-dirs.dirs", cfg);
    else snprintf(path, sizeof(path), "%s/.config/user-dirs.dirs", home);
    size_t len = 0;
    char *raw = lss_read_small_file(path, 65536u, &len);
    if (raw) {
        char *line = raw;
        while (*line) {
            char *nl = strchr(line, '\n');
            if (nl) *nl = 0;
            while (*line == ' ' || *line == '\t') line++;
            static const char kKey[] = "XDG_PICTURES_DIR=";
            if (strncmp(line, kKey, sizeof(kKey) - 1u) == 0) {
                char *v = line + sizeof(kKey) - 1u;
                while (*v == ' ' || *v == '\t') v++;
                while (*v == '"') v++;
                size_t vl = strlen(v);
                while (vl > 0 && (v[vl - 1] == '"' || v[vl - 1] == '\r' || v[vl - 1] == ' ' || v[vl - 1] == '\t')) v[--vl] = 0;
                char expanded[1024];
                if (strncmp(v, "$HOME", 5u) == 0) snprintf(expanded, sizeof(expanded), "%s%s", home, v + 5);
                else snprintf(expanded, sizeof(expanded), "%s", v);
                if (expanded[0] == '/' && strlen(expanded) < cap) {
                    snprintf(out, cap, "%s", expanded);
                    free(raw);
                    return true;
                }
            }
            if (!nl) break;
            line = nl + 1;
        }
        free(raw);
    }
    if (snprintf(out, cap, "%s/Pictures", home) >= (int)cap) return false;
    return true;
}

static bool lss_path_exists_dir(const char *path) {
    struct stat st;
    return stat(path, &st) == 0 && S_ISDIR(st.st_mode);
}

#define LSS_DIR_MAX 8u
#define LSS_DIR_CAP 512u

typedef struct {
    char path[LSS_DIR_CAP];
    bool all_images;
} LssDir;

typedef struct {
    LssDir items[LSS_DIR_MAX];
    size_t len;
} LssDirList;

static void lss_add_dir(LssDirList *dirs, const char *path, bool all_images) {
    if (!path || !path[0] || dirs->len >= LSS_DIR_MAX) return;
    for (size_t i = 0; i < dirs->len; i++) {
        if (strcmp(dirs->items[i].path, path) == 0) {
            if (all_images) dirs->items[i].all_images = true;
            return;
        }
    }
    if (strlen(path) >= sizeof(dirs->items[0].path)) return;
    snprintf(dirs->items[dirs->len].path, sizeof(dirs->items[0].path), "%s", path);
    dirs->items[dirs->len].all_images = all_images;
    dirs->len++;
}

static void lss_add_file(LssFile *files, size_t *len, size_t max, const char *path,
                         const char *name, const struct stat *st) {
    if (*len >= max || !path || !name || !name[0] || name[0] == '.') return;
    if (!lss_has_ext(name)) return;
    size_t plen = strlen(path);
    if (plen < 2u || path[0] != '/' || plen >= LSS_PATH_CAP) return;
    for (size_t i = 0; i < *len; i++) {
        if (strcmp(files[i].path, path) == 0) return;
    }
    if (strlen(name) >= LSS_NAME_CAP) return;
    LssFile *f = &files[*len];
    memset(f, 0, sizeof(*f));
    snprintf(f->path, sizeof(f->path), "%s", path);
    snprintf(f->name, sizeof(f->name), "%s", name);
    f->mtime_s = st->st_mtime > 0 ? (uint64_t)st->st_mtim.tv_sec : 0uLL;
    f->mtime_ns = st->st_mtim.tv_sec > 0
        ? (uint64_t)st->st_mtim.tv_sec * 1000000000uLL + (uint64_t)st->st_mtim.tv_nsec
        : 0uLL;
    f->size = st->st_size > 0 ? (uint64_t)st->st_size : 0uLL;
    lss_dimensions(path, &f->width, &f->height);
    (*len)++;
}

static int lss_cmp_file(const void *pa, const void *pb) {
    const LssFile *a = (const LssFile *)pa;
    const LssFile *b = (const LssFile *)pb;
    if (a->mtime_s != b->mtime_s) return a->mtime_s < b->mtime_s ? 1 : -1;
    if (a->mtime_ns != b->mtime_ns) return a->mtime_ns < b->mtime_ns ? 1 : -1;
    int c = strcasecmp(a->name, b->name);
    if (c != 0) return c;
    return strcmp(a->path, b->path);
}

static bool lss_discover(LssFile **out_files, size_t *out_len) {
    *out_files = NULL;
    *out_len = 0;
    const char *home = getenv("HOME");
    if (!home || !home[0]) return false;
    char home_clean[LSS_DIR_CAP];
    snprintf(home_clean, sizeof(home_clean), "%s", home);
    size_t hl = strlen(home_clean);
    while (hl > 1u && home_clean[hl - 1u] == '/') home_clean[--hl] = 0;

    LssDirList dirs;
    memset(&dirs, 0, sizeof(dirs));
    char pictures[LSS_DIR_CAP];
    if (!lss_pictures_dir(home_clean, pictures, sizeof(pictures))) {
        snprintf(pictures, sizeof(pictures), "%s/Pictures", home_clean);
    }
    size_t pl = strlen(pictures);
    while (pl > 1u && pictures[pl - 1u] == '/') pictures[--pl] = 0;
    char tmp[LSS_DIR_CAP];
    if (snprintf(tmp, sizeof(tmp), "%s/Screenshots", pictures) < (int)sizeof(tmp)) lss_add_dir(&dirs, tmp, true);
    if (snprintf(tmp, sizeof(tmp), "%s/screenshots", pictures) < (int)sizeof(tmp)) lss_add_dir(&dirs, tmp, true);
    if (snprintf(tmp, sizeof(tmp), "%s/Desktop/Screenshots", home_clean) < (int)sizeof(tmp)) lss_add_dir(&dirs, tmp, true);
    lss_add_dir(&dirs, pictures, false);
    if (snprintf(tmp, sizeof(tmp), "%s/Desktop", home_clean) < (int)sizeof(tmp)) lss_add_dir(&dirs, tmp, false);

    LssFile *files = (LssFile *)calloc(LSS_DISCOVER_MAX, sizeof(LssFile));
    if (!files) return false;
    size_t count = 0;
    for (size_t di = 0; di < dirs.len && count < LSS_DISCOVER_MAX; di++) {
        const LssDir *d = &dirs.items[di];
        if (!lss_path_exists_dir(d->path)) continue;
        DIR *dir = opendir(d->path);
        if (!dir) continue;
        struct dirent *de;
        while ((de = readdir(dir)) != NULL && count < LSS_DISCOVER_MAX) {
            const char *name = de->d_name;
            if (!name || !name[0] || name[0] == '.') continue;
            if (!lss_has_ext(name)) continue;
            if (!d->all_images && !lss_name_is_screenshot(name)) continue;
            char full[LSS_PATH_CAP];
            if (snprintf(full, sizeof(full), "%s/%s", d->path, name) >= (int)sizeof(full)) continue;
            struct stat st;
            if (lstat(full, &st) != 0 || !S_ISREG(st.st_mode) || st.st_size <= 0) continue;
            lss_add_file(files, &count, LSS_DISCOVER_MAX, full, name, &st);
        }
        closedir(dir);
    }
    if (count > 1u) qsort(files, count, sizeof(LssFile), lss_cmp_file);
    *out_files = files;
    *out_len = count;
    return true;
}

