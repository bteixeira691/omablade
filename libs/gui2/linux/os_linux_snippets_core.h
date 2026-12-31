// Pure snippet-rule parsing and keyboard-buffer matching for Linux global auto-expansion.
// Kept header-only so the standalone Linux host tests can cover it without a compositor.
#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#define OS_LIN_SNIP_RING_CAP     128u
#define OS_LIN_SNIP_KW_MAX_BYTES 64u
#define OS_LIN_SNIP_KW_MAX_UTF16 32u
#define OS_LIN_SNIP_TPL_MAX      16384u
#define OS_LIN_SNIP_MAX_RULES    512u

typedef struct {
    char    *keyword;
    size_t   kw_bytes;
    uint32_t kw_utf16;
    bool     needs_boundary;
    char    *tpl;
    size_t   tpl_len;
} OsLinSnipRule;

static inline bool os_lin_snip_ascii_word(unsigned char c) {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9');
}

// Decode one UTF-8 scalar at buf[0..len], returning its byte length (1 on malformed input).
static inline size_t os_lin_snip_utf8_step(const char *buf, size_t len, uint32_t *cp_out) {
    if (!buf || len == 0u) { if (cp_out) *cp_out = 0u; return 0u; }
    unsigned char b0 = (unsigned char)buf[0];
    unsigned char b1 = len > 1u ? (unsigned char)buf[1] : 0u;
    unsigned char b2 = len > 2u ? (unsigned char)buf[2] : 0u;
    unsigned char b3 = len > 3u ? (unsigned char)buf[3] : 0u;
    if (b0 < 0x80u) { if (cp_out) *cp_out = b0; return 1u; }
    if ((b0 & 0xE0u) == 0xC0u && len >= 2u && (b1 & 0xC0u) == 0x80u) {
        uint32_t cp = ((uint32_t)(b0 & 0x1Fu) << 6) | (uint32_t)(b1 & 0x3Fu);
        if (cp >= 0x80u) { if (cp_out) *cp_out = cp; return 2u; }
    } else if ((b0 & 0xF0u) == 0xE0u && len >= 3u && (b1 & 0xC0u) == 0x80u && (b2 & 0xC0u) == 0x80u) {
        uint32_t cp = ((uint32_t)(b0 & 0x0Fu) << 12) | ((uint32_t)(b1 & 0x3Fu) << 6) | (uint32_t)(b2 & 0x3Fu);
        if (cp >= 0x800u) { if (cp_out) *cp_out = cp; return 3u; }
    } else if ((b0 & 0xF8u) == 0xF0u && len >= 4u && (b1 & 0xC0u) == 0x80u &&
               (b2 & 0xC0u) == 0x80u && (b3 & 0xC0u) == 0x80u) {
        uint32_t cp = ((uint32_t)(b0 & 0x07u) << 18) | ((uint32_t)(b1 & 0x3Fu) << 12) |
                      ((uint32_t)(b2 & 0x3Fu) << 6) | (uint32_t)(b3 & 0x3Fu);
        if (cp >= 0x10000u && cp <= 0x10FFFFu) { if (cp_out) *cp_out = cp; return 4u; }
    }
    if (cp_out) *cp_out = b0;
    return 1u;
}

static inline uint32_t os_lin_snip_utf16_len(const char *s, size_t n) {
    uint32_t out = 0u;
    size_t i = 0u;
    while (i < n) {
        uint32_t cp = 0u;
        size_t step = os_lin_snip_utf8_step(s + i, n - i, &cp);
        if (step == 0u) break;
        out += cp > 0xFFFFu ? 2u : 1u;
        i += step;
    }
    return out;
}

static inline bool os_lin_snip_cp_is_word(uint32_t cp) {
    if (cp < 0x80u) return os_lin_snip_ascii_word((unsigned char)cp);
    return true;
}

static inline bool os_lin_snip_utf8_last_word(const char *buf, size_t len) {
    if (!buf || len == 0u) return false;
    size_t start = len - 1u;
    while (start > 0u && (((unsigned char)buf[start] & 0xC0u) == 0x80u) && (len - start) < 4u) start--;
    uint32_t cp = 0u;
    (void)os_lin_snip_utf8_step(buf + start, len - start, &cp);
    return os_lin_snip_cp_is_word(cp);
}

