#include "shelf.h"

extern const TSCastShelf ts_cast_large;
extern const TSCastShelf ts_cast_small;
extern const TSCastShelf ts_cast_steppe;
extern const TSCastShelf ts_cast_tiger;

static const TSCastShelf *const shelves[] = {
    &ts_cast_large,
    &ts_cast_small,
    &ts_cast_steppe,
    &ts_cast_tiger,
};
