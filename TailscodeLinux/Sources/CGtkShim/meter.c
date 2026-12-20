#include "include/CGtkShim.h"
#include <math.h>
#include <string.h>

/// The usage meter drawn as render nodes, never pixels: every frame is a handful of gradients,
/// clips, a blur and a few colour rectangles that GTK's GPU renderer draws, so a meter in motion
/// costs the main thread one small snapshot and uploads nothing. What moves and by how much is
/// Core's `MeterMotion`, handed over a frame at a time; this file only draws the frame it holds,
/// in the same grammar the Apple apps' shader uses: a rainbow halo, the fill walking the spectrum
/// with light flowing toward its head, gloss, a hot core at the head, the flash of the last rise, a
/// sweeping glint, the cells, embers off the head, the tail's stripes marching toward where it
/// lands, the tick, and the overload crackling at the wall.

#define METER_STOPS 64
#define METER_SPARKS 10
#define METER_TICK_OVERHANG 4.0
#define METER_TICK_WIDTH 2.0
#define METER_HATCH_PITCH 5.5
#define METER_HATCH_WIDTH 2.5
#define METER_HATCH_ALPHA 0.6
#define METER_APPROXIMATE_ALPHA 0.55

G_DECLARE_FINAL_TYPE(TailscodeMeterBar, tailscode_meter_bar, TAILSCODE, METER_BAR, GtkWidget)

struct _TailscodeMeterBar {
    GtkWidget parent_instance;
    double fraction;
    double ink[3];
    double stroke;
    double track;
    double tick;
    int tick_approximate;
    double tick_ink[3];
    double outline[3];
    double tail_end;
    double tail_ink[3];
    int stop_count;
    double stop_positions[METER_STOPS];
    double stop_inks[METER_STOPS * 3];
    double glow;
    double gloss;
    double tail_alpha;
    double ground[3];
    gboolean has_ground;
    gboolean dark;
    gboolean has_frame;
    TailscodeMeterFrame frame;
    int spark_count;
    double sparks[METER_SPARKS * 4];
    double cells_length;
    double cells_thickness;
    int cells;
};

G_DEFINE_TYPE(TailscodeMeterBar, tailscode_meter_bar, GTK_TYPE_WIDGET)

static int (*meter_cells_rule)(double length, double thickness) = NULL;

void tailscode_meter_set_cells_rule(int (*rule)(double length, double thickness)) {
    meter_cells_rule = rule;
}

static TailscodeMeterBar *meter_bar(GtkWidget *area) {
    if (!area || !TAILSCODE_IS_METER_BAR(area)) return NULL;
    return TAILSCODE_METER_BAR(area);
}

static double meter_hash(double x, double y) {
    double px = x * 123.34 - floor(x * 123.34);
    double py = y * 456.21 - floor(y * 456.21);
    double d = px * (px + 45.32) + py * (py + 45.32);
    px += d;
    py += d;
    double product = px * py;
    return product - floor(product);
}

/// Smooth value noise in 0-1, the shader's own, so the crackle bursts in the same rhythm here.
static double meter_noise(double x, double y) {
    double ix = floor(x), iy = floor(y);
    double fx = x - ix, fy = y - iy;
    double wx = fx * fx * (3.0 - 2.0 * fx);
    double wy = fy * fy * (3.0 - 2.0 * fy);
    double a = meter_hash(ix, iy), b = meter_hash(ix + 1, iy);
    double c = meter_hash(ix, iy + 1), d = meter_hash(ix + 1, iy + 1);
    double top = a + (b - a) * wx;
    double bottom = c + (d - c) * wx;
    return top + (bottom - top) * wy;
}

