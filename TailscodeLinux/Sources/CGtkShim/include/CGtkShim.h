#pragma once
#include <adwaita.h>
#include <gtk/gtk.h>
#include <glib.h>

/// Signal connection and idle scheduling that Swift cannot reach on its own: `g_signal_connect`
/// is a macro, and `g_idle_add` takes a varargs-free but GSourceFunc-shaped callback whose
/// lifetime rules are easier to get right in C than through an imported function pointer.
void tailscode_connect(gpointer instance, const char *signal, GCallback handler, gpointer data);

/// How the shim lets go of a Swift closure a signal was holding. Registered once at startup; the
/// closure is released when GObject finishes with the connection, which is the only moment at
/// which the handler is provably never called again.
void tailscode_set_box_release(void (*release)(void *));

/// Releases one such closure by hand, for an owner that is not a signal connection.
void tailscode_box_release_call(void *data);

/// Runs `handler(data)` once on the GLib main context, then frees nothing — the Swift side owns
/// `data` and releases it inside the handler.
void tailscode_on_main(void (*handler)(void *), void *data);

/// Marks the process as ending (or, for a selftest, as running again). While set, every callback
/// the shim owns — posted work, timed work, between-frames work, widget clocks and the tiling
/// drain — frees its own box and returns without calling into Swift, so nothing touches a widget
/// the toolkit is tearing down. The Swift closure a skipped callback held is left to the process
/// exit.
void tailscode_set_quitting(gboolean quitting);
gboolean tailscode_is_quitting(void);

/// What the tiling soak reads from the main context: closures posted by `tailscode_on_main` and
/// not yet run (and the deepest that queue got since the last read), how late a 100 ms timeout
/// fired over the window, and running totals of reveal markup parses, cache hits, frame-clock
/// callbacks and painted frames. Everything stays zero until `tailscode_soak_enable`.
typedef struct {
    long pending;
    long pending_max;
    long parses;
    long parse_hits;
    long tick_runs;
    long frames;
    /// Microseconds spent inside frame cycles (before-paint to after-paint), running total.
    long frame_us;
    /// The longest single frame cycle since the last read.
    long frame_max_us;
    /// Of those, the ticks and the layout phase, and the paint phase.
    long layout_us;
    long paint_us;
    int lag_samples;
    double lag50_ms;
    double lag95_ms;
    double lag_max_ms;
} TailscodeSoakSample;

void tailscode_soak_enable(void);
gboolean tailscode_soak_watch_frames(GtkWidget *widget);
void tailscode_soak_read(TailscodeSoakSample *out);

/// A `GtkListItemFactory` whose bind step calls back into Swift with the list item and the row's
/// position, which is all the transcript and the sidebar need.
GtkListItemFactory *tailscode_make_factory(
    void (*setup)(GtkListItem *, void *),
    void (*bind)(GtkListItem *, void *),
    void *data);

/// A key-press controller on `widget` forwarding to Swift. Returning true stops propagation, which
/// is how a normal-mode binding keeps a letter from reaching a text view.
/// A tag named `name` on `view`'s buffer, created on first use: its ink is `rgb` at `alpha`, struck
/// through when `strike`. Calling it again restyles the same tag, so a theme change recolours text
/// that is already tagged.
void tailscode_text_tag_style(
    GtkWidget *view, const char *name, double red, double green, double blue, double alpha, gboolean strike);

/// Lays tag `name` over the characters `start` to `end` of `view`'s buffer after lifting it from
/// everywhere else; an empty span only lifts it.
void tailscode_text_tag_span(GtkWidget *view, const char *name, int start, int end);

/// The modifiers the keyboard holds right now, for a click that means more with alt held.
guint tailscode_modifiers_held(GtkWidget *widget);

/// A key let go of anywhere in the window, in the capture phase: its keyval and the modifiers
/// held as it rose. Hold-to-talk needs the release as much as the press, and the press arrives
/// through `tailscode_connect_key`.
void tailscode_connect_key_release(
    GtkWidget *widget, void (*handler)(guint keyval, guint state, void *), void *data);

/// A primary press on `widget` that may travel: `begin` where it lands, `update` with how far it
/// has moved, `end` with the same when it lifts, and `cancel` when it was taken away. The press is
/// claimed, so a button under it never also clicks; the keyboard still activates it.
void tailscode_on_press_drag(
    GtkWidget *widget, void (*begin)(double x, double y, void *), void (*update)(double dx, double dy, void *),
    void (*end)(double dx, double dy, void *), void (*cancel)(void *), void *data);

/// A primary drag on `widget` that moves what is in it. Once the pointer has travelled far enough to
/// be a drag, `begin` answers whether there is anything to move; the press is claimed only then, so
/// a click on what is inside stays a click.
void tailscode_on_drag_pan(
    GtkWidget *widget, gboolean (*begin)(void *), void (*moved)(double dx, double dy, void *), void *data);

/// A primary drag on `widget` that only begins with Shift: `begin` is told where the press landed
/// and answers whether the drag is the pane's. Shift is read from the event that crossed the drag
/// threshold; a drag without it, or one `begin` turns down, is denied in the capture phase, so the
/// touch layer under the pointer keeps every plain drag. `update` and `end` carry how far the
/// pointer has travelled since it went down; `cancel` says the sequence was taken away.
void tailscode_on_shift_drag(
    GtkWidget *widget, gboolean (*begin)(double x, double y, void *),
    void (*update)(double dx, double dy, void *), void (*end)(double dx, double dy, void *),
    void (*cancel)(void *), void *data);

void tailscode_connect_key(
    GtkWidget *widget, gboolean (*handler)(guint keyval, guint state, void *), void *data);

/// A scroll controller on `widget` forwarding each wheel notch's vertical delta to Swift, in the
/// capture phase so a pill inside a scrolling row still sees the wheel first. Returning true stops
/// the scroll from reaching whatever is underneath.
void tailscode_connect_scroll(
    GtkWidget *widget, gboolean (*handler)(double dy, void *), void *data);

/// A press of any pointer button past the third on `widget`, in the capture phase: the button's
/// GDK number (8 and 9 for the side pair most mice carry, 10 and 11 for the forward and back keys the
/// kernel names apart). The press is claimed, so nothing under the pointer also receives it.
void tailscode_connect_pointer_buttons(
    GtkWidget *widget, void (*handler)(int button, void *), void *data);

/// Runs `handler` on the main context after every event already queued and before the next frame
/// is painted.
void tailscode_on_main_before_paint(void (*handler)(void *), void *data);

/// Whether the widget that currently has focus inside `root` is one that takes text.
gboolean tailscode_focus_is_editable(GtkWidget *root);

/// Whether a widget is a web page, which may have a field of its own under the keyboard and says nothing of it.
gboolean tailscode_is_page(GtkWidget *widget);

/// Whether something in a page fills the screen now.
gboolean tailscode_page_fills_screen(GtkWidget *page);

/// Runs a few words of the app's own in a page.
void tailscode_page_run(GtkWidget *page, const char *script);

/// What the clipboard is holding, asked before anything is read: a paste is an attach when a file
/// manager or a screenshot tool put it there, and the composer has to decide which without waiting
/// on an async read it may not need.
gboolean tailscode_clipboard_has_files(void);
gboolean tailscode_clipboard_has_image(void);
gboolean tailscode_clipboard_has_words(void);

/// The clipboard's files as local paths. Empty when what it holds cannot be reached on this disk.
void tailscode_clipboard_read_files(
    void (*handler)(const char *const *paths, gsize count, void *data), void *data);

