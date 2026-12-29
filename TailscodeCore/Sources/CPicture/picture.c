#include "picture.h"

#include <limits.h>
#include <stdlib.h>
#include <string.h>

#define STBI_ONLY_JPEG
#define STBI_SUPPORT_ZLIB
#define STBI_NO_STDIO
#define STBI_NO_HDR
#define STBI_NO_LINEAR
#ifdef __aarch64__
#define STBI_NEON
#endif
#define STB_IMAGE_STATIC
#define STB_IMAGE_IMPLEMENTATION
#pragma clang diagnostic ignored "-Wunused-function"
#include "upstream/stb_image.h"

uint8_t *tailscode_pixels_read(const uint8_t *bytes, size_t length, int *width, int *height) {
  int channels = 0;
  if (!bytes || length > INT_MAX) return NULL;
  return stbi_load_from_memory(bytes, (int)length, width, height, &channels, 4);
}

int tailscode_pixels_alpha(uint8_t *pixels, int width, int height, const uint8_t *bytes, size_t length) {
  int wide = 0, tall = 0, channels = 0;
  if (!pixels || !bytes || length > INT_MAX) return 0;
  uint8_t *grey = stbi_load_from_memory(bytes, (int)length, &wide, &tall, &channels, 1);
  int fits = grey && wide == width && tall == height;
  if (fits) {
    size_t count = (size_t)width * (size_t)height;
    for (size_t i = 0; i < count; i++) pixels[i * 4 + 3] = grey[i];
  }
  stbi_image_free(grey);
  return fits;
}

uint8_t *tailscode_pixels_halve(uint8_t *pixels, int *width, int *height) {
  if (!pixels || *width < 2 || *height < 2) return pixels;
  size_t stride = (size_t)*width * 4;
  int wide = *width / 2, tall = *height / 2;
  uint8_t *to = pixels;
  for (int y = 0; y < tall; y++) {
    const uint8_t *upper = pixels + (size_t)y * 2 * stride, *lower = upper + stride;
    for (int x = 0; x < wide; x++, upper += 8, lower += 8) {
      for (int c = 0; c < 4; c++) *to++ = (uint8_t)((upper[c] + upper[c + 4] + lower[c] + lower[c + 4] + 2) / 4);
    }
  }
  *width = wide;
  *height = tall;
  uint8_t *less = realloc(pixels, (size_t)wide * (size_t)tall * 4);
  return less ? less : pixels;
}

/// Adds `share` of a row to what has been gathered of the row it is a part of, each of its pixels in the pixels it falls in.
static void gather(float *sums, const uint8_t *row, int width, int wide, float share) {
  float each = (float)wide / (float)width;
  int to = 0;
  for (int x = 0; x < width; x++, row += 4) {
    float end = (float)(x + 1) * each, first = each, second = 0;
    if (end > (float)(to + 1) && to + 1 < wide) {
      second = end - (float)(to + 1);
      first = each - second;
    }
    for (int c = 0; c < 4; c++) sums[to * 4 + c] += (float)row[c] * first * share;
    if (second > 0 || (end >= (float)(to + 1) && to + 1 < wide)) {
      to++;
      for (int c = 0; c < 4; c++) sums[to * 4 + c] += (float)row[c] * second * share;
    }
  }
}

uint8_t *tailscode_pixels_fit(uint8_t *pixels, int *width, int *height, int wide, int tall) {
  if (!pixels || wide < 1 || tall < 1 || wide > *width || tall > *height || (wide == *width && tall == *height)) return pixels;
  float *sums = calloc((size_t)wide * 8, sizeof(float));
  if (!sums) return pixels;
  float *here = sums, *next = sums + (size_t)wide * 4, each = (float)tall / (float)*height;
  size_t stride = (size_t)*width * 4;
  int to = 0;
  for (int y = 0; y < *height; y++) {
    const uint8_t *row = pixels + (size_t)y * stride;
    float end = (float)(y + 1) * each, second = to + 1 < tall && end > (float)(to + 1) ? end - (float)(to + 1) : 0;
    gather(here, row, *width, wide, each - second);
    int isFull = y + 1 == *height || (to + 1 < tall && end >= (float)(to + 1));
    if (second > 0) gather(next, row, *width, wide, second);
    if (!isFull) continue;
    uint8_t *out = pixels + (size_t)to * (size_t)wide * 4;
    for (int x = 0; x < wide * 4; x++) out[x] = (uint8_t)(here[x] + 0.5f > 255 ? 255 : here[x] + 0.5f);
    memset(here, 0, (size_t)wide * 4 * sizeof(float));
    float *swap = here;
    here = next;
    next = swap;
    to++;
  }
  free(sums);
  *width = wide;
  *height = tall;
  uint8_t *less = realloc(pixels, (size_t)wide * (size_t)tall * 4);
  return less ? less : pixels;
}

/// Undoes the transform of one block, at once where all of it is one colour, which half of a cut out picture is.
static void unfold(stbi_uc *out, int stride, short data[64]) {
  uint64_t words[16], rest = 0;
  short level = data[0];
  data[0] = 0;
  memcpy(words, data, sizeof words);
  for (int i = 0; i < 16; i++) rest |= words[i];
  if (!rest) {
    int even = ((level + 4) >> 3) + 128;
    for (int y = 0; y < 8; y++) memset(out + y * stride, even < 0 ? 0 : even > 255 ? 255 : even, 8);
    return;
  }
  data[0] = level;
#if defined(STBI_NEON) || defined(STBI_SSE2)
  stbi__idct_simd(out, stride, data);
#else
  stbi__idct_block(out, stride, data);
#endif
}

