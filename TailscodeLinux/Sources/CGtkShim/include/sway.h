#ifndef TAILSCODE_SWAY_H
#define TAILSCODE_SWAY_H

#include <gtk/gtk.h>

/// A widget that is its one child, moved as drawn: `tailscode_sway_set` throws it `y` points down
/// from where it was laid out and nothing in it is laid out, restyled or drawn again for it. A CSS
/// animation of the same movement needs a class put on and taken off, and a class changed on the
/// window's content is every widget in the window matched against the whole sheet, twice, in the two
/// frames where that is seen the most.
GtkWidget *tailscode_sway_new(GtkWidget *child);
gboolean tailscode_is_sway(GtkWidget *widget);
void tailscode_sway_set(GtkWidget *sway, double y);
/// How far down it stands now.
double tailscode_sway_get(GtkWidget *sway);

#endif
