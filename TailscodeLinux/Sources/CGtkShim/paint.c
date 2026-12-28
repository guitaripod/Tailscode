#include "include/CGtkShim.h"
#include <math.h>
#include <string.h>

#define TAILSCODE_TYPE_PAINT (tailscode_paint_get_type())
G_DECLARE_FINAL_TYPE(TailscodePaint, tailscode_paint, TAILSCODE, PAINT, GtkWidget)

struct _TailscodePaint {
    GtkWidget parent_instance;
    TailscodeSnapshotDraw draw;
    void *data;
    void (*destroy)(void *);
};

G_DEFINE_FINAL_TYPE(TailscodePaint, tailscode_paint, GTK_TYPE_WIDGET)

static void tailscode_paint_snapshot(GtkWidget *widget, GtkSnapshot *snapshot) {
    TailscodePaint *self = TAILSCODE_PAINT(widget);
    int width = gtk_widget_get_width(widget);
    int height = gtk_widget_get_height(widget);
    if (!self->draw || width <= 0 || height <= 0 || tailscode_is_quitting()) return;
    self->draw(snapshot, width, height, self->data);
}

static void tailscode_paint_finalize(GObject *object) {
    TailscodePaint *self = TAILSCODE_PAINT(object);
    if (self->destroy && self->data) self->destroy(self->data);
    self->data = NULL;
    self->draw = NULL;
    G_OBJECT_CLASS(tailscode_paint_parent_class)->finalize(object);
}

static void tailscode_paint_class_init(TailscodePaintClass *class) {
    G_OBJECT_CLASS(class)->finalize = tailscode_paint_finalize;
    GTK_WIDGET_CLASS(class)->snapshot = tailscode_paint_snapshot;
    gtk_widget_class_set_css_name(GTK_WIDGET_CLASS(class), "paint-layer");
}

static void tailscode_paint_init(TailscodePaint *self) { (void)self; }

GtkWidget *tailscode_paint_new(TailscodeSnapshotDraw draw, void *data, void (*destroy)(void *)) {
    TailscodePaint *self = g_object_new(TAILSCODE_TYPE_PAINT, NULL);
    self->draw = draw;
    self->data = data;
    self->destroy = destroy;
    g_signal_connect(self, "notify::scale-factor", G_CALLBACK(gtk_widget_queue_draw), NULL);
    return GTK_WIDGET(self);
}

void tailscode_paint_set_draw(
    GtkWidget *widget, TailscodeSnapshotDraw draw, void *data, void (*destroy)(void *)) {
    TailscodePaint *self = TAILSCODE_PAINT(widget);
    if (self->destroy && self->data) self->destroy(self->data);
    self->draw = draw;
    self->data = data;
    self->destroy = destroy;
    gtk_widget_queue_draw(widget);
}

double tailscode_widget_device_scale(GtkWidget *widget) {
    GtkNative *native = widget ? gtk_widget_get_native(widget) : NULL;
    GdkSurface *surface = native ? gtk_native_get_surface(native) : NULL;
    if (surface) {
        double scale = gdk_surface_get_scale(surface);
        if (scale > 0) return scale;
    }
    return widget ? MAX(1, gtk_widget_get_scale_factor(widget)) : 1;
}

gboolean tailscode_widget_draws_with_gpu(GtkWidget *widget) {
    GtkNative *native = widget ? gtk_widget_get_native(widget) : NULL;
    GskRenderer *renderer = native ? gtk_native_get_renderer(native) : NULL;
    if (!renderer) return FALSE;
    return strstr(G_OBJECT_TYPE_NAME(renderer), "Cairo") == NULL;
}

struct _TailscodePicture {
    cairo_surface_t *surface;
    GdkTexture *texture;
    double width;
    double height;
    gsize bytes;
};

TailscodePicture *tailscode_picture_new(void) { return g_new0(TailscodePicture, 1); }

static void picture_clear(TailscodePicture *picture) {
    if (!picture) return;
    if (picture->surface) cairo_surface_destroy(picture->surface);
    picture->surface = NULL;
    g_clear_object(&picture->texture);
    picture->bytes = 0;
}

void tailscode_picture_free(TailscodePicture *picture) {
    if (!picture) return;
    picture_clear(picture);
    g_free(picture);
}

gboolean tailscode_picture_has_pixels(TailscodePicture *picture) {
    return picture && (picture->surface || picture->texture);
}

static void picture_release_surface(gpointer data) { cairo_surface_destroy(data); }

