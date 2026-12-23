#pragma once
#include <glib.h>

/// What became of asking the machine for its controllers.
typedef enum {
    TAILSCODE_PAD_SDL_READY = 0,
    /// SDL3 is not installed, or is too old to have what is asked of it.
    TAILSCODE_PAD_SDL_MISSING,
    /// It is there and would not start.
    TAILSCODE_PAD_SDL_REFUSED,
} TailscodePadSDL;

/// The buttons as bits, the four on the face by where they stand.
typedef enum {
    TAILSCODE_PAD_SOUTH = 1 << 0,
    TAILSCODE_PAD_EAST = 1 << 1,
    TAILSCODE_PAD_WEST = 1 << 2,
    TAILSCODE_PAD_NORTH = 1 << 3,
    TAILSCODE_PAD_UP = 1 << 4,
    TAILSCODE_PAD_DOWN = 1 << 5,
    TAILSCODE_PAD_LEFT = 1 << 6,
    TAILSCODE_PAD_RIGHT = 1 << 7,
    TAILSCODE_PAD_L1 = 1 << 8,
    TAILSCODE_PAD_R1 = 1 << 9,
    TAILSCODE_PAD_L3 = 1 << 10,
    TAILSCODE_PAD_R3 = 1 << 11,
    TAILSCODE_PAD_START = 1 << 12,
    TAILSCODE_PAD_BACK = 1 << 13,
    TAILSCODE_PAD_SHARE = 1 << 14,
    TAILSCODE_PAD_P1 = 1 << 15,
    TAILSCODE_PAD_P2 = 1 << 16,
    TAILSCODE_PAD_P3 = 1 << 17,
    TAILSCODE_PAD_P4 = 1 << 18,
} TailscodePadBit;

typedef struct {
    int id;
    char name[128];
    int vendor;
    int product;
    /// Every button it has.
    guint32 has;
    gboolean rumbles;
    /// From 0 to 100, or less than 0 when it does not say.
    int battery;
    gboolean charging;
} TailscodePadDevice;

typedef struct {
    guint32 down;
    /// Each from -1 to 1, and up is more than 0.
    double left_x, left_y, right_x, right_y;
    /// Each from 0 to 1.
    double l2, r2;
} TailscodePadReading;

/// Loads SDL3 and starts its gamepads and nothing else of it: no window, no sound, no signal handler. Everything
/// here is called on the one thread that called this.
TailscodePadSDL tailscode_pad_sdl_start(void);

/// What was wrong, in SDL's own words.
const char *tailscode_pad_sdl_error(void);

/// Takes in what has happened since. Whether a pad has come or gone.
gboolean tailscode_pad_sdl_poll(void);

/// The pads that are connected, each opened as it is first told of and closed once it is gone.
int tailscode_pad_sdl_devices(TailscodePadDevice *out, int most);

gboolean tailscode_pad_sdl_read(int id, TailscodePadReading *out);

/// Turns the heavy motor and the light one, each from 0 to 1, for so long unless it is told again.
void tailscode_pad_sdl_rumble(int id, double deep, double sharp, guint milliseconds);