/// The clipboard's words, read by this app rather than by the widget, so an overlong paste can
/// become the file it already is instead of landing in the box.
void tailscode_clipboard_read_text(void (*handler)(const char *text, void *data), void *data);

/// Decodes image bytes into a texture the app can keep and reuse across renders. NULL when the
/// bytes are not a decodable image. The caller owns the returned reference.
GdkTexture *tailscode_texture_from_bytes(const void *data, gsize len);

/// Decodes JPEG bytes on whatever thread calls it, so the expensive decode stays off the GTK
/// main loop; the caller owns the returned pixbuf and turns it into a texture on the main loop.
GdkPixbuf *tailscode_pixbuf_from_jpeg(const void *data, gsize len);
void *tailscode_picture_redrawn(const void *data, gsize len, int longest, gsize *written);

/// The cheap half: wraps an already-decoded pixbuf in a texture. Call it on the main loop.
GdkTexture *tailscode_texture_from_pixbuf(GdkPixbuf *pixbuf);

/// Decodes image bytes into a texture at most `max_dim` pixels on its long side, so a transcript
/// bubble — a thumbnail at 220×140 — does not pin a full-resolution screenshot in VRAM. The
/// original pixel size is reported back for the caption and the gallery's 1:1 zoom, whose
/// texture the gallery decodes separately, one page at a time. NULL when the bytes are not a
/// decodable image; the caller owns the returned reference.
GdkTexture *tailscode_texture_scaled(
    const void *data, gsize len, int max_dim, int *out_orig_w, int *out_orig_h);

/// Whether anything besides the caller's own reference holds the texture — a picture widget
/// drawing it, say. A cache uses it to spare a preview that is on screen: dropping the cache's
/// reference to one frees nothing.
gboolean tailscode_texture_held_elsewhere(GdkTexture *texture);

/// Tells the picture widgets which renderer the window got: a GPU renderer draws a preview as a
/// texture node it uploads once, the cairo renderer replays a cached cairo surface instead. Any
/// renderer name that is not a cairo one is a GPU renderer; NULL is cairo.
void tailscode_set_picture_renderer(const char *name);

/// A picture widget over a texture, sized to fit its own allocation. `GDK_PAINTABLE` is a macro,
/// which is why the cast lives here.
GtkWidget *tailscode_picture_for_texture(GdkTexture *texture);

/// The same picture, whose natural size is the one given rather than the texture's own — a
/// favicon decoded at 64 pixels that is drawn at 14 asks its container for 14, not for 64, which
/// matters wherever a container allocates its children their natural size.
GtkWidget *tailscode_picture_for_texture_sized(GdkTexture *texture, int width, int height);

/// Makes the label's `<a href>` spans open in the person's own browser. `activate-link` is
/// gboolean-returning and carries the uri, which the generic Swift signal bridge cannot express;
/// the launch also needs the toplevel as its parent so the portal knows who asked.
void tailscode_label_open_links(GtkWidget *label);

/// Hands every `<a href>` a label opens to `hook` first: an address the app keeps for itself (a
/// Clean mark's) answers TRUE and is never given to the browser.
void tailscode_label_set_link_hook(gboolean (*hook)(const char *uri));

/// Gives the link a label ends on a target a hand can hit: the whole height of the last line, from
/// a little before the link to well past it. Only a link whose address begins with `scheme` is
/// widened, and it is looked for at each press, so a label whose markup is rewritten needs nothing
/// more. `scheme` must outlive the label.
void tailscode_label_widen_last_link(GtkWidget *label, const char *scheme);

/// The middle of that target in the label's coordinates and its size; FALSE when the label ends on
/// no such link.
gboolean tailscode_label_last_link_target(
    GtkWidget *label, const char *scheme, double *x, double *y, double *width, double *height);

/// Opens a link or a file in whatever the desktop uses for it, through GTK's own launcher rather
/// than an `xdg-open` child: the launcher hands the browser the display this window is on, where a
/// bare child inherits only this process's environment — and a process restarted by a script
/// with no DISPLAY of its own has nothing to hand over, so the browser started and died unseen.
void tailscode_open_uri(GtkWidget *anchor, const char *uri);

/// Puts the display GTK actually connected to into this process's environment when nothing
/// there names one, so every child — a browser, a helper, a script — inherits a screen.
void tailscode_export_display_env(void);

/// The texture's pixel size, for captioning a picture with what it actually is.
int tailscode_texture_width(GdkTexture *texture);
int tailscode_texture_height(GdkTexture *texture);

/// Opens the file chooser and calls back with the chosen absolute paths — an empty call when the
/// person cancelled. `GtkFileDialog` is GAsyncResult-shaped, which Swift cannot complete without
/// the `GTK_FILE_DIALOG` macro cast; the whole exchange lives here and the callback runs on the
/// GLib main context.
void tailscode_file_open(
    GtkWindow *parent, void (*handler)(const char *const *paths, int count, void *data),
    void *data);

/// Opens the desktop's own folder chooser — the portal decides what "native" means — and calls
/// back with the chosen absolute path, or NULL when the person cancelled. Same GAsyncResult
/// shape as `tailscode_file_open`, same rule: the callback runs on the GLib main context.
void tailscode_select_folder(
    GtkWindow *parent, const char *initial,
    void (*handler)(const char *path, void *data), void *data);

/// Reads the clipboard's picture and calls back with its bytes and their MIME type, or with NULL
/// when the clipboard holds no picture. A PNG, JPEG, WebP or GIF arrives as the bytes the source
/// offered, streamed without decoding; anything else is decoded and encoded as PNG off the main
/// thread. Same GAsyncResult shape, same rule: the callback runs on the main context and the bytes
/// and the type are only valid inside it.
void tailscode_clipboard_read_image(
    void (*handler)(const void *bytes, gsize len, const char *mime, void *data), void *data);

/// Puts PNG bytes on the clipboard as an image. No-op when the display has no clipboard.
void tailscode_clipboard_set_image_png(const void *bytes, gsize len);

/// Puts text and a PNG on the clipboard together so a paste target that wants either gets it.
void tailscode_clipboard_set_text_and_image_png(
    const char *text, const void *bytes, gsize len);

/// Opens a Save dialog prefilled with `suggested_name` and writes `bytes` to the chosen path.
/// Calls back with the absolute path on success, or NULL when cancelled or the write failed.
void tailscode_file_save(
    GtkWindow *parent, const char *suggested_name, const void *bytes, gsize len,
    void (*handler)(const char *path, void *data), void *data);

/// A shoulder-tap's face: a tone squircle and its glyph, or the picture a turn handed back with
/// that face in the corner. It is drawn to be read at the size a notice shows it, which is small,
/// so it carries a glyph and no words. Colours are six-digit hex. `picture` may be NULL. Returns
/// newly-allocated PNG bytes (caller frees with `g_free`) and writes their length to `out_len`,
/// or NULL on failure.
unsigned char *tailscode_notification_plate_png(
    const char *tone, const char *ink, const char *canvas, const char *glyph,
    const void *picture, gsize picture_len, gsize *out_len);

/// The widget's vertical offset inside `ancestor`, or -1 when the two are not connected — what a
/// scroll-to-row needs from graphene without importing it.
double tailscode_widget_offset_y(GtkWidget *widget, GtkWidget *ancestor);

/// Scales every font in the app by setting `gtk-xft-dpi` (which is 1024ths of a DPI, hence the
/// shim: the property write is a varargs `g_object_set`).
void tailscode_set_text_scale(double scale);

