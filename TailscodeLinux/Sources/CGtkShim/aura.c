#include "include/CGtkShim.h"
#include "edgelight.h"
#include <math.h>
#include <string.h>

/// The ring of light round a prompt box, drawn rather than themed.
///
/// A CSS gradient cannot travel around a box: its angle sweeps across the whole rectangle, so the
/// colour crosses the corners instead of running along the edge, and reloading a provider every frame
/// restyles the entire display to repaint one border. So the ring is a widget of its own laid over the
/// prompt box, three laps of the metal inside each other, each lap four strips of gradient, under the
/// marks lit along it. It never takes input, so the box underneath behaves exactly as it did.
///
/// Every node of it is one the GPU has a shader for. It was a cairo drawing once, which GTK paints
/// and uploads again whenever anything over or under it moves, at whatever rate that is, though the
/// ring itself had not changed. A mark keeps the path it was given for as long as it is alight, since
/// GTK keeps the picture of a small stroke for as long as it is asked for the same path.

#define AURA_STOPS 16
#define AURA_BOLTS 160
#define AURA_BOLT_POINTS 1024

typedef struct {
    double *points;
    int count;
    double light;
    GskPath *path;
} AuraBolt;

G_DECLARE_FINAL_TYPE(TailscodeAura, tailscode_aura, TAILSCODE, AURA, GtkWidget)

struct _TailscodeAura {
    GtkWidget parent_instance;
    double phase;
    double glow;
    double weight;
    double stops[AURA_STOPS * 3];
    int stop_count;
    AuraBolt bolts[AURA_BOLTS];
    int bolt_count;
    double bolt_core[3];
    double bolt_glow[3];
};

G_DEFINE_TYPE(TailscodeAura, tailscode_aura, GTK_TYPE_WIDGET)

static TailscodeAura *aura_of(GtkWidget *widget) {
    return widget && TAILSCODE_IS_AURA(widget) ? TAILSCODE_AURA(widget) : NULL;
}

/// The metal sampled at `turn`, wrapping: the same walk over the same stops the shared
/// `StreamCascade.rainbow` does, so the edge of the prompt box and the writing in the transcript are
/// lit by one rainbow rather than two that merely resemble each other.
static GdkRGBA aura_colour(const TailscodeAura *aura, double turn, double alpha) {
    if (aura->stop_count < 2) return (GdkRGBA) {1, 1, 1, (float) alpha};
    double place = (turn - floor(turn)) * (aura->stop_count - 1);
    int index = MIN((int) place, aura->stop_count - 2);
    double mix = place - index;
    const double *from = &aura->stops[index * 3], *to = &aura->stops[(index + 1) * 3];
    return (GdkRGBA) {
        (float) (from[0] + (to[0] - from[0]) * mix), (float) (from[1] + (to[1] - from[1]) * mix),
        (float) (from[2] + (to[2] - from[2]) * mix), (float) alpha};
}

/// One side of a lap: the strip `cover`, along which the metal stands at `turn` where the strip begins
/// and moves on by `pace` with every point. A stop stands wherever one of the metal's own falls.
static void aura_side(
    const TailscodeAura *aura, GtkSnapshot *snapshot, graphene_rect_t cover, gboolean across, double turn,
    double pace, double alpha) {
    double low = across ? cover.origin.x : cover.origin.y;
    double length = across ? cover.size.width : cover.size.height;
    if (cover.size.width <= 0 || cover.size.height <= 0) return;
    double places[EDGE_LIGHT_STOPS];
    GdkRGBA inks[EDGE_LIGHT_STOPS];
    int count = 0;
    places[count] = low;
    inks[count++] = aura_colour(aura, turn, alpha);
    double step = 1.0 / MAX(1, aura->stop_count - 1);
    int way = pace > 0 ? 1 : -1;
    int next = (int) (way > 0 ? floor(turn / step) + 1 : ceil(turn / step) - 1);
    for (; count < EDGE_LIGHT_STOPS - 1; next += way) {
        double along = (next * step - turn) / pace;
        if (along >= length) break;
        if (along <= places[count - 1] - low) continue;
        places[count] = low + along;
        inks[count++] = aura_colour(aura, next * step, alpha);
    }
    places[count] = low + length;
    inks[count++] = aura_colour(aura, turn + pace * length, alpha);
    edge_light_strip(snapshot, &cover, across, places, inks, count);
}