void tailscode_picture_paint(
    TailscodePicture *picture, double width, double height, double scale, gboolean gpu,
    TailscodePictureDraw draw, void *data) {
    if (!picture) return;
    picture_clear(picture);
    if (width <= 0 || height <= 0) return;
    if (scale <= 0) scale = 1;
    int pixel_width = MAX(1, (int)ceil(width * scale - 0.01));
    int pixel_height = MAX(1, (int)ceil(height * scale - 0.01));
    cairo_surface_t *surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, pixel_width, pixel_height);
    if (cairo_surface_status(surface) != CAIRO_STATUS_SUCCESS) {
        cairo_surface_destroy(surface);
        return;
    }
    cairo_surface_set_device_scale(surface, pixel_width / width, pixel_height / height);
    cairo_t *cr = cairo_create(surface);
    if (draw) draw(cr, width, height, data);
    cairo_destroy(cr);
    cairo_surface_flush(surface);
    picture->width = width;
    picture->height = height;
    int stride = cairo_image_surface_get_stride(surface);
    picture->bytes = (gsize)stride * (gsize)pixel_height;
    if (gpu) {
        GBytes *bytes = g_bytes_new_with_free_func(
            cairo_image_surface_get_data(surface), picture->bytes, picture_release_surface, surface);
        picture->texture =
            gdk_memory_texture_new(pixel_width, pixel_height, GDK_MEMORY_DEFAULT, bytes, (gsize)stride);
        g_bytes_unref(bytes);
    } else {
        picture->surface = surface;
    }
}

void tailscode_picture_append(
    TailscodePicture *picture, GtkSnapshot *snapshot, double x, double y, double width, double height) {
    if (!picture || width <= 0 || height <= 0) return;
    graphene_rect_t bounds = GRAPHENE_RECT_INIT((float)x, (float)y, (float)width, (float)height);
    if (picture->texture) {
        gtk_snapshot_append_texture(snapshot, picture->texture, &bounds);
        return;
    }
    if (!picture->surface || picture->width <= 0 || picture->height <= 0) return;
    cairo_t *cr = gtk_snapshot_append_cairo(snapshot, &bounds);
    cairo_translate(cr, x, y);
    cairo_scale(cr, width / picture->width, height / picture->height);
    cairo_set_source_surface(cr, picture->surface, 0, 0);
    cairo_pattern_set_filter(cairo_get_source(cr), CAIRO_FILTER_GOOD);
    cairo_paint(cr);
    cairo_destroy(cr);
}

static GdkRGBA rgba(double red, double green, double blue, double alpha) {
    GdkRGBA colour = {(float)red, (float)green, (float)blue, (float)CLAMP(alpha, 0, 1)};
    return colour;
}

static GskRoundedRect rounded(double x, double y, double width, double height, double radius) {
    GskRoundedRect shape;
    graphene_rect_t rect = GRAPHENE_RECT_INIT((float)x, (float)y, (float)MAX(0, width), (float)MAX(0, height));
    double limit = MIN(width, height) / 2;
    gsk_rounded_rect_init_from_rect(&shape, &rect, (float)CLAMP(radius, 0, MAX(0, limit)));
    return shape;
}

static GskColorStop *color_stops(const double *stops, int count) {
    GskColorStop *out = g_new(GskColorStop, MAX(1, count));
    for (int index = 0; index < count; index++) {
        const double *run = stops + index * 5;
        out[index].offset = (float)CLAMP(run[0], 0, 1);
        out[index].color = rgba(run[1], run[2], run[3], run[4]);
    }
    return out;
}

void tailscode_snap_radial(
    GtkSnapshot *snapshot, double cx, double cy, double inner, double outer, const double *stops,
    int count) {
    if (outer <= 0 || count < 2) return;
    graphene_rect_t bounds =
        GRAPHENE_RECT_INIT((float)(cx - outer), (float)(cy - outer), (float)(2 * outer), (float)(2 * outer));
    graphene_point_t centre = GRAPHENE_POINT_INIT((float)cx, (float)cy);
    GskColorStop *colours = color_stops(stops, count);
    gtk_snapshot_append_radial_gradient(
        snapshot, &bounds, &centre, (float)outer, (float)outer, (float)CLAMP(inner / outer, 0, 1), 1.0f,
        colours, (gsize)count);
    g_free(colours);
}

void tailscode_snap_outline(
    GtkSnapshot *snapshot, const double *steps, int count, double red, double green, double blue, double alpha,
    double line) {
    if (steps == NULL || count < 2 || alpha <= 0.002) return;
    GskPathBuilder *builder = gsk_path_builder_new();
    for (int index = 0; index < count; index++) {
        const double *step = &steps[index * 7];
        switch ((int)step[0]) {
        case 0: gsk_path_builder_move_to(builder, (float)step[1], (float)step[2]); break;
        case 1: gsk_path_builder_line_to(builder, (float)step[1], (float)step[2]); break;
        case 2:
            gsk_path_builder_cubic_to(
                builder, (float)step[3], (float)step[4], (float)step[5], (float)step[6], (float)step[1],
                (float)step[2]);
            break;
        default: gsk_path_builder_close(builder); break;
        }
    }
    GskPath *path = gsk_path_builder_free_to_path(builder);
    GdkRGBA ink = {(float)red, (float)green, (float)blue, (float)alpha};
    if (line > 0) {
        GskStroke *stroke = gsk_stroke_new((float)line);
        gtk_snapshot_append_stroke(snapshot, path, stroke, &ink);
        gsk_stroke_free(stroke);
    } else {
        gtk_snapshot_append_fill(snapshot, path, GSK_FILL_RULE_WINDING, &ink);
    }
    gsk_path_unref(path);
}