/// Names a control for assistive technology. A button whose only child is a glyph has nothing an
/// AT can read, and `gtk_accessible_update_property` is variadic, so it cannot be called from
/// Swift directly. A name the widget already has is not said again: a wall that restates every
/// tile once a second would otherwise send the accessibility bus a change it does not carry.
void tailscode_set_accessible_label(GtkWidget *widget, const char *label);

/// A press delivered the way a click is, at once — `gtk_widget_activate` waits out the button's
/// pressed flash first — for a harness that has to read what the press did.
void tailscode_emit_clicked(GtkWidget *button);

/// What assistive technology would be told, for a harness: whether the widget's accessible name is
/// exactly `expected`, and whether its expanded (0), pressed (1) or checked (2) state is `value`.
gboolean tailscode_accessible_has_label(GtkWidget *widget, const char *expected);
gboolean tailscode_accessible_state_is(GtkWidget *widget, int which, int value);

/// A picture in straight RGBA, `width * height * 4` bytes, as a `data:image/png` address for a
/// stylesheet's `url()`. A string to `g_free`, or NULL when there is no picture to encode.
char *tailscode_rgba_data_url(const unsigned char *rgba, int width, int height);
/// The same picture as a texture, the caller's to unref.
GdkTexture *tailscode_rgba_texture(const unsigned char *rgba, int width, int height);

/// Every complaint GTK's own parser makes about a stylesheet — errors and warnings both, one
/// "line:column message" per line — as a string to `g_free`, or NULL when the sheet parses clean.
char *tailscode_css_problems(const char *css);

/// The state a disclosure, a toggle and a choice announce besides their name. Each call is
/// variadic in GTK, so Swift cannot make it.
void tailscode_set_accessible_expanded(GtkWidget *widget, gboolean expanded);
/// Says that pressing `widget` opens a menu, and which row of one is chosen while the keyboard stays
/// in the field above it.
void tailscode_set_accessible_menu(GtkWidget *widget);
void tailscode_set_accessible_active(GtkWidget *field, GtkWidget *row);
void tailscode_set_accessible_pressed(GtkWidget *widget, gboolean pressed);
void tailscode_set_accessible_checked(GtkWidget *widget, gboolean checked);

/// Whether the toolkit this was built and is running against can speak a sentence to a screen
/// reader unprompted (`gtk_accessible_announce`, GTK 4.14), and the call itself: a no-op where it
/// cannot. A turn that ends and a question that arrives are announced through it.
gboolean tailscode_can_announce(void);
void tailscode_accessible_announce(GtkWidget *widget, const char *message, gboolean assertive);

/// Makes a reveal label that holds only list items wrap under its words: the label hangs by the
/// width of `marker` set in its own font. NULL puts the ordinary indent back.
void tailscode_label_set_hanging_marker(GtkWidget *label, const char *marker);

/// How many times any hanging marker has been measured since launch.
int tailscode_hang_probe_count(void);

/// Takes a widget out of the accessibility tree, or puts it back. A picture that is only the
/// machine's sketch of another picture says nothing a screen reader should read twice.
void tailscode_set_accessible_hidden(GtkWidget *widget, gboolean hidden);

/// Makes `widget` a file the pointer can carry out of the window — to a file manager, to another
/// app. `resolve` is asked when the press has become a drag and answers the local path of the
/// file's own bytes (a string the shim frees), or NULL when this device does not hold them yet,
/// in which case nothing is dragged and the press stays a click.
void tailscode_make_file_drag_source(
    GtkWidget *widget, char *(*resolve)(void *data), void *data);

/// The widget that currently holds focus inside `root`, or NULL — how a key handler tells the
/// prompt box apart from the search field without guessing from the event.
GtkWidget *tailscode_focused_widget(GtkWidget *root);

/// The widget's rectangle inside `ancestor` — the whole frame, where `tailscode_widget_offset_y`
/// answers only the top edge. False when the two are not connected.
gboolean tailscode_widget_bounds_in(
    GtkWidget *widget, GtkWidget *ancestor, double *x, double *y, double *width, double *height);

/// The private type a dragged chat travels as. A boxed string rather than `G_TYPE_STRING`: every
/// editable text view in the app accepts dropped text, so a public type would let a chat dragged
/// slightly wide of a pane land in a prompt box as pasted words.
GType tailscode_chat_ref_get_type(void);

/// Makes `widget` draggable, carrying `payload` under that private type and dragging a likeness
/// of the widget itself so the pointer holds the row it picked up.
void tailscode_make_chat_drag_source(GtkWidget *widget, const char *payload);

/// Accepts a dragged chat over `widget`: `motion` on every move inside it (with the payload, which
/// the target preloads so the highlight can name the chat before it lands), `leave` when the
/// pointer goes, and `drop` to take it. The payload lives inside a `GValue` Swift cannot unbox.
void tailscode_accept_chat_drops(
    GtkWidget *widget,
    void (*motion)(const char *payload, double x, double y, void *data),
    void (*leave)(void *data),
    gboolean (*drop)(const char *payload, double x, double y, void *data),
    void *data);

/// The private type a dragged pane travels as, distinct from a chat's so a pane target never reads
/// a chat as a pane and a chat target never reads a pane as a chat.
GType tailscode_pane_ref_get_type(void);

/// Makes `widget` (a pane's identity strip) draggable, carrying `payload` under the pane type.
void tailscode_make_pane_drag_source(GtkWidget *widget, const char *payload);

/// Accepts a dragged pane over `widget`, exactly as `tailscode_accept_chat_drops` accepts a chat.
void tailscode_accept_pane_drops(
    GtkWidget *widget,
    void (*motion)(const char *payload, double x, double y, void *data),
    void (*leave)(void *data),
    gboolean (*drop)(const char *payload, double x, double y, void *data),
    void *data);

/// The private type a dragged party card travels as, distinct from a chat's and a pane's so no
/// other target reads a card, and a card target reads nothing else.
GType tailscode_party_ref_get_type(void);

/// Makes `widget` (a party card) draggable, carrying `payload` under the party type. `lift` is told
/// 1 when the pointer has picked the card up and 0 when it lets go, wherever it lands, so the card
/// can wear its lifted look for exactly as long as it is in the air. `data` is released with the
/// source.
void tailscode_make_party_drag_source(
    GtkWidget *widget, const char *payload, void (*lift)(int lifted, void *data), void *data);

/// Accepts a dragged card over `widget`, exactly as `tailscode_accept_chat_drops` accepts a chat.
void tailscode_accept_party_drops(
    GtkWidget *widget,
    void (*motion)(const char *payload, double x, double y, void *data),
    void (*leave)(void *data),
    gboolean (*drop)(const char *payload, double x, double y, void *data),
    void *data);

/// Accepts files dropped on `widget` and calls back with their paths. The drop payload is a
/// `GdkFileList` inside a `GValue`, neither of which Swift can unbox, so the whole exchange is C.
void tailscode_accept_file_drops(
    GtkWidget *widget, void (*handler)(const char *const *paths, int count, void *data),
    void *data);

/// Watches a GObject property. `notify::` signals carry a GParamSpec the two-argument trampoline
/// cannot marshal, so property watching gets its own three-argument trampoline here.
void tailscode_connect_notify(
    gpointer instance, const char *property, void (*handler)(void *), void *data);

/// Runs `handler(data)` once on the GLib main context after `ms` milliseconds — the timed cousin
/// of `tailscode_on_main`, with the same ownership rule.
void tailscode_after(guint ms, void (*handler)(void *), void *data);
void tailscode_on_release(GtkWidget *widget, void (*handler)(void *), void *data);