/// The walk's colour at a place along the whole bar, or the flat ink when there is no walk.
static GdkRGBA meter_walk(const TailscodeMeterBar *self, double at, double alpha) {
    GdkRGBA color = {(float) self->ink[0], (float) self->ink[1], (float) self->ink[2], (float) alpha};
    if (self->stop_count < 2) return color;
    at = CLAMP(at, 0.0, 1.0);
    int upper = 0;
    while (upper < self->stop_count && self->stop_positions[upper] < at) upper++;
    if (upper == 0) upper = 1;
    if (upper >= self->stop_count) upper = self->stop_count - 1;
    int lower = upper - 1;
    double from = self->stop_positions[lower], to = self->stop_positions[upper];
    double t = to > from ? CLAMP((at - from) / (to - from), 0.0, 1.0) : 0.0;
    const double *a = &self->stop_inks[lower * 3];
    const double *b = &self->stop_inks[upper * 3];
    color.red = (float) (a[0] + (b[0] - a[0]) * t);
    color.green = (float) (a[1] + (b[1] - a[1]) * t);
    color.blue = (float) (a[2] + (b[2] - a[2]) * t);
    return color;
}

/// The walk laid across the whole bar's width, so any stretch of it shows its own colours.
static void meter_append_walk(
    GtkSnapshot *snapshot, const TailscodeMeterBar *self, const graphene_rect_t *bounds,
    double width, double mid, double alpha) {
    if (self->stop_count < 2) {
        GdkRGBA flat = meter_walk(self, 0, alpha);
        gtk_snapshot_append_color(snapshot, &flat, bounds);
        return;
    }
    GskColorStop stops[METER_STOPS];
    double last = 0.0;
    for (int index = 0; index < self->stop_count; index++) {
        double offset = CLAMP(self->stop_positions[index], last, 1.0);
        last = offset;
        const double *ink = &self->stop_inks[index * 3];
        stops[index].offset = (float) offset;
        stops[index].color = (GdkRGBA) {(float) ink[0], (float) ink[1], (float) ink[2], (float) alpha};
    }
    graphene_point_t start = GRAPHENE_POINT_INIT(0, (float) mid);
    graphene_point_t end = GRAPHENE_POINT_INIT((float) width, (float) mid);
    gtk_snapshot_append_linear_gradient(snapshot, bounds, &start, &end, stops, self->stop_count);
}

static void meter_push_pill(GtkSnapshot *snapshot, double left, double right, double top, double thickness) {
    GskRoundedRect pill;
    graphene_rect_t rect = GRAPHENE_RECT_INIT(
        (float) left, (float) top, (float) MAX(right - left, thickness), (float) thickness);
    gsk_rounded_rect_init_from_rect(&pill, &rect, (float) (thickness / 2.0));
    gtk_snapshot_push_rounded_clip(snapshot, &pill);
}

static int meter_cells(TailscodeMeterBar *self, double length, double thickness) {
    if (!meter_cells_rule) return 0;
    if (self->cells_length != length || self->cells_thickness != thickness) {
        self->cells_length = length;
        self->cells_thickness = thickness;
        self->cells = meter_cells_rule(length, thickness);
    }
    return self->cells;
}

/// A soft round light: a radial gradient from `alpha` at the centre to nothing at `reach`.
static void meter_append_light(
    GtkSnapshot *snapshot, double x, double y, double reach, GdkRGBA color, double alpha) {
    if (reach <= 0 || alpha <= 0.002) return;
    graphene_rect_t bounds = GRAPHENE_RECT_INIT(
        (float) (x - reach), (float) (y - reach), (float) (reach * 2), (float) (reach * 2));
    graphene_point_t centre = GRAPHENE_POINT_INIT((float) x, (float) y);
    GdkRGBA clear = color;
    clear.alpha = 0;
    GskColorStop stops[4];
    stops[0] = (GskColorStop) {0.0f, color};
    stops[0].color.alpha = (float) alpha;
    stops[1] = (GskColorStop) {0.3f, color};
    stops[1].color.alpha = (float) (alpha * 0.55);
    stops[2] = (GskColorStop) {0.6f, color};
    stops[2].color.alpha = (float) (alpha * 0.14);
    stops[3] = (GskColorStop) {1.0f, clear};
    gtk_snapshot_append_radial_gradient(
        snapshot, &bounds, &centre, (float) reach, (float) reach, 0.0f, 1.0f, stops, 4);
}

