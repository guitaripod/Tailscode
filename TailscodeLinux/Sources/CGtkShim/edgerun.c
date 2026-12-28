#include "include/CGtkShim.h"
#include "edgelight.h"
#include <math.h>
#include <string.h>

/// A transformation's run round the window's edge, drawn only with nodes the GPU has a shader for:
/// a streak's straight stretch is a strip of the form's metal, one gradient whose stops stand where
/// the metal's bands cross it, over the shadow a strip of its glow would throw, with a white-hot head
/// and the glints it leaves behind, and once the streaks meet the whole edge rings with the same metal
/// and fades. Where everything sits is Core's (`EdgeLoop.legs`, `PowerMoment.EdgeRun`), handed over a
/// frame at a time.
///
/// It was strokes and blurs once, which read as cheaply and were not: GTK paints a stroke with cairo
/// into a picture as large as the stroke's bounds and uploads it, and blurs in pictures of the same
/// size, so a line three points wide round a 4K window cost the frame eight million pixels several
/// times over. Two rules keep that from coming back. Nothing whose bounds take in the window is ever
/// a stroke, a blur or a group with an opacity (a corner is a stroke, a dozen points across, whose
/// path is kept so that its picture is too), and everything is drawn inside one of four bands along
/// the sides, so that what a frame damages is the bands and never the window between them.

#define EDGE_METAL 16
#define EDGE_GLINTS 64
#define EDGE_LEG 6
/// The most stops GTK's gradient shader takes; one more and it draws a picture first.
#define EDGE_SHADER_STOPS 7

typedef struct {
    int place;
    gboolean turns;
    double x0, y0, x1, y1;
} EdgeLeg;

typedef struct {
    EdgeLeg *legs;
    int count;
} EdgeLegs;

G_DECLARE_FINAL_TYPE(TailscodeEdgeRun, tailscode_edge_run, TAILSCODE, EDGE_RUN, GtkWidget)

struct _TailscodeEdgeRun {
    GtkWidget parent_instance;
    double metal[EDGE_METAL * 3];
    int metal_count;
    double glow[3];
    double hot[3];
    double line;
    double glow_line;
    gboolean soft;
    double light;
    EdgeLegs bodies;
    EdgeLegs heads;
    EdgeLegs loop;
    GskPath *corners[4];
    double ring;
    double glints[EDGE_GLINTS * 3];
    int glint_count;
    double sheen;
    double *marks;
    int *mark_counts;
    int mark_count;
    double *mark_lights;
    double mark_ink[3];
    double mark_glow[3];
};

G_DEFINE_TYPE(TailscodeEdgeRun, tailscode_edge_run, GTK_TYPE_WIDGET)

static TailscodeEdgeRun *edge_run(GtkWidget *widget) {
    if (!widget || !TAILSCODE_IS_EDGE_RUN(widget)) return NULL;
    return TAILSCODE_EDGE_RUN(widget);
}

static GskStroke *edge_stroke(double width) {
    GskStroke *stroke = gsk_stroke_new((float) width);
    gsk_stroke_set_line_cap(stroke, GSK_LINE_CAP_ROUND);
    gsk_stroke_set_line_join(stroke, GSK_LINE_JOIN_ROUND);
    return stroke;
}

static GdkRGBA edge_ink(const double *rgb, double alpha) {
    return (GdkRGBA) {(float) rgb[0], (float) rgb[1], (float) rgb[2], (float) alpha};
}

/// How far past a line's edge the light of a blur `blur` wide is still there.
static double edge_reach(double blur) { return ceil(blur * 1.5); }

static gboolean edge_meets(const graphene_rect_t *a, const graphene_rect_t *b) {
    return graphene_rect_intersection(a, b, NULL);
}

static graphene_rect_t edge_grown(const graphene_rect_t *rect, double by) {
    graphene_rect_t grown;
    graphene_rect_inset_r(rect, (float) -by, (float) -by, &grown);
    return grown;
}

/// What a leg covers when it is drawn `width` wide: a straight one its strip, a corner the square it
/// turns in, out to the line's outer edge.
static graphene_rect_t edge_cover(const EdgeLeg *leg, double width) {
    double left = MIN(leg->x0, leg->x1), right = MAX(leg->x0, leg->x1);
    double top = MIN(leg->y0, leg->y1), bottom = MAX(leg->y0, leg->y1);
    double half = width / 2;
    if (leg->turns) {
        if (leg->place == 0 || leg->place == 1) left -= half;
        else right += half;
        if (leg->place == 1 || leg->place == 2) top -= half;
        else bottom += half;
    } else if (leg->place == 0 || leg->place == 2) {
        top -= half;
        bottom += half;
    } else {
        left -= half;
        right += half;
    }
    return GRAPHENE_RECT_INIT((float) left, (float) top, (float) (right - left), (float) (bottom - top));
}

