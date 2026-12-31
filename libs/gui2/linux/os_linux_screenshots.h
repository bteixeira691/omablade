// Async Linux screenshot discovery + OCR text search for Search Screenshots.
// Included by os_linux_scripts_tools.c and the standalone Linux screenshot test harness.
#pragma once

#include "os_linux_screenshots_scan.h"

// ---- OCR cache -------------------------------------------------------------

static void lss_cache_free(LssCache *c) {
    for (size_t i = 0; i < c->len; i++) {
        free(c->items[i].path);
        free(c->items[i].text);
    }
    free(c->items);
    memset(c, 0, sizeof(*c));
}

static char *lss_unescape_field(const char *s, size_t n) {
    char *out = (char *)malloc(n + 1u);
    if (!out) return NULL;
    size_t o = 0;
    for (size_t i = 0; i < n; i++) {
        char c = s[i];
        if (c == '\\' && i + 1u < n) {
            char e = s[i + 1u];
            if (e == 't') { out[o++] = '\t'; i++; continue; }
            if (e == 'n') { out[o++] = '\n'; i++; continue; }
            if (e == 'r') { out[o++] = '\r'; i++; continue; }
            if (e == '\\') { out[o++] = '\\'; i++; continue; }
        }
        out[o++] = c;
    }
    out[o] = 0;
    return out;
}

static bool lss_cache_path(char *out, size_t cap) {
    const char *sb = getenv("SWITCHBLADE_HOME");
    if (sb && sb[0] == '/') {
        int n = snprintf(out, cap, "%s/cache/screenshots-ocr.tsv", sb);
        return n > 0 && (size_t)n < cap;
    }
    const char *home = getenv("HOME");
    if (!home || !home[0]) return false;
    int n = snprintf(out, cap, "%s/.cache/switchblade/screenshots-ocr.tsv", home);
    return n > 0 && (size_t)n < cap;
}

static void lss_cache_set(LssCache *c, const char *path, uint64_t mtime_s, uint64_t mtime_ns,
                          uint64_t size, const char *text) {
    if (!path || !path[0]) return;
    for (size_t i = 0; i < c->len; i++) {
        if (strcmp(c->items[i].path, path) == 0) {
            char *nt = strdup(text ? text : "");
            if (!nt) return;
            free(c->items[i].text);
            c->items[i].text = nt;
            c->items[i].mtime_s = mtime_s;
            c->items[i].mtime_ns = mtime_ns;
            c->items[i].size = size;
            return;
        }
    }
    if (c->len >= LSS_CACHE_MAX_ENTRIES) return;
    if (c->len == c->cap) {
        size_t ncap = c->cap ? c->cap * 2u : 64u;
        if (ncap > LSS_CACHE_MAX_ENTRIES) ncap = LSS_CACHE_MAX_ENTRIES;
        LssCacheEntry *ni = (LssCacheEntry *)realloc(c->items, ncap * sizeof(LssCacheEntry));
        if (!ni) return;
        c->items = ni;
        c->cap = ncap;
    }
    char *np = strdup(path);
    char *nt = strdup(text ? text : "");
    if (!np || !nt) { free(np); free(nt); return; }
    c->items[c->len].path = np;
    c->items[c->len].text = nt;
    c->items[c->len].mtime_s = mtime_s;
    c->items[c->len].mtime_ns = mtime_ns;
    c->items[c->len].size = size;
    c->len++;
}

static void lss_cache_load(const char *path, LssCache *c) {
    memset(c, 0, sizeof(*c));
    if (!path || !path[0]) return;
    size_t len = 0;
    char *raw = lss_read_small_file(path, LSS_CACHE_MAX_BYTES, &len);
    if (!raw) return;
    char *line = raw;
    while (*line) {
        char *nl = strchr(line, '\n');
        if (nl) *nl = 0;
        char *trim = line;
        while (*trim == ' ' || *trim == '\t' || *trim == '\r') trim++;
        if (*trim == '#' || !*trim) {
            if (!nl) break;
            line = nl + 1;
            continue;
        }
        char *f[5] = { trim, NULL, NULL, NULL, NULL };
        int nf = 0;
        char *p = trim;
        while (*p && nf < 4) {
            char *tab = strchr(p, '\t');
            if (!tab) break;
            *tab = 0;
            f[++nf] = tab + 1;
            p = tab + 1;
        }
        if (nf == 4) {
            char *e1 = NULL, *e2 = NULL, *e3 = NULL;
            unsigned long long ms = strtoull(f[0], &e1, 10);
            unsigned long long mns = strtoull(f[1], &e2, 10);
            unsigned long long sz = strtoull(f[2], &e3, 10);
            if (e1 && *e1 == 0 && e2 && *e2 == 0 && e3 && *e3 == 0 && f[3][0] == '/') {
                char *up = lss_unescape_field(f[3], strlen(f[3]));
                char *ut = lss_unescape_field(f[4], strlen(f[4]));
                if (up && ut) lss_cache_set(c, up, (uint64_t)ms, (uint64_t)mns, (uint64_t)sz, ut);
                free(up);
                free(ut);
            }
        }
        if (!nl) break;
        line = nl + 1;
    }
    free(raw);
}