/// The halo behind the fill, blurred from the fill itself so it glows in each stretch's own
/// colour, and the flare at the head when the reading runs hot.
static void meter_glow(
    GtkSnapshot *snapshot, TailscodeMeterBar *self, double width, double top, double thickness,
    double span, double head_x, GdkRGBA head) {
    const TailscodeMeterFrame *f = &self->frame;
    double breath = self->has_frame ? f->breath : 1.0;
    double heat = self->has_frame ? f->heat : 0.0;
    double mid = top + thickness / 2.0;
    if (self->glow > 0) {
        double alpha = CLAMP(self->glow * 1.5 * breath, 0.0, 1.0);
        gtk_snapshot_push_opacity(snapshot, alpha);
        gtk_snapshot_push_blur(snapshot, thickness * (0.9 + 0.5 * heat));
        meter_push_pill(snapshot, 0, span, top, thickness);
        graphene_rect_t bounds = GRAPHENE_RECT_INIT(0, (float) top, (float) span, (float) thickness);
        meter_append_walk(snapshot, self, &bounds, width, mid, 1.0);
        gtk_snapshot_pop(snapshot);
        gtk_snapshot_pop(snapshot);
        gtk_snapshot_pop(snapshot);
    }
    if (heat > 0) {
        double flare = heat * (self->dark ? 0.6 : 0.35) * breath;
        meter_append_light(snapshot, head_x, mid, thickness * (0.6 + 0.6 * heat) * 2.0, head, flare);
    }
}

/// Stripes at 45 degrees from the fill to where it lands, walking the spectrum onward and marching
/// toward the landing.
static void meter_tail(
    GtkSnapshot *snapshot, TailscodeMeterBar *self, double width, double top, double thickness,
    double from) {
    double to = CLAMP(self->tail_end, 0.0, 1.0) * width;
    if (to - from < 1.0) return;
    double mid = top + thickness / 2.0;
    graphene_rect_t bounds = GRAPHENE_RECT_INIT((float) from, (float) top, (float) (to - from), (float) thickness);
    double march = self->has_frame ? self->frame.march : 0.0;
    double pitch = METER_HATCH_PITCH;
    double shift = (march - floor(march)) * pitch;
    double nx = G_SQRT2 / 2.0, ny = -G_SQRT2 / 2.0;
    graphene_point_t start = GRAPHENE_POINT_INIT((float) (from + shift * nx), (float) (mid + shift * ny));
    graphene_point_t end = GRAPHENE_POINT_INIT(
        (float) (from + (shift + pitch) * nx), (float) (mid + (shift + pitch) * ny));
    double edge = METER_HATCH_WIDTH / pitch;
    GdkRGBA ink = {1, 1, 1, 1};
    GdkRGBA clear = {1, 1, 1, 0};
    GskColorStop stops[4] = {
        {0.0f, ink}, {(float) edge, ink}, {(float) MIN(edge + 0.08, 1.0), clear}, {1.0f, clear}};
    double alpha = self->tail_alpha > 0 ? self->tail_alpha : METER_HATCH_ALPHA;
    gtk_snapshot_push_mask(snapshot, GSK_MASK_MODE_ALPHA);
    gtk_snapshot_append_repeating_linear_gradient(snapshot, &bounds, &start, &end, stops, 4);
    gtk_snapshot_pop(snapshot);
    if (self->stop_count >= 2) {
        meter_append_walk(snapshot, self, &bounds, width, mid, alpha);
    } else {
        GdkRGBA flat = {(float) self->tail_ink[0], (float) self->tail_ink[1], (float) self->tail_ink[2], (float) alpha};
        gtk_snapshot_append_color(snapshot, &flat, &bounds);
    }
    gtk_snapshot_pop(snapshot);
}

