#ifndef TAILSCODE_PICTURE_H
#define TAILSCODE_PICTURE_H

#include <stddef.h>
#include <stdint.h>

#include "sculpt.h"

#ifdef __cplusplus
extern "C" {
#endif

/// The JPEG in `bytes` as red, green, blue and a full alpha for every pixel, its first row at the top,
/// or NULL when it is not one. The same reader on every platform, so a picture is the same picture
/// everywhere. `tailscode_pixels_free` lets go of it.
uint8_t *tailscode_pixels_read(const uint8_t *bytes, size_t length, int *width, int *height);

/// Puts a grey JPEG of the same size into the alpha of `pixels`. False, and nothing changed, when it is
/// of another size or is not one.
int tailscode_pixels_alpha(uint8_t *pixels, int width, int height, const uint8_t *bytes, size_t length);

/// The same picture at half the size, each pixel the middle of four, in the memory it had. What it answers
/// takes the place of `pixels`, which is not to be used again.
uint8_t *tailscode_pixels_halve(uint8_t *pixels, int *width, int *height);

/// One picture of the cub as its texture takes it, `width` pixels across: `height` rows of `colour` with how much each
/// pixel covers, then half as many with the way it faces on the left, across and down, and on the right, in the first
/// quarter of a row, how far it goes to the next picture. `cover` is one grey JPEG of the last three under one another,
/// across beside down. NULL when either is not what it should be. `tailscode_pixels_free` lets go of it.
uint8_t *tailscode_pixels_reel(const uint8_t *colour, size_t colour_length, const uint8_t *cover, size_t cover_length, int width, int height);

void tailscode_pixels_free(uint8_t *pixels);

/// Opens a gzip file of one member into `out`, which holds `capacity` bytes. How many it wrote, or -1 when the
/// bytes are damaged or do not fit. The inflater is the one the pictures are read with.
int64_t tailscode_gzip_open(const uint8_t *bytes, size_t length, uint8_t *out, size_t capacity);

#ifdef __cplusplus
}
#endif

#endif
