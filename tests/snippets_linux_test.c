// Pure Linux snippet auto-expansion rule parsing and matching tests (no input devices needed).
#include "os_linux_snippets_core.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(cond) do { \
    if (!(cond)) { \
        fprintf(stderr, "FAIL %s:%d: %s\n", __FILE__, __LINE__, #cond); \
        exit(1); \
    } \
} while (0)

static bool buffer_has_match(const OsLinSnipRule *rules, size_t n, const char *typed, bool boundary_before, size_t *out_idx) {
    char buf[OS_LIN_SNIP_RING_CAP + 1u] = { 0 };
    size_t len = 0u;
    bool boundary = boundary_before;
    for (size_t i = 0; typed[i]; i++) {
        os_lin_snip_ring_append(buf, OS_LIN_SNIP_RING_CAP, &len, &boundary, &typed[i], 1u);
        for (size_t r = 0; r < n; r++) {
            if (os_lin_snip_rule_matches(&rules[r], buf, len, boundary)) {
                if (out_idx) *out_idx = r;
                return true;
            }
        }
    }
    return false;
}

static void test_parse_and_lengths(void) {
    const char *tsv =
        "SWITCHBLADE_SNIPPETS_V1\n"
        "# comment\n"
        ";sig\tThanks so much,\\n\\nBest\n"
        "draft\tdraft body\n"
        "a\ttoo short keyword\n"
        "mail\tName\\tSymbol\\tFrom\\tLine\\tTwo\n";
    OsLinSnipRule rules[OS_LIN_SNIP_MAX_RULES];
    memset(rules, 0, sizeof(rules));
    size_t n = os_lin_snip_rules_parse(tsv, strlen(tsv), rules, OS_LIN_SNIP_MAX_RULES);
    CHECK(n == 3u);
    int saw_draft = 0, saw_mail = 0, saw_sig = 0;
    for (size_t i = 0; i < n; i++) {
        if (strcmp(rules[i].keyword, "draft") == 0) {
            saw_draft = 1; CHECK(rules[i].needs_boundary);
        } else if (strcmp(rules[i].keyword, "mail") == 0) {
            saw_mail = 1; CHECK(strcmp(rules[i].tpl, "Name\tSymbol\tFrom\tLine\tTwo") == 0);
        } else if (strcmp(rules[i].keyword, ";sig") == 0) {
            saw_sig = 1; CHECK(!rules[i].needs_boundary);
            CHECK(strcmp(rules[i].tpl, "Thanks so much,\n\nBest") == 0);
        }
    }
    CHECK(saw_draft && saw_mail && saw_sig);
    os_lin_snip_rules_free(rules, n);
}

static void test_boundary_and_backspace(void) {
    const char *tsv = ";sig\tThanks\ndraft\tdraft body\n";
    OsLinSnipRule rules[OS_LIN_SNIP_MAX_RULES];
    memset(rules, 0, sizeof(rules));
    size_t n = os_lin_snip_rules_parse(tsv, strlen(tsv), rules, OS_LIN_SNIP_MAX_RULES);
    CHECK(n == 2u);
    size_t idx = 0u;
    CHECK(buffer_has_match(rules, n, ";sig", true, &idx));
    CHECK(strcmp(rules[idx].keyword, ";sig") == 0);
    CHECK(buffer_has_match(rules, n, "draft", true, &idx));
    CHECK(strcmp(rules[idx].keyword, "draft") == 0);
    CHECK(!buffer_has_match(rules, n, "xdraft", true, &idx));
    CHECK(buffer_has_match(rules, n, " draft", true, &idx));

    char buf[OS_LIN_SNIP_RING_CAP + 1u] = { 0 };
    size_t len = 0u;
    bool boundary = true;
    os_lin_snip_ring_append(buf, OS_LIN_SNIP_RING_CAP, &len, &boundary, ";si", 3u);
    os_lin_snip_ring_append(buf, OS_LIN_SNIP_RING_CAP, &len, &boundary, "g", 1u);
    CHECK(len == 4u);
    size_t sig_idx = n;
    for (size_t i = 0; i < n; i++) if (strcmp(rules[i].keyword, ";sig") == 0) sig_idx = i;
    CHECK(sig_idx < n);
    CHECK(os_lin_snip_rule_matches(&rules[sig_idx], buf, len, boundary));
    os_lin_snip_ring_backspace(buf, &len, &boundary);
    CHECK(len == 3u && strcmp(buf, ";si") == 0);

    os_lin_snip_rules_free(rules, n);
}

static void test_overflow_resets(void) {
    char buf[OS_LIN_SNIP_RING_CAP + 1u] = { 0 };
    size_t len = 0u;
    bool boundary = false;
    char chunk[65];
    memset(chunk, 'x', sizeof(chunk));
    chunk[64] = '\0';
    os_lin_snip_ring_append(buf, OS_LIN_SNIP_RING_CAP, &len, &boundary, chunk, 64u);
    os_lin_snip_ring_append(buf, OS_LIN_SNIP_RING_CAP, &len, &boundary, chunk, 64u);
    CHECK(len == OS_LIN_SNIP_RING_CAP);
    os_lin_snip_ring_append(buf, OS_LIN_SNIP_RING_CAP, &len, &boundary, "z", 1u);
    CHECK(len == 1u && strcmp(buf, "z") == 0);
}

int main(void) {
    test_parse_and_lengths();
    test_boundary_and_backspace();
    test_overflow_resets();
    puts("snippets_linux_test: ok");
    return 0;
}
