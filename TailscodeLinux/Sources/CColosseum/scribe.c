#include "colosseum.h"

#include <cairo.h>
#include <math.h>
#include <pango/pangocairo.h>
#include <stdlib.h>
#include <string.h>

struct TailscodeScribe {
    PangoFontMap *fonts;
    PangoContext *context;
    char *family;
    char *mono;
};

TailscodeScribe *tailscode_scribe_new(const char *family, const char *mono) {
    TailscodeScribe *scribe = calloc(1, sizeof *scribe);
    scribe->fonts = pango_cairo_font_map_new();
    scribe->context = pango_font_map_create_context(scribe->fonts);
    scribe->family = g_strdup(family && *family ? family : "Sans");
    scribe->mono = g_strdup(mono && *mono ? mono : "Monospace");
    cairo_font_options_t *options = cairo_font_options_create();
    cairo_font_options_set_antialias(options, CAIRO_ANTIALIAS_GRAY);
    cairo_font_options_set_hint_style(options, CAIRO_HINT_STYLE_NONE);
    cairo_font_options_set_hint_metrics(options, CAIRO_HINT_METRICS_OFF);
    pango_cairo_context_set_font_options(scribe->context, options);
    cairo_font_options_destroy(options);
    pango_context_set_round_glyph_positions(scribe->context, FALSE);
    return scribe;
}

void tailscode_scribe_free(TailscodeScribe *scribe) {
    if (!scribe) return;
    g_object_unref(scribe->context);
    g_object_unref(scribe->fonts);
    g_free(scribe->family);
    g_free(scribe->mono);
    free(scribe);
}

/// How far the dark edge of edged words reaches out of them, in points.
static double edge_of(const TailscodeScribeLine *line) { return line->edged ? fmax(1.4, line->size * 0.11) : 0; }

static void span(PangoAttrList *list, PangoAttribute *attribute, guint from, guint to) {
    attribute->start_index = from;
    attribute->end_index = to;
    pango_attr_list_insert(list, attribute);
}

static PangoLayout *layout_of(TailscodeScribe *scribe, const TailscodeScribeLine *line) {
    PangoLayout *layout = pango_layout_new(scribe->context);
    PangoFontDescription *font = pango_font_description_new();
    pango_font_description_set_family(font, scribe->family);
    pango_font_description_set_absolute_size(font, line->size * PANGO_SCALE);
    pango_layout_set_font_description(layout, font);
    pango_font_description_free(font);
    GString *text = g_string_new(NULL);
    PangoAttrList *list = pango_attr_list_new();
    for (int index = 0; index < line->run_count; index++) {
        const TailscodeScribeRun *run = &line->runs[index];
        guint from = (guint)text->len;
        g_string_append(text, run->text ? run->text : "");
        guint to = (guint)text->len;
        guint16 red = (guint16)(((run->ink >> 24) & 0xFF) * 257), green = (guint16)(((run->ink >> 16) & 0xFF) * 257);
        guint16 blue = (guint16)(((run->ink >> 8) & 0xFF) * 257), alpha = (guint16)((run->ink & 0xFF) * 257);
        span(list, pango_attr_foreground_new(red, green, blue), from, to);
        if (alpha < 0xFFFF) span(list, pango_attr_foreground_alpha_new(alpha), from, to);
        span(list, pango_attr_weight_new((PangoWeight)run->weight), from, to);
        if (run->mono) span(list, pango_attr_family_new(scribe->mono), from, to);
        if (line->tracking != 0) span(list, pango_attr_letter_spacing_new((int)(line->tracking * PANGO_SCALE)), from, to);
    }
    span(list, pango_attr_font_features_new("tnum=1"), 0, G_MAXUINT);
    pango_layout_set_text(layout, text->str, (int)text->len);
    pango_layout_set_attributes(layout, list);
    pango_attr_list_unref(list);
    g_string_free(text, TRUE);
    pango_layout_set_width(layout, (int)(fmax(1, line->width - edge_of(line) * 2) * PANGO_SCALE));
    pango_layout_set_wrap(layout, PANGO_WRAP_WORD_CHAR);
    pango_layout_set_ellipsize(layout, PANGO_ELLIPSIZE_END);
    pango_layout_set_height(layout, line->lines > 1 ? -line->lines : 0);
    pango_layout_set_single_paragraph_mode(layout, line->lines <= 1);
    pango_layout_set_alignment(
        layout, line->alignment == 1 ? PANGO_ALIGN_CENTER : (line->alignment == 2 ? PANGO_ALIGN_RIGHT : PANGO_ALIGN_LEFT));
    return layout;
}