/// The light flowing through the fill toward its head: bright bands a few thicknesses apart.
static void meter_flow(
    GtkSnapshot *snapshot, const TailscodeMeterBar *self, const graphene_rect_t *fill, double mid,
    double thickness) {
    const TailscodeMeterFrame *f = &self->frame;
    if (f->flow <= 0.002) return;
    double period = MAX(f->flow_spacing * thickness, 4.0);
    double phase = f->flow_phase - floor(f->flow_phase);
    double origin = (phase - 0.5) * period;
    graphene_point_t start = GRAPHENE_POINT_INIT((float) origin, (float) mid);
    graphene_point_t end = GRAPHENE_POINT_INIT((float) (origin + period), (float) mid);
    float peak = (float) CLAMP(f->flow * 0.32, 0.0, 1.0);
    GskColorStop stops[5] = {
        {0.0f, {1, 1, 1, 0}}, {0.36f, {1, 1, 1, 0}}, {0.5f, {1, 1, 1, peak}}, {0.64f, {1, 1, 1, 0}},
        {1.0f, {1, 1, 1, 0}}};
    gtk_snapshot_append_repeating_linear_gradient(snapshot, fill, &start, &end, stops, 5);
}

static void meter_gloss(
    GtkSnapshot *snapshot, const TailscodeMeterBar *self, const graphene_rect_t *fill, double top,
    double thickness) {
    if (self->gloss <= 0) return;
    graphene_point_t start = GRAPHENE_POINT_INIT(0, (float) top);
    graphene_point_t end = GRAPHENE_POINT_INIT(0, (float) (top + thickness));
    GskColorStop stops[3] = {
        {0.0f, {1, 1, 1, (float) self->gloss}}, {0.55f, {1, 1, 1, 0}},
        {1.0f, {0, 0, 0, self->dark ? 0.14f : 0.07f}}};
    gtk_snapshot_append_linear_gradient(snapshot, fill, &start, &end, stops, 3);
}

/// White heat gathering behind the head, hotter as the reading nears the wall.
static void meter_core(
    GtkSnapshot *snapshot, const TailscodeMeterBar *self, double head_x, double span, double top,
    double thickness) {
    double heat = self->has_frame ? self->frame.heat : 0.0;
    float strength = (float) (0.12 + 0.48 * heat);
    double from = MAX(head_x - 1.2 * thickness, 0.0);
    graphene_rect_t bounds = GRAPHENE_RECT_INIT((float) from, (float) top, (float) (span - from), (float) thickness);
    graphene_point_t start = GRAPHENE_POINT_INIT((float) (head_x - 1.2 * thickness), (float) top);
    graphene_point_t end = GRAPHENE_POINT_INIT((float) head_x, (float) top);
    GskColorStop stops[5] = {
        {0.0f, {1, 1, 1, 0}}, {0.25f, {1, 1, 1, strength * 0.105f}}, {0.5f, {1, 1, 1, strength * 0.37f}},
        {0.75f, {1, 1, 1, strength * 0.78f}}, {1.0f, {1, 1, 1, strength}}};
    gtk_snapshot_append_linear_gradient(snapshot, &bounds, &start, &end, stops, 5);
}

/// The stretch the last rise added, flashing white as it lands.
static void meter_chip(
    GtkSnapshot *snapshot, const TailscodeMeterBar *self, double width, double span, double top,
    double thickness) {
    const TailscodeMeterFrame *f = &self->frame;
    if (f->chip <= 0.002) return;
    double from = CLAMP(f->chip_from, 0.0, 1.0) * width;
    double to = MIN(CLAMP(f->chip_to, 0.0, 1.0) * width, span);
    if (to - from < 0.5) return;
    GdkRGBA flash = {1, 1, 1, (float) CLAMP(0.85 * f->chip, 0.0, 1.0)};
    graphene_rect_t bounds = GRAPHENE_RECT_INIT((float) from, (float) top, (float) (to - from), (float) thickness);
    gtk_snapshot_append_color(snapshot, &flash, &bounds);
}