/// A click of the primary button only: `handler(data)` when it is released over `widget`. A right
/// or middle press belongs to whatever else is listening on the widget — a context menu — and must
/// not also act as the click. `data` is let go of through the box release when the widget is
/// finalized, like every signal connection made through ``tailscode_connect``.
void tailscode_on_primary_release(GtkWidget *widget, void (*handler)(void *), void *data);
void tailscode_on_claimed_click(GtkWidget *widget, void (*handler)(void *), void *data);
void tailscode_on_claimed_press(GtkWidget *widget, void (*handler)(void *), void *data);

/// Any pointer button going down anywhere inside `widget`, with where it landed in `widget`'s own
/// coordinates. The gesture watches in the capture phase, which runs from the toplevel down before
/// any child sees the event, and never claims the sequence, so the text view still selects, the
/// button still fires and the scroller still drags. Watch the window rather than a subtree: a menu
/// button pops its popover on the press and the sequence never reaches an intermediate widget's
/// capture gesture at all. Watching every button rather than only the primary one means a right
/// click activates what it is about to open a menu on.
void tailscode_on_press_capture(
    GtkWidget *widget, void (*handler)(double x, double y, void *), void *data);

/// Whether a pointer button is currently held anywhere inside `widget`, reported as it goes down
/// and again as it comes back up. Watched from the capture phase and never claimed, so the press
/// keeps its ordinary meaning; a press whose release goes elsewhere (a drag of selected words, a
/// menu that took it) counts as up once the pointer moves with no button down. A transcript uses it to know that a click is in flight and that the row under the
/// pointer must not be torn down before the release lands on it.
void tailscode_on_press_hold(
    GtkWidget *widget, void (*down)(void *), void (*up)(void *), void *data);

/// Where the pointer is inside `widget`, reported on every move and on arrival, and when it leaves
/// altogether. One controller in the capture phase serves everything beneath it — rows, buttons,
/// labels — so a list is watched once rather than once per row, and the event is never claimed:
/// whatever is under the pointer still gets its hover and its press. `leave` is told only when the
/// pointer has left `widget` itself, not when it crossed from one child into another.
void tailscode_on_pointer(
    GtkWidget *widget, void (*move)(double x, double y, void *data), void (*leave)(void *data),
    void *data);

/// A double click on `paned`'s own handle — the gap between its two children, not anywhere in
/// them. The gesture watches in the capture phase so it sees the press before the paned's resize
/// drag does, and claims the sequence only for the second press on the handle, which leaves an
/// ordinary drag and every click inside a child untouched.
void tailscode_on_paned_handle_double_click(
    GtkWidget *paned, void (*handler)(void *), void *data);

/// A paned's handle answers the keyboard once it holds focus (a press on it, or F8): `key` is 0
/// for Left or Up, 1 for Right or Down, 2 for Home and 3 for End, `large` is set with shift. The
/// handler answers whether it used the key; a key pressed while focus is anywhere else inside the
/// paned is left alone, so the panes' own text fields keep their arrows.
void tailscode_paned_handle_keys(
    GtkWidget *paned, gboolean (*handler)(int key, int large, void *), void *data);

/// Names the handle for assistive technology: the label on the paned and its handle, and the
/// handle's position as a value between its extremes with the words a reader says.
void tailscode_paned_describe(
    GtkWidget *paned, const char *label, double minimum, double maximum, double now,
    const char *text);

/// Whether keyboard focus is on a paned's handle, so the window's own key handling can leave the
/// arrow keys and Home and End to the divider that holds focus.
gboolean tailscode_focus_on_divider(GtkWidget *root);

/// Moves keyboard focus onto the handle itself, as a press on it does.
gboolean tailscode_paned_focus_handle(GtkWidget *paned);

/// What the toolkit's accessibility layer now holds for the handle, compared with what the caller
/// meant it to hold: the role and, for the label and each value, ok, differs or missing. Caller
/// frees the string.
char *tailscode_paned_reading(
    GtkWidget *paned, const char *label, double minimum, double maximum, double now);

/// The middle of that same handle in the paned's own coordinates — what the driver aims a real
/// pointer at, so the test and the gesture agree on where the divider is.
gboolean tailscode_paned_handle_center(GtkWidget *paned, double *x, double *y);

/// A right click on `widget`, with where it landed in the widget's own coordinates. The gesture
/// claims the sequence on press so the widget underneath does not also treat it as a click, but
/// the handler fires on release: a popover popped up mid-press grabs the pointer, and the release
/// would land on whichever menu item the popover placed under it — a visible flash of a button
/// nobody chose.
void tailscode_on_right_click(
    GtkWidget *widget, void (*handler)(double x, double y, void *), void *data);
/// The same right click, claimed on the way down rather than the way up: for a widget whose own
/// child is itself selectable text, whose GtkLabel already answers a secondary click with its own
/// copy menu and would otherwise never let this widget's row menu see the press at all.
void tailscode_on_right_click_capture(
    GtkWidget *widget, void (*handler)(double x, double y, void *), void *data);
char *tailscode_label_selection(GtkWidget *widget);

/// A secondary click on words the agent wrote, claimed on the way down before a selectable label's
/// own menu can open. Unlike `tailscode_on_right_click_capture` it marks nothing for the key layer
/// or a controller: an answer is many rows and they offer it once, as one message.
void tailscode_on_words_menu(
    GtkWidget *widget, void (*handler)(double x, double y, void *), void *data);

/// The label under a point in `root`, and which of its characters the point is on, -1 for none.
GtkWidget *tailscode_label_under(GtkWidget *root, double x, double y, int *character);

/// Leaves a label's selection as the person made it. GTK selects all of a label's words whenever
/// focus comes back to it, so closing a menu opened on three words left the paragraph selected.
void tailscode_keep_label_selections(void);

/// The markup a label was given, or NULL when it holds plain text.
const char *tailscode_label_markup(GtkWidget *label);
gboolean tailscode_label_has_selection(GtkWidget *widget);
/// Whether a widget is a label — the band tints the label inside a segment, whatever wrapped it.
gboolean tailscode_is_label(GtkWidget *widget);

/// A label that can play its words out, one character at a time. It is an ordinary `GtkLabel` in
/// every other respect (selection, links, wrapping, find, copy), and with no reveal running its
/// drawing is the label's own, untouched. Every markup label the transcript builds is one, because
/// any prose row can become the one the agent is writing into.
GtkWidget *tailscode_reveal_label_new(void);

/// The stream cascade, painted into a reveal label from markup that is parsed once.
///
/// The whole arrived paragraph is laid out when it arrives — its text and attributes are set only
/// when they change — and a frame afterwards touches the layout not at all: it stores how many
/// characters are visible and the wave's colours and asks for a redraw. The label's own drawing
/// is then clipped to the words already written, and the last `wave` characters are drawn by hand
/// from the layout's own glyphs in the wave's colours; nothing past the edge is drawn. So no glyph
/// moves after it lands, no line re-wraps under the reader, and a frame costs the wave rather
/// than the paragraph. A paragraph whose wave touches a right-to-left run is drawn whole by the
/// label itself instead of drawn wrongly. Returns the markup's total rendered length, or -1 if it
/// could not be parsed or the label is not a reveal label. A negative `visible` clears the wave
/// and hands the label the whole markup back. The parse is cached on `holder` (see
/// `tailscode_markup_text`); a NULL holder parses into the scratch entry, which is what a one-off
/// settle wants.
int tailscode_label_reveal(
    GtkWidget *label, gpointer holder, const char *markup, int visible, int wave,
    const unsigned int *rgb, const unsigned short *alpha);

