#include "cast_art.h"

#include <string.h>

#include "shelves.h"

const uint8_t *tailscode_cast_art(const char *name, size_t *length) {
  for (size_t s = 0; s < sizeof shelves / sizeof *shelves; s++) {
    for (size_t f = 0; f < shelves[s]->count; f++) {
      const TSCastFile *file = &shelves[s]->files[f];
      if (strcmp(file->name, name) != 0) continue;
      if (length) *length = file->length;
      return file->bytes;
    }
  }
  if (length) *length = 0;
  return NULL;
}

size_t tailscode_cast_art_count(void) {
  size_t count = 0;
  for (size_t s = 0; s < sizeof shelves / sizeof *shelves; s++) count += shelves[s]->count;
  return count;
}

const char *tailscode_cast_art_name(size_t index) {
  for (size_t s = 0; s < sizeof shelves / sizeof *shelves; s++) {
    if (index < shelves[s]->count) return shelves[s]->files[index].name;
    index -= shelves[s]->count;
  }
  return NULL;
}
