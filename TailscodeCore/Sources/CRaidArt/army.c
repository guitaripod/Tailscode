#include "shelf.h"

#pragma clang diagnostic ignored "-Wc23-extensions"

static const _Alignas(16) uint8_t army__troops_alpha_jpg[] = {
#embed "army/troops.alpha.jpg"
};
static const _Alignas(16) uint8_t army__troops_jpg[] = {
#embed "army/troops.jpg"
};

static const TSRaidFile files[] = {
    {"army/troops.alpha.jpg", army__troops_alpha_jpg, sizeof army__troops_alpha_jpg},
    {"army/troops.jpg", army__troops_jpg, sizeof army__troops_jpg},
};

const TSRaidShelf ts_raid_army = {files, sizeof files / sizeof *files};
