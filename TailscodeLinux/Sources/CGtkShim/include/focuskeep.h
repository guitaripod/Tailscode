#ifndef TAILSCODE_FOCUSKEEP_H
#define TAILSCODE_FOCUSKEEP_H

#include <gtk/gtk.h>

/// Where the keyboard is in a box that is about to be emptied and filled again.
typedef struct TailscodeFocusPlace TailscodeFocusPlace;

/// Notes the place before the box is emptied. NULL when the keyboard is somewhere else, or on
/// something that has been scrolled out of sight.
TailscodeFocusPlace *tailscode_focus_note(GtkWidget *within);

/// Called once the box is empty: before the next key is read, the keyboard goes back to the same place
/// in what fills it, unless something has been given it by then. Until then nothing has it, so that one
/// given it on purpose is never taken for the neighbour GTK happened to drop it on. Takes the note.
void tailscode_focus_give_back(TailscodeFocusPlace *place);

#endif