/// Light thrown off a leg: the shadow of what it covers, which the GPU works out at each pixel, so it
/// needs no picture of the line first. A box casts its shadow round itself and never under itself, so
/// the box stands off the edge by more than the shadow reaches and the shadow is thrown back.
/// On a machine already struggling the light is left sharp and fainter.
static void edge_glow(
    const TailscodeEdgeRun *self, GtkSnapshot *snapshot, const EdgeLeg *leg, const graphene_rect_t *band,
    double width, const double *rgb, double alpha, double blur) {
    graphene_rect_t cover = edge_cover(leg, width);
    if (cover.size.width <= 0 || cover.size.height <= 0) return;
    graphene_rect_t lit = edge_grown(&cover, self->soft ? edge_reach(blur) : 0);
    if (!edge_meets(&lit, band)) return;
    if (!self->soft) {
        GdkRGBA ink = edge_ink(rgb, alpha * 0.5);
        gtk_snapshot_append_color(snapshot, &ink, &cover);
        return;
    }
    GdkRGBA ink = edge_ink(rgb, alpha);
    static const int out[4][2] = {{0, 1}, {-1, 0}, {0, -1}, {1, 0}};
    double away = width + 2 * edge_reach(blur) + 4;
    double dx = out[leg->place][0] * away, dy = out[leg->place][1] * away;
    GskRoundedRect box;
    gsk_rounded_rect_init_from_rect(&box, &cover, 0);
    if (leg->turns) {
        static const GskCorner turned[4] = {
            GSK_CORNER_BOTTOM_LEFT, GSK_CORNER_TOP_LEFT, GSK_CORNER_TOP_RIGHT, GSK_CORNER_BOTTOM_RIGHT};
        dx *= 1 + cover.size.width / away;
        dy *= 1 + cover.size.height / away;
        box.corner[turned[leg->place]] = cover.size;
    }
    gsk_rounded_rect_offset(&box, (float) dx, (float) dy);
    gtk_snapshot_append_outset_shadow(snapshot, &box, &ink, (float) -dx, (float) -dy, 0, (float) blur);
}

void edge_light_strip(
    GtkSnapshot *snapshot, const graphene_rect_t *cover, gboolean across, const double *places,
    const GdkRGBA *inks, int count) {
    for (int first = 0; first < count - 1; first += EDGE_SHADER_STOPS - 1) {
        int last = MIN(first + EDGE_SHADER_STOPS - 1, count - 1);
        double from = places[first], to = places[last];
        double starts = first == 0 ? from : round(from), stops_at = last == count - 1 ? to : round(to);
        if (to - from < 1e-3 || stops_at <= starts) continue;
        GskColorStop stops[EDGE_SHADER_STOPS];
        for (int index = first; index <= last; index++) {
            stops[index - first].offset = (float) CLAMP((places[index] - from) / (to - from), 0, 1);
            stops[index - first].color = inks[index];
        }
        graphene_rect_t part = *cover;
        graphene_point_t start = cover->origin, end = cover->origin;
        if (across) {
            part.origin.x = (float) starts;
            part.size.width = (float) (stops_at - starts);
            start.x = (float) from;
            end.x = (float) to;
        } else {
            part.origin.y = (float) starts;
            part.size.height = (float) (stops_at - starts);
            start.y = (float) from;
            end.y = (float) to;
        }
        gtk_snapshot_append_linear_gradient(snapshot, &part, &start, &end, stops, (gsize) (last - first + 1));
    }
}

/// How far round the metal's bands the point `x`, `y` from the middle of the edge stands: clockwise
/// from the top, less how far the bands have turned.
static double edge_turn(const TailscodeEdgeRun *self, double x, double y) {
    return atan2(x, -y) / (2 * G_PI) - self->sheen / 360;
}

static GdkRGBA edge_metal_at(const TailscodeEdgeRun *self, double turn, double alpha) {
    double place = (turn - floor(turn)) * (self->metal_count - 1);
    int index = MIN((int) place, self->metal_count - 2);
    double mix = place - index;
    const double *from = &self->metal[index * 3], *to = &self->metal[(index + 1) * 3];
    double ink[3];
    for (int part = 0; part < 3; part++) ink[part] = from[part] + (to[part] - from[part]) * mix;
    return edge_ink(ink, alpha);
}

