#ifndef TAILSCODE_PAINT_H
#define TAILSCODE_PAINT_H

#include <gtk/gtk.h>

/// Drawing that costs the GPU and not the main thread. A paint widget hands its snapshot to the
/// caller, who builds it from pictures painted once and from gradients the renderer draws itself.
/// Under a GPU renderer a picture is a texture node, uploaded once and cached by the renderer; under
/// the cairo renderer it is a cairo node replaying one surface, which is a copy. Nothing here
/// rasterises per frame unless the caller paints a picture again.

typedef void (*TailscodeSnapshotDraw)(GtkSnapshot *snapshot, double width, double height, void *data);

/// A widget whose snapshot is `draw`, called with its own size. `destroy` runs once when the
/// widget is finalized, the only moment `data` is provably never drawn with again.
GtkWidget *tailscode_paint_new(TailscodeSnapshotDraw draw, void *data, void (*destroy)(void *));

/// Gives a paint widget made without one its drawing, for an owner that needs the widget before it
/// can hand the widget itself to the closure. `destroy` runs once when the widget is finalized.
void tailscode_paint_set_draw(
    GtkWidget *widget, TailscodeSnapshotDraw draw, void *data, void (*destroy)(void *));

/// Device pixels per logical pixel where the widget is shown: the surface's own scale, which is
/// fractional under a fractionally scaled desktop, or the widget's integer factor before it has one.
double tailscode_widget_device_scale(GtkWidget *widget);

/// Whether the widget's window draws with a GPU renderer (Vulkan or GL) rather than cairo.
gboolean tailscode_widget_draws_with_gpu(GtkWidget *widget);

typedef struct _TailscodePicture TailscodePicture;
typedef void (*TailscodePictureDraw)(cairo_t *cr, double width, double height, void *data);

TailscodePicture *tailscode_picture_new(void);
void tailscode_picture_free(TailscodePicture *picture);

/// Paints the picture again: `width` by `height` logical pixels at `scale` device pixels each, on
/// a cleared surface handed to `draw`. With `gpu` the pixels become a texture at once and the
/// surface is let go; otherwise the surface is kept for the cairo renderer to replay.
void tailscode_picture_paint(
    TailscodePicture *picture, double width, double height, double scale, gboolean gpu,
    TailscodePictureDraw draw, void *data);

gboolean tailscode_picture_has_pixels(TailscodePicture *picture);

/// Draws the picture stretched over the rectangle.
void tailscode_picture_append(
    TailscodePicture *picture, GtkSnapshot *snapshot, double x, double y, double width, double height);

/// How much of a grid one device pixel fine is lost between painting a picture as a texture and a
/// screen `scale` times as fine showing it: 0 when every pixel arrives, about half when the grid
/// is smeared to grey, below 0 when nothing could be rendered. For the self test.
double tailscode_picture_loss(int scale);

/// An outline in one colour, filled by the winding rule or, for a `line` above zero, traced that
/// wide. `steps` is `count` runs of seven: 0 to move, 1 to draw a line, 2 a curve, 3 to close, then the
/// step's points with its end first and a curve's two controls after it.
void tailscode_snap_outline(
    GtkSnapshot *snapshot, const double *steps, int count, double red, double green, double blue, double alpha,
    double line);

/// A circle about (`x`, `y`) traced `line` wide.
void tailscode_snap_circle(
    GtkSnapshot *snapshot, double x, double y, double radius, double line, double red, double green, double blue,
    double alpha);

/// A radial gradient about (`cx`, `cy`) from `inner` to `outer`, drawn over the square that holds
/// the outer circle. `stops` is `count` runs of offset, red, green, blue, alpha.
void tailscode_snap_radial(
    GtkSnapshot *snapshot, double cx, double cy, double inner, double outer, const double *stops,
    int count);

/// Draws a texture stretched over the rectangle, filtered both ways, so a picture drawn at any
/// size between a thumbnail's and a window's is smooth on every frame of the way.
void tailscode_snap_texture(
    GtkSnapshot *snapshot, GdkTexture *texture, double x, double y, double width, double height);

/// Where `widget` stands in `space`, an ancestor or a sibling under the same root, as x, y, width
/// and height in `out`, followed by the share of its area (0…1) that shows through every scroller
/// it is inside: a tile scrolled out of its transcript is laid out and mapped and not in sight.
/// False when either is not laid out.
gboolean tailscode_widget_sight_in(GtkWidget *widget, GtkWidget *space, double *out);

/// Clips what follows to a rounded rectangle; `gtk_snapshot_pop` ends it.
void tailscode_snap_push_rounded_clip(
    GtkSnapshot *snapshot, double x, double y, double width, double height, double radius);

/// How many square points of what `widget` draws itself GTK rasterises or copies through a picture of
/// their own before the GPU sees them, for a self test to hold what moves every frame to; -1 before it
/// has a size.
double tailscode_widget_painted_area(GtkWidget *widget);

#endif
