#ifndef TAILSCODE_PROMPTVIEW_H
#define TAILSCODE_PROMPTVIEW_H

#include <gtk/gtk.h>

/// The prompt box's text view: an ordinary `GtkTextView` that can also draw vim's own caret.
/// GTK draws a beam and nothing else, and draws nothing at all while words are selected, so a hand
/// in normal or visual mode could not see where it stood.
GtkWidget *tailscode_prompt_view_new(void);

typedef enum {
    TAILSCODE_CARET_BEAM = 0,
    TAILSCODE_CARET_BLOCK = 1,
    TAILSCODE_CARET_UNDERLINE = 2,
} TailscodeCaret;

/// Which caret the view draws and the character it stands on. The beam is GTK's own; the block
/// fills the character's cell with `fill` and draws the character again over it in `ink`, and the
/// underline is a bar along the cell's foot. Neither is drawn while the view has no focus.
void tailscode_prompt_view_set_caret(
    GtkWidget *view, TailscodeCaret caret, int offset, const GdkRGBA *fill, const GdkRGBA *ink);

/// Where the caret drawn over a character is, in the view's own coordinates, for the selftest.
/// False when none is drawn.
gboolean tailscode_prompt_view_caret_rect(GtkWidget *view, GdkRectangle *out);

/// The character a caret at `offset` lands on `rows` rows down (or up, below zero) as the text is
/// wrapped, aiming `aim` pixels across, or where it stands now when `aim` is below zero. `aimed`
/// is what to hand back for the next step. Answers -1 when there is no such row.
int tailscode_prompt_view_row(GtkWidget *view, int offset, int rows, double aim, double *aimed);

/// The clipboard's words when it was this app that put them there, which can be read at once, or
/// NULL when they are another app's. To be freed by the caller.
char *tailscode_clipboard_own_text(void);

#endif