/// The form's metal along a straight leg, bands of its colours turning about the middle of the edge,
/// so the streak shines and darkens as it passes them. A stop stands wherever a band's colour, or the
/// middle between two, crosses the leg.
static void edge_metal_strip(
    const TailscodeEdgeRun *self, GtkSnapshot *snapshot, const EdgeLeg *leg, double width,
    const graphene_point_t *centre, double alpha) {
    graphene_rect_t cover = edge_cover(leg, width);
    gboolean across = leg->place == 0 || leg->place == 2;
    double low = across ? cover.origin.x : cover.origin.y;
    double high = low + (across ? cover.size.width : cover.size.height);
    if (high - low < 0.01) return;
    double side = across ? leg->y0 - centre->y : leg->x0 - centre->x;
    double middle = across ? centre->x : centre->y;
    double begins = across ? edge_turn(self, low - middle, side) : edge_turn(self, side, low - middle);
    double ends = across ? edge_turn(self, high - middle, side) : edge_turn(self, side, high - middle);
    if (ends - begins > 0.5) ends -= 1;
    if (ends - begins < -0.5) ends += 1;
    double places[EDGE_LIGHT_STOPS];
    GdkRGBA inks[EDGE_LIGHT_STOPS];
    int count = 0;
    places[count] = low;
    inks[count++] = edge_metal_at(self, begins, alpha);
    double step = 1.0 / (2 * (self->metal_count - 1));
    int way = ends > begins ? 1 : -1;
    int next = (int) (way > 0 ? floor(begins / step) + 1 : ceil(begins / step) - 1);
    for (; count < EDGE_LIGHT_STOPS - 1 && (way > 0 ? next * step < ends : next * step > ends); next += way) {
        double angle = (next * step + self->sheen / 360) * 2 * G_PI;
        double along = across ? side * sin(angle) / -cos(angle) : side * -cos(angle) / sin(angle);
        double place = middle + along;
        if (!(place > places[count - 1] && place < high)) continue;
        places[count] = place;
        inks[count++] = edge_metal_at(self, next * step, alpha);
    }
    places[count] = high;
    inks[count++] = edge_metal_at(self, ends, alpha);
    edge_light_strip(snapshot, &cover, across, places, inks, count);
}

/// A corner of the line in one ink: its arc, whose path is the run's own and never a new one, since
/// GTK keeps the picture of a small stroke for as long as it is asked for the same path. A square
/// corner is only the square that closes the line.
static void edge_corner(
    const TailscodeEdgeRun *self, GtkSnapshot *snapshot, const EdgeLeg *leg, double width, const GdkRGBA *ink) {
    if (self->corners[leg->place]) {
        GskStroke *stroke = edge_stroke(width);
        gsk_stroke_set_line_cap(stroke, GSK_LINE_CAP_BUTT);
        gtk_snapshot_append_stroke(snapshot, self->corners[leg->place], stroke, ink);
        gsk_stroke_free(stroke);
        return;
    }
    graphene_rect_t cover = edge_cover(leg, width);
    gtk_snapshot_append_color(snapshot, ink, &cover);
}

static void edge_metal(
    const TailscodeEdgeRun *self, GtkSnapshot *snapshot, const EdgeLeg *leg, const graphene_rect_t *band,
    double width, const graphene_point_t *centre, double alpha) {
    graphene_rect_t cover = edge_cover(leg, width);
    if (self->metal_count < 2 || !edge_meets(&cover, band)) return;
    if (!leg->turns) return edge_metal_strip(self, snapshot, leg, width, centre, alpha);
    double turn = edge_turn(
        self, (leg->x0 + leg->x1) / 2 - centre->x, (leg->y0 + leg->y1) / 2 - centre->y);
    GdkRGBA ink = edge_metal_at(self, turn, alpha);
    edge_corner(self, snapshot, leg, width, &ink);
}

static void edge_hot(
    const TailscodeEdgeRun *self, GtkSnapshot *snapshot, const EdgeLeg *leg, const graphene_rect_t *band,
    double width, double alpha) {
    graphene_rect_t cover = edge_cover(leg, width);
    if (!edge_meets(&cover, band)) return;
    GdkRGBA ink = edge_ink(self->hot, alpha);
    if (leg->turns) edge_corner(self, snapshot, leg, width, &ink);
    else gtk_snapshot_append_color(snapshot, &ink, &cover);
}

