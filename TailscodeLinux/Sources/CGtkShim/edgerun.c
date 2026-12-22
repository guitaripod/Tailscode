#include "include/CGtkShim.h"
#include <string.h>

/// A transformation's run round the window's edge, drawn as render nodes and never pixels: each
/// streak is a stroke that masks one conic gradient of the form's metal, over a blurred stroke of
/// its glow, with a white-hot head and the glints it leaves behind, and once the streaks meet the
/// whole edge rings with the same metal and fades. Where everything sits is Core's (`EdgeLoop`,
/// `PowerMoment.EdgeRun`), handed over a frame at a time; this file only draws the frame it
/// holds, so a run laid over the whole window costs the main thread one small snapshot and the GPU
/// a handful of nodes, and uploads nothing.

#define EDGE_METAL 16
#define EDGE_GLINTS 64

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
    double *bodies;
    int *body_counts;
    int body_count;
    double *heads;
    int *head_counts;
    int head_count;
    double *loop;
    int loop_count;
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

static GskPath *edge_path(const double *xy, int count) {
    if (!xy || count < 2) return NULL;
    GskPathBuilder *builder = gsk_path_builder_new();
    gsk_path_builder_move_to(builder, (float) xy[0], (float) xy[1]);
    for (int index = 1; index < count; index++) {
        gsk_path_builder_line_to(builder, (float) xy[index * 2], (float) xy[index * 2 + 1]);
    }
    return gsk_path_builder_free_to_path(builder);
}

static GskStroke *edge_stroke(double width) {
    GskStroke *stroke = gsk_stroke_new((float) width);
    gsk_stroke_set_line_cap(stroke, GSK_LINE_CAP_ROUND);
    gsk_stroke_set_line_join(stroke, GSK_LINE_JOIN_ROUND);
    return stroke;
}

/// The form's metal seen through `path`: bands of its colours turning about the window's middle,
/// so the streak shines and darkens as it passes them.
static void edge_metal(
    const TailscodeEdgeRun *self, GtkSnapshot *snapshot, GskPath *path, double width,
    const graphene_rect_t *bounds) {
    if (self->metal_count < 2) return;
    GskStroke *stroke = edge_stroke(width);
    gtk_snapshot_push_stroke(snapshot, path, stroke);
    GskColorStop stops[EDGE_METAL];
    for (int index = 0; index < self->metal_count; index++) {
        const double *ink = &self->metal[index * 3];
        stops[index].offset = (float) index / (float) (self->metal_count - 1);
        stops[index].color = (GdkRGBA) {(float) ink[0], (float) ink[1], (float) ink[2], 1.0f};
    }
    graphene_point_t centre = GRAPHENE_POINT_INIT(
        bounds->origin.x + bounds->size.width / 2, bounds->origin.y + bounds->size.height / 2);
    gtk_snapshot_append_conic_gradient(
        snapshot, bounds, &centre, (float) self->sheen, stops, (gsize) self->metal_count);
    gtk_snapshot_pop(snapshot);
    gsk_stroke_free(stroke);
}

/// Light thrown off `path`, a wide stroke blurred soft — or, on a machine already struggling,
/// left sharp and fainter, since a blur is the one node here whose cost grows with its reach.
static void edge_glow(
    const TailscodeEdgeRun *self, GtkSnapshot *snapshot, GskPath *path, double width, const double *rgb,
    double alpha, double blur) {
    GskStroke *stroke = edge_stroke(width);
    GdkRGBA ink = {(float) rgb[0], (float) rgb[1], (float) rgb[2], (float) (self->soft ? alpha : alpha * 0.5)};
    if (self->soft) gtk_snapshot_push_blur(snapshot, blur);
    gtk_snapshot_append_stroke(snapshot, path, stroke, &ink);
    if (self->soft) gtk_snapshot_pop(snapshot);
    gsk_stroke_free(stroke);
}

