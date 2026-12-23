#include "picture.h"

#include <limits.h>
#include <stdlib.h>

#define STBI_ONLY_JPEG
#define STBI_NO_STDIO
#define STBI_NO_HDR
#define STBI_NO_LINEAR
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

void tailscode_pixels_free(uint8_t *pixels) { stbi_image_free(pixels); }
