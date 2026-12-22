#include "shelf.h"

#pragma clang diagnostic ignored "-Wc23-extensions"

static const _Alignas(16) uint8_t music__ascension_ogg[] = {
#embed "music/ascension.ogg"
};
static const _Alignas(16) uint8_t music__battle_ogg[] = {
#embed "music/battle.ogg"
};
static const _Alignas(16) uint8_t music__camp_ogg[] = {
#embed "music/camp.ogg"
};
static const _Alignas(16) uint8_t music__chrome_ogg[] = {
#embed "music/chrome.ogg"
};
static const _Alignas(16) uint8_t music__clash_ogg[] = {
#embed "music/clash.ogg"
};
static const _Alignas(16) uint8_t music__dread_ogg[] = {
#embed "music/dread.ogg"
};
static const _Alignas(16) uint8_t music__victory_ogg[] = {
#embed "music/victory.ogg"
};

static const TSRaidFile files[] = {
    {"music/ascension.ogg", music__ascension_ogg, sizeof music__ascension_ogg},
    {"music/battle.ogg", music__battle_ogg, sizeof music__battle_ogg},
    {"music/camp.ogg", music__camp_ogg, sizeof music__camp_ogg},
    {"music/chrome.ogg", music__chrome_ogg, sizeof music__chrome_ogg},
    {"music/clash.ogg", music__clash_ogg, sizeof music__clash_ogg},
    {"music/dread.ogg", music__dread_ogg, sizeof music__dread_ogg},
    {"music/victory.ogg", music__victory_ogg, sizeof music__victory_ogg},
};

const TSRaidShelf ts_raid_music = {files, sizeof files / sizeof *files};