/// The same frame for a label whose arrival has already been handed over: `revision` names the
/// arrival (the one given to `tailscode_label_reveal_revision` after `tailscode_label_reveal`
/// landed it), and a frame of that arrival reads neither the markup nor the label's text, so its
/// cost does not grow with the answer. Returns the rendered length, or -1 when the arrival is not
/// the one the label holds, which is the caller's cue to hand the markup over again.
void tailscode_label_reveal_revision(GtkWidget *label, unsigned int revision);
int tailscode_label_reveal_frame(
    GtkWidget *label, unsigned int revision, int visible, int wave, const unsigned int *rgb,
    const unsigned short *alpha);

/// What a frame at `visible` characters would draw, as numbers, so the geometry can be checked
/// without a screen. Writes `[fallback, empty, clipCount, unitCount]`, then two clip rectangles
/// and then one `[x, y, width, height, firstChar, charCount]` per tinted cluster, all in widget
/// pixels, and returns how many numbers it wrote, or -1 if the label has no layout or `capacity`
/// is too small. The clips are what the label's own drawing may fill; the clusters are what the
/// wave paints.
int tailscode_label_reveal_plan(GtkWidget *label, int visible, int wave, double *out, int capacity);

/// Where the last written glyph ends: the bottom of the line holding the label's `visible`th
/// character, in pixels from the label's top. The whole layout's height once `visible` reaches
/// the end, so the caller's "laid out past the reveal" is simply the label's height less this.
/// Negative when the label has no layout to read.
double tailscode_label_revealed_height(GtkWidget *label, int visible);

/// The markup's rendered text — what a reader actually sees, with every marker already eaten.
/// The caller paces over this, so it has to be the same string the label will show. Owned by
/// `holder`'s parse cache (a scratch entry when `holder` is NULL) and valid until the next call
/// on that holder with different markup. `tailscode_label_reveal` takes the same holder, so the
/// rendered length and every frame after it read one parse per holder.
const char *tailscode_markup_text(gpointer holder, const char *markup);

/// A callback on the widget's own frame clock. A chained timeout drifts against the compositor and
/// lands two frames in one and none in the next, which is the stutter a cascade exists to remove;
/// the frame clock is what the screen is actually doing.
guint tailscode_add_tick(GtkWidget *widget, void (*handler)(void *), void *data);

/// Runs `handler` on the main loop when the process is asked to stop (`SIGTERM`, `SIGINT`,
/// `SIGHUP`), so the app can leave the way a closed window does instead of being cut down.
void tailscode_on_terminate(void (*handler)(void *), void *data);
void tailscode_remove_tick(GtkWidget *widget, guint id);

/// The same clock for a caller that cannot promise to outlive it. `data` is a retained box the
/// clock owns and releases when it goes — lifted, torn down with its widget, or ended by `handler`
/// answering FALSE — so an owner released while its clock still runs is a clock that takes itself
/// off on the next frame rather than one that calls into freed memory.
guint tailscode_add_owned_tick(GtkWidget *widget, gboolean (*handler)(void *), void *data);

/// How many of those clocks this process is holding right now. Every frame in this client comes
/// from one of them, so the number is the whole of what the app is asking the compositor to redraw
/// — which is what makes a claim about a lap being taken off, or never stacked on its predecessor,
/// something a harness can prove rather than assert: GTK will not enumerate a widget's tick
/// callbacks, and a still frame and a moving one are the same picture in any screenshot.
int tailscode_live_ticks(void);

/// Whether the desktop wants motion at all. A person who has turned animations off has said what
/// they want from a cascade, and the answer is the text.
gboolean tailscode_animations_enabled(void);

/// Calls `handler(data)` whenever the desktop changes its mind about animations, for exactly as
/// long as `lifetime` is alive. A motion that never ends on its own is up for as long as the thing
/// it stands for, so the preference has to be re-read while it runs rather than once where it was
/// laid; GTK announces the change as `notify::gtk-enable-animations` on the default settings, and
/// tying the connection to a widget is what keeps a window's worth of marks from outliving it.
/// Watching the same widget twice replaces the handler rather than connecting a second one.
void tailscode_watch_animations(GtkWidget *lifetime, void (*handler)(void *), void *data);

/// The harness's own hand on that preference: it changes what this process's default settings say
/// about animations, which is how a claim about re-asking is proved rather than asserted. Nothing
/// in the app calls it — a client that wrote the desktop's motion setting would be answering a
/// question it is supposed to be asking.
/// Re-asks every motion watcher whether it may move, as a change of the desk's setting would.
void tailscode_notify_animations(void);
void tailscode_set_animations_enabled(gboolean enabled);

/// The tailnet radar: a drawing area that shows a scan as a dial rather than a spinner. Every
/// number it draws comes from Core's `TailnetRadar` — the sweep's angle, the ping ring, and each
/// found machine's place and brightness — so the three clients search at one speed and put the
/// same machine in the same place. The area never takes input.
GtkWidget *tailscode_radar_new(void);

/// The four inks, as RGB triples in 0-1: the grid, then a machine that is ready, one that wants a
/// password, and one still being asked.
void tailscode_radar_ink(GtkWidget *area, const double *rgb, int colour_count);

/// One frame: the sweep's angle and light, the ping ring's radius and light, the fixed rings as
/// fractions of the dial, and the sparks as angle/radius/light/scale/tone quintuples.
void tailscode_radar_set(
    GtkWidget *area, double sweep, double sweep_light, double ping, double ping_light,
    const double *rings, int ring_count, const double *sparks, int spark_count);

/// A ring filled to a share: the context window's fill on the band and in its panel. Drawn rather
/// than styled because CSS has no arc, and one painter for both sizes keeps the small ring and the
/// hero the same picture. The area never takes input.
GtkWidget *tailscode_ring_new(void);

/// One state: how far round the ring is filled (0–1), its ink as RGB in 0–1, how thick the stroke
/// is in pixels, and how bright the unfilled track is against the ink (0–1).
void tailscode_ring_set(
    GtkWidget *area, double fraction, const double *rgb, double stroke, double track);

/// A horizontal meter drawn rather than styled: the track and its fill both painted against the
/// area's real allocation, so a bar reads its fraction of whatever width the layout gave it — a
/// fill sized against a nominal constant inside a track that expands reads short forever, and a
/// full window reading as 95% is a wall drawn as nearly enough. The area never takes input.
/// A transparent layer that draws light round the edge of the control under it: a faint track and
/// up to twelve strokes, each a stretch of the perimeter given as fractions of the way round from
/// the top centre, clockwise, with an ink worth `0...1`. Strokes never cross the top. The ink is one
/// colour for the whole frame; the layer is never a target and never takes focus.
GtkWidget *tailscode_edge_new(void);
void tailscode_edge_set(
    GtkWidget *area, const double *rgb, double track, int count, const double *starts,
    const double *lengths, const double *intensities, double radius, double width);

/// A transparent layer that lays one soft band of light across the capsule under it, clipped to a
/// fully rounded outline: `progress` is where the band is, 0 left of the capsule and 1 right of it,
/// and a negative value draws nothing. The ink is one RGB colour in 0-1 and `peak` is the band's
/// brightest alpha. The layer is never a target and never takes focus.
GtkWidget *tailscode_sheen_new(void);
void tailscode_sheen_set(GtkWidget *area, double progress, const double *rgb, double peak);

