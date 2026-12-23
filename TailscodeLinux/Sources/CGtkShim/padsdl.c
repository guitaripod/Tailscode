#include "padsdl.h"

#include <dlfcn.h>
#include <stdbool.h>
#include <stdint.h>
#include <string.h>

/// What is used of SDL3, whose headers a build does not need: the numbers are part of what it promises to
/// every program ever built against it.
enum {
    PAD_INIT_GAMEPAD = 0x00002000,
    PAD_EVENT_ADDED = 0x653,
    PAD_EVENT_REMOVED = 0x654,
    PAD_POWER_ON_BATTERY = 1,
    PAD_POWER_CHARGING = 3,
    PAD_POWER_CHARGED = 4,
    PAD_VENDOR_SONY = 0x054C,
};

typedef struct PadGamepad PadGamepad;

typedef union {
    uint32_t type;
    uint8_t room[128];
} PadEvent;

static struct {
    bool (*SetHint)(const char *, const char *);
    bool (*InitSubSystem)(uint32_t);
    const char *(*GetError)(void);
    bool (*PollEvent)(PadEvent *);
    uint32_t *(*GetGamepads)(int *);
    void (*free)(void *);
    PadGamepad *(*OpenGamepad)(uint32_t);
    void (*CloseGamepad)(PadGamepad *);
    bool (*GamepadConnected)(PadGamepad *);
    const char *(*GetGamepadName)(PadGamepad *);
    uint16_t (*GetGamepadVendor)(PadGamepad *);
    uint16_t (*GetGamepadProduct)(PadGamepad *);
    int (*GetGamepadPowerInfo)(PadGamepad *, int *);
    uint32_t (*GetGamepadProperties)(PadGamepad *);
    bool (*GetBooleanProperty)(uint32_t, const char *, bool);
    bool (*GamepadHasButton)(PadGamepad *, int);
    bool (*GetGamepadButton)(PadGamepad *, int);
    int16_t (*GetGamepadAxis)(PadGamepad *, int);
    bool (*RumbleGamepad)(PadGamepad *, uint16_t, uint16_t, uint32_t);
} sdl;

static const struct {
    const char *name;
    void *where;
} pad_calls[] = {
    {"SDL_SetHint", &sdl.SetHint},
    {"SDL_InitSubSystem", &sdl.InitSubSystem},
    {"SDL_GetError", &sdl.GetError},
    {"SDL_PollEvent", &sdl.PollEvent},
    {"SDL_GetGamepads", &sdl.GetGamepads},
    {"SDL_free", &sdl.free},
    {"SDL_OpenGamepad", &sdl.OpenGamepad},
    {"SDL_CloseGamepad", &sdl.CloseGamepad},
    {"SDL_GamepadConnected", &sdl.GamepadConnected},
    {"SDL_GetGamepadName", &sdl.GetGamepadName},
    {"SDL_GetGamepadVendor", &sdl.GetGamepadVendor},
    {"SDL_GetGamepadProduct", &sdl.GetGamepadProduct},
    {"SDL_GetGamepadPowerInfo", &sdl.GetGamepadPowerInfo},
    {"SDL_GetGamepadProperties", &sdl.GetGamepadProperties},
    {"SDL_GetBooleanProperty", &sdl.GetBooleanProperty},
    {"SDL_GamepadHasButton", &sdl.GamepadHasButton},
    {"SDL_GetGamepadButton", &sdl.GetGamepadButton},
    {"SDL_GetGamepadAxis", &sdl.GetGamepadAxis},
    {"SDL_RumbleGamepad", &sdl.RumbleGamepad},
};

/// Which of SDL's buttons each of ours is, in the order of the bits.
static const int pad_buttons[] = {0, 1, 2, 3, 11, 12, 13, 14, 9, 10, 7, 8, 6, 4, 15, 16, 17, 18, 19};
static const int pad_touchpad = 20;
static const int pad_share = 14;

enum { PAD_MOST = 8 };

static struct {
    uint32_t id;
    PadGamepad *pad;
    bool is_sony;
} pads[PAD_MOST];

static char pad_error[256];

static const char *pad_libraries[] = {"libSDL3.so.0", "libSDL3.so"};

static void *pad_library(void) {
    for (guint i = 0; i < G_N_ELEMENTS(pad_libraries); i++) {
        void *library = dlopen(pad_libraries[i], RTLD_NOW | RTLD_LOCAL);
        if (library) return library;
    }
    return NULL;
}

TailscodePadSDL tailscode_pad_sdl_start(void) {
    void *library = pad_library();
    if (!library) {
        g_strlcpy(pad_error, dlerror() ?: "", sizeof pad_error);
        return TAILSCODE_PAD_SDL_MISSING;
    }
    for (guint i = 0; i < G_N_ELEMENTS(pad_calls); i++) {
        void *call = dlsym(library, pad_calls[i].name);
        if (!call) {
            g_snprintf(pad_error, sizeof pad_error, "%s", pad_calls[i].name);
            return TAILSCODE_PAD_SDL_MISSING;
        }
        memcpy(pad_calls[i].where, &call, sizeof call);
    }
    sdl.SetHint("SDL_NO_SIGNAL_HANDLERS", "1");
    sdl.SetHint("SDL_JOYSTICK_ALLOW_BACKGROUND_EVENTS", "1");
    sdl.SetHint("SDL_JOYSTICK_HIDAPI_STEAMDECK", "0");
    if (sdl.InitSubSystem(PAD_INIT_GAMEPAD)) return TAILSCODE_PAD_SDL_READY;
    g_strlcpy(pad_error, sdl.GetError() ?: "", sizeof pad_error);
    return TAILSCODE_PAD_SDL_REFUSED;
}

