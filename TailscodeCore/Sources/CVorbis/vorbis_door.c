#include "vorbis_door.h"

#include <limits.h>

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Weverything"
#define STB_VORBIS_NO_STDIO
#define STB_VORBIS_NO_PUSHDATA_API
#define STB_VORBIS_NO_COMMENTS
#define STB_VORBIS_MAX_CHANNELS 2
#include "stb_names.h"
#include "upstream/stb_vorbis.c"
#pragma clang diagnostic pop

struct TSVorbis {
  stb_vorbis *file;
  stb_vorbis_info info;
};

TSVorbis *ts_vorbis_open(const uint8_t *bytes, size_t length) {
  if (!bytes || length == 0 || length > INT_MAX) return NULL;
  int failure = 0;
  stb_vorbis *file = stb_vorbis_open_memory(bytes, (int)length, &failure, NULL);
  if (!file) return NULL;
  TSVorbis *reader = calloc(1, sizeof *reader);
  if (!reader) {
    stb_vorbis_close(file);
    return NULL;
  }
  reader->file = file;
  reader->info = stb_vorbis_get_info(file);
  return reader;
}

void ts_vorbis_close(TSVorbis *reader) {
  if (!reader) return;
  stb_vorbis_close(reader->file);
  free(reader);
}

int ts_vorbis_channels(const TSVorbis *reader) { return reader->info.channels; }

int ts_vorbis_rate(const TSVorbis *reader) { return (int)reader->info.sample_rate; }

uint32_t ts_vorbis_frames(TSVorbis *reader) { return stb_vorbis_stream_length_in_samples(reader->file); }

bool ts_vorbis_seek(TSVorbis *reader, uint32_t frame) {
  return frame == 0 ? stb_vorbis_seek_start(reader->file) != 0 : stb_vorbis_seek(reader->file, frame) != 0;
}

uint32_t ts_vorbis_read(TSVorbis *reader, float *into, uint32_t channels, uint32_t frames) {
  uint32_t held = 0;
  if (channels == 1 && reader->info.channels == 2) {
    float pair[2 * 256];
    while (held < frames) {
      uint32_t want = frames - held < 256 ? frames - held : 256;
      int got = stb_vorbis_get_samples_float_interleaved(reader->file, 2, pair, (int)(want * 2));
      if (got <= 0) break;
      for (int i = 0; i < got; i++) into[held + (uint32_t)i] = 0.5f * (pair[2 * i] + pair[2 * i + 1]);
      held += (uint32_t)got;
    }
    return held;
  }
  while (held < frames) {
    int got = stb_vorbis_get_samples_float_interleaved(
        reader->file, (int)channels, into + (size_t)held * channels, (int)((frames - held) * channels));
    if (got <= 0) break;
    held += (uint32_t)got;
  }
  if (channels == 2 && reader->info.channels == 1)
    for (uint32_t i = 0; i < held; i++) into[2 * (size_t)i + 1] = into[2 * (size_t)i];
  return held;
}
