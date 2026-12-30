// Linux corner_radius helpers: Hyprland's rounding answer, the corner limit, and which records
// the clamp skips.
#define _GNU_SOURCE
#include "omarchy_linux.h"
#include <stdio.h>

#define CHECK(cond) do { if (!(cond)) { fprintf(stderr, "FAIL: %s:%d %s\n", __FILE__, __LINE__, #cond); exit(1); } } while (0)

int main(void) {
    CHECK(sb_omarchy_parse_rounding("{\"option\": \"decoration:rounding\", \"int\": 0, \"set\": true }") == 0);
    CHECK(sb_omarchy_parse_rounding("{\"int\":12}") == 12);
    CHECK(sb_omarchy_parse_rounding("{\"int\": -4}") == -1);
    CHECK(sb_omarchy_parse_rounding("no such option") == -1 && sb_omarchy_parse_rounding(NULL) == -1);

    CHECK(sb_style_corner_limit(22.0f, 0, 1.0f) == 22.0f && sb_style_corner_limit(30.0f, 0, 1.0f) == 22.0f);
    CHECK(sb_style_corner_limit(0.0f, 12, 1.0f) == 0.0f && sb_style_corner_limit(6.0f, 12, 1.3f) == 6.0f);
    CHECK(sb_style_corner_limit(-1.0f, -1, 1.0f) == 22.0f); // not Hyprland: the stock corners
    CHECK(sb_style_corner_limit(-1.0f, 0, 1.0f) == 0.0f);
    CHECK(fabsf(sb_style_corner_limit(-1.0f, 13, 1.3f) - 10.0f) < 0.001f);
    CHECK(sb_style_corner_limit(NAN, 0, 1.0f) == 22.0f);
    CHECK(sb_style_radii_clamp(false, 0.0f) && !sb_style_radii_clamp(false, 22.0f) && !sb_style_radii_clamp(true, 0.0f));

    puts("corner_radius_linux_test: ok");
    return 0;
}
