#include "shelf.h"

#pragma clang diagnostic ignored "-Wc23-extensions"

static const _Alignas(16) uint8_t steppe__tall_jpg[] = {
#embed "steppe/tall.jpg"
};
static const _Alignas(16) uint8_t steppe__wide_jpg[] = {
#embed "steppe/wide.jpg"
};

static const TSCastFile files[] = {
    {"steppe/tall.jpg", steppe__tall_jpg, sizeof steppe__tall_jpg},
    {"steppe/wide.jpg", steppe__wide_jpg, sizeof steppe__wide_jpg},
};

const TSCastShelf ts_cast_steppe = {files, sizeof files / sizeof *files};