static inline bool os_lin_snip_prev_word(const char *buf, size_t pos) {
    if (!buf || pos == 0u) return false;
    size_t start = pos - 1u;
    while (start > 0u && (((unsigned char)buf[start] & 0xC0u) == 0x80u) && (pos - start) < 4u) start--;
    uint32_t cp = 0u;
    (void)os_lin_snip_utf8_step(buf + start, pos - start, &cp);
    return os_lin_snip_cp_is_word(cp);
}

static inline size_t os_lin_snip_utf8_prev(const char *buf, size_t len) {
    if (!buf || len == 0u) return 0u;
    size_t start = len - 1u;
    while (start > 0u && (((unsigned char)buf[start] & 0xC0u) == 0x80u) && (len - start) < 4u) start--;
    return start;
}

// Append bytes to the rolling buffer; overflow resets the buffer while preserving boundary state.
static inline void os_lin_snip_ring_append(char *buf, size_t cap, size_t *len, bool *boundary, const char *add, size_t add_len) {
    if (!buf || !len || !boundary || !add || add_len == 0u || cap == 0u) return;
    if (add_len > cap) { *len = 0u; *boundary = true; return; }
    if (*len + add_len > cap) {
        *boundary = !os_lin_snip_utf8_last_word(buf, *len);
        *len = 0u;
    }
    memcpy(buf + *len, add, add_len);
    *len += add_len;
    buf[*len] = '\0';
}

static inline void os_lin_snip_ring_backspace(char *buf, size_t *len, bool *boundary) {
    if (!buf || !len || *len == 0u) return;
    size_t start = os_lin_snip_utf8_prev(buf, *len);
    *len = start;
    buf[*len] = '\0';
    if (*len == 0u) *boundary = true;
    (void)boundary;
}

static inline bool os_lin_snip_rule_matches(const OsLinSnipRule *r, const char *buf, size_t len, bool boundary_before) {
    if (!r || !r->keyword || r->kw_bytes == 0u || !buf || len < r->kw_bytes) return false;
    size_t start = len - r->kw_bytes;
    if (memcmp(buf + start, r->keyword, r->kw_bytes) != 0) return false;
    if (!r->needs_boundary) return true;
    if (start == 0u) return boundary_before;
    return !os_lin_snip_prev_word(buf, start);
}

static inline void os_lin_snip_rules_free(OsLinSnipRule *rules, size_t count) {
    if (!rules) return;
    for (size_t i = 0; i < count; i++) {
        free(rules[i].keyword);
        free(rules[i].tpl);
        memset(&rules[i], 0, sizeof(rules[i]));
    }
}

static inline char *os_lin_snip_dup(const char *s, size_t n) {
    char *out = (char *)malloc(n + 1u);
    if (!out) return NULL;
    if (n) memcpy(out, s, n);
    out[n] = '\0';
    return out;
}

// Unescape the snippet TSV field encoding: \\, \t, \n, \r; other escapes stay literal.
static inline char *os_lin_snip_unescape(const char *src, size_t len) {
    char *out = (char *)malloc(len + 1u);
    if (!out) return NULL;
    size_t o = 0u;
    for (size_t i = 0; i < len; i++) {
        if (src[i] == '\\' && i + 1u < len) {
            char nx = src[i + 1u];
            if (nx == 't') { out[o++] = '\t'; i++; continue; }
            if (nx == 'n') { out[o++] = '\n'; i++; continue; }
            if (nx == 'r') { out[o++] = '\r'; i++; continue; }
            if (nx == '\\') { out[o++] = '\\'; i++; continue; }
        }
        out[o++] = src[i];
    }
    out[o] = '\0';
    return out;
}

static inline const char *os_lin_snip_trim_span(const char *s, size_t *len) {
    if (!s || !len) return s;
    size_t a = 0u, b = *len;
    while (a < b && (s[a] == ' ' || s[a] == '\t' || s[a] == '\r' || s[a] == '\n')) a++;
    while (b > a && (s[b - 1u] == ' ' || s[b - 1u] == '\t' || s[b - 1u] == '\r' || s[b - 1u] == '\n')) b--;
    *len = b - a;
    return s + a;
}

