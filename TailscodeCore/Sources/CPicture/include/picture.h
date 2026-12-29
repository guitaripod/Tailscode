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

/// The same picture at `wide` by `tall`, neither more than it has, each pixel the middle of all that it stands for. What it
/// answers takes the place of `pixels`, which is not to be used again.
uint8_t *tailscode_pixels_fit(uint8_t *pixels, int *width, int *height, int wide, int tall);

/// One picture of the cub as its two sheets take it, out of a colour JPEG with half as many of its colours each way and a
/// grey one under it: `width` by `height` pairs of how bright a pixel is and how much it covers; then half as many each way,
/// four bytes each, of the way the fur faces, across and down, and the two numbers of its colour; then a quarter as many of
/// how far it goes to the next picture, across and down, with two bytes to spare. `cover` holds what covers, what faces and
/// what goes under one another, across beside down. NULL when either is not what it should be.
/// `tailscode_pixels_free` lets go of it.
uint8_t *tailscode_pixels_reel(const uint8_t *colour, size_t colour_length, const uint8_t *cover, size_t cover_length, int width, int height);

void tailscode_pixels_free(uint8_t *pixels);

/// Opens a gzip file of one member into `out`, which holds `capacity` bytes. How many it wrote, or -1 when the
/// bytes are damaged or do not fit. The inflater is the one the pictures are read with.
int64_t tailscode_gzip_open(const uint8_t *bytes, size_t length, uint8_t *out, size_t capacity);

#ifdef __cplusplus
}
#endif

#endif