/// A usage meter drawn as GPU render nodes (meter.c): a capsule track and the fill walking a
/// spectrum, its pace marks, and whatever frame of Core's `MeterMotion` it was last handed.
GtkWidget *tailscode_meter_new(void);

/// One state: how far across the bar is filled (0–1), the fill's ink as RGB in 0–1, how bright
/// the unfilled track is against the ink (0–1), and the bar's height in pixels.
void tailscode_meter_set(
    GtkWidget *area, double fraction, const double *rgb, double track, double height);

/// Paints a meter with a spectrum instead of one flat ink: `count` stops (at most 64), each a
/// position across the whole bar in 0-1 and an RGB triple in `rgbs`, so the fill and the tail show
/// the colours of their own stretch of the bar. `glow` is the halo's strength behind the fill
/// (0 for none), `gloss` the light along its top, and `tail_alpha` the stripes' opacity. A count
/// of 0 goes back to the flat ink. Call after `tailscode_meter_set`.
void tailscode_meter_set_spectrum(
    GtkWidget *area, int count, const double *positions, const double *rgbs, double glow,
    double gloss, double tail_alpha);

/// The pace marks on a meter, read against the same 0-1 axis as the fill: `tick` is where an even
/// burn would be by now (negative for none; the bar grows 4 pixels above and below to carry it, in
/// `tick_rgb` over a one pixel `outline_rgb` edge, dashed and dimmer when `tick_approximate`), and
/// `tail_end` is where the fill lands at the pace so far (negative for none; drawn as 45 degree
/// stripes walking the spectrum from the fill to there). Call after `tailscode_meter_set`.
void tailscode_meter_set_pace(
    GtkWidget *area, double tick, int tick_approximate, const double *tick_rgb,
    const double *outline_rgb, double tail_end, const double *tail_rgb);

/// The ground the meter sits on, as RGB in 0-1: the cells are cut in its colour, and on a dark
/// ground the embers burn brighter.
void tailscode_meter_set_ground(GtkWidget *area, const double *rgb, int dark);

/// One frame of Core's `MeterFrame`, fractions of the bar and strengths in 0-1. `glint` is a
/// fraction of the fill, negative between sweeps; `flow_spacing` is the flowing light's band
/// spacing in thicknesses; `crackle` is the overload's clock in seconds.
typedef struct {
    double fill;
    double chip_from;
    double chip_to;
    double chip;
    double flow_phase;
    double flow;
    double flow_spacing;
    double glint;
    double glint_strength;
    double heat;
    double breath;
    double overload;
    double crackle;
    double march;
} TailscodeMeterFrame;

/// Hands the meter a frame to draw and its embers, four numbers each (how far behind the head,
/// how far above the centre line, the radius, all in thicknesses, and the alpha), at most
/// `tailscode_meter_spark_capacity()` of them.
void tailscode_meter_set_frame(
    GtkWidget *area, const TailscodeMeterFrame *frame, const double *sparks, int spark_count);
int tailscode_meter_spark_capacity(void);

/// How many cells a bar of a length and thickness in pixels is cut into: Core's `MeterCells`,
/// installed once so the rule has one home.
void tailscode_meter_set_cells_rule(int (*rule)(double length, double thickness));

enum {
    TAILSCODE_METER_HIDDEN = 0,
    TAILSCODE_METER_AWAY = 1,
    TAILSCODE_METER_SEEN = 2,
};

/// Whether anybody can see the meter: hidden when it is unmapped or its window is not the active,
/// shown one; away when a scrolled view or the window holds it outside what it shows; seen
/// otherwise.
int tailscode_meter_visibility(GtkWidget *area);

/// A repeating clock for the meter stage: `tick` runs every `interval_ms` until it returns 0 or
/// the clock is stopped.
guint tailscode_meter_clock_start(guint interval_ms, int (*tick)(void *), void *data);
void tailscode_meter_clock_stop(guint source);

/// The ultracode aura, drawn rather than themed: a widget to lay over the prompt box, whose
/// perimeter carries the rainbow round and round under a soft glow. A CSS gradient cannot travel
/// around a box — its angle sweeps across the whole rectangle, so the colour crosses the corners
/// instead of running along the edge — and reloading a provider every frame restyles the entire
/// display to repaint one border. The area never takes input.
GtkWidget *tailscode_aura_new(void);

/// One frame: where the rainbow's head sits (`phase`, wrapping at 1), how brightly the glow burns
/// (`glow`, 0–1), and the stops themselves as flat RGB triples in 0–1.
void tailscode_aura_set(
    GtkWidget *area, double phase, double glow, const double *rgb, int stop_count);
/// How heavy the ring's lines are drawn, 1 being their own weight: the band and its halo grow
/// inward from the edge, and the marks on it with them. Takes effect with the next
/// `tailscode_aura_set`.
void tailscode_aura_set_weight(GtkWidget *area, double weight);
/// The marks to draw over the ring at its next paint, bolts of lightning or whatever a design
/// writes there: `stroke_count` runs of points, `lengths[i]` points each, laid end to end in
/// `points` as x, y pairs, each lit `lights[i]`, in `core` over `glow`. At most 160 runs of 1024
/// points in all. Takes effect with the next `tailscode_aura_set`.
void tailscode_aura_set_bolts(
    GtkWidget *area, const double *points, const int *lengths, const double *lights, int stroke_count,
    const double *core, const double *glow);

/// A transformation's run round the window's edge (edgerun.c), drawn as render nodes: streaks of
/// a form's metal over a blurred glow, white-hot heads, glints, and the whole edge ringing once
/// they meet. It never takes input; lay it over the window's content for the run and take it off.
GtkWidget *tailscode_edge_run_new(void);

/// The run's look, set once: the metal's stops as flat RGB triples (at most 16), the glow and the
/// head's colours, how wide the line and its glow are, how strongly the whole of it shows (0-1),
/// and whether the glow is soft (a machine drawing without a GPU and already shedding work gets it
/// sharp and fainter instead).
void tailscode_edge_run_style(
    GtkWidget *run, const double *metal, int metal_count, const double *glow, const double *hot,
    double line, double glow_line, double light, gboolean soft);

/// The whole edge as the legs of Core's `EdgeLoop.legs`, which the ring is drawn along: six numbers
/// each, its place, whether it turns a corner, and where it begins and ends as x, y, x, y.
void tailscode_edge_run_loop(GtkWidget *run, const double *legs, int count);

/// One frame: the streaks' bodies and heads as legs, how lit the ring is (0-1), the glints as x, y,
/// light triples (at most 64), and where the metal's bands stand, in degrees.
void tailscode_edge_run_frame(
    GtkWidget *run, const double *bodies, int body_count, const double *heads, int head_count, double ring,
    const double *glints, int glint_count, double sheen);

/// What the streaks have left written along the edge at the next frame: `stroke_count` runs of
/// points laid end to end in `xy`, `counts[i]` points each and lit `lights[i]`, in `ink` over `glow`.
/// Runs that follow each other at one light are drawn as one. Call before `tailscode_edge_run_frame`.
void tailscode_edge_run_marks(
    GtkWidget *run, const double *xy, const int *counts, const double *lights, int stroke_count,
    const double *ink, const double *glow);

