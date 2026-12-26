#include "sculpt.h"

#include <math.h>
#include <string.h>

/// One pixel of the page, as four numbers a channel apart that can be added up two at a time.
static inline uint32_t pixel(const uint8_t *page, int wide, int x, int y) {
  uint32_t p;
  memcpy(&p, page + ((size_t)y * (size_t)wide + (size_t)x) * 4, 4);
  return p;
}

/// `a` and `b` mixed by `t` of 256, all four channels at once.
static inline uint32_t mix(uint32_t a, uint32_t b, uint32_t t) {
  uint32_t s = 256 - t;
  uint32_t even = (((a & 0x00ff00ff) * s + (b & 0x00ff00ff) * t) >> 8) & 0x00ff00ff;
  uint32_t odd = (((a >> 8) & 0x00ff00ff) * s + ((b >> 8) & 0x00ff00ff) * t) & 0xff00ff00;
  return even | odd;
}

/// `under` seen through what covers `cover` of 255 of it.
static inline uint32_t through(uint32_t under, uint32_t cover) {
  uint32_t k = 255 - cover;
  uint32_t even = (under & 0x00ff00ff) * k + 0x00800080, odd = ((under >> 8) & 0x00ff00ff) * k + 0x00800080;
  even = ((even + ((even >> 8) & 0x00ff00ff)) >> 8) & 0x00ff00ff;
  odd = (odd + ((odd >> 8) & 0x00ff00ff)) & 0xff00ff00;
  return even | odd;
}

static inline int held(int v, int top) { return v < 0 ? 0 : v > top ? top : v; }

typedef struct {
  uint8_t *to;
  int width, height;
  const uint8_t *page;
  int wide, tall;
  const uint32_t *ramp;
} Bench;

/// Where the edge between two corners crosses the middle of a row, worked out the same whichever way round it is
/// given, so that two triangles that share it agree.
static inline float crossing(const TailscodeSculptCorner *a, const TailscodeSculptCorner *b, float y) {
  if (a->y > b->y || (a->y == b->y && a->x > b->x)) {
    const TailscodeSculptCorner *c = a;
    a = b;
    b = c;
  }
  return a->x + (b->x - a->x) * ((y - a->y) / (b->y - a->y));
}

/// `p` laid over the pixel at `to`.
static inline void over(uint8_t *to, uint32_t p) {
  uint32_t cover = p >> 24;
  if (cover < 255) {
    uint32_t beneath;
    memcpy(&beneath, to, 4);
    p += through(beneath, cover);
  }
  memcpy(to, &p, 4);
}

