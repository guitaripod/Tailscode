#pragma once
#include <gtk/gtk.h>

/// Whether a sign is being put together out of several keys in the field that has the keyboard: an accent waiting
/// for its letter, or a word an input method has not settled yet.
gboolean tailscode_key_composes(GtkWidget *within);

/// Whether a key belongs to what is being put together there rather than to the app. The app's listeners hear a key
/// before the field does, so a Return that settles a word would send half of it.
gboolean tailscode_key_settles(GtkWidget *within, guint keyval, GdkModifierType state);

/// Has a field say that it is putting a sign together, for a check that has no input method.
void tailscode_key_compose(GtkWidget *field, const char *sign);
