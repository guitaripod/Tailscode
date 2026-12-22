#pragma once
#include <gtk/gtk.h>

/// What pressing something with a controller comes to.
typedef enum {
    TAILSCODE_PAD_NOTHING = 0,
    /// A button, a check, a row or an item: clicked or activated.
    TAILSCODE_PAD_PRESS,
    /// A menu button: its menu opens.
    TAILSCODE_PAD_OPEN,
    /// A switch: the other way.
    TAILSCODE_PAD_FLIP,
    /// Something to write in: it takes the keyboard.
    TAILSCODE_PAD_WRITE,
    /// Something left and right turn down and up.
    TAILSCODE_PAD_TURN,
    /// A widget that listens for clicks itself: it gets one.
    TAILSCODE_PAD_CLICK,
    /// A link inside a label: it is followed.
    TAILSCODE_PAD_LINK,
    /// Something only a secondary click does anything to: its menu opens.
    TAILSCODE_PAD_MENU,
    /// Something drawn in one piece that is worked with the keyboard once it has it.
    TAILSCODE_PAD_FOCUS,
} TailscodePadDeed;

typedef struct {
    GtkWidget *widget;
    TailscodePadDeed deed;
    /// Where all of it is on its surface, in sight or not.
    double x, y, width, height;
    /// The area it scrolls in, or -1.
    int area;
    gboolean has_menu;
    char *link;
    /// Which of its widget's links it is.
    int link_index;
} TailscodePadTarget;

/// A part of the surface that scrolls.
typedef struct {
    GtkWidget *widget;
    double x, y, width, height;
    /// The area it is in itself, or -1.
    int within;
    gboolean up, down, left, right;
} TailscodePadArea;

typedef struct {
    TailscodePadTarget *targets;
    int count;
    TailscodePadArea *areas;
    int area_count;
} TailscodePadSight;

/// Marks a widget that answers clicks through a gesture of its own, or has a menu on a secondary one, under
/// the names the keyboard's letters know it by.
void tailscode_pad_mark(GtkWidget *widget, gboolean menu);
/// Has the ring pass over a widget that takes clicks only to close something.
void tailscode_pad_overlook(GtkWidget *widget);
/// Has the ring go to a widget the pointer passes through because what is under it answers for it.
void tailscode_pad_reach(GtkWidget *widget);

/// What pressing something takes.
typedef enum {
    TAILSCODE_PAD_GROUND_PLAIN = 0,
    /// It counts only once it has been held.
    TAILSCODE_PAD_GROUND_HELD,
    /// The same, and it times that itself.
    TAILSCODE_PAD_GROUND_HOLDS_ITSELF,
} TailscodePadGround;
void tailscode_pad_set_ground(GtkWidget *widget, TailscodePadGround ground);
TailscodePadGround tailscode_pad_ground(GtkWidget *widget);

/// Says that what is on this card answers an agent, and which button of it says no where there is one.
void tailscode_pad_set_asking(GtkWidget *card, GtkWidget *no);
/// The card an agent asks on that this is on, or NULL.
GtkWidget *tailscode_pad_asks(GtkWidget *widget);
/// The button that says no on the card this is on, or NULL.
GtkWidget *tailscode_pad_says_no(GtkWidget *widget);

/// Everything in sight on this surface that can be pressed, and what of it scrolls.
TailscodePadSight *tailscode_pad_look(GtkWidget *native);
void tailscode_pad_look_free(TailscodePadSight *sight);

/// Where a widget is on its surface now. False when it is not to be seen.
gboolean tailscode_pad_place(GtkWidget *widget, GtkWidget *native, double *x, double *y, double *width, double *height);

/// Presses something the way a pointer would. False when there was nothing to press.
gboolean tailscode_pad_press(GtkWidget *widget, TailscodePadDeed deed, const char *link);
/// Shows something held down for as long as `down` says.
void tailscode_pad_light(GtkWidget *widget, gboolean down);
/// Has something, and all it is in, look as it does under a pointer, so that what shows only there is seen.
/// NULL lets go of the last.
void tailscode_pad_hover(GtkWidget *widget);
/// Whether it is the chosen row of a list.
gboolean tailscode_pad_is_chosen(GtkWidget *widget);
/// Opens the menu of a widget, of what is around it or of what is in it.
gboolean tailscode_pad_menu(GtkWidget *widget);
/// Turns a slider or a stepper by one step. False when it is at its end.
gboolean tailscode_pad_turn(GtkWidget *widget, int steps);