/// The presence orb's canvas: a GL area whose every frame is one metaball field rasterised by a
/// fragment shader. The shader draws exactly what Core's `PresenceField` handed over and adds
/// nothing — no motion, no colour choice, no state lives on this side. The area is transparent:
/// the creature is composited over whatever the sidebar draws, so it wears no box of its own.
/// A machine whose GL cannot compile the program reports not-ready and the area stays clear.
GtkWidget *tailscode_orb_new(void);
gboolean tailscode_orb_ready(GtkWidget *area);

/// One frame: blobs as x/y/radius/weight quads in the orb's unit space, the body ink as RGB in
/// 0–1, the breath (`intensity`), the glow budget (`energy`), and the ultracode rim (`rainbow`
/// 0–1 over the shared stops, head at `rainbow_phase`).
void tailscode_orb_set(
    GtkWidget *area, const float *blobs, int blob_count, const float *color, float energy,
    float intensity, float rainbow, float rainbow_phase, float rainbow_glow, const float *stops,
    int stop_count);

/// The video slot's player. libmpv draws into a GL area the pane owns, so a stream is a widget in
/// the split tree rather than a window floating over it — Wayland gives a client no way to place
/// an external window inside another, and a pane that cannot be tiled is not a pane. Compiled out
/// where libmpv is absent, which is what `tailscode_mpv_available` reports.
typedef struct TailscodeMpv TailscodeMpv;

gboolean tailscode_mpv_available(void);

/// Creates the player and its GL area. `event` is called on the main thread with a kind
/// ("loaded", "title", "end", "error", "pause", "mute") and the payload that goes with it.
TailscodeMpv *tailscode_mpv_new(
    void (*event)(void *user, const char *kind, const char *text), void *user);

/// Why the last `tailscode_mpv_new` came back NULL, in mpv's own words.
const char *tailscode_mpv_last_error(void);

GtkWidget *tailscode_mpv_area(TailscodeMpv *player);
/// How many frames the area drew since the last call, the time `mpv_render_context_render` held
/// the main thread for them in total and at most, in microseconds; the counters start again.
/// A property as mpv prints it, in a buffer the next call overwrites; empty when it has none.
const char *tailscode_mpv_text(TailscodeMpv *player, const char *name);
void tailscode_mpv_take_render_stats(TailscodeMpv *player, guint64 *renders, gint64 *total_us, gint64 *max_us);
/// Opens `url`, at once or as soon as the player has something to draw into.
void tailscode_mpv_play(TailscodeMpv *player, const char *url);

/// A NULL-terminated mpv command, exactly as `VideoCommand.mpvCommand` states it.
void tailscode_mpv_command(TailscodeMpv *player, const char *const *args);

gboolean tailscode_mpv_flag(TailscodeMpv *player, const char *name);
void tailscode_mpv_free(TailscodeMpv *player);

/// A numeric property of a playing file ("time-pos", "duration"), or -1 while it has none.
double tailscode_mpv_number(TailscodeMpv *player, const char *name);

/// Puts the process's numeric locale where libmpv insists it be. Main thread, before any probe.
void tailscode_mpv_numeric_locale(void);

/// Opens a file or URL headlessly and reads its length; with `poster_dir`, also writes one frame a
/// tenth of the way in as `00000001.jpg` there. Blocks for up to `timeout` seconds, so it runs off
/// the main thread. Returns 0 when the file opened, `TAILSCODE_MPV_PROBE_LATE` when the time ran out
/// before mpv could say, `TAILSCODE_MPV_PROBE_UNREAD` when its bytes could not be had, and -1 for a
/// file mpv does not play.
#define TAILSCODE_MPV_PROBE_LATE -2
#define TAILSCODE_MPV_PROBE_UNREAD -3
int tailscode_mpv_probe(const char *url, const char *poster_dir, double timeout, double *duration);
/// One exact frame of a clip as a PNG at `out_path`, the last one where `at` is negative. Blocking,
/// so never on the main thread. Returns 0 once the file is written.
int tailscode_mpv_frame(const char *url, double at, const char *out_path, double timeout);

/// The browser slot's engine. WebKitGTK is a GtkWidget, so a page is a widget the tiling owns
/// exactly like the transcript beside it — no window to place, no process to reparent, and the
/// same compositor path the rest of the app draws through. Compiled out where it is absent, and
/// unavailable where the library came without WebKit's own programs, which is what
/// `tailscode_web_available` reports.
typedef struct TailscodeWeb TailscodeWeb;

gboolean tailscode_web_available(void);

/// Creates the web view. `event` is called on the main thread with a kind ("title", "uri",
/// "progress", "history", "error") and the payload that goes with it.
TailscodeWeb *tailscode_web_new(
    void (*event)(void *user, const char *kind, const char *text), void *user);

GtkWidget *tailscode_web_widget(TailscodeWeb *web);
void tailscode_web_load(TailscodeWeb *web, const char *uri);

/// Markup held in memory rather than an address to fetch — a design mock read off the server over
/// the file route has no URL on this machine, and writing it to a temporary file to give it one
/// would leave somebody else's work on this disk.
void tailscode_web_load_html(TailscodeWeb *web, const char *html, const char *base_uri);

/// One of "back", "forward", "reload", "stop".
void tailscode_web_verb(TailscodeWeb *web, const char *verb);
void tailscode_web_zoom(TailscodeWeb *web, double level);
void tailscode_web_free(TailscodeWeb *web);

/// The usable height of the monitor a widget is on, in logical pixels, or 0 when it cannot be read
/// — a window that has not been mapped yet has no surface, and therefore no monitor. Passing NULL
/// asks the default display's first monitor, which is the right answer for a dialog with no parent.
/// Callers use it to bound how tall they may grow; nothing here decides that for them.
int tailscode_monitor_workarea_height(GtkWidget *near);

/// The logical size of the monitor the widget's window is on — the first monitor when it is on
/// none yet — so a surface that wants the whole screen can ask for it before it is mapped.
void tailscode_monitor_size(GtkWidget *near, int *width, int *height);

/// Whether the shift modifier is held on the widget's display's keyboard, read at signal time so a
/// click handler that gets no event (a button's "clicked") can still tell a plain mark from a
/// range mark. A keyboard activation — Enter or Space — reads the same state, which is what it is:
/// shift-Enter marking a range is the same gesture with another device.
bool tailscode_shift_held(GtkWidget *near);

/// Whether control is held, read from the keyboard at signal time like ``tailscode_shift_held``:
/// a link row's "clicked" carries no event, and control-click copies where a click opens.
bool tailscode_ctrl_held(GtkWidget *near);

/// A box that announces itself as something other than a generic container — a link, a button —
/// which a screen reader reads from the role and which can only be chosen when it is made.
GtkWidget *tailscode_box_new_with_role(
    GtkOrientation orientation, int spacing, GtkAccessibleRole role);

/// Puts a widget's translation inside a `GtkFixed` at `(x, y)` without touching its allocation.
/// A move made this way is drawn and picked at the new place and never measures or lays out the
/// child again, which is what lets a sheet slide in over a studio that must not re-wrap per frame.
void tailscode_fixed_place(GtkWidget *fixed, GtkWidget *child, double x, double y);
/// The same, the child scaled by `scale` about its own corner after it is moved there.
void tailscode_fixed_place_scaled(GtkWidget *fixed, GtkWidget *child, double x, double y, double scale);
/// The same, the child turned, stretched and sized: its own point `(u, v)` stands at `(x, y)` and a
/// step `(p, q)` from it lands `(a p + c q, b p + d q)` away.
void tailscode_fixed_place_mapped(
    GtkWidget *fixed, GtkWidget *child, double x, double y, double a, double b, double c, double d, double u,
    double v);

