#include "picture.h"

#include <limits.h>

#define STBI_ONLY_JPEG
#define STBI_NO_STDIO
#define STBI_NO_HDR
#define STBI_NO_LINEAR
#define STB_IMAGE_STATIC
#define STB_IMAGE_IMPLEMENTATION
#pragma clang diagnostic ignored "-Wunused-function"
#include "upstream/stb_image.h"

uint8_t *tailscode_picture_read(const uint8_t *bytes, size_t length, int *width, int *height) {
  int channels = 0;
  if (!bytes || length > INT_MAX) return NULL;
  return stbi_load_from_memory(bytes, (int)length, width, height, &channels, 4);
}

int tailscode_picture_alpha(uint8_t *pixels, int width, int height, const uint8_t *bytes, size_t length) {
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

void tailscode_picture_free(uint8_t *pixels) { stbi_image_free(pixels); }