/// A circle traced `line` wide. It is the border of a box with corners as round as it is wide, which
/// the GPU draws by itself: the same circle as a path is painted into a picture as wide as it first.
void tailscode_snap_circle(
    GtkSnapshot *snapshot, double x, double y, double radius, double line, double red, double green, double blue,
    double alpha) {
    double out = radius + line / 2;
    if (alpha <= 0.002 || radius <= 0 || line <= 0) return;
    float width = (float)MIN(line, out);
    GdkRGBA ink = {(float)red, (float)green, (float)blue, (float)MIN(1, alpha)};
    GskRoundedRect box;
    gsk_rounded_rect_init_from_rect(
        &box, &GRAPHENE_RECT_INIT((float)(x - out), (float)(y - out), (float)(2 * out), (float)(2 * out)), (float)out);
    gtk_snapshot_append_border(
        snapshot, &box, (float[4]){width, width, width, width}, (GdkRGBA[4]){ink, ink, ink, ink});
}

/// The finest scale of any screen the app may be on.
static double finest_screen_scale(void) {
    GdkDisplay *display = gdk_display_get_default();
    GListModel *monitors = display ? gdk_display_get_monitors(display) : NULL;
    double finest = 1;
    for (guint index = 0; monitors && index < g_list_model_get_n_items(monitors); index++) {
        GdkMonitor *monitor = g_list_model_get_item(monitors, index);
        finest = MAX(finest, gdk_monitor_get_scale(monitor));
        g_object_unref(monitor);
    }
    return finest;
}

/// Draws a texture resampled to its place. GTK resamples a scaled texture at one pixel to a point
/// of the node's own space whatever the screen's scale is, so the node is laid out in the finest
/// screen's pixels and brought back to points around it: a picture on a screen at twice the size
/// keeps all the detail the screen can show.
void tailscode_snap_texture(
    GtkSnapshot *snapshot, GdkTexture *texture, double x, double y, double width, double height) {
    if (texture == NULL || width <= 0 || height <= 0) return;
    double scale = finest_screen_scale();
    graphene_rect_t pixels =
        GRAPHENE_RECT_INIT((float)(x * scale), (float)(y * scale), (float)(width * scale), (float)(height * scale));
    gtk_snapshot_save(snapshot);
    gtk_snapshot_scale(snapshot, (float)(1 / scale), (float)(1 / scale));
    gtk_snapshot_append_scaled_texture(snapshot, texture, GSK_SCALING_FILTER_TRILINEAR, &pixels);
    gtk_snapshot_restore(snapshot);
}

gboolean tailscode_widget_sight_in(GtkWidget *widget, GtkWidget *space, double *out) {
    graphene_rect_t bounds;
    if (widget == NULL || space == NULL || out == NULL) return FALSE;
    if (!gtk_widget_get_mapped(widget) || !gtk_widget_get_mapped(space)) return FALSE;
    if (!gtk_widget_compute_bounds(widget, space, &bounds)) return FALSE;
    out[0] = bounds.origin.x;
    out[1] = bounds.origin.y;
    out[2] = bounds.size.width;
    out[3] = bounds.size.height;
    graphene_rect_t seen = bounds;
    gboolean in_sight = TRUE;
    for (GtkWidget *above = gtk_widget_get_parent(widget); above != NULL && above != space;
         above = gtk_widget_get_parent(above)) {
        graphene_rect_t port;
        if (!GTK_IS_SCROLLED_WINDOW(above)) continue;
        if (!gtk_widget_compute_bounds(above, space, &port)) continue;
        if (!graphene_rect_intersection(&seen, &port, &seen)) {
            in_sight = FALSE;
            break;
        }
    }
    double area = (double)bounds.size.width * (double)bounds.size.height;
    out[4] = in_sight && area > 0
        ? ((double)seen.size.width * (double)seen.size.height) / area
        : 0;
    return TRUE;
}

void tailscode_snap_push_rounded_clip(
    GtkSnapshot *snapshot, double x, double y, double width, double height, double radius) {
    GskRoundedRect shape = rounded(x, y, width, height, radius);
    gtk_snapshot_push_rounded_clip(snapshot, &shape);
}

