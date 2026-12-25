#ifndef TAILSCODE_CAST_SHELF_H
#define TAILSCODE_CAST_SHELF_H

#include <stddef.h>
#include <stdint.h>

typedef struct {
  const char *name;
  const uint8_t *bytes;
  size_t length;
} TSCastFile;

/// One folder of the cast. `scripts/embed-art.py` writes a shelf for every folder beside this
/// file, and the list of them.
typedef struct {
  const TSCastFile *files;
  size_t count;
} TSCastShelf;

#endif