static void edge_glint(GtkSnapshot *snapshot, double x, double y, double light) {
    double radius = 2.0 + 5.0 * light;
    graphene_rect_t bounds = GRAPHENE_RECT_INIT(
        (float) (x - radius), (float) (y - radius), (float) (radius * 2), (float) (radius * 2));
    graphene_point_t centre = GRAPHENE_POINT_INIT((float) x, (float) y);
    GskColorStop stops[3] = {
        {0.0f, {1.0f, 1.0f, 1.0f, (float) light}},
        {0.35f, {1.0f, 1.0f, 1.0f, (float) (light * 0.8)}},
        {1.0f, {1.0f, 1.0f, 1.0f, 0.0f}},
    };
    gtk_snapshot_append_radial_gradient(
        snapshot, &bounds, &centre, (float) radius, (float) radius, 0.0f, 1.0f, stops, 3);
}

/// What the streaks have left written along the edge, each stroke in its own light: runs that share
/// one are a single path, so a written edge costs a node or two for every mark alight.
static void edge_marks(const TailscodeEdgeRun *self, GtkSnapshot *snapshot) {
    int offset = 0, index = 0;
    while (index < self->mark_count) {
        double light = self->mark_lights[index];
        GskPathBuilder *builder = gsk_path_builder_new();
        for (; index < self->mark_count && self->mark_lights[index] == light; index++) {
            const double *xy = &self->marks[offset * 2];
            for (int point = 0; point < self->mark_counts[index]; point++) {
                if (point == 0) gsk_path_builder_move_to(builder, (float) xy[0], (float) xy[1]);
                else gsk_path_builder_line_to(builder, (float) xy[point * 2], (float) xy[point * 2 + 1]);
            }
            offset += self->mark_counts[index];
        }
        GskPath *path = gsk_path_builder_free_to_path(builder);
        if (light > 0.004) {
            edge_glow(self, snapshot, path, self->line * 2.6, self->mark_glow, 0.8 * light, 6);
            GskStroke *stroke = edge_stroke(self->line * 0.55);
            GdkRGBA ink = {
                (float) self->mark_ink[0], (float) self->mark_ink[1], (float) self->mark_ink[2], (float) light};
            gtk_snapshot_append_stroke(snapshot, path, stroke, &ink);
            gsk_stroke_free(stroke);
        }
        gsk_path_unref(path);
    }
}

static void edge_run_snapshot(GtkWidget *widget, GtkSnapshot *snapshot) {
    TailscodeEdgeRun *self = TAILSCODE_EDGE_RUN(widget);
    double width = gtk_widget_get_width(widget), height = gtk_widget_get_height(widget);
    if (width <= 0 || height <= 0) return;
    graphene_rect_t bounds = GRAPHENE_RECT_INIT(0, 0, (float) width, (float) height);
    static const double white[3] = {1, 1, 1};
    if (self->ring > 0.001) {
        GskPath *loop = edge_path(self->loop, self->loop_count);
        if (loop) {
            gtk_snapshot_push_opacity(snapshot, self->ring);
            edge_glow(self, snapshot, loop, self->glow_line, self->glow, 0.4, 8);
            edge_metal(self, snapshot, loop, self->line, &bounds);
            gtk_snapshot_pop(snapshot);
            gsk_path_unref(loop);
        }
    }
    int offset = 0;
    for (int index = 0; index < self->body_count; index++) {
        GskPath *body = edge_path(&self->bodies[offset * 2], self->body_counts[index]);
        offset += self->body_counts[index];
        if (!body) continue;
        edge_glow(self, snapshot, body, self->glow_line, self->glow, 0.45, 10);
        edge_metal(self, snapshot, body, self->line, &bounds);
        gsk_path_unref(body);
    }
    offset = 0;
    for (int index = 0; index < self->head_count; index++) {
        GskPath *head = edge_path(&self->heads[offset * 2], self->head_counts[index]);
        offset += self->head_counts[index];
        if (!head) continue;
        edge_glow(self, snapshot, head, self->line * 3, white, 0.9, 5);
        GskStroke *stroke = edge_stroke(self->line * 1.3);
        GdkRGBA ink = {(float) self->hot[0], (float) self->hot[1], (float) self->hot[2], 1.0f};
        gtk_snapshot_append_stroke(snapshot, head, stroke, &ink);
        gsk_stroke_free(stroke);
        gsk_path_unref(head);
    }
    for (int index = 0; index < self->glint_count; index++) {
        const double *glint = &self->glints[index * 3];
        edge_glint(snapshot, glint[0], glint[1], glint[2]);
    }
    edge_marks(self, snapshot);
}

