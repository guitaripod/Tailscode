#pragma once
#include <glib.h>
#include <gtk/gtk.h>

/// The neural trace's drawing. The head's two picture layers are cairo image surfaces the shim owns
/// and the Swift compositor writes into, and the nodes, wires, glyph and card are painted by Swift
/// through cairo into a canvas whose draw callback it supplies. Neither decides anything: a
/// picture, a size and a colour are always the caller's.

typedef void (*TailscodeCanvasDraw)(cairo_t *cr, int width, int height, void *data);

/// A drawing area that calls `draw` with its own cairo context and size. `destroy` runs once when
/// the widget is finalized, which is the only moment `data` is provably never drawn with again.
GtkWidget *tailscode_canvas_new(TailscodeCanvasDraw draw, void *data, void (*destroy)(void *));

/// The same canvas announced to assistive technology as a list, for the step list.
GtkWidget *tailscode_list_canvas_new(TailscodeCanvasDraw draw, void *data, void (*destroy)(void *));

/// A drawing area that paints one ARGB32 image surface the caller fills with `tailscode_layer_blit`.
/// `opaque` replaces what is under it; otherwise the surface is laid over it, premultiplied.
GtkWidget *tailscode_layer_new(gboolean opaque);

/// Gives the layer a surface of `width` by `height` device pixels drawn at `scale` device pixels
/// per logical one, cleared to transparent. A layer already that size is left as it is.
void tailscode_layer_resize(GtkWidget *layer, int width, int height, int scale);

/// The same with a fractional scale, which is how a picture rendered smaller than the layer is
/// stretched back to it: the surface is `width` by `height` device pixels and the layer paints it
/// `width / scale` points wide, smoothly whenever that is not a whole pixel per pixel.
void tailscode_layer_resize_scaled(GtkWidget *layer, int width, int height, double scale);

/// Frees the surface and leaves the layer blank, for a pane that is parked.
void tailscode_layer_release(GtkWidget *layer);

/// Copies the rows `y..<y+h`, columns `x..<x+w`, of a tightly packed BGRA picture `width` pixels
/// wide into the layer's surface and asks for a redraw. A picture of another size is ignored.
void tailscode_layer_blit(
    GtkWidget *layer, const guint8 *bytes, int width, int height, int x, int y, int w, int h);

/// Paints the surface scaled by `scale` about the point (`cx`, `cy`) given as fractions of the
/// layer, which is the interior and the nodes following a dive. A scale of one is pixel-exact.
void tailscode_layer_zoom(GtkWidget *layer, double cx, double cy, double scale);

/// Where the surface sits behind the layer's window, in logical pixels: the layer paints it
/// shifted left and up by this much, which is how a stage shows a head trimmed to its own bounds
/// from a picture rendered over the whole design space.
void tailscode_layer_set_offset(GtkWidget *layer, double ox, double oy);

/// The cairo surface the layer paints, borrowed and never to be destroyed by the caller; NULL
/// before the layer has one. A move paints it scaled, which is how the head travels.
cairo_surface_t *tailscode_layer_surface(GtkWidget *layer);

/// The caller drew on the layer's own surface: it is shown from here on, in place of the picture
/// held from before the layer's last resize.
void tailscode_layer_painted(GtkWidget *layer);

/// What the layer's surface holds, in bytes, for the harness.
gsize tailscode_layer_footprint(GtkWidget *layer);

/// Presses, with how many were made in a row and which button, wherever they land inside `widget`.
/// Watched in the capture phase and never claimed, so the press keeps its ordinary meaning.
void tailscode_on_click_at(
    GtkWidget *widget, void (*handler)(double x, double y, int presses, int button, void *data),
    void *data);

/// Text through Pango, for painting onto a Swift-owned cairo context. `font` is a Pango font
/// description ("Monospace Bold 9"), `width` the wrap width in pixels or a number below one for
/// none. `align` is 0 left, 1 centre, 2 right; `max_lines` of zero is unlimited and a limit
/// ellipsizes the last line it keeps.
void tailscode_text_measure(
    const char *text, const char *font, double width, int max_lines, double *out_width,
    double *out_height);
double tailscode_text_draw(
    cairo_t *cr, const char *text, const char *font, double x, double y, double width, int align,
    int max_lines, double red, double green, double blue, double alpha);

/// The same with Pango markup, for a word set in two weights.
double tailscode_markup_draw(
    cairo_t *cr, const char *markup, const char *font, double x, double y, double width, int align,
    int max_lines, double red, double green, double blue, double alpha);

/// Text for a poster: the same as `tailscode_text_draw` with a line-height factor (1 is the
/// font's own, 0 leaves it) and a letter spacing in pixels added after every glyph.
double tailscode_poster_text(
    cairo_t *cr, const char *text, const char *font, double x, double y, double width, int align,
    int max_lines, double line_factor, double tracking, double red, double green, double blue,
    double alpha);

/// Text for a card: wrapped lines set `line_height` apart in user units, whatever the face's own
/// leading is and at whatever scale the context is drawn, so a paragraph reserves the room its
/// layout computed. The leading is read from the layout's own first line.
double tailscode_poster_text_leaded(
    cairo_t *cr, const char *text, const char *font, double x, double y, double width, int align,
    int max_lines, double line_height, double tracking, double red, double green, double blue,
    double alpha);