/// Opens a JPEG as the planes it is made of, which is all that `planes` has afterwards; 0 when it is not one of `count`
/// planes, `width` by `height`.
static int open_planes(stbi__jpeg *planes, stbi__context *source, const uint8_t *bytes, size_t length, int count, int width, int height) {
  memset(planes, 0, sizeof *planes);
  stbi__start_mem(source, bytes, (int)length);
  planes->s = source;
  stbi__setup_jpeg(planes);
  planes->idct_block_kernel = unfold;
  source->img_n = 0;
  int isOpen = stbi__decode_jpeg_image(planes);
  return isOpen && source->img_n == count && (int)source->img_x == width && (int)source->img_y == height;
}

/// Lays two rows as one, a byte of each in turn.
static void pair(uint8_t *restrict to, const uint8_t *restrict first, const uint8_t *restrict second, int count) {
  for (int x = 0; x < count; x++) {
    to[x * 2] = first[x];
    to[x * 2 + 1] = second[x];
  }
}

static void braid(uint8_t *restrict to, const uint8_t *restrict a, const uint8_t *restrict b, const uint8_t *restrict c, const uint8_t *restrict d, int count) {
  for (int x = 0; x < count; x++) {
    to[x * 4] = a[x];
    to[x * 4 + 1] = b[x];
    to[x * 4 + 2] = c[x];
    to[x * 4 + 3] = d[x];
  }
}

uint8_t *tailscode_pixels_reel(const uint8_t *colour, size_t colour_length, const uint8_t *cover, size_t cover_length, int width, int height) {
  if (!colour || !cover || colour_length > INT_MAX || cover_length > INT_MAX || width < 8 || height < 8 || width % 8 || height % 8) return NULL;
  stbi__jpeg *skin = malloc(sizeof *skin * 2), *grey = skin + 1;
  if (!skin) return NULL;
  stbi__context sources[2];
  size_t count = (size_t)width * (size_t)height;
  int isSkin = open_planes(skin, &sources[0], colour, colour_length, 3, width, height) && skin->img_comp[0].h == 2 && skin->img_comp[0].v == 2 &&
               skin->img_comp[1].h == 1 && skin->img_comp[1].v == 1 && skin->img_comp[2].h == 1 && skin->img_comp[2].v == 1;
  int isGrey = open_planes(grey, &sources[1], cover, cover_length, 1, width, height + height / 2 + height / 4);
  uint8_t *pixels = isSkin && isGrey ? malloc(count * 3 + count / 4) : NULL;
  if (pixels) {
    int half = width / 2, quarter = width / 4, stride = grey->img_comp[0].w2;
    const uint8_t *covers = grey->img_comp[0].data, *faces = covers + (size_t)height * (size_t)stride, *goes = faces + (size_t)height / 2 * (size_t)stride;
    uint8_t *halves = pixels + count * 2, *quarters = halves + count;
    for (int y = 0; y < height; y++) pair(pixels + (size_t)y * (size_t)width * 2, skin->img_comp[0].data + (size_t)y * (size_t)skin->img_comp[0].w2, covers + (size_t)y * (size_t)stride, width);
    for (int y = 0; y < height / 2; y++) {
      const uint8_t *row = faces + (size_t)y * (size_t)stride;
      braid(
          halves + (size_t)y * (size_t)half * 4, row, row + half, skin->img_comp[1].data + (size_t)y * (size_t)skin->img_comp[1].w2,
          skin->img_comp[2].data + (size_t)y * (size_t)skin->img_comp[2].w2, half);
    }
    for (int y = 0; y < height / 4; y++) {
      const uint8_t *row = goes + (size_t)y * (size_t)stride;
      braid(quarters + (size_t)y * (size_t)quarter * 4, row, row + quarter, row, row + quarter, quarter);
    }
  }
  stbi__cleanup_jpeg(skin);
  stbi__cleanup_jpeg(grey);
  free(skin);
  return pixels;
}

void tailscode_pixels_free(uint8_t *pixels) { stbi_image_free(pixels); }

/// Where the deflated bytes begin, past gzip's header and whatever optional fields it carries, or 0 when it is
/// not gzip.
static size_t gzip_body(const uint8_t *bytes, size_t length) {
  if (length < 18 || bytes[0] != 0x1f || bytes[1] != 0x8b || bytes[2] != 8) return 0;
  uint8_t flags = bytes[3];
  size_t at = 10;
  if (flags & 4) at += 2 + (size_t)bytes[10] + ((size_t)bytes[11] << 8);
  for (int field = 8; field <= 16; field *= 2) {
    if (!(flags & field)) continue;
    while (at < length && bytes[at]) at++;
    at++;
  }
  if (flags & 2) at += 2;
  return at + 8 < length ? at : 0;
}

int64_t tailscode_gzip_open(const uint8_t *bytes, size_t length, uint8_t *out, size_t capacity) {
  if (!bytes || !out || length > INT_MAX || capacity > INT_MAX) return -1;
  size_t body = gzip_body(bytes, length);
  if (!body) return -1;
  return stbi_zlib_decode_noheader_buffer((char *)out, (int)capacity, (const char *)bytes + body, (int)(length - body - 8));
}
