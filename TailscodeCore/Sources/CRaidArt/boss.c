#include "shelf.h"

#pragma clang diagnostic ignored "-Wc23-extensions"

static const _Alignas(16) uint8_t boss__conflict_carving_jpg[] = {
#embed "boss/conflict.carving.jpg"
};
static const _Alignas(16) uint8_t boss__conflict_coat_jpg[] = {
#embed "boss/conflict.coat.jpg"
};
static const _Alignas(16) uint8_t boss__conflict_glow_jpg[] = {
#embed "boss/conflict.glow.jpg"
};
static const _Alignas(16) uint8_t boss__conflict_rbm[] = {
#embed "boss/conflict.rbm"
};
static const _Alignas(16) uint8_t boss__conflict_stuff_jpg[] = {
#embed "boss/conflict.stuff.jpg"
};
static const _Alignas(16) uint8_t boss__creep_carving_jpg[] = {
#embed "boss/creep.carving.jpg"
};
static const _Alignas(16) uint8_t boss__creep_coat_jpg[] = {
#embed "boss/creep.coat.jpg"
};
static const _Alignas(16) uint8_t boss__creep_glow_jpg[] = {
#embed "boss/creep.glow.jpg"
};
static const _Alignas(16) uint8_t boss__creep_rbm[] = {
#embed "boss/creep.rbm"
};
static const _Alignas(16) uint8_t boss__creep_stuff_jpg[] = {
#embed "boss/creep.stuff.jpg"
};
static const _Alignas(16) uint8_t boss__daemon_carving_jpg[] = {
#embed "boss/daemon.carving.jpg"
};
static const _Alignas(16) uint8_t boss__daemon_coat_jpg[] = {
#embed "boss/daemon.coat.jpg"
};
static const _Alignas(16) uint8_t boss__daemon_glow_jpg[] = {
#embed "boss/daemon.glow.jpg"
};
static const _Alignas(16) uint8_t boss__daemon_rbm[] = {
#embed "boss/daemon.rbm"
};
static const _Alignas(16) uint8_t boss__daemon_stuff_jpg[] = {
#embed "boss/daemon.stuff.jpg"
};
static const _Alignas(16) uint8_t boss__deadline_carving_jpg[] = {
#embed "boss/deadline.carving.jpg"
};
static const _Alignas(16) uint8_t boss__deadline_coat_jpg[] = {
#embed "boss/deadline.coat.jpg"
};
static const _Alignas(16) uint8_t boss__deadline_glow_jpg[] = {
#embed "boss/deadline.glow.jpg"
};
static const _Alignas(16) uint8_t boss__deadline_rbm[] = {
#embed "boss/deadline.rbm"
};
static const _Alignas(16) uint8_t boss__deadline_stuff_jpg[] = {
#embed "boss/deadline.stuff.jpg"
};
static const _Alignas(16) uint8_t boss__duck_carving_jpg[] = {
#embed "boss/duck.carving.jpg"
};
static const _Alignas(16) uint8_t boss__duck_coat_jpg[] = {
#embed "boss/duck.coat.jpg"
};
static const _Alignas(16) uint8_t boss__duck_glow_jpg[] = {
#embed "boss/duck.glow.jpg"
};
static const _Alignas(16) uint8_t boss__duck_rbm[] = {
#embed "boss/duck.rbm"
};
static const _Alignas(16) uint8_t boss__duck_stuff_jpg[] = {
#embed "boss/duck.stuff.jpg"
};
static const _Alignas(16) uint8_t boss__leak_carving_jpg[] = {
#embed "boss/leak.carving.jpg"
};
static const _Alignas(16) uint8_t boss__leak_coat_jpg[] = {
#embed "boss/leak.coat.jpg"
};
static const _Alignas(16) uint8_t boss__leak_glow_jpg[] = {
#embed "boss/leak.glow.jpg"
};
static const _Alignas(16) uint8_t boss__leak_rbm[] = {
#embed "boss/leak.rbm"
};
static const _Alignas(16) uint8_t boss__leak_stuff_jpg[] = {
#embed "boss/leak.stuff.jpg"
};
static const _Alignas(16) uint8_t boss__legacy_carving_jpg[] = {
#embed "boss/legacy.carving.jpg"
};
static const _Alignas(16) uint8_t boss__legacy_coat_jpg[] = {
#embed "boss/legacy.coat.jpg"
};
static const _Alignas(16) uint8_t boss__legacy_glow_jpg[] = {
#embed "boss/legacy.glow.jpg"
};
static const _Alignas(16) uint8_t boss__legacy_rbm[] = {
#embed "boss/legacy.rbm"
};
static const _Alignas(16) uint8_t boss__legacy_stuff_jpg[] = {
#embed "boss/legacy.stuff.jpg"
};
static const _Alignas(16) uint8_t boss__loop_carving_jpg[] = {
#embed "boss/loop.carving.jpg"
};
static const _Alignas(16) uint8_t boss__loop_coat_jpg[] = {
#embed "boss/loop.coat.jpg"
};
static const _Alignas(16) uint8_t boss__loop_glow_jpg[] = {
#embed "boss/loop.glow.jpg"
};
static const _Alignas(16) uint8_t boss__loop_rbm[] = {
#embed "boss/loop.rbm"
};
static const _Alignas(16) uint8_t boss__loop_stuff_jpg[] = {
#embed "boss/loop.stuff.jpg"
};
static const _Alignas(16) uint8_t boss__null_carving_jpg[] = {
#embed "boss/null.carving.jpg"
};
static const _Alignas(16) uint8_t boss__null_coat_jpg[] = {
#embed "boss/null.coat.jpg"
};
static const _Alignas(16) uint8_t boss__null_glow_jpg[] = {
#embed "boss/null.glow.jpg"
};
static const _Alignas(16) uint8_t boss__null_rbm[] = {
#embed "boss/null.rbm"
};
static const _Alignas(16) uint8_t boss__null_stuff_jpg[] = {
#embed "boss/null.stuff.jpg"
};
static const _Alignas(16) uint8_t boss__panic_carving_jpg[] = {
#embed "boss/panic.carving.jpg"
};
static const _Alignas(16) uint8_t boss__panic_coat_jpg[] = {
#embed "boss/panic.coat.jpg"
};
static const _Alignas(16) uint8_t boss__panic_glow_jpg[] = {
#embed "boss/panic.glow.jpg"
};
static const _Alignas(16) uint8_t boss__panic_rbm[] = {
#embed "boss/panic.rbm"
};
static const _Alignas(16) uint8_t boss__panic_stuff_jpg[] = {
#embed "boss/panic.stuff.jpg"
};
static const _Alignas(16) uint8_t boss__regression_carving_jpg[] = {
#embed "boss/regression.carving.jpg"
};
static const _Alignas(16) uint8_t boss__regression_coat_jpg[] = {
#embed "boss/regression.coat.jpg"
};
static const _Alignas(16) uint8_t boss__regression_glow_jpg[] = {
#embed "boss/regression.glow.jpg"
};
static const _Alignas(16) uint8_t boss__regression_rbm[] = {
#embed "boss/regression.rbm"
};
static const _Alignas(16) uint8_t boss__regression_stuff_jpg[] = {
#embed "boss/regression.stuff.jpg"
};
static const _Alignas(16) uint8_t boss__sudo_carving_jpg[] = {
#embed "boss/sudo.carving.jpg"
};
static const _Alignas(16) uint8_t boss__sudo_coat_jpg[] = {
#embed "boss/sudo.coat.jpg"
};
static const _Alignas(16) uint8_t boss__sudo_glow_jpg[] = {
#embed "boss/sudo.glow.jpg"
};
static const _Alignas(16) uint8_t boss__sudo_rbm[] = {
#embed "boss/sudo.rbm"
};
static const _Alignas(16) uint8_t boss__sudo_stuff_jpg[] = {
#embed "boss/sudo.stuff.jpg"
};
static const _Alignas(16) uint8_t boss__zeroday_carving_jpg[] = {
#embed "boss/zeroday.carving.jpg"
};
static const _Alignas(16) uint8_t boss__zeroday_coat_jpg[] = {
#embed "boss/zeroday.coat.jpg"
};
static const _Alignas(16) uint8_t boss__zeroday_glow_jpg[] = {
#embed "boss/zeroday.glow.jpg"
};
static const _Alignas(16) uint8_t boss__zeroday_rbm[] = {
#embed "boss/zeroday.rbm"
};
static const _Alignas(16) uint8_t boss__zeroday_stuff_jpg[] = {
#embed "boss/zeroday.stuff.jpg"
};

