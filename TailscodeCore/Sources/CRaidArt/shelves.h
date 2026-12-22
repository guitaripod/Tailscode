#include "shelf.h"

extern const TSRaidShelf ts_raid_army;
extern const TSRaidShelf ts_raid_boss;
extern const TSRaidShelf ts_raid_effects;
extern const TSRaidShelf ts_raid_music;

static const TSRaidShelf *const shelves[] = {
    &ts_raid_army,
    &ts_raid_boss,
    &ts_raid_effects,
    &ts_raid_music,
};