/// The menu or popover that is open over this window and was opened last, or NULL.
GtkWidget *tailscode_pad_menu_over(GtkWidget *window);
/// Whether a dialog of the toolkit's own stands inside the window.
GtkWidget *tailscode_pad_dialog_in(GtkWidget *window);

/// The box that is being written in, in this window or NULL.
GtkWidget *tailscode_pad_writing(GtkWidget *window);
gboolean tailscode_pad_has_words(GtkWidget *box);
void tailscode_pad_erase_word(GtkWidget *box);
/// Moves the caret, by letters across and by lines up and down. False when it could not.
gboolean tailscode_pad_move_caret(GtkWidget *box, int letters, int lines);

typedef struct {
    /// Draws over everything on a window or a menu, last of all.
    void (*paint)(GtkWidget *native, GtkSnapshot *snapshot);
    /// A key, a pointer or a finger was used while there was something to paint.
    void (*hands)(void);
    /// Another window came to the front, or none of them is there any more.
    void (*front)(void);
} TailscodePadHooks;
/// Watches every window and menu there is. Installed before anything else that takes over the drawing of a
/// surface.
void tailscode_pad_install(TailscodePadHooks hooks);
/// The window the person is in, or NULL while it is another app's.
GtkWidget *tailscode_pad_front(void);
/// What fills a window, which gives up its foot to the line of hints.
GtkWidget *tailscode_pad_filling(GtkWidget *window);
/// Says whether there is anything to paint, so that a window nobody drives with a controller draws as it always has.
void tailscode_pad_set_painting(gboolean paints);

/// The ring: a line round a rounded box, the light round that, and how much of the line is filled while
/// something is held.
typedef struct {
    double x, y, width, height, radius;
    double line, glow, alpha, share;
    GdkRGBA colour;
    GdkRGBA under;
} TailscodePadRing;
void tailscode_pad_draw_ring(GtkSnapshot *snapshot, const TailscodePadRing *ring);

typedef enum {
    TAILSCODE_PAD_GLYPH_ROUND = 0,
    TAILSCODE_PAD_GLYPH_LONG,
    TAILSCODE_PAD_GLYPH_CROSS,
    TAILSCODE_PAD_GLYPH_CIRCLE,
    TAILSCODE_PAD_GLYPH_SQUARE,
    TAILSCODE_PAD_GLYPH_TRIANGLE,
    TAILSCODE_PAD_GLYPH_ARM_UP,
    TAILSCODE_PAD_GLYPH_ARM_DOWN,
    TAILSCODE_PAD_GLYPH_ARM_LEFT,
    TAILSCODE_PAD_GLYPH_ARM_RIGHT,
    TAILSCODE_PAD_GLYPH_LINES,
    TAILSCODE_PAD_GLYPH_SQUARES,
    TAILSCODE_PAD_GLYPH_PLUS,
    TAILSCODE_PAD_GLYPH_MINUS,
    TAILSCODE_PAD_GLYPH_SHARE,
} TailscodePadGlyph;

/// How wide a button is drawn at this height.
double tailscode_pad_glyph_width(GtkWidget *widget, TailscodePadGlyph glyph, const char *letters, double height);
/// Draws a button as its pad prints it: `face` is what it is made of and `ink` what is printed on it.
void tailscode_pad_draw_glyph(
    GtkSnapshot *snapshot, GtkWidget *widget, TailscodePadGlyph glyph, const char *letters, double x, double y,
    double height, const GdkRGBA *face, const GdkRGBA *ink);

/// A line of words in the interface's own type.
double tailscode_pad_words_width(GtkWidget *widget, const char *words, double size, gboolean bold);
void tailscode_pad_draw_words(
    GtkSnapshot *snapshot, GtkWidget *widget, const char *words, double x, double middle, double size, gboolean bold,
    const GdkRGBA *ink);
void tailscode_pad_draw_card(
    GtkSnapshot *snapshot, double x, double y, double width, double height, double radius, const GdkRGBA *ground,
    const GdkRGBA *rim);