static const char *lss_cache_get(const LssCache *c, const LssFile *f) {
    for (size_t i = 0; i < c->len; i++) {
        const LssCacheEntry *e = &c->items[i];
        if (e->mtime_s == f->mtime_s && e->mtime_ns == f->mtime_ns && e->size == f->size
            && strcmp(e->path, f->path) == 0) {
            return e->text ? e->text : "";
        }
    }
    return NULL;
}

static void lss_cache_save(const char *cache_path, const LssCache *c) {
    if (!cache_path || !cache_path[0]) return;
    LssBuf b = {0};
    lss_buf_puts(&b, "# switchblade screenshot ocr cache v1\n");
    for (size_t i = 0; i < c->len; i++) {
        const LssCacheEntry *e = &c->items[i];
        lss_buf_u64(&b, e->mtime_s);
        lss_buf_puts(&b, "\t");
        lss_buf_u64(&b, e->mtime_ns);
        lss_buf_puts(&b, "\t");
        lss_buf_u64(&b, e->size);
        lss_buf_puts(&b, "\t");
        lss_buf_escape(&b, e->path ? e->path : "");
        lss_buf_puts(&b, "\t");
        lss_buf_escape(&b, e->text ? e->text : "");
        lss_buf_puts(&b, "\n");
    }
    if (!b.oom && b.len > 0) {
        (void)gui2_linux_write_private_bytes(cache_path, (const uint8_t *)b.data, b.len);
    }
    lss_buf_free(&b);
}

// ---- OCR + query matching --------------------------------------------------

static bool lss_query_matches(const char *name, const char *ocr, const char *query) {
    const char *p = query;
    bool any = false;
    while (*p) {
        while (*p == ' ' || *p == '\t' || *p == '\r' || *p == '\n') p++;
        if (!*p) break;
        const char *start = p;
        while (*p && *p != ' ' && *p != '\t' && *p != '\r' && *p != '\n') p++;
        char tok[LSS_QUERY_MAX + 1u];
        size_t n = (size_t)(p - start);
        if (n >= sizeof(tok)) n = sizeof(tok) - 1u;
        memcpy(tok, start, n);
        tok[n] = 0;
        any = true;
        if (!lss_ci_has(name ? name : "", tok) && !lss_ci_has(ocr ? ocr : "", tok)) return false;
    }
    return any;
}

static bool lss_ocr_file(const char *path, const char *lang_spec, bool have_langs, int timeout_ms,
                         char *out, size_t cap) {
    if (!path || !out || cap < 2u || timeout_ms <= 0) return false;
    char *argv[10];
    int ac = 0;
    argv[ac++] = (char *)"tesseract";
    argv[ac++] = (char *)path;
    argv[ac++] = (char *)"stdout";
    if (have_langs && lang_spec && lang_spec[0]) {
        argv[ac++] = (char *)"-l";
        argv[ac++] = (char *)lang_spec;
    }
    argv[ac++] = (char *)"--psm";
    argv[ac++] = (char *)"6";
    argv[ac] = NULL;
    Gui2LinuxChildOpts opts = { .timeout_ms = timeout_ms, .merge_stderr = false, .drain_to_eof = true };
    int code = 127;
    size_t n = gui2_linux_run_child(argv, &opts, out, cap, &code);
    if (code != 0) {
        out[0] = 0;
        return false;
    }
    if (n >= cap) n = cap - 1u;
    out[n] = 0;
    os_lin_trim_clean(out);
    return true;
}

