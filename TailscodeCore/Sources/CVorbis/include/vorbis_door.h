#ifndef TAILSCODE_VORBIS_DOOR_H
#define TAILSCODE_VORBIS_DOOR_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// One Ogg Vorbis file being read out of memory: the raid's score and its effects, on every
/// platform by the same decoder, so a loop closes on the same sample everywhere. The decoding is
/// stb_vorbis's (public domain, in `upstream/` as it was published); this is the narrow door to it.
///
/// A reader belongs to one thread at a time. The bytes are never copied and must outlive it.
typedef struct TSVorbis TSVorbis;

/// Opens the file in `bytes`, or answers NULL when it is not one this can read.
TSVorbis *ts_vorbis_open(const uint8_t *bytes, size_t length);
void ts_vorbis_close(TSVorbis *reader);

int ts_vorbis_channels(const TSVorbis *reader);
int ts_vorbis_rate(const TSVorbis *reader);
/// How many frames the whole file holds.
uint32_t ts_vorbis_frames(TSVorbis *reader);

/// Moves so that the next frame read is `frame`, exactly, sounding as it does when read from the
/// start.
bool ts_vorbis_seek(TSVorbis *reader, uint32_t frame);

/// Reads up to `frames` frames of `channels` interleaved samples and answers how many there were;
/// 0 at the end. One channel asked of a stereo file is the two of them mixed.
uint32_t ts_vorbis_read(TSVorbis *reader, float *into, uint32_t channels, uint32_t frames);

#ifdef __cplusplus
}
#endif

#endif
