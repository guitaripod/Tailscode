#ifndef TAILSCODE_EDGELIGHT_H
#define TAILSCODE_EDGELIGHT_H

#include <gtk/gtk.h>

/// The most stops one strip of light may be given.
#define EDGE_LIGHT_STOPS 40

/// Light along one straight strip, `cover`, changing colour along it: `inks[i]` stands at
/// `places[i]`, in the strip's own coordinates and rising, the first and the last being its ends.
/// Drawn as gradients short enough for GTK's shader, which past seven stops draws a picture first.
void edge_light_strip(
    GtkSnapshot *snapshot, const graphene_rect_t *cover, gboolean across, const double *places,
    const GdkRGBA *inks, int count);

#endif