static void triangle(const Bench *s, const TailscodeSculptCorner *a, const TailscodeSculptCorner *b, const TailscodeSculptCorner *c) {
  float area = (b->x - a->x) * (c->y - a->y) - (b->y - a->y) * (c->x - a->x);
  if (!(fabsf(area) > 1e-6f)) return;
  float ux = ((b->u - a->u) * (c->y - a->y) - (c->u - a->u) * (b->y - a->y)) / area;
  float uy = ((c->u - a->u) * (b->x - a->x) - (b->u - a->u) * (c->x - a->x)) / area;
  float vx = ((b->v - a->v) * (c->y - a->y) - (c->v - a->v) * (b->y - a->y)) / area;
  float vy = ((c->v - a->v) * (b->x - a->x) - (b->v - a->v) * (c->x - a->x)) / area;
  const TailscodeSculptCorner *edges[3][2] = {{a, b}, {b, c}, {c, a}};
  float low = fminf(a->y, fminf(b->y, c->y)), high = fmaxf(a->y, fmaxf(b->y, c->y));
  if (!(low < s->height && high > 0)) return;
  int first = held((int)ceilf(low - 0.5f), s->height), last = held((int)ceilf(high - 0.5f), s->height);
  int right = s->wide - 1, under = s->tall - 1;
  int32_t du = (int32_t)lrintf(ux * 65536), dv = (int32_t)lrintf(vx * 65536);
  float lx = ((b->light - a->light) * (c->y - a->y) - (c->light - a->light) * (b->y - a->y)) / area;
  float ly = ((c->light - a->light) * (b->x - a->x) - (b->light - a->light) * (c->x - a->x)) / area;
  int32_t dl = (int32_t)lrintf(lx * 65536);
  for (int y = first; y < last; y++) {
    float middle = (float)y + 0.5f, from = INFINITY, till = -INFINITY;
    for (int e = 0; e < 3; e++) {
      const TailscodeSculptCorner *p = edges[e][0], *q = edges[e][1];
      if ((p->y <= middle) == (q->y <= middle)) continue;
      float x = crossing(p, q, middle);
      from = fminf(from, x);
      till = fmaxf(till, x);
    }
    if (!(from < till) || till <= 0 || from >= s->width) continue;
    int x0 = held((int)ceilf(from - 0.5f), s->width), x1 = held((int)ceilf(till - 0.5f), s->width);
    if (x0 >= x1) continue;
    float dx = (float)x0 + 0.5f - a->x, dy = middle - a->y;
    int32_t u = (int32_t)lrintf((a->u + ux * dx + uy * dy - 0.5f) * 65536), v = (int32_t)lrintf((a->v + vx * dx + vy * dy - 0.5f) * 65536);
    int32_t l = (int32_t)lrintf((a->light + lx * dx + ly * dy) * 65536);
    uint8_t *to = s->to + ((size_t)y * (size_t)s->width + (size_t)x0) * 4;
    for (int x = x0; x < x1; x++, u += du, v += dv, l += dl, to += 4) {
      int px = u >> 16, py = v >> 16;
      int x2 = held(px + 1, right), y2 = held(py + 1, under);
      px = held(px, right);
      py = held(py, under);
      uint32_t s0 = pixel(s->page, s->wide, px, py), s1 = pixel(s->page, s->wide, x2, py);
      uint32_t s2 = pixel(s->page, s->wide, px, y2), s3 = pixel(s->page, s->wide, x2, y2);
      if (((s0 | s1 | s2 | s3) >> 24) == 0) continue;
      uint32_t t = ((uint32_t)u >> 8) & 0xff;
      uint32_t p = mix(mix(s0, s1, t), mix(s2, s3, t), ((uint32_t)v >> 8) & 0xff);
      if (s->ramp) p = s->ramp[held((int)(((int64_t)(p >> 24) * l + 32768) >> 16), 255)];
      over(to, p);
    }
  }
}

void tailscode_sculpt_lay(uint8_t *to, int width, int height, const uint8_t *page, int wide, int tall, const TailscodeSculptCorner *corners, const uint16_t (*cells)[4], size_t count, const uint32_t *ramp) {
  if (!to || !page || width < 1 || height < 1 || wide < 1 || tall < 1) return;
  Bench bench = {to, width, height, page, wide, tall, ramp};
  for (size_t i = 0; i < count; i++) {
    const TailscodeSculptCorner *a = &corners[cells[i][0]], *b = &corners[cells[i][1]], *c = &corners[cells[i][2]], *d = &corners[cells[i][3]];
    triangle(&bench, a, b, c);
    triangle(&bench, b, d, c);
  }
}

void tailscode_sculpt_light(uint8_t *pixels, size_t count, const uint8_t color[3], int amount) {
  for (size_t i = 0; i < count; i++, pixels += 4) {
    int cover = pixels[3];
    if (!cover) continue;
    for (int c = 0; c < 3; c++) pixels[c] = (uint8_t)((pixels[c] * (256 - amount) + color[c] * cover / 255 * amount) >> 8);
  }
}

void tailscode_sculpt_weigh(uint8_t *pixels, size_t count) {
  for (size_t i = 0; i < count; i++, pixels += 4) {
    int cover = pixels[3], red = pixels[0];
    pixels[0] = (uint8_t)((pixels[2] * cover + 127) / 255);
    pixels[1] = (uint8_t)((pixels[1] * cover + 127) / 255);
    pixels[2] = (uint8_t)((red * cover + 127) / 255);
  }
}
