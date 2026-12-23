#pragma once
#include <gtk/gtk.h>

/// Sends a key through a window the way the toolkit sends one from the keyboard, for a check that has
/// no keyboard: on its way in from the window down to whatever has the focus, or on its way back out.
/// Only the app's own listeners are asked, because the toolkit's want an event that a check cannot make.
/// Whether one of them took it.
gboolean tailscode_key_replay(GtkWidget *window, gboolean on_the_way_in, guint keyval, GdkModifierType state);

/// What Enter does in a field of one line that has the focus. Whether it was one.
gboolean tailscode_key_enters(GtkWidget *field);

/// Marks a listener as one of the app's own.
void tailscode_key_replayable(GtkEventController *keys);
