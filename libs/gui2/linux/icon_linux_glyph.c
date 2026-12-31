// FreeType rendering of non-ASCII UTF-8 glyph icon names (Nerd Font symbols).
#define _POSIX_C_SOURCE 200809L
#include "icon_linux_internal.h"
#include <ft2build.h>
#include FT_FREETYPE_H
#include <math.h>

// Fontconfig fallback lookup shared with the text stack (text_linux_fallback.c).
bool sb_text_fc_find_for_cp(uint32_t cp, char *out, size_t out_sz, int *out_face_index);

uint32_t sb_icon_utf8_first_cp(const uint8_t *s, uint32_t len) {
    if (len == 0) return 0;
    uint8_t c = s[0];
    if (c < 0x80u) return c;
    if ((c & 0xE0u) == 0xC0u && len >= 2) return ((uint32_t)(c & 0x1Fu) << 6) | (s[1] & 0x3Fu);
    if ((c & 0xF0u) == 0xE0u && len >= 3) return ((uint32_t)(c & 0x0Fu) << 12) | ((uint32_t)(s[1] & 0x3Fu) << 6) | (s[2] & 0x3Fu);
    if ((c & 0xF8u) == 0xF0u && len >= 4) return ((uint32_t)(c & 0x07u) << 18) | ((uint32_t)(s[1] & 0x3Fu) << 12) | ((uint32_t)(s[2] & 0x3Fu) << 6) | (s[3] & 0x3Fu);
    return c;
}

static bool str_has_non_ascii(const uint8_t *s, uint32_t len) {
    if (!s) return false;
    for (uint32_t i = 0; i < len; i++) {
        if (s[i] >= 0x80u) return true;
    }
    return false;
}

bool sb_icon_draw_glyph_ft(FT_Library ft, cairo_t *cr, const uint8_t *utf8, uint32_t len, uint32_t px_w, uint32_t px_h) {
    if (!ft || !cr || !utf8 || len == 0 || !str_has_non_ascii(utf8, len)) return false;
    uint32_t cp = sb_icon_utf8_first_cp(utf8, len);
    if (cp < 0x80u || cp > 0x10FFFFu) return false;
    char path[512] = { 0 };
    int face_ix = 0;
    if (!sb_text_fc_find_for_cp(cp, path, sizeof(path), &face_ix)) return false;
    FT_Face face = NULL;
    if (FT_New_Face(ft, path, (FT_Long)face_ix, &face) != 0 || !face) return false;
    bool ok = false;
    FT_UInt gid = FT_Get_Char_Index(face, cp);
    uint32_t size = px_h > px_w ? px_h : px_w;
    if (gid != 0 && FT_Set_Pixel_Sizes(face, 0, (FT_UInt)size) == 0 &&
        FT_Load_Glyph(face, gid, FT_LOAD_DEFAULT) == 0 &&
        FT_Render_Glyph(face->glyph, FT_RENDER_MODE_NORMAL) == 0) {
        FT_Bitmap *bm = &face->glyph->bitmap;
        if (bm->pixel_mode == FT_PIXEL_MODE_GRAY && bm->width > 0 && bm->rows > 0 &&
            bm->buffer && bm->pitch != 0 && bm->width <= 4096 && bm->rows <= 4096) {
            cairo_surface_t *src = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, (int)bm->width, (int)bm->rows);
            if (src && cairo_surface_status(src) == CAIRO_STATUS_SUCCESS) {
                uint8_t *dst = cairo_image_surface_get_data(src);
                int stride = cairo_image_surface_get_stride(src);
                if (dst && stride >= (int)(bm->width * 4u)) {
                    int pitch = bm->pitch;
                    size_t step = (size_t)(pitch < 0 ? -pitch : pitch);
                    for (uint32_t y = 0; y < bm->rows; y++) {
                        int src_row = pitch < 0 ? (int)(bm->rows - 1u - y) : (int)y;
                        const uint8_t *row = bm->buffer + (size_t)src_row * step;
                        uint8_t *drow = dst + (size_t)y * (size_t)stride;
                        for (uint32_t x = 0; x < bm->width; x++) {
                            uint8_t a = row[x];
                            drow[(size_t)x * 4u + 0u] = a;
                            drow[(size_t)x * 4u + 1u] = a;
                            drow[(size_t)x * 4u + 2u] = a;
                            drow[(size_t)x * 4u + 3u] = a;
                        }
                    }
                    cairo_surface_mark_dirty(src);
                    double sc = fmin((double)px_w / (double)bm->width, (double)px_h / (double)bm->rows) * 0.90;
                    double ox = ((double)px_w - (double)bm->width * sc) * 0.5;
                    double oy = ((double)px_h - (double)bm->rows * sc) * 0.5;
                    cairo_save(cr);
                    cairo_translate(cr, ox, oy);
                    cairo_scale(cr, sc, sc);
                    cairo_set_source_surface(cr, src, 0, 0);
                    cairo_pattern_set_filter(cairo_get_source(cr), CAIRO_FILTER_BEST);
                    cairo_paint(cr);
                    cairo_restore(cr);
                    ok = true;
                }
            }
            if (src) cairo_surface_destroy(src);
        }
    }
    FT_Done_Face(face);
    return ok;
}