static int lss_build_payload(uint64_t seq, const char *raw_query, char **out_payload, size_t *out_len) {
    *out_payload = NULL;
    *out_len = 0;
    char query[LSS_QUERY_MAX + 1u];
    snprintf(query, sizeof(query), "%s", raw_query ? raw_query : "");
    char *qs = query;
    while (*qs == ' ' || *qs == '\t' || *qs == '\r' || *qs == '\n') qs++;
    size_t ql = strlen(qs);
    while (ql > 0 && (qs[ql - 1u] == ' ' || qs[ql - 1u] == '\t' || qs[ql - 1u] == '\r' || qs[ql - 1u] == '\n')) qs[--ql] = 0;
    bool is_search = ql > 0u;

    LssFile *files = NULL;
    size_t count = 0;
    if (!lss_discover(&files, &count)) {
        LssBuf err = {0};
        lss_buf_puts(&err, "ERR\t");
        lss_buf_u64(&err, seq);
        lss_buf_puts(&err, "\tunavailable\n");
        if (err.oom) { lss_buf_free(&err); return 0; }
        *out_payload = err.data;
        *out_len = err.len;
        return 1;
    }

    LssBuf rows = {0};
    size_t kept = 0;
    const size_t max_rows = LSS_OUT_LIMIT;

    if (!is_search) {
        for (size_t i = 0; i < count && kept < max_rows; i++) {
            LssFile *f = &files[i];
            LssBuf row = {0};
            lss_buf_puts(&row, "R\t");
            lss_buf_u64(&row, f->mtime_s);
            lss_buf_puts(&row, "\t");
            lss_buf_u64(&row, f->width);
            lss_buf_puts(&row, "\t");
            lss_buf_u64(&row, f->height);
            lss_buf_puts(&row, "\t");
            lss_buf_u64(&row, f->size);
            lss_buf_puts(&row, "\t");
            lss_buf_field(&row, f->name);
            lss_buf_puts(&row, "\t");
            lss_buf_field(&row, f->path);
            lss_buf_puts(&row, "\n");
            if (!row.oom && rows.len + row.len + 128u < LSS_BUF_CAP) {
                lss_buf_append(&rows, row.data, row.len);
                kept++;
            }
            lss_buf_free(&row);
            if (rows.len + 2048u >= LSS_BUF_CAP) break;
        }
    } else {
        char cache_path[1024];
        bool have_cache_path = lss_cache_path(cache_path, sizeof(cache_path));
        LssCache cache;
        lss_cache_load(have_cache_path ? cache_path : "", &cache);
        bool cache_dirty = false;
        size_t dirty_ocr = 0;
        bool have_tess = os_lin_has_cmd("tesseract");
        bool have_langs = false;
        char lang_spec[OS_LIN_OCR_SPEC_CAP] = { 0 };
        if (have_tess) {
            have_langs = os_lin_ocr_detect_langs(lang_spec, sizeof(lang_spec));
        }
        uint64_t deadline_ns = os_lin_mono_ns() + (uint64_t)LSS_OCR_TOTAL_MS * 1000000uLL;
        size_t ocr_runs = 0;
        char ocr_buf[LSS_OCR_TEXT_CAP];
        bool cancelled = false;

        for (size_t i = 0; i < count && kept < max_rows; i++) {
            if ((uint64_t)atomic_load(&g_lss_active_seq) != seq) { cancelled = true; break; }
            LssFile *f = &files[i];
            const char *text = lss_cache_get(&cache, f);
            if (!text) {
                text = "";
                if (have_tess && ocr_runs < LSS_OCR_MAX_FILES) {
                    uint64_t now_ns = os_lin_mono_ns();
                    if (deadline_ns > now_ns) {
                        uint64_t remain_ms = (deadline_ns - now_ns) / 1000000uLL;
                        int timeout = remain_ms > (uint64_t)LSS_OCR_FILE_MS ? LSS_OCR_FILE_MS : (int)remain_ms;
                        if (timeout < 1) timeout = 1;
                        ocr_buf[0] = 0;
                        if (lss_ocr_file(f->path, lang_spec, have_langs, timeout, ocr_buf, sizeof(ocr_buf))) {
                            lss_cache_set(&cache, f->path, f->mtime_s, f->mtime_ns, f->size, ocr_buf);
                            text = lss_cache_get(&cache, f);
                            if (!text) text = "";
                            cache_dirty = true;
                            ocr_runs++;
                            dirty_ocr++;
                            if (dirty_ocr >= 8u && have_cache_path) {
                                lss_cache_save(cache_path, &cache);
                                dirty_ocr = 0;
                            }
                        } else {
                            ocr_runs++;
                        }
                    }
                }
            }
            if (lss_query_matches(f->name, text, qs)) {
                LssBuf row = {0};
                lss_buf_puts(&row, "R\t");
                lss_buf_u64(&row, f->mtime_s);
                lss_buf_puts(&row, "\t");
                lss_buf_u64(&row, f->width);
                lss_buf_puts(&row, "\t");
                lss_buf_u64(&row, f->height);
                lss_buf_puts(&row, "\t");
                lss_buf_u64(&row, f->size);
                lss_buf_puts(&row, "\t");
                lss_buf_field(&row, f->name);
                lss_buf_puts(&row, "\t");
                lss_buf_field(&row, f->path);
                lss_buf_puts(&row, "\n");
                if (!row.oom && rows.len + row.len + 128u < LSS_BUF_CAP) {
                    lss_buf_append(&rows, row.data, row.len);
                    kept++;
                }
                lss_buf_free(&row);
                if (rows.len + 2048u >= LSS_BUF_CAP) break;
            }
        }
        if ((uint64_t)atomic_load(&g_lss_active_seq) != seq) cancelled = true;
        if (cache_dirty && have_cache_path) lss_cache_save(cache_path, &cache);
        lss_cache_free(&cache);
        if (cancelled) {
            free(files);
            lss_buf_free(&rows);
            return -1;
        }
    }

    free(files);
    LssBuf out = {0};
    lss_buf_puts(&out, "OK\t");
    lss_buf_u64(&out, seq);
    lss_buf_puts(&out, is_search ? "\tsearch\t" : "\trecent\t");
    lss_buf_u64(&out, kept);
    lss_buf_puts(&out, "\n");
    if (rows.len > 0) lss_buf_append(&out, rows.data, rows.len);
    lss_buf_free(&rows);
    if (out.oom) { lss_buf_free(&out); return 0; }
    *out_payload = out.data;
    *out_len = out.len;
    return 1;
}