static void edge_glint(
    GtkSnapshot *snapshot, const graphene_rect_t *band, double x, double y, double light, double alpha) {
    double radius = 2.0 + 5.0 * light;
    graphene_rect_t bounds = GRAPHENE_RECT_INIT(
        (float) (x - radius), (float) (y - radius), (float) (radius * 2), (float) (radius * 2));
    if (!edge_meets(&bounds, band)) return;
    graphene_point_t centre = GRAPHENE_POINT_INIT((float) x, (float) y);
    GskColorStop stops[3] = {
        {0.0f, {1.0f, 1.0f, 1.0f, (float) (light * alpha)}},
        {0.35f, {1.0f, 1.0f, 1.0f, (float) (light * alpha * 0.8)}},
        {1.0f, {1.0f, 1.0f, 1.0f, 0.0f}},
    };
    gtk_snapshot_append_radial_gradient(
        snapshot, &bounds, &centre, (float) radius, (float) radius, 0.0f, 1.0f, stops, 3);
}

/// Which side of the edge a mark is written along.
static int edge_side(const double *xy, double width, double height) {
    double to[4] = {height - xy[1], xy[0], xy[1], width - xy[0]};
    int nearest = 0;
    for (int side = 1; side < 4; side++) if (to[side] < to[nearest]) nearest = side;
    return nearest;
}

/// What the streaks have left written along one side, each stroke in its own light: runs that share
/// one are a single path, so a written side costs a node or two for every mark alight, and a picture
/// no larger than the writing.
static void edge_marks(
    const TailscodeEdgeRun *self, GtkSnapshot *snapshot, int side, double width, double height) {
    int offset = 0, index = 0;
    while (index < self->mark_count) {
        double light = self->mark_lights[index];
        gboolean written = FALSE;
        GskPathBuilder *builder = gsk_path_builder_new();
        for (; index < self->mark_count && self->mark_lights[index] == light; index++) {
            const double *xy = &self->marks[offset * 2];
            int points = self->mark_counts[index];
            offset += points;
            if (points < 2 || edge_side(xy, width, height) != side) continue;
            written = TRUE;
            gsk_path_builder_move_to(builder, (float) xy[0], (float) xy[1]);
            for (int point = 1; point < points; point++) {
                gsk_path_builder_line_to(builder, (float) xy[point * 2], (float) xy[point * 2 + 1]);
            }
        }
        GskPath *path = gsk_path_builder_free_to_path(builder);
        double lit = light * self->light;
        if (written && lit > 0.004) {
            GskStroke *wide = edge_stroke(self->line * 2.6), *thin = edge_stroke(self->line * 0.55);
            GdkRGBA glow = edge_ink(self->mark_glow, (self->soft ? 0.8 : 0.4) * lit);
            GdkRGBA ink = edge_ink(self->mark_ink, lit);
            if (self->soft) gtk_snapshot_push_blur(snapshot, 6);
            gtk_snapshot_append_stroke(snapshot, path, wide, &glow);
            if (self->soft) gtk_snapshot_pop(snapshot);
            gtk_snapshot_append_stroke(snapshot, path, thin, &ink);
            gsk_stroke_free(wide);
            gsk_stroke_free(thin);
        }
        gsk_path_unref(path);
    }
}

/// Everything that shows in one band along a side.
static void edge_band(
    const TailscodeEdgeRun *self, GtkSnapshot *snapshot, const graphene_rect_t *band,
    const graphene_point_t *centre) {
    static const double white[3] = {1, 1, 1};
    double ring = self->ring * self->light, light = self->light;
    if (ring > 0.001) {
        for (int index = 0; index < self->loop.count; index++) {
            edge_glow(self, snapshot, &self->loop.legs[index], band, self->glow_line, self->glow, 0.4 * ring, 8);
        }
        for (int index = 0; index < self->loop.count; index++) {
            edge_metal(self, snapshot, &self->loop.legs[index], band, self->line, centre, ring);
        }
    }
    for (int index = 0; index < self->bodies.count; index++) {
        edge_glow(self, snapshot, &self->bodies.legs[index], band, self->glow_line, self->glow, 0.45 * light, 10);
    }
    for (int index = 0; index < self->bodies.count; index++) {
        edge_metal(self, snapshot, &self->bodies.legs[index], band, self->line, centre, light);
    }
    for (int index = 0; index < self->heads.count; index++) {
        edge_glow(self, snapshot, &self->heads.legs[index], band, self->line * 3, white, 0.9 * light, 5);
    }
    for (int index = 0; index < self->heads.count; index++) {
        edge_hot(self, snapshot, &self->heads.legs[index], band, self->line * 1.3, light);
    }
    for (int index = 0; index < self->glint_count; index++) {
        const double *glint = &self->glints[index * 3];
        edge_glint(snapshot, band, glint[0], glint[1], glint[2], light);
    }
}

