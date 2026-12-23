#pragma once
#include <gtk/gtk.h>

/// What pressing a control without a pointer comes to.
typedef enum {
    TAILSCODE_KEY_NONE = 0,
    /// A button, a check, a row or an item: clicked or activated.
    TAILSCODE_KEY_PRESS,
    /// A menu button: its menu opens.
    TAILSCODE_KEY_OPEN,
    /// A switch: the other way.
    TAILSCODE_KEY_FLIP,
    /// Something written in or moved with the arrow keys: it takes the keyboard.
    TAILSCODE_KEY_FOCUS,
    /// A widget that listens for clicks itself: it gets one.
    TAILSCODE_KEY_CLICK,
    /// A link inside a label: it is followed.
    TAILSCODE_KEY_LINK,
    /// Something only a secondary click does anything to: its menu opens.
    TAILSCODE_KEY_MENU,
} TailscodeKeyDeed;

/// What a control is to the ones around it.
typedef enum {
    TAILSCODE_KEY_WHOLE = 0,
    /// Inside something that is pressed as a whole, or a small extra beside one, such as the mark
    /// box of a row.
    TAILSCODE_KEY_DETAIL,
    /// It does what the control beside it does, and gets no letters of its own.
    TAILSCODE_KEY_TWIN,
    /// One of the window's own buttons.
    TAILSCODE_KEY_FRAME,
    /// What it does cannot be taken back, so letters never press it: it is reached with Tab and
    /// pressed with Enter.
    TAILSCODE_KEY_GUARDED,
    /// A clear button over something that is drawn there. It leaves the pointer to the drawing under
    /// it, and is what keys press.
    TAILSCODE_KEY_STAND_IN,
} TailscodeKeyPart;

/// One thing a pointer could press on a window or a popover, and the part of it that shows, in that
/// surface's own coordinates. `link` is the address of a `TAILSCODE_KEY_LINK`, NULL otherwise.
typedef struct {
    GtkWidget *widget;
    TailscodeKeyDeed deed;
    TailscodeKeyPart part;
    double x, y, width, height;
    char *link;
} TailscodeKeyTarget;

/// Everything pressable that shows on `native` and that a pointer would really reach there, in the
/// order the widgets stand in. The widgets are referenced until the list is freed.
int tailscode_key_targets(GtkWidget *native, TailscodeKeyTarget **out);
void tailscode_key_targets_free(TailscodeKeyTarget *targets, int count);

/// Does what a click would, without one. `link` is only read for `TAILSCODE_KEY_LINK`.
void tailscode_key_press(GtkWidget *widget, TailscodeKeyDeed deed, const char *link);

/// Opens the menu a secondary click on `widget` would, its own or the nearest one around it.
/// Whether there was one.
gboolean tailscode_key_menu(GtkWidget *widget);

/// Marks a widget that answers a primary (`menu` false) or a secondary click with a gesture of its
/// own, which nothing about its type would say.
void tailscode_key_mark(GtkWidget *widget, gboolean menu);
gboolean tailscode_key_has_menu(GtkWidget *widget);

/// Marks a drawing that is worked with keys once it has the keyboard although they come to it by
/// way of its window, so that nothing on the drawing itself says so.
void tailscode_key_mark_moves(GtkWidget *widget);

/// Says that a control is a detail or a twin, which only the one who built it can know.
void tailscode_key_set_part(GtkWidget *widget, TailscodeKeyPart part);
TailscodeKeyPart tailscode_key_part(GtkWidget *widget);

/// Marks a solid ground that lies over whatever was drawn before it, a sheet for one. What it hides is
/// nothing a cap has to keep off.
void tailscode_key_set_cover(GtkWidget *widget);

/// Names what a row of a list stands for, which stays when the row is made again, and tells the name of
/// the row a control stands in or is, NULL when it stands in none.
void tailscode_key_set_home(GtkWidget *row, const char *name);
const char *tailscode_key_home(GtkWidget *widget);

/// Gives a control the name of the shortcut that does the same, NULL to take it away, and lists the
/// ones on a surface that show.
void tailscode_key_tag(GtkWidget *widget, const char *id);
const char *tailscode_key_tag_of(GtkWidget *widget);
typedef void (*TailscodeKeyVisit)(
    GtkWidget *widget, const char *id, double x, double y, double width, double height, void *data);
void tailscode_key_tagged(GtkWidget *native, TailscodeKeyVisit visit, void *data);

/// The control on `native` that goes by this name and can be pressed, NULL when there is none. One that
/// a scroll has taken out of sight counts too.
GtkWidget *tailscode_key_named(GtkWidget *native, const char *id);

/// Whether something other than `widget` has the keyboard in its window and is what Enter presses.
gboolean tailscode_key_enter_is_taken(GtkWidget *widget);

/// Marks a part of a window that reads keys of its own, and says whether two widgets are on the same
/// one. A window is the surface of whatever no smaller one claims.
void tailscode_key_set_surface(GtkWidget *widget);
gboolean tailscode_key_same_surface(GtkWidget *one, GtkWidget *other);

/// The part of `widget` that is not scrolled out of sight, in `native`'s coordinates. Whether
/// enough of it is left to point at.
gboolean tailscode_key_shows(
    GtkWidget *widget, GtkWidget *native, double *x, double *y, double *width, double *height);

typedef struct {
    double x, y, width, height;
} TailscodeKeyArea;

