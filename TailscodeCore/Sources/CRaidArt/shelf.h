#ifndef TAILSCODE_RAID_SHELF_H
#define TAILSCODE_RAID_SHELF_H

#include <stddef.h>
#include <stdint.h>

typedef struct {
  const char *name;
  const uint8_t *bytes;
  size_t length;
} TSRaidFile;

/// One folder of the raid's art. `scripts/embed-art.py` writes a shelf for every folder beside this
/// file, and the list of them.
typedef struct {
  const TSRaidFile *files;
  size_t count;
} TSRaidShelf;

#endif
