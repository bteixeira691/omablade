// Headless C11 unit tests for Linux interface font family selection (text_linux_family.c).
#include "text_linux_family.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

static void set_str(const char *s, bool expect_ok) {
    bool ok = sb_text_family_set((const uint8_t *)s, strlen(s));
    assert(ok == expect_ok);
}

int main(void) {
    // 1. Default (empty) loads bundled/system default and reports "Inter".
    uint32_t g0 = sb_text_family_gen();
    set_str("", true);
    assert(sb_text_family_gen() == g0); // no-op from initial default

    SbTextFaces def_faces;
    uint32_t loaded_g0 = sb_text_faces_load(&def_faces);
    assert(loaded_g0 == g0);
    assert(def_faces.sans_reg.path[0] != '\0');
    char drawn[SB_TEXT_FAMILY_MAX + 1u] = { 0 };
    sb_text_family_drawn(drawn, sizeof(drawn));
    assert(strcmp(drawn, "Inter") == 0);

    // 2. Switching to "monospace" (omarchy) bumps gen and aligns sans/mono/serif faces.
    set_str("monospace", true);
    uint32_t g1 = sb_text_family_gen();
    assert(g1 == g0 + 1u);

    // Calling again with the same family succeeds (no-op) without bumping gen.
    set_str("monospace", true);
    assert(sb_text_family_gen() == g1);

    SbTextFaces mono_faces;
    uint32_t loaded_g1 = sb_text_faces_load(&mono_faces);
    assert(loaded_g1 == g1);
    assert(mono_faces.sans_reg.path[0] != '\0');
    assert(strcmp(mono_faces.sans_reg.path, mono_faces.mono_reg.path) == 0);
    assert(strcmp(mono_faces.sans_reg.path, mono_faces.serif_reg.path) == 0);
    sb_text_family_drawn(drawn, sizeof(drawn));
    assert(drawn[0] != '\0');

    // 3. Invalid inputs (overlong, NULL with non-zero len, embedded NUL) return false without bumping gen.
    uint8_t too_long[SB_TEXT_FAMILY_MAX + 2u];
    memset(too_long, 'a', sizeof(too_long));
    assert(!sb_text_family_set(too_long, SB_TEXT_FAMILY_MAX + 1u));
    assert(!sb_text_family_set(NULL, 4u));
    const uint8_t with_nul[4] = { 'A', '\0', 'B', 'C' };
    assert(!sb_text_family_set(with_nul, 4u));
    assert(sb_text_family_gen() == g1);

    // 4. Uninstalled family name falls back cleanly to default ("Inter").
    set_str("__nonexistent_omablade_font_999__", true);
    uint32_t g2 = sb_text_family_gen();
    assert(g2 == g1 + 1u);

    SbTextFaces missing_faces;
    uint32_t loaded_g2 = sb_text_faces_load(&missing_faces);
    assert(loaded_g2 == g2);
    assert(strcmp(missing_faces.sans_reg.path, def_faces.sans_reg.path) == 0);
    sb_text_family_drawn(drawn, sizeof(drawn));
    assert(strcmp(drawn, "Inter") == 0);

    // 5. Resetting back to default bumps gen and restores default.
    set_str("", true);
    uint32_t g3 = sb_text_family_gen();
    assert(g3 == g2 + 1u);
    SbTextFaces back_faces;
    assert(sb_text_faces_load(&back_faces) == g3);
    assert(strcmp(back_faces.sans_reg.path, def_faces.sans_reg.path) == 0);

    printf("font_family_linux_test: OK\n");
    return 0;
}