/// A specular glint sweeping the fill, slanted like light across a bevel.
static void meter_glint(
    GtkSnapshot *snapshot, const TailscodeMeterBar *self, const graphene_rect_t *fill, double span,
    double mid, double thickness) {
    const TailscodeMeterFrame *f = &self->frame;
    if (f->glint < -0.5 || f->glint_strength <= 0.002) return;
    double cx = f->glint * span;
    double reach = 2.1 * thickness;
    double nx = 0.8, ny = 0.6;
    graphene_point_t start = GRAPHENE_POINT_INIT((float) (cx - reach * nx), (float) (mid - reach * ny));
    graphene_point_t end = GRAPHENE_POINT_INIT((float) (cx + reach * nx), (float) (mid + reach * ny));
    float s = (float) CLAMP(0.95 * f->glint_strength, 0.0, 1.0);
    GskColorStop stops[9] = {
        {0.0f, {1, 1, 1, 0}},          {0.129f, {1, 1, 1, s * 0.105f}}, {0.252f, {1, 1, 1, s * 0.37f}},
        {0.376f, {1, 1, 1, s * 0.78f}}, {0.5f, {1, 1, 1, s}},            {0.624f, {1, 1, 1, s * 0.78f}},
        {0.748f, {1, 1, 1, s * 0.37f}}, {0.871f, {1, 1, 1, s * 0.105f}}, {1.0f, {1, 1, 1, 0}}};
    gtk_snapshot_append_linear_gradient(snapshot, fill, &start, &end, stops, 9);
}

/// The cells: thin gaps in the ground's colour across the whole bar.
static void meter_notches(
    GtkSnapshot *snapshot, const TailscodeMeterBar *self, int cells, double width, double top,
    double thickness) {
    if (cells < 2 || !self->has_ground) return;
    GdkRGBA gap = {(float) self->ground[0], (float) self->ground[1], (float) self->ground[2], 0.72f};
    for (int index = 1; index < cells; index++) {
        double x = width * index / cells;
        graphene_rect_t bounds = GRAPHENE_RECT_INIT((float) (x - 0.5), (float) top, 1.0f, (float) thickness);
        gtk_snapshot_append_color(snapshot, &gap, &bounds);
    }
}

/// Bursts of white arcing through the fill while it sits at the wall.
static void meter_crackle(
    GtkSnapshot *snapshot, const TailscodeMeterBar *self, double span, double mid, double thickness,
    GdkRGBA head) {
    const TailscodeMeterFrame *f = &self->frame;
    if (f->overload <= 0.002 || span <= thickness) return;
    double time = fmod(f->crackle, 1000.0);
    double step = MAX(thickness * 0.7, 3.0);
    int count = (int) ceil(span / step);
    GskPathBuilder *builder = NULL;
    double run_alpha = 0;
    int run_length = 0;
    GdkRGBA ink = {
        (float) MIN(1.0, 0.65 + head.red * 0.35), (float) MIN(1.0, 0.65 + head.green * 0.35),
        (float) MIN(1.0, 0.65 + head.blue * 0.35), 1.0f};
    GskStroke *stroke = gsk_stroke_new(1.1f);
    for (int index = 0; index <= count; index++) {
        double x = MIN(index * step, span);
        double burst = meter_noise(time * 7.0, x / (thickness * 4.0));
        double flicker = CLAMP((burst - 0.58) / 0.1, 0.0, 1.0);
        flicker = flicker * flicker * (3.0 - 2.0 * flicker);
        double wander = meter_noise(x / (thickness * 1.4) + time * 6.0, time * 3.7);
        double y = mid + (wander - 0.5) * thickness * 0.8;
        if (flicker > 0.05 && index < count) {
            if (!builder) {
                builder = gsk_path_builder_new();
                gsk_path_builder_move_to(builder, (float) x, (float) y);
                run_alpha = 0;
                run_length = 0;
            } else {
                gsk_path_builder_line_to(builder, (float) x, (float) y);
            }
            run_alpha += flicker;
            run_length++;
        } else if (builder) {
            gsk_path_builder_line_to(builder, (float) x, (float) y);
            GskPath *path = gsk_path_builder_free_to_path(builder);
            builder = NULL;
            ink.alpha = (float) CLAMP(run_alpha / MAX(run_length, 1) * f->overload, 0.0, 1.0);
            gtk_snapshot_append_stroke(snapshot, path, stroke, &ink);
            gsk_path_unref(path);
        }
    }
    if (builder) gsk_path_builder_unref(builder);
    gsk_stroke_free(stroke);
}