static const TSRaidFile files[] = {
    {"boss/conflict.carving.jpg", boss__conflict_carving_jpg, sizeof boss__conflict_carving_jpg},
    {"boss/conflict.coat.jpg", boss__conflict_coat_jpg, sizeof boss__conflict_coat_jpg},
    {"boss/conflict.glow.jpg", boss__conflict_glow_jpg, sizeof boss__conflict_glow_jpg},
    {"boss/conflict.rbm", boss__conflict_rbm, sizeof boss__conflict_rbm},
    {"boss/conflict.stuff.jpg", boss__conflict_stuff_jpg, sizeof boss__conflict_stuff_jpg},
    {"boss/creep.carving.jpg", boss__creep_carving_jpg, sizeof boss__creep_carving_jpg},
    {"boss/creep.coat.jpg", boss__creep_coat_jpg, sizeof boss__creep_coat_jpg},
    {"boss/creep.glow.jpg", boss__creep_glow_jpg, sizeof boss__creep_glow_jpg},
    {"boss/creep.rbm", boss__creep_rbm, sizeof boss__creep_rbm},
    {"boss/creep.stuff.jpg", boss__creep_stuff_jpg, sizeof boss__creep_stuff_jpg},
    {"boss/daemon.carving.jpg", boss__daemon_carving_jpg, sizeof boss__daemon_carving_jpg},
    {"boss/daemon.coat.jpg", boss__daemon_coat_jpg, sizeof boss__daemon_coat_jpg},
    {"boss/daemon.glow.jpg", boss__daemon_glow_jpg, sizeof boss__daemon_glow_jpg},
    {"boss/daemon.rbm", boss__daemon_rbm, sizeof boss__daemon_rbm},
    {"boss/daemon.stuff.jpg", boss__daemon_stuff_jpg, sizeof boss__daemon_stuff_jpg},
    {"boss/deadline.carving.jpg", boss__deadline_carving_jpg, sizeof boss__deadline_carving_jpg},
    {"boss/deadline.coat.jpg", boss__deadline_coat_jpg, sizeof boss__deadline_coat_jpg},
    {"boss/deadline.glow.jpg", boss__deadline_glow_jpg, sizeof boss__deadline_glow_jpg},
    {"boss/deadline.rbm", boss__deadline_rbm, sizeof boss__deadline_rbm},
    {"boss/deadline.stuff.jpg", boss__deadline_stuff_jpg, sizeof boss__deadline_stuff_jpg},
    {"boss/duck.carving.jpg", boss__duck_carving_jpg, sizeof boss__duck_carving_jpg},
    {"boss/duck.coat.jpg", boss__duck_coat_jpg, sizeof boss__duck_coat_jpg},
    {"boss/duck.glow.jpg", boss__duck_glow_jpg, sizeof boss__duck_glow_jpg},
    {"boss/duck.rbm", boss__duck_rbm, sizeof boss__duck_rbm},
    {"boss/duck.stuff.jpg", boss__duck_stuff_jpg, sizeof boss__duck_stuff_jpg},
    {"boss/leak.carving.jpg", boss__leak_carving_jpg, sizeof boss__leak_carving_jpg},
    {"boss/leak.coat.jpg", boss__leak_coat_jpg, sizeof boss__leak_coat_jpg},
    {"boss/leak.glow.jpg", boss__leak_glow_jpg, sizeof boss__leak_glow_jpg},
    {"boss/leak.rbm", boss__leak_rbm, sizeof boss__leak_rbm},
    {"boss/leak.stuff.jpg", boss__leak_stuff_jpg, sizeof boss__leak_stuff_jpg},
    {"boss/legacy.carving.jpg", boss__legacy_carving_jpg, sizeof boss__legacy_carving_jpg},
    {"boss/legacy.coat.jpg", boss__legacy_coat_jpg, sizeof boss__legacy_coat_jpg},
    {"boss/legacy.glow.jpg", boss__legacy_glow_jpg, sizeof boss__legacy_glow_jpg},
    {"boss/legacy.rbm", boss__legacy_rbm, sizeof boss__legacy_rbm},
    {"boss/legacy.stuff.jpg", boss__legacy_stuff_jpg, sizeof boss__legacy_stuff_jpg},
    {"boss/loop.carving.jpg", boss__loop_carving_jpg, sizeof boss__loop_carving_jpg},
    {"boss/loop.coat.jpg", boss__loop_coat_jpg, sizeof boss__loop_coat_jpg},
    {"boss/loop.glow.jpg", boss__loop_glow_jpg, sizeof boss__loop_glow_jpg},
    {"boss/loop.rbm", boss__loop_rbm, sizeof boss__loop_rbm},
    {"boss/loop.stuff.jpg", boss__loop_stuff_jpg, sizeof boss__loop_stuff_jpg},
    {"boss/null.carving.jpg", boss__null_carving_jpg, sizeof boss__null_carving_jpg},
    {"boss/null.coat.jpg", boss__null_coat_jpg, sizeof boss__null_coat_jpg},
    {"boss/null.glow.jpg", boss__null_glow_jpg, sizeof boss__null_glow_jpg},
    {"boss/null.rbm", boss__null_rbm, sizeof boss__null_rbm},
    {"boss/null.stuff.jpg", boss__null_stuff_jpg, sizeof boss__null_stuff_jpg},
    {"boss/panic.carving.jpg", boss__panic_carving_jpg, sizeof boss__panic_carving_jpg},
    {"boss/panic.coat.jpg", boss__panic_coat_jpg, sizeof boss__panic_coat_jpg},
    {"boss/panic.glow.jpg", boss__panic_glow_jpg, sizeof boss__panic_glow_jpg},
    {"boss/panic.rbm", boss__panic_rbm, sizeof boss__panic_rbm},
    {"boss/panic.stuff.jpg", boss__panic_stuff_jpg, sizeof boss__panic_stuff_jpg},
    {"boss/regression.carving.jpg", boss__regression_carving_jpg, sizeof boss__regression_carving_jpg},
    {"boss/regression.coat.jpg", boss__regression_coat_jpg, sizeof boss__regression_coat_jpg},
    {"boss/regression.glow.jpg", boss__regression_glow_jpg, sizeof boss__regression_glow_jpg},
    {"boss/regression.rbm", boss__regression_rbm, sizeof boss__regression_rbm},
    {"boss/regression.stuff.jpg", boss__regression_stuff_jpg, sizeof boss__regression_stuff_jpg},
    {"boss/sudo.carving.jpg", boss__sudo_carving_jpg, sizeof boss__sudo_carving_jpg},
    {"boss/sudo.coat.jpg", boss__sudo_coat_jpg, sizeof boss__sudo_coat_jpg},
    {"boss/sudo.glow.jpg", boss__sudo_glow_jpg, sizeof boss__sudo_glow_jpg},
    {"boss/sudo.rbm", boss__sudo_rbm, sizeof boss__sudo_rbm},
    {"boss/sudo.stuff.jpg", boss__sudo_stuff_jpg, sizeof boss__sudo_stuff_jpg},
    {"boss/zeroday.carving.jpg", boss__zeroday_carving_jpg, sizeof boss__zeroday_carving_jpg},
    {"boss/zeroday.coat.jpg", boss__zeroday_coat_jpg, sizeof boss__zeroday_coat_jpg},
    {"boss/zeroday.glow.jpg", boss__zeroday_glow_jpg, sizeof boss__zeroday_glow_jpg},
    {"boss/zeroday.rbm", boss__zeroday_rbm, sizeof boss__zeroday_rbm},
    {"boss/zeroday.stuff.jpg", boss__zeroday_stuff_jpg, sizeof boss__zeroday_stuff_jpg},
};

const TSRaidShelf ts_raid_boss = {files, sizeof files / sizeof *files};