static void draw_fine_grid(cairo_t *cr, double width, double height, void *data) {
    double pixel = 1 / *(double *)data;
    cairo_set_antialias(cr, CAIRO_ANTIALIAS_NONE);
    cairo_set_source_rgb(cr, 1, 1, 1);
    for (int row = 0; row * pixel < height; row++)
        for (int column = row % 2; column * pixel < width; column += 2)
            cairo_rectangle(cr, column * pixel, row * pixel, pixel, pixel);
    cairo_fill(cr);
}

double tailscode_picture_loss(int scale) {
    enum { SIDE = 20 };
    double fineness = scale;
    int across = SIDE * scale;
    GskRenderer *renderer = gsk_cairo_renderer_new();
    if (!gsk_renderer_realize_for_display(renderer, gdk_display_get_default(), NULL)) {
        g_object_unref(renderer);
        return -1;
    }
    TailscodePicture *picture = tailscode_picture_new();
    tailscode_picture_paint(picture, SIDE, SIDE, scale, TRUE, draw_fine_grid, &fineness);
    GtkSnapshot *snapshot = gtk_snapshot_new();
    gtk_snapshot_scale(snapshot, (float)scale, (float)scale);
    tailscode_picture_append(picture, snapshot, 0, 0, SIDE, SIDE);
    GskRenderNode *node = gtk_snapshot_free_to_node(snapshot);
    GdkTexture *shown = gsk_renderer_render_texture(
        renderer, node, &GRAPHENE_RECT_INIT(0, 0, (float)across, (float)across));
    guchar *pixels = g_malloc((gsize)across * (gsize)across * 4);
    gdk_texture_download(shown, pixels, (gsize)across * 4);
    double loss = 0;
    for (int row = 0; row < across; row++)
        for (int column = 0; column < across; column++) {
            int wanted = (row + column) % 2 ? 0 : 255;
            loss += abs(pixels[(row * across + column) * 4] - wanted) / 255.0;
        }
    g_free(pixels);
    g_object_unref(shown);
    gsk_render_node_unref(node);
    tailscode_picture_free(picture);
    gsk_renderer_unrealize(renderer);
    g_object_unref(renderer);
    return loss / (across * across);
}


/// How many square points of `node` GTK paints or copies through a picture of their own before the GPU
/// sees them: cairo drawings, strokes and fills (rasterised with cairo and uploaded), blurs, masks and
/// groups faded as one. What is clipped away is not counted.
static double painted_area(GskRenderNode *node, const graphene_rect_t *seen) {
    if (!node) return 0;
    graphene_rect_t bounds;
    gsk_render_node_get_bounds(node, &bounds);
    if (seen && !graphene_rect_intersection(&bounds, seen, &bounds)) return 0;
    double area = (double)bounds.size.width * bounds.size.height;
    switch (gsk_render_node_get_node_type(node)) {
    case GSK_CAIRO_NODE:
    case GSK_STROKE_NODE:
    case GSK_FILL_NODE:
    case GSK_MASK_NODE: return area;
    case GSK_BLUR_NODE: return area + painted_area(gsk_blur_node_get_child(node), seen);
    case GSK_OPACITY_NODE: {
        GskRenderNode *child = gsk_opacity_node_get_child(node);
        double group = gsk_render_node_get_node_type(child) == GSK_CONTAINER_NODE ? area : 0;
        return group + painted_area(child, seen);
    }
    case GSK_CLIP_NODE: return painted_area(gsk_clip_node_get_child(node), &bounds);
    case GSK_ROUNDED_CLIP_NODE: return painted_area(gsk_rounded_clip_node_get_child(node), &bounds);
    case GSK_TRANSFORM_NODE: return painted_area(gsk_transform_node_get_child(node), NULL);
    case GSK_DEBUG_NODE: return painted_area(gsk_debug_node_get_child(node), seen);
    case GSK_CONTAINER_NODE: {
        double total = 0;
        for (guint index = 0; index < gsk_container_node_get_n_children(node); index++) {
            total += painted_area(gsk_container_node_get_child(node, index), seen);
        }
        return total;
    }
    default: return 0;
    }
}

double tailscode_widget_painted_area(GtkWidget *widget) {
    double width = gtk_widget_get_width(widget), height = gtk_widget_get_height(widget);
    if (width <= 0 || height <= 0) return -1;
    GtkSnapshot *snapshot = gtk_snapshot_new();
    GTK_WIDGET_GET_CLASS(widget)->snapshot(widget, snapshot);
    GskRenderNode *node = gtk_snapshot_free_to_node(snapshot);
    if (!node) return -1;
    double area = painted_area(node, NULL);
    gsk_render_node_unref(node);
    return area;
}