static void meter_sparks(
    GtkSnapshot *snapshot, const TailscodeMeterBar *self, double head_x, double mid, double thickness,
    GdkRGBA head) {
    GdkRGBA ember = head;
    if (self->dark) {
        ember.red = (float) (head.red + (1.0 - head.red) * 0.55);
        ember.green = (float) (head.green + (1.0 - head.green) * 0.55);
        ember.blue = (float) (head.blue + (1.0 - head.blue) * 0.55);
    }
    ember.alpha = 1;
    for (int index = 0; index < self->spark_count; index++) {
        const double *spark = &self->sparks[index * 4];
        double x = head_x - spark[0] * thickness;
        if (x < -thickness || spark[3] <= 0.01) continue;
        double y = mid - spark[1] * thickness;
        double radius = MAX(spark[2] * thickness, 0.6);
        meter_append_light(snapshot, x, y, radius * 3.0, ember, CLAMP(spark[3], 0.0, 1.0));
    }
}

static void meter_tick(
    GtkSnapshot *snapshot, const TailscodeMeterBar *self, double width, double top, double thickness) {
    double half = METER_TICK_WIDTH / 2.0;
    double x = CLAMP(self->tick, 0.0, 1.0) * width;
    x = CLAMP(x, half + 1.0, MAX(width - half - 1.0, half + 1.0));
    double y0 = top - METER_TICK_OVERHANG;
    double y1 = top + thickness + METER_TICK_OVERHANG;
    GdkRGBA outline = {(float) self->outline[0], (float) self->outline[1], (float) self->outline[2], 1};
    graphene_rect_t ring = GRAPHENE_RECT_INIT(
        (float) (x - half - 1.0), (float) (y0 - 1.0), (float) (METER_TICK_WIDTH + 2.0), (float) (y1 - y0 + 2.0));
    gtk_snapshot_append_color(snapshot, &outline, &ring);
    GdkRGBA ink = {
        (float) self->tick_ink[0], (float) self->tick_ink[1], (float) self->tick_ink[2],
        self->tick_approximate ? (float) METER_APPROXIMATE_ALPHA : 1.0f};
    if (!self->tick_approximate) {
        graphene_rect_t mark = GRAPHENE_RECT_INIT((float) (x - half), (float) y0, (float) METER_TICK_WIDTH, (float) (y1 - y0));
        gtk_snapshot_append_color(snapshot, &ink, &mark);
        return;
    }
    for (double y = y0; y < y1; y += 5.0) {
        graphene_rect_t dash = GRAPHENE_RECT_INIT(
            (float) (x - half), (float) y, (float) METER_TICK_WIDTH, (float) MIN(3.0, y1 - y));
        gtk_snapshot_append_color(snapshot, &ink, &dash);
    }
}

static void meter_bar_snapshot(GtkWidget *widget, GtkSnapshot *snapshot) {
    TailscodeMeterBar *self = TAILSCODE_METER_BAR(widget);
    double height = gtk_widget_get_height(widget);
    double thickness = self->stroke > 0 ? self->stroke : 6.0;
    if (thickness > height) thickness = height;
    if (thickness <= 0) return;
    double width = MAX((double) gtk_widget_get_width(widget), thickness);
    double top = (height - thickness) / 2.0;
    double mid = top + thickness / 2.0;
    double fill = CLAMP(self->has_frame ? self->frame.fill : self->fraction, 0.0, 1.0);
    double span = fill > 0.0005 ? MIN(MAX(fill * width, thickness), width) : 0.0;
    double head_x = MAX(span - thickness / 2.0, thickness / 2.0);
    GdkRGBA head = meter_walk(self, fill, 1.0);
    int cells = meter_cells(self, width, thickness);

    if (span > 0) meter_glow(snapshot, self, width, top, thickness, span, head_x, head);

    meter_push_pill(snapshot, 0, width, top, thickness);
    graphene_rect_t track = GRAPHENE_RECT_INIT(0, (float) top, (float) width, (float) thickness);
    GdkRGBA wash = head;
    wash.alpha = (float) CLAMP(self->track, 0.0, 1.0);
    gtk_snapshot_append_color(snapshot, &wash, &track);
    if (self->tail_end >= 0 && self->tail_end > fill) {
        meter_tail(snapshot, self, width, top, thickness, span);
    }
    if (span > 0) {
        meter_push_pill(snapshot, 0, span, top, thickness);
        graphene_rect_t body = GRAPHENE_RECT_INIT(0, (float) top, (float) span, (float) thickness);
        meter_append_walk(snapshot, self, &body, width, mid, 1.0);
        if (self->has_frame) meter_flow(snapshot, self, &body, mid, thickness);
        meter_gloss(snapshot, self, &body, top, thickness);
        meter_core(snapshot, self, head_x, span, top, thickness);
        if (self->has_frame) {
            meter_chip(snapshot, self, width, span, top, thickness);
            meter_glint(snapshot, self, &body, span, mid, thickness);
            meter_crackle(snapshot, self, span, mid, thickness, head);
        }
        gtk_snapshot_pop(snapshot);
    }
    meter_notches(snapshot, self, cells, width, top, thickness);
    gtk_snapshot_pop(snapshot);

    if (span > 0 && self->has_frame) meter_sparks(snapshot, self, head_x, mid, thickness, head);
    if (self->tick >= 0) meter_tick(snapshot, self, width, top, thickness);
}

