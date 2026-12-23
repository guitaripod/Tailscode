#ifndef TAILSCODE_KEYWELL_H
#define TAILSCODE_KEYWELL_H

#include <gtk/gtk.h>

/// A box that Tab stands on by itself, which GTK's own never is: that one only hands the keyboard on to
/// what is inside it.
GtkWidget *tailscode_key_well_new(int spacing);

/// Whether the keyboard is on `widget` itself. FALSE for one that is no longer in a window.
gboolean tailscode_key_is_on(GtkWidget *widget);

#endif