/// A cairo surface as PNG bytes, newly allocated (free with `g_free`), or NULL on failure.
unsigned char *tailscode_surface_png(cairo_surface_t *surface, gsize *out_len);

/// Whether the pointer is over `widget` or the keyboard is on it, announced once when either
/// begins and once when both have ended. Never claimed, so the widget keeps its own behaviour.
void tailscode_on_hover_focus(
    GtkWidget *widget, void (*enter)(void *), void (*leave)(void *), void *data);

/// A container that keeps its one child at a fixed proportion, as wide as the space allows up to
/// `max_width` and centred, and asks for exactly the height that proportion needs. It requests
/// almost no width of its own, so a narrow pane is never widened by it.
GtkWidget *tailscode_aspect_new(double ratio, int max_width);
void tailscode_aspect_set_child(GtkWidget *aspect, GtkWidget *child);

/// Hands the allocator's free pages back to the system, for the moment after the head's layers
/// are decoded and resampled and their transient copies are gone.
void tailscode_malloc_trim(void);

/// The brain's row: one container whose children are placed by rectangles Swift computes at the
/// moment of allocation, in the order they were added (which is also their stacking order and
/// their focus order). It asks for almost no width, so a narrow pane is never widened by it, and
/// for the height Swift gives for the width it is about to be allocated. A child the solver does
/// not place is hidden with `set_child_visible`, which keeps it realised and out of every pointer
/// and focus walk, so a move between the card and the stage never re-parents anything.
typedef struct TailscodeBrainRowSink TailscodeBrainRowSink;
typedef void (*TailscodeBrainRowSolve)(int width, int height, TailscodeBrainRowSink *sink, void *data);
typedef int (*TailscodeBrainRowHeight)(int width, void *data);

GtkWidget *tailscode_brain_row_new(
    TailscodeBrainRowSolve solve, TailscodeBrainRowHeight height, void *data,
    void (*destroy)(void *));
void tailscode_brain_row_add(GtkWidget *row, GtkWidget *child);
void tailscode_brain_row_remove(GtkWidget *row, GtkWidget *child);
/// Moves a child to the top of the stacking and focus order.
void tailscode_brain_row_raise(GtkWidget *row, GtkWidget *child);
/// Asks for another allocation pass, which runs the solver again.
void tailscode_brain_row_invalidate(GtkWidget *row);
/// Asks for another measure, which asks Swift for the height again.
void tailscode_brain_row_remeasure(GtkWidget *row);
void tailscode_brain_row_place(
    TailscodeBrainRowSink *sink, GtkWidget *child, int x, int y, int width, int height);

/// Places a child of `width` by `height` in its own points at `x`, `y` of the row, drawn `zoom`
/// times larger: GTK lays it out and picks in it as if it were its normal size, and its words and
/// lines are drawn at the pixels they land on.
void tailscode_brain_row_place_magnified(
    TailscodeBrainRowSink *sink, GtkWidget *child, int x, int y, int width, int height, double zoom);

/// Focus arriving on `widget` or one of its descendants, and leaving it, announced once each way.
/// The widget keeps its own behaviour; the handler's data is released with it.
void tailscode_on_focus_change(
    GtkWidget *widget, void (*enter)(void *), void (*leave)(void *), void *data);

/// The font a widget's style gives its text, as a Pango description string (free with `g_free`):
/// how a canvas draws a word in the same face, weight and size as the labels beside it.
char *tailscode_widget_font(GtkWidget *widget);

/// The height of a label's laid-out text, in pixels.
double tailscode_label_line_height(GtkWidget *label);

/// How the text layout cache has done since launch: hits, misses and the layouts it holds.
void tailscode_text_cache_stats(long *hits, long *misses, int *entries);

/// What a scroll controller heard: `kind` is 0 for fingers beginning a gesture, 1 for an event
/// that moves, 2 for the fingers lifting and 3 for the speed a lifted gesture leaves, in pixels a
/// second. `dy` is in pixels when `flags` has bit 1 (a touchpad) and in notches of a wheel, which
/// may be fractions of one, when it has not. Bit 2 says the pointer is over a scrolled window
/// that sits inside the widget and has something to scroll.
typedef gboolean (*TailscodeScrollStream)(int kind, double dy, int flags, void *data);

/// A scroll controller on `widget` that hears every vertical event as it is, with no rounding to
/// whole notches: a wheel with fine steps and a touchpad send fractions, and a controller that
/// waits for a whole notch lets every one of them through to whatever the widget sits in.
/// `capture` hears an event on its way down to what is under the pointer, before anything has
/// taken it; otherwise after the widgets inside have had it. `kinetic` asks for the speed at the
/// end of a gesture. `probe` fills bit 2 of the flags. The handler's answer to a moving event is
/// whether the event stops here.
void tailscode_connect_scroll_stream(
    GtkWidget *widget, gboolean capture, gboolean kinetic, gboolean probe, TailscodeScrollStream handler,
    void *data);
