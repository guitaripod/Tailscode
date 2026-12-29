#ifndef TAILSCODE_MODELHANDS_H
#define TAILSCODE_MODELHANDS_H

#include <gtk/gtk.h>

enum {
    TAILSCODE_MODEL_HOVERS,
    TAILSCODE_MODEL_LEAVES,
    TAILSCODE_MODEL_TURNS,
    TAILSCODE_MODEL_SLIDES,
    TAILSCODE_MODEL_ZOOMS,
    TAILSCODE_MODEL_TAPS,
    TAILSCODE_MODEL_GOES_HOME,
    TAILSCODE_MODEL_LETS_GO,
};

/// Everything a hand does to a 3D model, told as one thing at a time: the pointer's place, a drag's
/// steps (with shift or the middle button it slides rather than turns), a wheel or a pinch as a
/// factor, a press that was no drag, and two of them. Where `wheel_zooms` is no, a wheel belongs to
/// the page the model stands in unless control is held.
void tailscode_model_hands(
    GtkWidget *widget, gboolean wheel_zooms, void (*said)(int what, double a, double b, void *), void *data);

/// Runs `step` before each frame until it answers no, with the seconds since the last one.
void tailscode_model_tick(GtkWidget *widget, gboolean (*step)(double seconds, void *), void *data);

#endif