/// The sentence assistive technology reads after a control's name — the hint on Done while a
/// render is out. NULL or empty takes it away. The call is variadic, so Swift cannot make it.
void tailscode_set_accessible_description(GtkWidget *widget, const char *text);

/// The role a widget announces, as the `GtkAccessibleRole` raw value.
int tailscode_accessible_role(GtkWidget *widget);

/// What the main loop did since the last read, in monotonic microseconds: time outside `g_poll`
/// (busy), time inside it (idle), and the longest stretch between leaving one poll and entering
/// the next, a slice still running at the read included.
typedef struct {
    gint64 now_us;
    gint64 busy_us;
    gint64 idle_us;
    gint64 worst_us;
} TailscodeLoopSample;

/// Wraps the default main context's poll function with one that timestamps entry and exit, so
/// busy is wall time minus time spent waiting. Installed once; later calls do nothing.
void tailscode_loop_meter_install(void);

/// Reads and resets the meter. Main context only.
void tailscode_loop_meter_take(TailscodeLoopSample *out);

/// The stall watchdog's question to the main loop, safe from any thread: a `G_PRIORITY_DEFAULT`
/// idle that stamps the time it ran. Only one is outstanding at once.
void tailscode_watchdog_ping(void);

/// When the main loop last answered a ping, in monotonic microseconds; 0 before the first ping.
gint64 tailscode_watchdog_answered(void);

/// Whether the window is mapped and neither minimised nor suspended by the compositor, which is
/// when nothing it draws can be seen.
gboolean tailscode_window_is_visible(GtkWidget *window);

/// Calls `handler(visible, data)` on the main thread each time ``tailscode_window_is_visible``
/// changes for `window`, which must already be realised. The window is held weakly, so a change
/// during teardown finds nothing. Registered once per window for the life of the process.
void tailscode_window_watch_visibility(
    GtkWidget *window, void (*handler)(int visible, void *data), void *data);

/// The GSK renderer the realised window actually draws with, as its GObject type name
/// (`GskNglRenderer`, `GskVulkanRenderer`, `GskCairoRenderer`); NULL before it is realised.
const char *tailscode_renderer_name(GtkWidget *window);

/// The GL vendor string of a context made on the window's surface, best effort; NULL when the
/// surface cannot make one. The caller frees the string with `g_free`.
char *tailscode_gl_vendor(GtkWidget *window);

/// `org.freedesktop.Notifications.Notify`. GNotification cannot carry an image, a sound or
/// markup, and a desktop that can show them is how a notice is told apart before it is read.
/// `actions` is key, label, key, label; the key `inline-reply` asks for a text field and is
/// dropped where the daemon does not offer one. `origin` names where the notice came from (the
/// server), and `reply_placeholder` is what the field asks for. `file_path` is the file the notice
/// is about, which a desktop that takes files shows and lets somebody drag straight out of the
/// notice; one that does not is told nothing. No sound name is no sound. Returns the daemon id, or
/// 0 when nothing is listening. A later `ActionInvoked` is handed to `action` with that id, text typed
/// into the field to `replied`, and `NotificationClosed`, however the notice went (dismissed,
/// expired, withdrawn), to `closed`, so nothing is kept for an id the daemon may hand to another
/// app's notice.
void tailscode_desktop_notify_listen(
    void (*action)(guint32 id, const char *action, void *data),
    void (*closed)(guint32 id, void *data),
    void (*replied)(guint32 id, const char *text, void *data), void *data);
guint32 tailscode_desktop_notify(
    const char *summary, const char *body_markup, const char *body_plain, const char *image_path,
    const char *sound_name, const char *category, const char *desktop_entry, const char *origin,
    unsigned char urgency, int resident, int timeout_ms, guint32 replaces_id,
    const char *const *actions, int action_count, const char *reply_placeholder,
    const char *file_path);
void tailscode_desktop_notify_close(guint32 id);

/// Whether this desktop shows the file a notice is about by itself, so the notice's own picture
/// need not be a second copy of it.
gboolean tailscode_desktop_notify_takes_files(void);

/// `org.freedesktop.systemd1.Manager.SetUnitProperties(unit, runtime=true, a(sv))` on the session
/// bus, every value a `t`. `g_variant_new` is varargs, which Swift cannot call. On failure the
/// message is handed back in `error_out`, which the caller frees with `g_free`.
gboolean tailscode_systemd_set_unit_properties(
    const char *unit, const char *const *names, const guint64 *values, int count, char **error_out);

/// Names the calling thread for `ps`, `top` and `/proc/self/task/<tid>/comm` (15 characters kept).
/// `prctl` is variadic, which Swift cannot call.
void tailscode_name_thread(const char *name);
/// Makes the calling thread, and whatever it starts, give way to everything else that wants to run.
void tailscode_yield_thread(void);

/// The tiling drain's seat on the main context (see shim.c): `run(data, one)` is called from an
/// idle below the frame clock's paint with `one` false, or from the 100 ms starvation guard with
/// `one` true, which asks for exactly one ready slot. `request` is idempotent while pending and
/// callable from any thread.
typedef struct TailscodeDrain TailscodeDrain;
TailscodeDrain *tailscode_drain_new(void (*run)(void *, int), void *data);
void tailscode_drain_request(TailscodeDrain *drain);
gboolean tailscode_drain_pending(TailscodeDrain *drain);

/// Runs `handler(data)` once after `widget`'s next frame has been laid out and painted (asking for
/// that frame), from an idle below the frame clock. Same ownership rule as `tailscode_on_main`.
void tailscode_between_frames(GtkWidget *widget, void (*handler)(void *), void *data);

/// Bytes malloc reports in use (`mallinfo2().uordblks`), for the soak line.
long tailscode_heap_in_use(void);
/// Bytes malloc holds free inside its arenas, and bytes it serves in blocks with their own mapping.
long tailscode_heap_free(void);
long tailscode_heap_mapped(void);

/// Gives the free tails of every arena back to the system, for the soak.
int tailscode_heap_trim(void);

/// Caps glibc's malloc arenas, called before the first thread starts.
void tailscode_malloc_tune(void);

/// Transcript row widgets made and not yet finalized, counted while the soak runs.
void tailscode_soak_track_row(GtkWidget *widget);
long tailscode_soak_rows(void);

/// Puts `group` at `index` among a preferences page's groups, with libadwaita's own insert where
/// the headers have one (1.8) and by placing it in the page's box where they do not, which is
/// Ubuntu 24.04's 1.5 and so the release tarball. An index past the last group appends.
void tailscode_preferences_page_insert(
    AdwPreferencesPage *page, AdwPreferencesGroup *group, int index);
/// The placing that needs no libadwaita newer than 1.5, exported so the selftest holds it to the
/// order the library's own insert gives on a machine that has both.
void tailscode_preferences_page_insert_placing(
    AdwPreferencesPage *page, AdwPreferencesGroup *group, int index);

#include "tile.h"
#include "columns.h"
#include "previewlens.h"
#include "meridian.h"
#include "brain.h"
#include "selfdiag.h"
#include "stage.h"
#include "sway.h"
#include "frames.h"
#include "paint.h"
#include "desk.h"
#include "termview.h"
#include "hovertip.h"
#include "promptview.h"
#include "keylayer.h"
#include "keycompose.h"
#include "keyreplay.h"
#include "focuskeep.h"
#include "keywell.h"
#include "padlayer.h"
#include "padsdl.h"
#include "runner.h"
#include "launcher.h"
#include "modelstage.h"
#include "modelhands.h"