/// The four bands the run is drawn in, as far to either side of the line as its light goes: along the
/// bottom and the top the whole way across, and down the sides between them, so no pixel is in two.
static void edge_bands(const TailscodeEdgeRun *self, double width, double height, graphene_rect_t *bands) {
    double left = width, right = 0, top = height, bottom = 0;
    for (int index = 0; index < self->loop.count; index++) {
        const EdgeLeg *leg = &self->loop.legs[index];
        left = MIN(left, MIN(leg->x0, leg->x1));
        right = MAX(right, MAX(leg->x0, leg->x1));
        top = MIN(top, MIN(leg->y0, leg->y1));
        bottom = MAX(bottom, MAX(leg->y0, leg->y1));
    }
    double reach = MAX(MAX(self->glow_line / 2 + edge_reach(10), self->line * 1.5 + edge_reach(5)), 8);
    double deep = MIN(reach, (bottom - top) / 2);
    double tall = MAX(0, bottom - top - 2 * deep), wide = right - left + 2 * reach;
    double aside = MIN(reach, (right - left) / 2);
    float x = (float) (left - reach), inner = (float) (top + deep);
    bands[0] = GRAPHENE_RECT_INIT(x, (float) (bottom - deep), (float) wide, (float) (deep + reach));
    bands[1] = GRAPHENE_RECT_INIT(x, inner, (float) (reach + aside), (float) tall);
    bands[2] = GRAPHENE_RECT_INIT(x, (float) (top - reach), (float) wide, (float) (reach + deep));
    bands[3] = GRAPHENE_RECT_INIT((float) (right - aside), inner, (float) (reach + aside), (float) tall);
}

static void edge_run_snapshot(GtkWidget *widget, GtkSnapshot *snapshot) {
    TailscodeEdgeRun *self = TAILSCODE_EDGE_RUN(widget);
    double width = gtk_widget_get_width(widget), height = gtk_widget_get_height(widget);
    if (width <= 0 || height <= 0 || self->loop.count == 0 || self->light <= 0) return;
    graphene_point_t centre = GRAPHENE_POINT_INIT((float) (width / 2), (float) (height / 2));
    graphene_rect_t bands[4];
    edge_bands(self, width, height, bands);
    for (int side = 0; side < 4; side++) {
        if (bands[side].size.width <= 0 || bands[side].size.height <= 0) continue;
        gtk_snapshot_push_clip(snapshot, &bands[side]);
        edge_band(self, snapshot, &bands[side], &centre);
        gtk_snapshot_pop(snapshot);
    }
    for (int side = 0; side < 4 && self->mark_count > 0; side++) edge_marks(self, snapshot, side, width, height);
}

static void edge_drop_corners(TailscodeEdgeRun *self) {
    for (int corner = 0; corner < 4; corner++) g_clear_pointer(&self->corners[corner], gsk_path_unref);
}

static void edge_run_finalize(GObject *object) {
    TailscodeEdgeRun *self = TAILSCODE_EDGE_RUN(object);
    g_free(self->bodies.legs);
    g_free(self->heads.legs);
    g_free(self->loop.legs);
    edge_drop_corners(self);
    g_free(self->marks);
    g_free(self->mark_counts);
    g_free(self->mark_lights);
    G_OBJECT_CLASS(tailscode_edge_run_parent_class)->finalize(object);
}

static void tailscode_edge_run_class_init(TailscodeEdgeRunClass *klass) {
    GtkWidgetClass *widget_class = GTK_WIDGET_CLASS(klass);
    widget_class->snapshot = edge_run_snapshot;
    G_OBJECT_CLASS(klass)->finalize = edge_run_finalize;
}

static void tailscode_edge_run_init(TailscodeEdgeRun *self) {
    self->line = 3;
    self->glow_line = 12;
    self->soft = TRUE;
    self->light = 1;
    gtk_widget_set_can_target(GTK_WIDGET(self), FALSE);
    gtk_widget_set_can_focus(GTK_WIDGET(self), FALSE);
}

