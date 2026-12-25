#ifndef TAILSCODE_SCULPT_H
#define TAILSCODE_SCULPT_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Where a corner of a net is laid, in pixels, and what of the page is pinned there, in the page's.
typedef struct {
  float x, y, u, v;
} TailscodeSculptCorner;

/// Lays `count` cells of `page` over the picture `to`, one after another, each four corners given as left and
/// right above, left and right below. Both hold four bytes a pixel, the last of them how much it covers and the
/// others already weighed by that. Cells that share an edge meet without a seam and never cover a pixel twice.
void tailscode_sculpt_lay(uint8_t *to, int width, int height, const uint8_t *page, int wide, int tall, const TailscodeSculptCorner *corners, const uint16_t (*cells)[4], size_t count);

/// Turns everything `pixels` covers toward one colour, given in the picture's own order, by `amount` of 256.
void tailscode_sculpt_light(uint8_t *pixels, size_t count, const uint8_t color[3], int amount);

/// Weighs each pixel's colour by how much it covers, and turns red and blue round.
void tailscode_sculpt_weigh(uint8_t *pixels, size_t count);

#ifdef __cplusplus
}
#endif

#endif