static void *lss_worker_thread(void *arg) {
    (void)arg;
    for (;;) {
        pthread_mutex_lock(&g_lss_mu);
        if (!g_lss_have_req) {
            g_lss_worker_running = false;
            pthread_mutex_unlock(&g_lss_mu);
            return NULL;
        }
        uint64_t seq = g_lss_req_seq;
        char query[LSS_QUERY_MAX + 1u];
        memcpy(query, g_lss_req_query, sizeof(query));
        g_lss_have_req = false;
        pthread_mutex_unlock(&g_lss_mu);
        if ((uint64_t)atomic_load(&g_lss_active_seq) != seq) continue;
        char *payload = NULL;
        size_t plen = 0;
        int rc = lss_build_payload(seq, query, &payload, &plen);
        if (rc == 1 && payload && (uint64_t)atomic_load(&g_lss_active_seq) == seq) {
            pthread_mutex_lock(&g_lss_mu);
            if ((uint64_t)atomic_load(&g_lss_active_seq) == seq) {
                size_t n = plen < LSS_BUF_CAP ? plen : LSS_BUF_CAP;
                if (n > 0) memcpy(g_lss_buf, payload, n);
                g_lss_len = n;
            }
            pthread_mutex_unlock(&g_lss_mu);
        }
        free(payload);
    }
}

uint64_t switchblade_mac_screenshots_search(uint64_t host, uint64_t seq, const uint8_t *query, uint64_t query_len) {
    (void)host;
    if (seq == 0uLL) {
        atomic_store(&g_lss_active_seq, 0uLL);
        pthread_mutex_lock(&g_lss_mu);
        g_lss_have_req = false;
        g_lss_len = 0;
        pthread_mutex_unlock(&g_lss_mu);
        return 1u;
    }
    char qbuf[LSS_QUERY_MAX + 1u];
    qbuf[0] = 0;
    if (query_len > 0u) {
        if (!query) return 0u;
        size_t n = gui2_linux_utf8_floor(query, (size_t)query_len, LSS_QUERY_MAX);
        if (n > 0) memcpy(qbuf, query, n);
        qbuf[n] = 0;
    }
    atomic_store(&g_lss_active_seq, seq);
    pthread_mutex_lock(&g_lss_mu);
    g_lss_have_req = true;
    g_lss_req_seq = seq;
    memcpy(g_lss_req_query, qbuf, strlen(qbuf) + 1u);
    g_lss_len = 0;
    bool spawn = !g_lss_worker_running;
    if (spawn) g_lss_worker_running = true;
    pthread_mutex_unlock(&g_lss_mu);
    if (spawn) {
        pthread_t th;
        if (pthread_create(&th, NULL, lss_worker_thread, NULL) != 0) {
            pthread_mutex_lock(&g_lss_mu);
            g_lss_worker_running = false;
            if (g_lss_req_seq == seq) g_lss_have_req = false;
            pthread_mutex_unlock(&g_lss_mu);
            return 0u;
        }
        pthread_detach(th);
    }
    return 1u;
}

uint64_t switchblade_mac_screenshots_read(uint64_t host, uint8_t *buf, uint64_t cap) {
    (void)host;
    if (!buf || cap == 0u) return 0u;
    pthread_mutex_lock(&g_lss_mu);
    size_t n = gui2_linux_utf8_floor((const uint8_t *)g_lss_buf, g_lss_len, (size_t)cap);
    if (n > 0) memcpy(buf, g_lss_buf, n);
    g_lss_len = 0;
    pthread_mutex_unlock(&g_lss_mu);
    return (uint64_t)n;
}