/// One lap of the metal, clockwise from the top's left, as a band `width` deep inside the edge. The
/// top and the bottom go the whole way across and the sides stand between them, so no corner is lit
/// twice.
static void aura_lap(
    const TailscodeAura *aura, GtkSnapshot *snapshot, double across, double down, double width, double alpha) {
    double inset = width / 2, w = across - width, h = down - width;
    if (w <= 1 || h <= 1 || alpha <= 0) return;
    double around = 2 * (w + h), pace = 1 / around, phase = aura->phase;
    double deep = MIN(width, down / 2), tall = down - 2 * deep;
    aura_side(
        aura, snapshot, GRAPHENE_RECT_INIT(0, 0, (float) across, (float) deep), TRUE, phase - inset * pace, pace,
        alpha);
    aura_side(
        aura, snapshot, GRAPHENE_RECT_INIT((float) (across - width), (float) deep, (float) width, (float) tall), FALSE,
        phase + (w + deep - inset) * pace, pace, alpha);
    aura_side(
        aura, snapshot, GRAPHENE_RECT_INIT(0, (float) (down - deep), (float) across, (float) deep), TRUE,
        phase + (w + h + w + inset) * pace, -pace, alpha);
    aura_side(
        aura, snapshot, GRAPHENE_RECT_INIT(0, (float) deep, (float) width, (float) tall), FALSE,
        phase + (2 * w + h + h + inset - deep) * pace, -pace, alpha);
}

/// The marks alight on the ring this frame, each a run of points with how lit it is: a faint halo and
/// a wider stroke of the light it throws under a thin white-hot line.
static void aura_bolts(const TailscodeAura *aura, GtkSnapshot *snapshot) {
    static const double widths[3] = {7.0, 3.0, 1.3};
    static const double alphas[3] = {0.2, 0.65, 1.0};
    for (int pass = 0; pass < 3 && aura->bolt_count > 0; pass++) {
        const double *ink = pass < 2 ? aura->bolt_glow : aura->bolt_core;
        GskStroke *stroke = gsk_stroke_new((float) (widths[pass] * aura->weight));
        gsk_stroke_set_line_cap(stroke, GSK_LINE_CAP_ROUND);
        for (int index = 0; index < aura->bolt_count; index++) {
            const AuraBolt *bolt = &aura->bolts[index];
            if (!bolt->path || bolt->light <= 0) continue;
            GdkRGBA lit = {(float) ink[0], (float) ink[1], (float) ink[2], (float) (alphas[pass] * bolt->light)};
            gtk_snapshot_append_stroke(snapshot, bolt->path, stroke, &lit);
        }
        gsk_stroke_free(stroke);
    }
}

/// The glow falls inside the line rather than around it: the widget is laid over the prompt box and
/// gets exactly its allocation, so a halo centred on the edge would lose its outer half and the breath
/// would stop being visible at all. It has to stay shallow for the same reason: a prompt box is one
/// line tall to begin with, and a bloom deep enough to look generous on a wide window meets itself in
/// the middle and floods the box with colour instead of lighting its edge.
static void aura_snapshot(GtkWidget *widget, GtkSnapshot *snapshot) {
    TailscodeAura *aura = TAILSCODE_AURA(widget);
    double width = gtk_widget_get_width(widget), height = gtk_widget_get_height(widget);
    if (width <= 0 || height <= 0) return;
    gtk_snapshot_push_clip(snapshot, &GRAPHENE_RECT_INIT(0, 0, (float) width, (float) height));
    double weight = aura->weight;
    aura_lap(aura, snapshot, width, height, 8.0 * weight, 0.10 * aura->glow);
    aura_lap(aura, snapshot, width, height, 3.5 * weight, 0.20 * aura->glow);
    aura_lap(aura, snapshot, width, height, 2.0 * weight, aura->glow);
    aura_bolts(aura, snapshot);
    gtk_snapshot_pop(snapshot);
}