TailscodeScribeMeasure tailscode_scribe_measure(TailscodeScribe *scribe, const TailscodeScribeLine *line) {
    PangoLayout *layout = layout_of(scribe, line);
    PangoRectangle logical;
    pango_layout_get_extents(layout, NULL, &logical);
    double edge = edge_of(line);
    TailscodeScribeMeasure measure = {
        .width = (double)logical.width / PANGO_SCALE + edge * 2,
        .height = (double)logical.height / PANGO_SCALE + edge * 2,
        .lines = pango_layout_get_line_count(layout),
        .cut = pango_layout_is_ellipsized(layout) ? 1 : 0,
    };
    g_object_unref(layout);
    return measure;
}

/// Turns Cairo's own order of channels into the one a texture is filled in.
static void swap_channels(uint8_t *out, const uint8_t *in, int stride, int width, int height) {
    for (int y = 0; y < height; y++) {
        const uint32_t *from = (const uint32_t *)(in + (size_t)y * (size_t)stride);
        uint8_t *to = out + (size_t)y * (size_t)width * 4;
        for (int x = 0; x < width; x++) {
            uint32_t pixel = from[x];
            to[x * 4] = (uint8_t)(pixel >> 16);
            to[x * 4 + 1] = (uint8_t)(pixel >> 8);
            to[x * 4 + 2] = (uint8_t)pixel;
            to[x * 4 + 3] = (uint8_t)(pixel >> 24);
        }
    }
}

int tailscode_scribe_draw(
    TailscodeScribe *scribe, const TailscodeScribeLine *line, int width, int height, double scale, int pad,
    uint8_t *pixels) {
    if (width <= 0 || height <= 0) return 0;
    cairo_surface_t *surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, width, height);
    if (cairo_surface_status(surface) != CAIRO_STATUS_SUCCESS) {
        cairo_surface_destroy(surface);
        return 0;
    }
    PangoLayout *layout = layout_of(scribe, line);
    PangoRectangle logical;
    pango_layout_get_extents(layout, NULL, &logical);
    cairo_t *cr = cairo_create(surface);
    double edge = edge_of(line);
    cairo_translate(cr, pad, pad);
    cairo_scale(cr, scale, scale);
    cairo_translate(cr, edge - (double)logical.x / PANGO_SCALE, edge - (double)logical.y / PANGO_SCALE);
    if (edge > 0) {
        pango_cairo_layout_path(cr, layout);
        cairo_set_line_join(cr, CAIRO_LINE_JOIN_ROUND);
        cairo_set_line_width(cr, edge * 2);
        cairo_set_source_rgba(cr, 0.02, 0.02, 0.05, 0.88);
        cairo_stroke(cr);
        cairo_move_to(cr, 0, 0);
    }
    pango_cairo_show_layout(cr, layout);
    cairo_destroy(cr);
    g_object_unref(layout);
    cairo_surface_flush(surface);
    swap_channels(pixels, cairo_image_surface_get_data(surface), cairo_image_surface_get_stride(surface), width, height);
    cairo_surface_destroy(surface);
    return 1;
}

int tailscode_colosseum_png(const char *path, const uint8_t *pixels, int width, int height) {
    cairo_surface_t *surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, width, height);
    if (cairo_surface_status(surface) != CAIRO_STATUS_SUCCESS) return 0;
    cairo_surface_flush(surface);
    uint8_t *out = cairo_image_surface_get_data(surface);
    int stride = cairo_image_surface_get_stride(surface);
    for (int y = 0; y < height; y++) {
        uint32_t *to = (uint32_t *)(out + (size_t)y * (size_t)stride);
        const uint8_t *from = pixels + (size_t)y * (size_t)width * 4;
        for (int x = 0; x < width; x++) {
            to[x] = (uint32_t)from[x * 4 + 3] << 24 | (uint32_t)from[x * 4] << 16 | (uint32_t)from[x * 4 + 1] << 8 | from[x * 4 + 2];
        }
    }
    cairo_surface_mark_dirty(surface);
    cairo_status_t status = cairo_surface_write_to_png(surface, path);
    cairo_surface_destroy(surface);
    return status == CAIRO_STATUS_SUCCESS;
}
