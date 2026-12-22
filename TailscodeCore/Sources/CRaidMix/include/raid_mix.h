#ifndef TAILSCODE_RAID_MIX_H
#define TAILSCODE_RAID_MIX_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// The raid's mixer, the half of it that runs on the audio thread: it takes no lock, asks for no
/// memory and waits for nobody. Everything else is Core's `RaidMixer`, which hands it orders
/// through a queue one thread at a time may write.
///
/// Time is counted in frames of 48 kHz from the moment it was woken, and one mapping, kept from
/// what each sink says about when its buffer will be heard, turns frames into the host's clock and
/// back. Between buffers, and with no sink at all, the mapping simply goes on.
typedef struct TSRaidMix TSRaidMix;

enum {
  TS_MIX_RATE = 48000,
  /// How many effects sound at once before the quietest gives way.
  TS_MIX_VOICES = 48,
  /// How many tracks can be playing, arriving or leaving at once.
  TS_MIX_DECKS = 4,
  /// How many frames of a track are held ahead.
  TS_MIX_RING = 1 << 16,
  /// How many frames one step of a clip's hull covers.
  TS_MIX_HULL = 1024,
  /// How long after it is mixed a frame leaves the limiter.
  TS_MIX_DELAY = 63,
};

/// A decoded effect. The mix reads it where it lies, so it stays until `ts_mix_sleep` has
/// returned.
typedef struct {
  const int16_t *pcm;
  /// How loud each `TS_MIX_HULL` frames are, 0 to 255, which is what decides who gives way.
  const uint8_t *hull;
  uint32_t frames;
  /// 1, or 2 interleaved.
  uint32_t channels;
} TSMixClip;

typedef struct {
  TSMixClip clip;
  /// The frame it begins on. One that has gone by begins at once.
  int64_t start;
  uint32_t id;
  float gain;
  /// -1 left, 1 right.
  float pan;
  /// How fast it is read: 2 is an octave up and half as long.
  float pitch;
} TSMixVoice;

/// The mapping between frames and the host's clock, in seconds.
typedef struct {
  /// The next frame to be mixed.
  int64_t next;
  /// A frame and when it is heard.
  int64_t frame;
  double host;
  /// Whether the last buffer was a sink's.
  bool sounding;
} TSMixClock;

typedef struct {
  uint32_t voices;
  /// Effects that gave way to a louder one, or were never begun.
  uint32_t given_up;
  /// Buffers in which a track had nothing decoded to play.
  uint32_t starved;
  /// Times a sink fell so far behind that the score had to skip to stay on its beat.
  uint32_t skipped;
  /// How loud the score and the effects are now, 0 to 1, eased.
  float score;
  float effects;
} TSMixState;

TSRaidMix *ts_mix_new(void);
void ts_mix_free(TSRaidMix *mix);

/// Starts counting at `host`. False when there is no memory for the rings.
bool ts_mix_wake(TSRaidMix *mix, double host);
/// Waits for a buffer being mixed to be done, lets every voice and track go, and answers silence
/// from then on.
void ts_mix_sleep(TSRaidMix *mix);

/// The orders. Each answers false when the queue is full, and is one thread's at a time.
bool ts_mix_play(TSRaidMix *mix, const TSMixVoice *voice);
bool ts_mix_stop(TSRaidMix *mix, uint32_t id, uint32_t fade);
bool ts_mix_duck(TSRaidMix *mix, float decibels, uint32_t attack, uint32_t hold, uint32_t release);
/// 0 leaves the score open, 1 shuts it behind a wall.
bool ts_mix_muffle(TSRaidMix *mix, float amount, uint32_t glide);
bool ts_mix_volumes(TSRaidMix *mix, float score, float effects, uint32_t glide);
/// The track in `deck` begins at frame `origin`, eased in over `fade`.
bool ts_mix_deck_begin(TSRaidMix *mix, int deck, int64_t origin, uint32_t fade);
/// It leaves from frame `at` over `fade` and gives its deck back.
bool ts_mix_deck_end(TSRaidMix *mix, int deck, int64_t at, uint32_t fade);

/// A deck nothing is playing in, or -1. It is the caller's until `ts_mix_deck_end` has run out.
int ts_mix_deck_claim(TSRaidMix *mix);
bool ts_mix_deck_claimed(const TSRaidMix *mix, int deck);
/// The frame of its track the mix has reached, 0 before it begins.
int64_t ts_mix_deck_reached(const TSRaidMix *mix, int deck);
int64_t ts_mix_deck_written(const TSRaidMix *mix, int deck);
/// Moves what will be written next to track frame `frame`, with silence in between.
void ts_mix_deck_skip(TSRaidMix *mix, int deck, int64_t frame);
/// Where the next frames of interleaved stereo go and how many fit there in one piece.
float *ts_mix_deck_space(TSRaidMix *mix, int deck, uint32_t *frames);
void ts_mix_deck_wrote(TSRaidMix *mix, int deck, uint32_t frames);

/// Any thread's.
TSMixClock ts_mix_clock(const TSRaidMix *mix);
TSMixState ts_mix_state(const TSRaidMix *mix);

/// Mixes `frames` frames into two channels, `stride` samples from one frame to the next, whose
/// first is heard at `host`; NaN when the sink cannot say. With nowhere to write it only lets the
/// time pass, which is how the score keeps its beat without a sink. One caller at a time: a second
/// one gets silence rather than a wait.
void ts_mix_render(
    TSRaidMix *mix, float *left, float *right, uint32_t stride, uint32_t frames, double host);

#ifdef __cplusplus
}
#endif

#endif
