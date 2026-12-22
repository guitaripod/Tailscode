#ifndef TAILSCODE_COLOSSEUM_HANDS_H
#define TAILSCODE_COLOSSEUM_HANDS_H

#include <gtk/gtk.h>

/// What a hand does over a widget, in the widget's own points. Whatever is left `NULL` is not
/// listened for, and nothing is ever claimed, so the widgets under the hand keep working.
typedef struct {
    /// The pointer is there, and is gone.
    void (*moved)(double x, double y, void *data);
    void (*left)(void *data);
    /// A button or a finger went down: `button` is 1 for the primary one and for a finger.
    void (*pressed)(double x, double y, unsigned button, void *data);
    /// The primary one was let go of there, or was taken away by something else.
    void (*released)(double x, double y, void *data);
    void (*taken)(void *data);
    /// Two fingers spread or close on a touchpad or a screen; `share` is how far apart they are of
    /// how far they began, and `ended` is 1 when they let go and 2 when they were taken away.
    void (*pinched)(double share, int ended, void *data);
} TailscodeHands;

/// Listens for as long as the widget lives, and calls `release` with `data` when it goes.
void tailscode_hands_lay(GtkWidget *widget, TailscodeHands hands, void *data, GDestroyNotify release);

#endif
