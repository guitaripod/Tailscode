#pragma once
#include <glib.h>
#include <gtk/gtk.h>

/// A column flow for a page of sections: the children of `box` stand in as many columns as its
/// width holds at `minimum_column` each, up to `maximum_columns`, every column no wider than
/// `maximum_column` and the block centred. Each child goes under the column that is shortest so
/// far, in order, so a wide window reads as several short columns where a narrow one reads as one
/// long one, and a child marked with `tailscode_columns_span` stands across all of them, ending
/// the columns above it. The box keeps its own children and its own API; only its layout changes.
void tailscode_columns_attach(
    GtkWidget *box, int minimum_column, int maximum_column, int maximum_columns, int gap);

/// How a child is placed: 0 under the shortest column, 1 across every column, 2 under the child
/// before it, in its column, with half the gap between.
void tailscode_columns_place(GtkWidget *child, int mode);

/// How many columns the box was last allocated in, for a self-test to read back.
int tailscode_columns_count(GtkWidget *box);
