#include "shelf.h"

#pragma clang diagnostic ignored "-Wc23-extensions"

static const _Alignas(16) uint8_t tiger__down_reel[] = {
#embed "tiger/down.reel"
};
static const _Alignas(16) uint8_t tiger__doze_reel[] = {
#embed "tiger/doze.reel"
};
static const _Alignas(16) uint8_t tiger__gallop_reel[] = {
#embed "tiger/gallop.reel"
};
static const _Alignas(16) uint8_t tiger__hurt_reel[] = {
#embed "tiger/hurt.reel"
};
static const _Alignas(16) uint8_t tiger__leap_reel[] = {
#embed "tiger/leap.reel"
};
static const _Alignas(16) uint8_t tiger__ready_reel[] = {
#embed "tiger/ready.reel"
};
static const _Alignas(16) uint8_t tiger__roar_reel[] = {
#embed "tiger/roar.reel"
};
static const _Alignas(16) uint8_t tiger__small__down_reel[] = {
#embed "tiger/small/down.reel"
};
static const _Alignas(16) uint8_t tiger__small__doze_reel[] = {
#embed "tiger/small/doze.reel"
};
static const _Alignas(16) uint8_t tiger__small__gallop_reel[] = {
#embed "tiger/small/gallop.reel"
};
static const _Alignas(16) uint8_t tiger__small__hurt_reel[] = {
#embed "tiger/small/hurt.reel"
};
static const _Alignas(16) uint8_t tiger__small__leap_reel[] = {
#embed "tiger/small/leap.reel"
};
static const _Alignas(16) uint8_t tiger__small__ready_reel[] = {
#embed "tiger/small/ready.reel"
};
static const _Alignas(16) uint8_t tiger__small__roar_reel[] = {
#embed "tiger/small/roar.reel"
};
static const _Alignas(16) uint8_t tiger__small__stalk_reel[] = {
#embed "tiger/small/stalk.reel"
};
static const _Alignas(16) uint8_t tiger__small__swat_reel[] = {
#embed "tiger/small/swat.reel"
};
static const _Alignas(16) uint8_t tiger__small__turn_reel[] = {
#embed "tiger/small/turn.reel"
};
static const _Alignas(16) uint8_t tiger__small__wake_reel[] = {
#embed "tiger/small/wake.reel"
};
static const _Alignas(16) uint8_t tiger__stalk_reel[] = {
#embed "tiger/stalk.reel"
};
static const _Alignas(16) uint8_t tiger__swat_reel[] = {
#embed "tiger/swat.reel"
};
static const _Alignas(16) uint8_t tiger__turn_reel[] = {
#embed "tiger/turn.reel"
};
static const _Alignas(16) uint8_t tiger__wake_reel[] = {
#embed "tiger/wake.reel"
};

static const TSCastFile files[] = {
    {"tiger/down.reel", tiger__down_reel, sizeof tiger__down_reel},
    {"tiger/doze.reel", tiger__doze_reel, sizeof tiger__doze_reel},
    {"tiger/gallop.reel", tiger__gallop_reel, sizeof tiger__gallop_reel},
    {"tiger/hurt.reel", tiger__hurt_reel, sizeof tiger__hurt_reel},
    {"tiger/leap.reel", tiger__leap_reel, sizeof tiger__leap_reel},
    {"tiger/ready.reel", tiger__ready_reel, sizeof tiger__ready_reel},
    {"tiger/roar.reel", tiger__roar_reel, sizeof tiger__roar_reel},
    {"tiger/small/down.reel", tiger__small__down_reel, sizeof tiger__small__down_reel},
    {"tiger/small/doze.reel", tiger__small__doze_reel, sizeof tiger__small__doze_reel},
    {"tiger/small/gallop.reel", tiger__small__gallop_reel, sizeof tiger__small__gallop_reel},
    {"tiger/small/hurt.reel", tiger__small__hurt_reel, sizeof tiger__small__hurt_reel},
    {"tiger/small/leap.reel", tiger__small__leap_reel, sizeof tiger__small__leap_reel},
    {"tiger/small/ready.reel", tiger__small__ready_reel, sizeof tiger__small__ready_reel},
    {"tiger/small/roar.reel", tiger__small__roar_reel, sizeof tiger__small__roar_reel},
    {"tiger/small/stalk.reel", tiger__small__stalk_reel, sizeof tiger__small__stalk_reel},
    {"tiger/small/swat.reel", tiger__small__swat_reel, sizeof tiger__small__swat_reel},
    {"tiger/small/turn.reel", tiger__small__turn_reel, sizeof tiger__small__turn_reel},
    {"tiger/small/wake.reel", tiger__small__wake_reel, sizeof tiger__small__wake_reel},
    {"tiger/stalk.reel", tiger__stalk_reel, sizeof tiger__stalk_reel},
    {"tiger/swat.reel", tiger__swat_reel, sizeof tiger__swat_reel},
    {"tiger/turn.reel", tiger__turn_reel, sizeof tiger__turn_reel},
    {"tiger/wake.reel", tiger__wake_reel, sizeof tiger__wake_reel},
};

const TSCastShelf ts_cast_tiger = {files, sizeof files / sizeof *files};
