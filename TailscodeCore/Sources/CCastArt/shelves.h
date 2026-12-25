#include "shelf.h"

extern const TSCastShelf ts_cast_large;
extern const TSCastShelf ts_cast_small;

static const TSCastShelf *const shelves[] = {
    &ts_cast_large,
    &ts_cast_small,
};