static void tailscode_meter_bar_class_init(TailscodeMeterBarClass *klass) {
    GtkWidgetClass *widget_class = GTK_WIDGET_CLASS(klass);
    widget_class->snapshot = meter_bar_snapshot;
    gtk_widget_class_set_accessible_role(widget_class, GTK_ACCESSIBLE_ROLE_IMG);
}

static void tailscode_meter_bar_init(TailscodeMeterBar *self) {
    self->ink[0] = self->ink[1] = self->ink[2] = 0.5;
    self->stroke = 6.0;
    self->track = 0.12;
    self->tick = -1;
    self->tail_end = -1;
    self->frame.glint = -1;
    self->frame.breath = 1;
    self->cells_length = -1;
    gtk_widget_set_can_target(GTK_WIDGET(self), FALSE);
}

GtkWidget *tailscode_meter_new(void) {
    return g_object_new(tailscode_meter_bar_get_type(), NULL);
}

static void meter_resize(GtkWidget *area, const TailscodeMeterBar *self) {
    double room = self->tick >= 0 ? METER_TICK_OVERHANG * 2.0 : 0.0;
    gtk_widget_set_size_request(area, -1, (int) (self->stroke + room));
}

void tailscode_meter_set(
    GtkWidget *area, double fraction, const double *rgb, double track, double height) {
    TailscodeMeterBar *self = meter_bar(area);
    if (!self) return;
    self->fraction = fraction;
    if (rgb) memcpy(self->ink, rgb, sizeof self->ink);
    self->track = track;
    self->stroke = height > 0 ? height : 6.0;
    meter_resize(area, self);
    gtk_widget_queue_draw(area);
}

void tailscode_meter_set_spectrum(
    GtkWidget *area, int count, const double *positions, const double *rgbs, double glow,
    double gloss, double tail_alpha) {
    TailscodeMeterBar *self = meter_bar(area);
    if (!self) return;
    self->stop_count = (positions && rgbs) ? CLAMP(count, 0, METER_STOPS) : 0;
    for (int index = 0; index < self->stop_count; index++) {
        self->stop_positions[index] = positions[index];
        memcpy(&self->stop_inks[index * 3], &rgbs[index * 3], sizeof(double) * 3);
    }
    self->glow = glow;
    self->gloss = gloss;
    self->tail_alpha = tail_alpha;
    gtk_widget_queue_draw(area);
}

void tailscode_meter_set_pace(
    GtkWidget *area, double tick, int tick_approximate, const double *tick_rgb,
    const double *outline_rgb, double tail_end, const double *tail_rgb) {
    TailscodeMeterBar *self = meter_bar(area);
    if (!self) return;
    self->tick = tick;
    self->tick_approximate = tick_approximate;
    self->tail_end = tail_end;
    if (tick_rgb) memcpy(self->tick_ink, tick_rgb, sizeof self->tick_ink);
    if (outline_rgb) memcpy(self->outline, outline_rgb, sizeof self->outline);
    if (tail_rgb) memcpy(self->tail_ink, tail_rgb, sizeof self->tail_ink);
    meter_resize(area, self);
    gtk_widget_queue_draw(area);
}