static void aura_drop(AuraBolt *bolt) {
    g_clear_pointer(&bolt->points, g_free);
    g_clear_pointer(&bolt->path, gsk_path_unref);
}

static void aura_finalize(GObject *object) {
    TailscodeAura *aura = TAILSCODE_AURA(object);
    for (int index = 0; index < aura->bolt_count; index++) aura_drop(&aura->bolts[index]);
    G_OBJECT_CLASS(tailscode_aura_parent_class)->finalize(object);
}

static void tailscode_aura_class_init(TailscodeAuraClass *klass) {
    GTK_WIDGET_CLASS(klass)->snapshot = aura_snapshot;
    G_OBJECT_CLASS(klass)->finalize = aura_finalize;
}

static void tailscode_aura_init(TailscodeAura *aura) {
    aura->glow = 1.0;
    aura->weight = 1.0;
    gtk_widget_set_can_target(GTK_WIDGET(aura), FALSE);
    gtk_widget_set_can_focus(GTK_WIDGET(aura), FALSE);
}

GtkWidget *tailscode_aura_new(void) {
    return g_object_new(tailscode_aura_get_type(), NULL);
}

void tailscode_aura_set(GtkWidget *area, double phase, double glow, const double *rgb, int stop_count) {
    TailscodeAura *aura = aura_of(area);
    if (!aura) return;
    aura->phase = phase;
    aura->glow = glow;
    if (rgb && stop_count > 1) {
        aura->stop_count = MIN(stop_count, AURA_STOPS);
        memcpy(aura->stops, rgb, sizeof(double) * 3 * (size_t) aura->stop_count);
    }
    gtk_widget_queue_draw(area);
}

void tailscode_aura_set_weight(GtkWidget *area, double weight) {
    TailscodeAura *aura = aura_of(area);
    if (aura && weight > 0) aura->weight = weight;
}

static GskPath *aura_path(const double *points, int count) {
    if (count < 2) return NULL;
    GskPathBuilder *builder = gsk_path_builder_new();
    gsk_path_builder_move_to(builder, (float) points[0], (float) points[1]);
    for (int index = 1; index < count; index++) {
        gsk_path_builder_line_to(builder, (float) points[index * 2], (float) points[index * 2 + 1]);
    }
    return gsk_path_builder_free_to_path(builder);
}

/// The path of a bolt that was alight in the frame before and runs through the same points, taken
/// from it, or a new one.
static AuraBolt aura_bolt(AuraBolt *before, int count_before, const double *points, int count, double light) {
    size_t size = sizeof(double) * 2 * (size_t) count;
    for (int index = 0; index < count_before; index++) {
        AuraBolt *held = &before[index];
        if (!held->points || held->count != count || memcmp(held->points, points, size) != 0) continue;
        AuraBolt kept = *held;
        kept.light = light;
        held->points = NULL;
        held->path = NULL;
        return kept;
    }
    return (AuraBolt) {g_memdup2(points, size), count, light, aura_path(points, count)};
}

void tailscode_aura_set_bolts(
    GtkWidget *area, const double *points, const int *lengths, const double *lights, int stroke_count,
    const double *core, const double *glow) {
    TailscodeAura *aura = aura_of(area);
    if (!aura) return;
    if (core) memcpy(aura->bolt_core, core, sizeof aura->bolt_core);
    if (glow) memcpy(aura->bolt_glow, glow, sizeof aura->bolt_glow);
    if (stroke_count <= 0 && aura->bolt_count == 0) return;
    AuraBolt before[AURA_BOLTS];
    int count_before = aura->bolt_count, kept = 0, used = 0;
    memcpy(before, aura->bolts, sizeof(AuraBolt) * (size_t) count_before);
    for (int stroke = 0; stroke < stroke_count && kept < AURA_BOLTS; stroke++) {
        int length = lengths[stroke];
        if (length < 0 || used + length > AURA_BOLT_POINTS) break;
        if (length >= 2) {
            aura->bolts[kept++] = aura_bolt(before, count_before, &points[used * 2], length, lights[stroke]);
        }
        used += length;
    }
    aura->bolt_count = kept;
    for (int index = 0; index < count_before; index++) aura_drop(&before[index]);
}
