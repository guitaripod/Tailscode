#ifndef TAILSCODE_COLOSSEUM_GLASS_H
#define TAILSCODE_COLOSSEUM_GLASS_H

#include <gtk/gtk.h>

/// What the Colosseum is looked at through on Linux: four frames a thread of its own draws into by
/// turns, and the widget that shows the newest one. Where the machine allows it a frame is a dmabuf
/// on the GPU GTK draws with, so nothing is ever copied, and once the world fills the widget it is
/// handed to the compositor as it is. Where not, a frame is read back into bytes.
///
/// Calls marked D belong to the thread that draws, with its context current; the rest to GTK's.
typedef struct TailscodeGlass TailscodeGlass;

/// `copies` reads every frame back, whatever the machine could do.
TailscodeGlass *tailscode_glass_new(int copies);
/// Lets go of all of it. The drawing thread has to be done with it, its frames emptied.
void tailscode_glass_free(TailscodeGlass *glass);

/// The widget to put on screen, and the one in it whose `resize` says how large that is.
GtkWidget *tailscode_glass_widget(TailscodeGlass *glass);
GtkWidget *tailscode_glass_probe(TailscodeGlass *glass);
/// The `EGLDisplay` the drawing thread has to open its context on; `NULL` where frames are read back
/// and any will do.
void *tailscode_glass_display(TailscodeGlass *glass);
/// Device pixels a point.
double tailscode_glass_scale(TailscodeGlass *glass);
/// Whether the frame fills the widget without a clear pixel in it, so the compositor may show it alone.
void tailscode_glass_fills(TailscodeGlass *glass, int fills);

/// D: makes the frames this many pixels large, keeping them when they already are; `0` when the
/// machine would not make them.
int tailscode_glass_fit(TailscodeGlass *glass, int width, int height);
/// D: lets go of the frames.
void tailscode_glass_empty(TailscodeGlass *glass);
/// D: takes a frame nobody shows, waiting for one a while; `-1` when there is none.
int tailscode_glass_take(TailscodeGlass *glass, int milliseconds, unsigned *framebuffer);
/// D: hands a drawn frame over as the newest, `solid` when it has no clear pixel in it. One that was
/// never shown gives way to it.
void tailscode_glass_hand(TailscodeGlass *glass, int frame, int solid);
/// D: gives a frame back undrawn.
void tailscode_glass_return(TailscodeGlass *glass, int frame);

/// Puts the newest frame on screen: `1` when there was one, `0` when not, `-1` when GTK refused it.
int tailscode_glass_show(TailscodeGlass *glass);

/// The family the desk sets its interface in, freed with `g_free`.
char *tailscode_glass_family(void);

#endif