void tailscode_meter_set_ground(GtkWidget *area, const double *rgb, int dark) {
    TailscodeMeterBar *self = meter_bar(area);
    if (!self) return;
    self->has_ground = rgb != NULL;
    if (rgb) memcpy(self->ground, rgb, sizeof self->ground);
    self->dark = dark != 0;
    gtk_widget_queue_draw(area);
}

void tailscode_meter_set_frame(
    GtkWidget *area, const TailscodeMeterFrame *frame, const double *sparks, int spark_count) {
    TailscodeMeterBar *self = meter_bar(area);
    if (!self || !frame) return;
    self->frame = *frame;
    self->has_frame = TRUE;
    self->spark_count = sparks ? CLAMP(spark_count, 0, METER_SPARKS) : 0;
    if (self->spark_count > 0) memcpy(self->sparks, sparks, sizeof(double) * 4 * self->spark_count);
    gtk_widget_queue_draw(area);
}

int tailscode_meter_spark_capacity(void) {
    return METER_SPARKS;
}

static gboolean meter_window_hidden(GtkRoot *root) {
    if (!GTK_IS_WINDOW(root)) return TRUE;
    if (!gtk_window_is_active(GTK_WINDOW(root))) return TRUE;
    GdkSurface *surface = gtk_native_get_surface(GTK_NATIVE(root));
    if (!surface || !gdk_surface_get_mapped(surface)) return TRUE;
    if (GDK_IS_TOPLEVEL(surface)) {
        GdkToplevelState state = gdk_toplevel_get_state(GDK_TOPLEVEL(surface));
        if (state & (GDK_TOPLEVEL_STATE_MINIMIZED | GDK_TOPLEVEL_STATE_SUSPENDED)) return TRUE;
    }
    return FALSE;
}

int tailscode_meter_visibility(GtkWidget *area) {
    if (!area || !gtk_widget_get_mapped(area)) return TAILSCODE_METER_HIDDEN;
    GtkRoot *root = gtk_widget_get_root(area);
    if (!root || meter_window_hidden(root)) return TAILSCODE_METER_HIDDEN;
    for (GtkWidget *ancestor = gtk_widget_get_parent(area); ancestor;
         ancestor = gtk_widget_get_parent(ancestor)) {
        if (!GTK_IS_VIEWPORT(ancestor) && !GTK_IS_SCROLLED_WINDOW(ancestor) &&
            ancestor != GTK_WIDGET(root)) {
            continue;
        }
        graphene_rect_t bounds;
        if (!gtk_widget_compute_bounds(area, ancestor, &bounds)) return TAILSCODE_METER_AWAY;
        double reach = 12.0;
        if (bounds.origin.x + bounds.size.width < -reach ||
            bounds.origin.y + bounds.size.height < -reach ||
            bounds.origin.x > gtk_widget_get_width(ancestor) + reach ||
            bounds.origin.y > gtk_widget_get_height(ancestor) + reach) {
            return TAILSCODE_METER_AWAY;
        }
    }
    return TAILSCODE_METER_SEEN;
}

typedef struct {
    int (*tick)(void *);
    void *data;
} MeterClock;

static gboolean meter_clock_fired(gpointer raw) {
    MeterClock *clock = raw;
    return clock->tick(clock->data) ? G_SOURCE_CONTINUE : G_SOURCE_REMOVE;
}

guint tailscode_meter_clock_start(guint interval_ms, int (*tick)(void *), void *data) {
    MeterClock *clock = g_new0(MeterClock, 1);
    clock->tick = tick;
    clock->data = data;
    return g_timeout_add_full(G_PRIORITY_DEFAULT, MAX(interval_ms, 1), meter_clock_fired, clock, g_free);
}

void tailscode_meter_clock_stop(guint source) {
    if (source) g_source_remove(source);
}