GtkWidget *tailscode_edge_run_new(void) {
    return g_object_new(tailscode_edge_run_get_type(), NULL);
}

void tailscode_edge_run_style(
    GtkWidget *widget, const double *metal, int metal_count, const double *glow, const double *hot,
    double line, double glow_line, double light, gboolean soft) {
    TailscodeEdgeRun *self = edge_run(widget);
    if (!self) return;
    int count = metal_count > EDGE_METAL ? EDGE_METAL : metal_count;
    if (metal && count > 0) memcpy(self->metal, metal, sizeof(double) * 3 * (size_t) count);
    self->metal_count = metal ? count : 0;
    if (glow) memcpy(self->glow, glow, sizeof self->glow);
    if (hot) memcpy(self->hot, hot, sizeof self->hot);
    self->line = line;
    self->glow_line = glow_line;
    self->light = CLAMP(light, 0, 1);
    self->soft = soft;
}

/// Reads `count` legs, six numbers each, over the ones held before.
static void edge_take(EdgeLegs *held, const double *legs, int count) {
    int taken = legs && count > 0 ? count : 0;
    if (taken > held->count) held->legs = g_renew(EdgeLeg, held->legs, taken);
    held->count = taken;
    for (int index = 0; index < taken; index++) {
        const double *leg = &legs[index * EDGE_LEG];
        held->legs[index] = (EdgeLeg) {CLAMP((int) leg[0], 0, 3), leg[1] != 0, leg[2], leg[3], leg[4], leg[5]};
    }
}

void tailscode_edge_run_frame(
    GtkWidget *widget, const double *bodies, int body_count, const double *heads, int head_count, double ring,
    const double *glints, int glint_count, double sheen) {
    TailscodeEdgeRun *self = edge_run(widget);
    if (!self) return;
    edge_take(&self->bodies, bodies, body_count);
    edge_take(&self->heads, heads, head_count);
    self->ring = ring;
    int count = glint_count > EDGE_GLINTS ? EDGE_GLINTS : glint_count;
    if (glints && count > 0) memcpy(self->glints, glints, sizeof(double) * 3 * (size_t) count);
    self->glint_count = glints && count > 0 ? count : 0;
    self->sheen = sheen;
    gtk_widget_queue_draw(widget);
}

void tailscode_edge_run_marks(
    GtkWidget *widget, const double *xy, const int *counts, const double *lights, int stroke_count,
    const double *ink, const double *glow) {
    TailscodeEdgeRun *self = edge_run(widget);
    if (!self) return;
    g_clear_pointer(&self->marks, g_free);
    g_clear_pointer(&self->mark_counts, g_free);
    g_clear_pointer(&self->mark_lights, g_free);
    self->mark_count = 0;
    if (ink) memcpy(self->mark_ink, ink, sizeof self->mark_ink);
    if (glow) memcpy(self->mark_glow, glow, sizeof self->mark_glow);
    if (!xy || !counts || !lights || stroke_count <= 0) return;
    int points = 0;
    for (int index = 0; index < stroke_count; index++) points += counts[index];
    self->marks = g_memdup2(xy, sizeof(double) * 2 * (size_t) points);
    self->mark_counts = g_memdup2(counts, sizeof(int) * (size_t) stroke_count);
    self->mark_lights = g_memdup2(lights, sizeof(double) * (size_t) stroke_count);
    self->mark_count = stroke_count;
}

void tailscode_edge_run_loop(GtkWidget *widget, const double *legs, int count) {
    TailscodeEdgeRun *self = edge_run(widget);
    if (!self) return;
    edge_take(&self->loop, legs, count);
    edge_drop_corners(self);
    for (int index = 0; index < self->loop.count; index++) {
        const EdgeLeg *leg = &self->loop.legs[index];
        double radius = fabs(leg->x1 - leg->x0);
        if (!leg->turns || radius < 0.01) continue;
        GskPathBuilder *builder = gsk_path_builder_new();
        gsk_path_builder_move_to(builder, (float) leg->x0, (float) leg->y0);
        gsk_path_builder_svg_arc_to(
            builder, (float) radius, (float) radius, 0, FALSE, TRUE, (float) leg->x1, (float) leg->y1);
        g_clear_pointer(&self->corners[leg->place], gsk_path_unref);
        self->corners[leg->place] = gsk_path_builder_free_to_path(builder);
    }
}