const char *tailscode_pad_sdl_error(void) { return pad_error; }

gboolean tailscode_pad_sdl_poll(void) {
    gboolean changed = FALSE;
    PadEvent event;
    while (sdl.PollEvent(&event)) changed = changed || event.type == PAD_EVENT_ADDED || event.type == PAD_EVENT_REMOVED;
    return changed;
}

static int pad_slot(uint32_t id) {
    for (int i = 0; i < PAD_MOST; i++)
        if (pads[i].pad && pads[i].id == id) return i;
    return -1;
}

static void pad_open(uint32_t id) {
    for (int i = 0; i < PAD_MOST; i++) {
        if (pads[i].pad) continue;
        pads[i].pad = sdl.OpenGamepad(id);
        pads[i].id = id;
        pads[i].is_sony = pads[i].pad && sdl.GetGamepadVendor(pads[i].pad) == PAD_VENDOR_SONY;
        return;
    }
}

static int pad_sdl_button(int slot, guint bit) {
    return bit == (guint)pad_share && pads[slot].is_sony ? pad_touchpad : pad_buttons[bit];
}

static void pad_tell(int slot, TailscodePadDevice *out) {
    PadGamepad *pad = pads[slot].pad;
    memset(out, 0, sizeof *out);
    out->id = (int)pads[slot].id;
    g_strlcpy(out->name, sdl.GetGamepadName(pad) ?: "", sizeof out->name);
    out->vendor = sdl.GetGamepadVendor(pad);
    out->product = sdl.GetGamepadProduct(pad);
    for (guint bit = 0; bit < G_N_ELEMENTS(pad_buttons); bit++)
        if (sdl.GamepadHasButton(pad, pad_sdl_button(slot, bit))) out->has |= 1u << bit;
    out->rumbles = sdl.GetBooleanProperty(sdl.GetGamepadProperties(pad), "SDL.joystick.cap.rumble", false);
    int percent = -1;
    int state = sdl.GetGamepadPowerInfo(pad, &percent);
    gboolean says = state == PAD_POWER_ON_BATTERY || state == PAD_POWER_CHARGING || state == PAD_POWER_CHARGED;
    out->battery = says ? percent : -1;
    out->charging = state == PAD_POWER_CHARGING || state == PAD_POWER_CHARGED;
}

int tailscode_pad_sdl_devices(TailscodePadDevice *out, int most) {
    int count = 0, told = 0;
    uint32_t *there = sdl.GetGamepads(&count);
    for (int i = 0; i < PAD_MOST; i++) {
        if (!pads[i].pad || sdl.GamepadConnected(pads[i].pad)) continue;
        sdl.CloseGamepad(pads[i].pad);
        pads[i].pad = NULL;
    }
    for (int i = 0; there && i < count; i++) {
        if (pad_slot(there[i]) < 0) pad_open(there[i]);
        int slot = pad_slot(there[i]);
        if (slot >= 0 && told < most) pad_tell(slot, &out[told++]);
    }
    if (there) sdl.free(there);
    return told;
}

static double pad_axis(PadGamepad *pad, int axis) {
    double value = sdl.GetGamepadAxis(pad, axis) / 32767.0;
    return CLAMP(value, -1, 1);
}

gboolean tailscode_pad_sdl_read(int id, TailscodePadReading *out) {
    int slot = pad_slot((uint32_t)id);
    if (slot < 0) return FALSE;
    PadGamepad *pad = pads[slot].pad;
    memset(out, 0, sizeof *out);
    for (guint bit = 0; bit < G_N_ELEMENTS(pad_buttons); bit++)
        if (sdl.GetGamepadButton(pad, pad_sdl_button(slot, bit))) out->down |= 1u << bit;
    out->left_x = pad_axis(pad, 0);
    out->left_y = -pad_axis(pad, 1);
    out->right_x = pad_axis(pad, 2);
    out->right_y = -pad_axis(pad, 3);
    out->l2 = MAX(0, pad_axis(pad, 4));
    out->r2 = MAX(0, pad_axis(pad, 5));
    return TRUE;
}

void tailscode_pad_sdl_rumble(int id, double deep, double sharp, guint milliseconds) {
    int slot = pad_slot((uint32_t)id);
    if (slot < 0) return;
    sdl.RumbleGamepad(
        pads[slot].pad, (uint16_t)(CLAMP(deep, 0, 1) * 65535), (uint16_t)(CLAMP(sharp, 0, 1) * 65535), milliseconds);
}
