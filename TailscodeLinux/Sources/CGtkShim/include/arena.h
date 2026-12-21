#ifndef TAILSCODE_ARENA_H
#define TAILSCODE_ARENA_H

#include <gtk/gtk.h>
#include <stdint.h>

/// The Agents arena drawn as render nodes, from the scene Core builds for every client
/// (`ArenaScene`): outlines filled by the renderer under their own fill rule, holes cut with a fill
/// node that keeps everything outside them, round lights as gradients and discs, and words as
/// Pango layouts. Nothing here paints pixels on the main thread but the outlines' coverage, which
/// the renderer rasterises for each shape that moved.

/// One shape. `points` are x, y pairs in logical pixels; `contours` two ints an outline (first
/// point, point count); `layers` four ints a layer (first outline, outline count, even-odd, cut).
/// The layers make one coverage, which is filled once in `rgba`, so a shape fading out fades as one
/// piece: an adding layer joins it, a cutting one takes its outlines out of what came before.
/// `bounds` is the shape's reach, min x, min y, max x, max y.
void tailscode_arena_fill(
    GtkSnapshot *snapshot, const float *points, const int32_t *contours, const int32_t *layers,
    int layer_count, const float *rgba, const float *bounds);

/// Every shape of one frame painted into one texture on the CPU, each in its own slot, so the
/// renderer uploads one picture a frame and draws each shape as a slice of it, instead of making,
/// rasterising and uploading a mask for each of the frame's hundreds of shapes.
typedef struct _TailscodeArenaAtlas TailscodeArenaAtlas;

TailscodeArenaAtlas *tailscode_arena_atlas_new(void);
void tailscode_arena_atlas_free(TailscodeArenaAtlas *atlas);

/// Packs `count` shapes by their reach (`bounds`, four floats a shape, as `tailscode_arena_fill`
/// takes them) at `scale` device pixels a logical one, and readies a clear picture for them. A
/// shape whose `breaks` is set follows something that is not a shape, and starts a new run.
void tailscode_arena_atlas_begin(
    TailscodeArenaAtlas *atlas, const float *bounds, const uint8_t *breaks, int count, double scale);

/// Paints every packed shape: `layers` four ints a layer for the whole scene (as
/// `tailscode_arena_fill` reads them), `shapes` two ints a shape (its first layer, its layer
/// count) and `inks` four floats a shape. A frame with much to paint is shared by area between a
/// few helper threads and this one, each painting slots no other touches.
void tailscode_arena_atlas_paint(
    TailscodeArenaAtlas *atlas, const float *points, const int32_t *contours, const int32_t *layers,
    const int32_t *shapes, const float *inks);

/// Hands the painted picture to the renderer; nothing can be painted after.
void tailscode_arena_atlas_finish(TailscodeArenaAtlas *atlas);

/// Draws shape `index` from the picture: the first shape of a run draws the whole run, the rest
/// nothing. FALSE when it did not fit, for the caller to fill it as a path instead.
gboolean tailscode_arena_atlas_draw(TailscodeArenaAtlas *atlas, GtkSnapshot *snapshot, int index);

/// The bytes the atlas holds now, lent to the renderer and kept for reuse, for a check that it
/// stays bounded.
gsize tailscode_arena_atlas_bytes(TailscodeArenaAtlas *atlas);

/// A soft round light: full at the middle, falling to four tenths by nearly half its radius and to
/// nothing at its edge.
void tailscode_arena_glow(
    GtkSnapshot *snapshot, double x, double y, double radius, double red, double green, double blue,
    double alpha);

/// The arena's sky: the wall's deep colour falling to its ground, two spotlights sweeping slowly
/// from the top corners in the mood's light, a crowd of twinkling seats in the stands, a glow on
/// the floor and a vignette. `beam` is a texture made by `tailscode_arena_beam_new` for the same
/// light, drawn turned and stretched for each spotlight. `stands`, `groups` of them, are the
/// crowd baked by `tailscode_arena_stands_new`, pulsing apart; without them each seat is drawn.
/// Every gradient keeps to seven stops and every texture is drawn plain, never filtered, because
/// past either the GPU renderer paints the node into a picture of its own every frame.
void tailscode_arena_backdrop(
    GtkSnapshot *snapshot, double width, double height, const double *top, const double *bottom,
    const double *light, double heat, double time, GdkTexture *beam, GdkTexture *const *stands, int groups);

/// One of `groups` shares of the crowd in the stands, painted once at full brightness in a band
/// across the stage at `scale`, for the backdrop to pulse as a whole: the renderer then blends a
/// few pictures a frame instead of drawing hundreds of seats.
GdkTexture *tailscode_arena_stands_new(
    double width, double height, const double *light, double heat, int group, int groups, double scale);

/// The backdrop rendered once into a texture by the widget's own renderer, its spotlights and
/// seats held still, for the software renderer: it paints every gradient pixel by pixel on the
/// main thread, so a backdrop drawn afresh each frame would cost more than the frame. NULL before
/// the widget has a renderer.
GdkTexture *tailscode_arena_backdrop_bake(
    GtkWidget *widget, double width, double height, const double *top, const double *bottom,
    const double *light, double heat, GdkTexture *beam);

/// A baked backdrop laid over the widget at its own size.
void tailscode_arena_backdrop_still(GtkSnapshot *snapshot, GdkTexture *texture, double width, double height);

/// One spotlight's beam, painted once for a light and a heat: a cone along the texture's height,
/// its core and halo across, fading with distance as the shader on the Apple clients fades it.
GdkTexture *tailscode_arena_beam_new(const double *light, double heat);

/// A line of words in the arena's face, `size` pixels, black when `heavy`, bold otherwise.
PangoLayout *tailscode_arena_words_new(GtkWidget *widget, const char *text, double size, gboolean heavy);

/// Draws `layout` centred on `x`, `y`, turned by `tilt` radians and scaled by `stretch` from the
/// size it was set at to `size`, over a soft shadow a little below.
void tailscode_arena_words(
    GtkSnapshot *snapshot, PangoLayout *layout, double x, double y, double tilt, double size,
    double stretch, const double *rgba);

#endif