/// What lies around a control.
typedef enum {
    /// Words, a picture or a small drawing.
    TAILSCODE_KEY_INK = 0,
    TAILSCODE_KEY_BUTTON,
    /// A solid ground over everything that was told of before it.
    TAILSCODE_KEY_COVER,
} TailscodeKeyMatter;
typedef void (*TailscodeKeySight)(
    TailscodeKeyMatter matter, double x, double y, double width, double height, void *data);

/// Tells of what is on `native` in the order it is drawn, as far as it lies within `reach` of one of the
/// areas asked about, so that a cap can be set down beside it.
void tailscode_key_ground(
    GtkWidget *native, const TailscodeKeyArea *near, int count, double reach, TailscodeKeySight sight, void *data);

/// Told of every window as it opens, once, asked to draw over a window or a popover each time one is
/// drawn while the layer is lit, and handed the keys of a menu that nothing in it had a use for.
typedef struct {
    void (*opened)(GtkWidget *window);
    void (*paint)(GtkWidget *native, GtkSnapshot *snapshot);
    gboolean (*unread)(GtkWidget *menu, guint keyval, GdkModifierType state);
} TailscodeKeyLayer;
void tailscode_keylayer_install(TailscodeKeyLayer layer);
void tailscode_keylayer_light(gboolean lit);

/// The popover that has the keyboard, or NULL when the window itself does.
GtkWidget *tailscode_key_popover(GtkWidget *window);

/// Told that the keyboard has moved in a window: gives it back to the menu open over it when it has
/// slipped out of that.
void tailscode_key_focus_moved(GtkWidget *window);

/// What the thing with the keyboard in a menu is named, for a menu about to draw itself again, or
/// NULL; and the keyboard to the thing in `within` that has that name, when there is one.
char *tailscode_key_place(GtkWidget *menu);
void tailscode_key_go_to(GtkWidget *within, const char *name);

/// The one place inside a popover the keyboard is, or NULL.
GtkWidget *tailscode_key_focus(GtkWidget *window);

/// Whether the text field this is, or is part of, has anything written in it.
gboolean tailscode_key_has_words(GtkWidget *field);

/// Return on a row of a list that does nothing itself but holds something that does: it steps into a
/// field, presses the one thing in the row, or steps onto the first where there are several or where
/// it cannot be undone. Whether the keyboard was on such a row.
gboolean tailscode_key_enters_row(GtkWidget *window);

/// Back from the field Return stepped into onto the row it is in. Whether it was in one.
gboolean tailscode_key_steps_back(GtkWidget *window);

/// Whether the keyboard is on a row of a list itself, and not on something inside one.
gboolean tailscode_key_on_row(GtkWidget *window);

/// Whether a search field has the keyboard and keeps Escape to itself with nobody listening.
gboolean tailscode_key_swallows_escape(GtkWidget *window);

/// Takes the keyboard off a field, onto the row it is in where it is in one and otherwise so that
/// keys go to the window; `field` gets it back, with nothing in it selected.
void tailscode_key_let_go_of_focus(GtkWidget *window);
void tailscode_key_back_to(GtkWidget *field);

/// Gives the keyboard to the first or the last thing inside `within` that takes it.
void tailscode_key_focus_end(GtkWidget *within, gboolean last);

/// Moves the keyboard a row down or up the list or the column of buttons it is in, and on from the
/// end of a list into the next one, the way an arrow would. Whether it was in one and had somewhere
/// to go.
gboolean tailscode_key_walk(GtkWidget *window, gboolean down);

/// Takes the keyboard into a page: to the first thing on it that can be worked, small extras aside,
/// standing on the row where that is in one. Whether there was one.
gboolean tailscode_key_enter(GtkWidget *page);

/// What the keys that scroll move in a window: the scroller around the keyboard when it has
/// somewhere to go, otherwise the largest one in sight that has, or NULL.
GtkWidget *tailscode_key_scroller(GtkWidget *window);

/// The web page in sight inside `within`, or NULL.
GtkWidget *tailscode_key_page(GtkWidget *within);

/// Whether the keyboard in `widget`'s window belongs to a menu open over it. False for anything
/// that is not a window.
gboolean tailscode_key_menu_has(GtkWidget *widget);

/// Whether something between the focused widget and its popover listens for keys itself.
gboolean tailscode_key_popover_speaks(GtkWidget *popover);

/// A rounded patch of one colour, and a line `line` wide along its edge.
void tailscode_key_fill(
    GtkSnapshot *snapshot, double x, double y, double width, double height, double radius, double red, double green,
    double blue, double alpha);
void tailscode_key_rim(
    GtkSnapshot *snapshot, double x, double y, double width, double height, double radius, double line, double red,
    double green, double blue, double alpha);

/// A cap's words set in the surface's own type, `size` of its height: how much room they take, and
/// the words drawn at a point.
void tailscode_key_text_size(GtkWidget *native, const char *text, double size, double *width, double *height);
void tailscode_key_text(
    GtkSnapshot *snapshot, GtkWidget *native, const char *text, double size, double x, double y, double red,
    double green, double blue, double alpha);

/// Unhandled keys of a window: what is left once the widget with the keyboard and everything around
/// it had no use for them.
void tailscode_connect_leftover_key(
    GtkWidget *widget, gboolean (*handler)(guint keyval, guint state, void *), void *data);