static void edge_run_finalize(GObject *object) {
    TailscodeEdgeRun *self = TAILSCODE_EDGE_RUN(object);
    g_free(self->bodies);
    g_free(self->body_counts);
    g_free(self->heads);
    g_free(self->head_counts);
    g_free(self->loop);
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
    gtk_widget_set_can_target(GTK_WIDGET(self), FALSE);
    gtk_widget_set_can_focus(GTK_WIDGET(self), FALSE);
}

GtkWidget *tailscode_edge_run_new(void) {
    return g_object_new(tailscode_edge_run_get_type(), NULL);
}

void tailscode_edge_run_style(
    GtkWidget *widget, const double *metal, int metal_count, const double *glow, const double *hot,
    double line, double glow_line, gboolean soft) {
    TailscodeEdgeRun *self = edge_run(widget);
    if (!self) return;
    int count = metal_count > EDGE_METAL ? EDGE_METAL : metal_count;
    if (metal && count > 0) memcpy(self->metal, metal, sizeof(double) * 3 * (size_t) count);
    self->metal_count = metal ? count : 0;
    if (glow) memcpy(self->glow, glow, sizeof self->glow);
    if (hot) memcpy(self->hot, hot, sizeof self->hot);
    self->line = line;
    self->glow_line = glow_line;
    self->soft = soft;
}

/// Copies `count` polylines laid end to end in `xy`, their lengths in `counts`, into the run.
static void edge_take(
    double **xy_out, int **counts_out, int *count_out, const double *xy, const int *counts, int count) {
    g_free(*xy_out);
    g_free(*counts_out);
    *xy_out = NULL;
    *counts_out = NULL;
    *count_out = 0;
    if (!xy || !counts || count <= 0) return;
    int points = 0;
    for (int index = 0; index < count; index++) points += counts[index];
    *xy_out = g_memdup2(xy, sizeof(double) * 2 * (size_t) points);
    *counts_out = g_memdup2(counts, sizeof(int) * (size_t) count);
    *count_out = count;
}

void tailscode_edge_run_frame(
    GtkWidget *widget, const double *bodies, const int *body_counts, int body_count,
    const double *heads, const int *head_counts, int head_count, double ring, const double *glints,
    int glint_count, double sheen) {
    TailscodeEdgeRun *self = edge_run(widget);
    if (!self) return;
    edge_take(&self->bodies, &self->body_counts, &self->body_count, bodies, body_counts, body_count);
    edge_take(&self->heads, &self->head_counts, &self->head_count, heads, head_counts, head_count);
    self->ring = ring;
    int count = glint_count > EDGE_GLINTS ? EDGE_GLINTS : glint_count;
    if (glints && count > 0) memcpy(self->glints, glints, sizeof(double) * 3 * (size_t) count);
    self->glint_count = glints ? count : 0;
    self->sheen = sheen;
    gtk_widget_queue_draw(widget);
}

void tailscode_edge_run_marks(
    GtkWidget *widget, const double *xy, const int *counts, const double *lights, int stroke_count,
    const double *ink, const double *glow) {
    TailscodeEdgeRun *self = edge_run(widget);
    if (!self) return;
    edge_take(&self->marks, &self->mark_counts, &self->mark_count, xy, counts, stroke_count);
    g_free(self->mark_lights);
    self->mark_lights = self->mark_count > 0 && lights
        ? g_memdup2(lights, sizeof(double) * (size_t) self->mark_count) : NULL;
    if (!self->mark_lights) self->mark_count = 0;
    if (ink) memcpy(self->mark_ink, ink, sizeof self->mark_ink);
    if (glow) memcpy(self->mark_glow, glow, sizeof self->mark_glow);
}

void tailscode_edge_run_loop(GtkWidget *widget, const double *xy, int count) {
    TailscodeEdgeRun *self = edge_run(widget);
    if (!self) return;
    g_free(self->loop);
    self->loop = xy && count > 1 ? g_memdup2(xy, sizeof(double) * 2 * (size_t) count) : NULL;
    self->loop_count = self->loop ? count : 0;
}