// Parse the same TSV contract as snippets_sync: keyword<TAB>template (or 4-column snippet rows).
// Returns the number of rules stored in `rules` (0 on empty input or parse failure).
static inline size_t os_lin_snip_rules_parse(const char *tsv, size_t tsv_len, OsLinSnipRule *rules, size_t max_rules) {
    if (!tsv || tsv_len == 0u || !rules || max_rules == 0u) return 0u;
    size_t count = 0u;
    size_t pos = 0u;
    while (pos < tsv_len && count < max_rules) {
        size_t end = pos;
        while (end < tsv_len && tsv[end] != '\n') end++;
        size_t line_len = end - pos;
        if (line_len > 0u && tsv[pos + line_len - 1u] == '\r') line_len--;
        const char *line = tsv + pos;
        size_t trimmed_len = line_len;
        const char *trimmed = os_lin_snip_trim_span(line, &trimmed_len);
        if (trimmed_len > 0u && trimmed[0] != '#') {
            bool is_header = trimmed_len == 23u && memcmp(trimmed, "SWITCHBLADE_SNIPPETS_V1", 23u) == 0;
            if (!is_header && !(trimmed_len == 12u && memcmp(trimmed, "KNIFE_SNIPPETS_V1", 17u) == 0)) {
                // Split up to 8 columns.
                const char *col[8];
                size_t clen[8];
                size_t ncol = 0u, start = 0u;
                for (size_t i = 0; i <= line_len && ncol < 8u; i++) {
                    if (i == line_len || line[i] == '\t') {
                        col[ncol] = line + start;
                        clen[ncol] = i - start;
                        ncol++;
                        start = i + 1u;
                    }
                }
                if (ncol >= 2u) {
                    size_t kw_len = clen[0];
                    const char *kw_src = os_lin_snip_trim_span(col[0], &kw_len);
                    char *kw = os_lin_snip_unescape(kw_src, kw_len);
                    char *tpl = NULL;
                    if (ncol == 2u || ncol == 3u) {
                        tpl = os_lin_snip_unescape(col[1], clen[1]);
                    } else if (ncol >= 4u) {
                        // Snippet-store rows: keyword, name, symbol, content (+ raw tabs).
                        size_t extra = 0u;
                        for (size_t k = 4u; k < ncol; k++) extra += clen[k] + 1u;
                        size_t src_len = clen[3] + extra;
                        char *raw = (char *)malloc(src_len + 1u);
                        if (raw) {
                            size_t o = 0u;
                            memcpy(raw, col[3], clen[3]);
                            o = clen[3];
                            for (size_t k = 4u; k < ncol; k++) {
                                char *piece = os_lin_snip_unescape(col[k], clen[k]);
                                if (piece) {
                                    raw[o++] = '\t';
                                    size_t pl = strlen(piece);
                                    memcpy(raw + o, piece, pl);
                                    o += pl;
                                    free(piece);
                                }
                            }
                            raw[o] = '\0';
                            tpl = raw;
                        }
                    }
                    if (kw && tpl) {
                        size_t kw_bytes = strlen(kw);
                        uint32_t kw_u16 = os_lin_snip_utf16_len(kw, kw_bytes);
                        size_t tpl_len = strlen(tpl);
                        if (kw_bytes >= 2u && kw_bytes <= OS_LIN_SNIP_KW_MAX_BYTES &&
                            kw_u16 >= 2u && kw_u16 <= OS_LIN_SNIP_KW_MAX_UTF16 &&
                            tpl_len > 0u && tpl_len <= OS_LIN_SNIP_TPL_MAX) {
                            rules[count].keyword = kw;
                            rules[count].kw_bytes = kw_bytes;
                            rules[count].kw_utf16 = kw_u16;
                            uint32_t first_cp = 0u;
                            size_t first_step = os_lin_snip_utf8_step(kw, kw_bytes, &first_cp);
                            rules[count].needs_boundary = os_lin_snip_cp_is_word(first_cp);
                            (void)first_step;
                            rules[count].tpl = tpl;
                            rules[count].tpl_len = tpl_len;
                            count++;
                            kw = NULL;
                            tpl = NULL;
                        }
                    }
                    free(kw);
                    free(tpl);
                }
            }
        }
        pos = end + 1u;
    }
    // Longest keyword first so overlapping rules prefer the most specific match.
    for (size_t i = 1u; i < count; i++) {
        OsLinSnipRule cur = rules[i];
        size_t j = i;
        while (j > 0u && rules[j - 1u].kw_bytes < cur.kw_bytes) {
            rules[j] = rules[j - 1u];
            j--;
        }
        rules[j] = cur;
    }
    return count;
}
