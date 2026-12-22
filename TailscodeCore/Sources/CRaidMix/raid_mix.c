#include "raid_mix.h"

#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#define TS_BLOCK 256u
#define TS_STEP 32u
#define TS_SLOTS (TS_MIX_VOICES + 8)
#define TS_PENDING 256
#define TS_ORDERS 1024u
#define TS_LOOK 64u
#define TS_GIVEN_WAY 240u
#define TS_TOO_LATE 9600
#define TS_CEILING 0.891f
#define TS_OUT_OF_STEP 0.08
#define TS_FIRST_WAIT 0.7
#define TS_WORTH_IT 1024
#define TS_RING_MASK ((int64_t)TS_MIX_RING - 1)
#define TS_ONE ((uint64_t)1 << 32)
#define TS_PI 3.14159265358979323846f

typedef enum {
  TS_ORDER_PLAY,
  TS_ORDER_STOP,
  TS_ORDER_DUCK,
  TS_ORDER_MUFFLE,
  TS_ORDER_VOLUMES,
  TS_ORDER_BEGIN,
  TS_ORDER_END,
} TSOrderKind;

typedef struct {
  TSOrderKind kind;
  int deck;
  uint32_t id;
  uint32_t fade;
  uint32_t hold;
  uint32_t release;
  int64_t at;
  float a;
  float b;
  TSMixVoice voice;
} TSOrder;

typedef struct {
  TSMixClip clip;
  uint64_t at;
  uint64_t step;
  float left;
  float right;
  float gain;
  uint32_t id;
  uint32_t leaving;
  uint32_t leave;
  bool sounding;
} TSSlot;

/// A value on its way to another in a straight line.
typedef struct {
  float now;
  float goal;
  float step;
  uint32_t left;
} TSGlide;

typedef struct {
  float *ring;
  _Atomic int64_t written;
  _Atomic int64_t reached;
  _Atomic bool claimed;
  bool playing;
  int64_t origin;
  uint32_t rise;
  int64_t end;
  uint32_t fall;
} TSDeck;

typedef struct {
  float held_left[TS_LOOK];
  float held_right[TS_LOOK];
  float need[TS_LOOK];
  float eased[TS_LOOK];
  double sum;
  float gain;
  float recover;
  uint32_t at;
  uint32_t calm;
} TSLimiter;

struct TSRaidMix {
  _Atomic bool busy;
  _Atomic bool awake;

  _Atomic uint32_t turn;
  _Atomic int64_t clock_next;
  _Atomic int64_t clock_frame;
  _Atomic double clock_host;
  _Atomic bool clock_sounding;

  _Atomic uint32_t said_voices;
  _Atomic uint32_t said_given_up;
  _Atomic uint32_t said_starved;
  _Atomic uint32_t said_skipped;
  _Atomic float said_score;
  _Atomic float said_effects;

  TSOrder orders[TS_ORDERS];
  _Atomic uint32_t order_head;
  _Atomic uint32_t order_tail;

  int64_t next;
  int64_t anchor;
  double anchor_host;
  uint32_t settled;
  bool sounding;

  TSSlot slots[TS_SLOTS];
  TSMixVoice pending[TS_PENDING];
  uint32_t pending_count;
  TSDeck decks[TS_MIX_DECKS];

  TSGlide score_volume;
  TSGlide effects_volume;
  TSGlide muffle;
  float low[2][2];
  float duck;
  float duck_goal;
  float duck_fall;
  float duck_rise;
  uint32_t duck_hold;
  float duck_gain;
  float loud_score;
  float loud_effects;

  TSLimiter limiter;
  float score_left[TS_BLOCK];
  float score_right[TS_BLOCK];
  float effects_left[TS_BLOCK];
  float effects_right[TS_BLOCK];
};

static float clampf(float value, float low, float high) {
  return value < low ? low : value > high ? high : value;
}

static uint32_t least(uint32_t a, uint32_t b) { return a < b ? a : b; }

static void glide_to(TSGlide *glide, float goal, uint32_t frames) {
  glide->goal = goal;
  glide->left = frames;
  if (frames == 0) {
    glide->now = goal;
    glide->step = 0;
  } else {
    glide->step = (goal - glide->now) / (float)frames;
  }
}

static float glide_by(TSGlide *glide, uint32_t frames) {
  if (glide->left <= frames) {
    glide->now = glide->goal;
    glide->left = 0;
  } else {
    glide->now += glide->step * (float)frames;
    glide->left -= frames;
  }
  return glide->now;
}

TSRaidMix *ts_mix_new(void) { return calloc(1, sizeof(TSRaidMix)); }

void ts_mix_free(TSRaidMix *mix) {
  if (!mix) return;
  ts_mix_sleep(mix);
  free(mix);
}

/// Keeps the render out, waiting for one that is under way. Never the audio thread's.
static void shut(TSRaidMix *mix) {
  while (atomic_exchange_explicit(&mix->busy, true, memory_order_acquire)) {
    struct timespec pause = {0, 200000};
    nanosleep(&pause, NULL);
  }
}

static void open_again(TSRaidMix *mix) { atomic_store_explicit(&mix->busy, false, memory_order_release); }

static void publish(TSRaidMix *mix) {
  uint32_t turn = atomic_load_explicit(&mix->turn, memory_order_relaxed);
  atomic_store_explicit(&mix->turn, turn + 1, memory_order_relaxed);
  atomic_thread_fence(memory_order_release);
  atomic_store_explicit(&mix->clock_next, mix->next, memory_order_relaxed);
  atomic_store_explicit(&mix->clock_frame, mix->anchor, memory_order_relaxed);
  atomic_store_explicit(&mix->clock_host, mix->anchor_host, memory_order_relaxed);
  atomic_store_explicit(&mix->clock_sounding, mix->sounding, memory_order_relaxed);
  atomic_store_explicit(&mix->turn, turn + 2, memory_order_release);
}

TSMixClock ts_mix_clock(const TSRaidMix *mix) {
  TSMixClock clock;
  uint32_t before, after;
  do {
    before = atomic_load_explicit(&mix->turn, memory_order_acquire);
    clock.next = atomic_load_explicit(&mix->clock_next, memory_order_relaxed);
    clock.frame = atomic_load_explicit(&mix->clock_frame, memory_order_relaxed);
    clock.host = atomic_load_explicit(&mix->clock_host, memory_order_relaxed);
    clock.sounding = atomic_load_explicit(&mix->clock_sounding, memory_order_relaxed);
    atomic_thread_fence(memory_order_acquire);
    after = atomic_load_explicit(&mix->turn, memory_order_relaxed);
  } while (before != after || (before & 1));
  return clock;
}

TSMixState ts_mix_state(const TSRaidMix *mix) {
  TSMixState state;
  state.voices = atomic_load_explicit(&mix->said_voices, memory_order_relaxed);
  state.given_up = atomic_load_explicit(&mix->said_given_up, memory_order_relaxed);
  state.starved = atomic_load_explicit(&mix->said_starved, memory_order_relaxed);
  state.skipped = atomic_load_explicit(&mix->said_skipped, memory_order_relaxed);
  state.score = atomic_load_explicit(&mix->said_score, memory_order_relaxed);
  state.effects = atomic_load_explicit(&mix->said_effects, memory_order_relaxed);
  return state;
}

static void forget(TSRaidMix *mix) {
  memset(mix->slots, 0, sizeof mix->slots);
  mix->pending_count = 0;
  atomic_store_explicit(
      &mix->order_tail, atomic_load_explicit(&mix->order_head, memory_order_acquire), memory_order_release);
  for (int d = 0; d < TS_MIX_DECKS; d++) {
    TSDeck *deck = &mix->decks[d];
    deck->playing = false;
    atomic_store_explicit(&deck->written, 0, memory_order_relaxed);
    atomic_store_explicit(&deck->reached, 0, memory_order_relaxed);
    atomic_store_explicit(&deck->claimed, false, memory_order_release);
  }
  memset(&mix->limiter, 0, sizeof mix->limiter);
  for (uint32_t i = 0; i < TS_LOOK; i++) mix->limiter.need[i] = mix->limiter.eased[i] = 1;
  mix->limiter.sum = TS_LOOK;
  mix->limiter.gain = 1;
  mix->limiter.calm = 2 * TS_LOOK;
  mix->limiter.recover = 1 - expf(-1.0f / (0.12f * TS_MIX_RATE));
  memset(mix->low, 0, sizeof mix->low);
  mix->duck = mix->duck_goal = 0;
  mix->duck_hold = 0;
  mix->duck_gain = 1;
  mix->loud_score = mix->loud_effects = 0;
  glide_to(&mix->muffle, 0, 0);
}

bool ts_mix_wake(TSRaidMix *mix, double host) {
  shut(mix);
  bool whole = true;
  for (int d = 0; d < TS_MIX_DECKS; d++) {
    if (!mix->decks[d].ring) mix->decks[d].ring = calloc(TS_MIX_RING, 2 * sizeof(float));
    whole = whole && mix->decks[d].ring;
  }
  forget(mix);
  mix->next = 0;
  mix->anchor = 0;
  mix->anchor_host = host;
  mix->settled = 0;
  mix->sounding = false;
  publish(mix);
  atomic_store_explicit(&mix->said_given_up, 0, memory_order_relaxed);
  atomic_store_explicit(&mix->said_starved, 0, memory_order_relaxed);
  atomic_store_explicit(&mix->said_skipped, 0, memory_order_relaxed);
  atomic_store_explicit(&mix->awake, whole, memory_order_release);
  open_again(mix);
  return whole;
}

void ts_mix_sleep(TSRaidMix *mix) {
  shut(mix);
  atomic_store_explicit(&mix->awake, false, memory_order_release);
  forget(mix);
  mix->sounding = false;
  publish(mix);
  for (int d = 0; d < TS_MIX_DECKS; d++) {
    free(mix->decks[d].ring);
    mix->decks[d].ring = NULL;
  }
  open_again(mix);
}

static bool order(TSRaidMix *mix, const TSOrder *made) {
  uint32_t head = atomic_load_explicit(&mix->order_head, memory_order_relaxed);
  uint32_t tail = atomic_load_explicit(&mix->order_tail, memory_order_acquire);
  if (head - tail >= TS_ORDERS) return false;
  mix->orders[head % TS_ORDERS] = *made;
  atomic_store_explicit(&mix->order_head, head + 1, memory_order_release);
  return true;
}

bool ts_mix_play(TSRaidMix *mix, const TSMixVoice *voice) {
  if (!voice->clip.pcm || voice->clip.frames == 0) return false;
  TSOrder made = {.kind = TS_ORDER_PLAY, .voice = *voice};
  return order(mix, &made);
}

bool ts_mix_stop(TSRaidMix *mix, uint32_t id, uint32_t fade) {
  TSOrder made = {.kind = TS_ORDER_STOP, .id = id, .fade = fade};
  return order(mix, &made);
}

bool ts_mix_duck(TSRaidMix *mix, float decibels, uint32_t attack, uint32_t hold, uint32_t release) {
  TSOrder made = {.kind = TS_ORDER_DUCK, .a = decibels, .fade = attack, .hold = hold, .release = release};
  return order(mix, &made);
}

bool ts_mix_muffle(TSRaidMix *mix, float amount, uint32_t glide) {
  TSOrder made = {.kind = TS_ORDER_MUFFLE, .a = clampf(amount, 0, 1), .fade = glide};
  return order(mix, &made);
}

bool ts_mix_volumes(TSRaidMix *mix, float score, float effects, uint32_t glide) {
  TSOrder made = {.kind = TS_ORDER_VOLUMES, .a = score, .b = effects, .fade = glide};
  return order(mix, &made);
}

bool ts_mix_deck_begin(TSRaidMix *mix, int deck, int64_t origin, uint32_t fade) {
  TSOrder made = {.kind = TS_ORDER_BEGIN, .deck = deck, .at = origin, .fade = fade};
  return order(mix, &made);
}

bool ts_mix_deck_end(TSRaidMix *mix, int deck, int64_t at, uint32_t fade) {
  TSOrder made = {.kind = TS_ORDER_END, .deck = deck, .at = at, .fade = fade};
  return order(mix, &made);
}

int ts_mix_deck_claim(TSRaidMix *mix) {
  for (int d = 0; d < TS_MIX_DECKS; d++) {
    TSDeck *deck = &mix->decks[d];
    if (!deck->ring || atomic_load_explicit(&deck->claimed, memory_order_acquire)) continue;
    atomic_store_explicit(&deck->written, 0, memory_order_relaxed);
    atomic_store_explicit(&deck->reached, 0, memory_order_relaxed);
    atomic_store_explicit(&deck->claimed, true, memory_order_release);
    return d;
  }
  return -1;
}

bool ts_mix_deck_claimed(const TSRaidMix *mix, int deck) {
  return atomic_load_explicit(&mix->decks[deck].claimed, memory_order_acquire);
}

int64_t ts_mix_deck_reached(const TSRaidMix *mix, int deck) {
  return atomic_load_explicit(&mix->decks[deck].reached, memory_order_acquire);
}

int64_t ts_mix_deck_written(const TSRaidMix *mix, int deck) {
  return atomic_load_explicit(&mix->decks[deck].written, memory_order_relaxed);
}

void ts_mix_deck_skip(TSRaidMix *mix, int deck, int64_t frame) {
  TSDeck *held = &mix->decks[deck];
  int64_t written = atomic_load_explicit(&held->written, memory_order_relaxed);
  if (frame <= written) return;
  int64_t gap = frame - written;
  if (gap > TS_MIX_RING) gap = TS_MIX_RING;
  for (int64_t i = 0; i < gap; i++) {
    int64_t at = ((frame - 1 - i) & TS_RING_MASK) * 2;
    held->ring[at] = held->ring[at + 1] = 0;
  }
  atomic_store_explicit(&held->written, frame, memory_order_release);
}

float *ts_mix_deck_space(TSRaidMix *mix, int deck, uint32_t *frames) {
  TSDeck *held = &mix->decks[deck];
  int64_t written = atomic_load_explicit(&held->written, memory_order_relaxed);
  int64_t reached = atomic_load_explicit(&held->reached, memory_order_acquire);
  int64_t room = TS_MIX_RING - TS_BLOCK - (written - reached);
  if (room < TS_WORTH_IT) room = 0;
  int64_t place = written & TS_RING_MASK;
  if (room > TS_MIX_RING - place) room = TS_MIX_RING - place;
  *frames = room > 0 ? (uint32_t)room : 0;
  return held->ring + place * 2;
}

void ts_mix_deck_wrote(TSRaidMix *mix, int deck, uint32_t frames) {
  TSDeck *held = &mix->decks[deck];
  int64_t written = atomic_load_explicit(&held->written, memory_order_relaxed);
  atomic_store_explicit(&held->written, written + frames, memory_order_release);
}

/// How loud the slot is at the moment it has reached.
static float loudness(const TSSlot *slot) {
  uint32_t step = (uint32_t)(slot->at >> 32) / TS_MIX_HULL;
  return slot->gain * (float)slot->clip.hull[step] / 255.0f;
}

static float loudness_ahead(const TSMixVoice *voice) {
  uint32_t steps = (voice->clip.frames + TS_MIX_HULL - 1) / TS_MIX_HULL;
  uint8_t most = 0;
  for (uint32_t i = 0; i < least(steps, 8); i++) most = voice->clip.hull[i] > most ? voice->clip.hull[i] : most;
  return voice->gain * (float)most / 255.0f;
}

static void leave(TSSlot *slot, uint32_t fade) {
  if (fade == 0) {
    slot->sounding = false;
    return;
  }
  if (slot->leave && slot->leaving <= fade) return;
  slot->leave = fade;
  slot->leaving = fade;
}

/// A slot for a voice: a free one, or the quietest's when all are taken and it is quieter than the
/// one that asks. The one that gives way fades in a slot kept for it.
static TSSlot *seat(TSRaidMix *mix, const TSMixVoice *voice) {
  TSSlot *spare = NULL, *quietest = NULL, *leaving = NULL;
  uint32_t staying = 0;
  float quiet = INFINITY;
  for (uint32_t i = 0; i < TS_SLOTS; i++) {
    TSSlot *slot = &mix->slots[i];
    if (!slot->sounding) {
      if (!spare) spare = slot;
    } else if (slot->leave) {
      if (!leaving || slot->leaving < leaving->leaving) leaving = slot;
    } else {
      staying++;
      float loud = loudness(slot);
      if (loud < quiet) {
        quiet = loud;
        quietest = slot;
      }
    }
  }
  if (staying >= TS_MIX_VOICES) {
    atomic_fetch_add_explicit(&mix->said_given_up, 1, memory_order_relaxed);
    if (!quietest || loudness_ahead(voice) <= quiet) return NULL;
    leave(quietest, TS_GIVEN_WAY);
  }
  return spare ? spare : leaving;
}

static void sound_voice(TSSlot *slot, float *left, float *right, uint32_t frames);

static void begin(TSRaidMix *mix, const TSMixVoice *voice, uint32_t offset, uint32_t frames) {
  TSSlot *slot = seat(mix, voice);
  if (!slot) return;
  float pan = clampf(voice->pan, -1, 1);
  memset(slot, 0, sizeof *slot);
  slot->clip = voice->clip;
  slot->step = (uint64_t)((double)clampf(voice->pitch, 0.25f, 4) * (double)TS_ONE);
  if (voice->clip.channels == 1) {
    slot->left = voice->gain * cosf((pan + 1) * TS_PI / 4) * 1.41421356f;
    slot->right = voice->gain * sinf((pan + 1) * TS_PI / 4) * 1.41421356f;
  } else {
    slot->left = voice->gain * (pan > 0 ? 1 - pan : 1);
    slot->right = voice->gain * (pan < 0 ? 1 + pan : 1);
  }
  slot->gain = voice->gain;
  slot->id = voice->id;
  slot->sounding = true;
  sound_voice(slot, mix->effects_left + offset, mix->effects_right + offset, frames - offset);
}

static float sample_at(const TSMixClip *clip, int64_t frame, uint32_t channel) {
  if (frame < 0 || frame >= (int64_t)clip->frames) return 0;
  return (float)clip->pcm[(size_t)frame * clip->channels + channel];
}

/// The clip between its samples, along the curve through the four nearest.
static float between(const TSMixClip *clip, int64_t frame, float share, uint32_t channel) {
  float a = sample_at(clip, frame - 1, channel), b = sample_at(clip, frame, channel);
  float c = sample_at(clip, frame + 1, channel), d = sample_at(clip, frame + 2, channel);
  float slope = 0.5f * (c - a), curve = a - 2.5f * b + 2 * c - 0.5f * d, turn = 0.5f * (d - a) + 1.5f * (b - c);
  return ((turn * share + curve) * share + slope) * share + b;
}

static void sound_voice(TSSlot *slot, float *restrict left, float *restrict right, uint32_t frames) {
  const TSMixClip *clip = &slot->clip;
  const float scale = 1.0f / 32768.0f;
  if (slot->step == TS_ONE && !slot->leave) {
    uint32_t at = (uint32_t)(slot->at >> 32);
    uint32_t count = least(frames, clip->frames - at);
    float gain_left = slot->left * scale, gain_right = slot->right * scale;
    if (clip->channels == 1) {
      const int16_t *restrict pcm = clip->pcm + at;
      for (uint32_t i = 0; i < count; i++) {
        left[i] += (float)pcm[i] * gain_left;
        right[i] += (float)pcm[i] * gain_right;
      }
    } else {
      const int16_t *restrict pcm = clip->pcm + 2 * (size_t)at;
      for (uint32_t i = 0; i < count; i++) {
        left[i] += (float)pcm[2 * i] * gain_left;
        right[i] += (float)pcm[2 * i + 1] * gain_right;
      }
    }
    slot->at += (uint64_t)count << 32;
  } else {
    uint32_t second = clip->channels - 1;
    for (uint32_t i = 0; i < frames; i++) {
      int64_t frame = (int64_t)(slot->at >> 32);
      if (frame >= (int64_t)clip->frames) break;
      float share = (float)(uint32_t)slot->at * (1.0f / 4294967296.0f);
      float ease = scale;
      if (slot->leave) {
        if (slot->leaving == 0) break;
        ease *= (float)slot->leaving / (float)slot->leave;
        slot->leaving--;
      }
      float l = between(clip, frame, share, 0);
      float r = second ? between(clip, frame, share, 1) : l;
      left[i] += l * slot->left * ease;
      right[i] += r * slot->right * ease;
      slot->at += slot->step;
    }
  }
  if ((slot->at >> 32) >= clip->frames || (slot->leave && slot->leaving == 0)) slot->sounding = false;
}

static void wait_for(TSRaidMix *mix, const TSMixVoice *voice) {
  if (mix->pending_count >= TS_PENDING) {
    atomic_fetch_add_explicit(&mix->said_given_up, 1, memory_order_relaxed);
    return;
  }
  mix->pending[mix->pending_count++] = *voice;
}

static void obey(TSRaidMix *mix, const TSOrder *given) {
  TSDeck *deck = &mix->decks[given->deck];
  switch (given->kind) {
    case TS_ORDER_PLAY:
      wait_for(mix, &given->voice);
      break;
    case TS_ORDER_STOP:
      for (uint32_t i = 0; i < TS_SLOTS; i++) {
        if (mix->slots[i].sounding && mix->slots[i].id == given->id) leave(&mix->slots[i], given->fade);
      }
      for (uint32_t i = 0; i < mix->pending_count;) {
        if (mix->pending[i].id == given->id) {
          mix->pending[i] = mix->pending[--mix->pending_count];
        } else {
          i++;
        }
      }
      break;
    case TS_ORDER_DUCK: {
      float goal = -fabsf(given->a);
      if (mix->duck_hold == 0 || goal < mix->duck_goal) mix->duck_goal = goal;
      if (given->fade + given->hold > mix->duck_hold) mix->duck_hold = given->fade + given->hold;
      mix->duck_fall = fabsf(mix->duck_goal) / (float)(given->fade > TS_STEP ? given->fade : TS_STEP);
      mix->duck_rise = fabsf(mix->duck_goal) / (float)(given->release > TS_STEP ? given->release : TS_STEP);
      break;
    }
    case TS_ORDER_MUFFLE:
      glide_to(&mix->muffle, given->a, given->fade);
      break;
    case TS_ORDER_VOLUMES:
      glide_to(&mix->score_volume, given->a, given->fade);
      glide_to(&mix->effects_volume, given->b, given->fade);
      break;
    case TS_ORDER_BEGIN:
      deck->origin = given->at;
      deck->rise = given->fade;
      deck->end = INT64_MAX;
      deck->fall = 0;
      deck->playing = true;
      break;
    case TS_ORDER_END:
      deck->end = given->at > mix->next ? given->at : mix->next;
      deck->fall = given->fade;
      break;
  }
}

static void obey_all(TSRaidMix *mix) {
  uint32_t tail = atomic_load_explicit(&mix->order_tail, memory_order_relaxed);
  uint32_t head = atomic_load_explicit(&mix->order_head, memory_order_acquire);
  for (; tail != head; tail++) obey(mix, &mix->orders[tail % TS_ORDERS]);
  atomic_store_explicit(&mix->order_tail, tail, memory_order_release);
}

/// How much of itself a deck gives at a frame of the mix: its rise, and its fall from where it was
/// told to leave.
static float presence(const TSDeck *deck, int64_t frame) {
  float share = 1;
  int64_t since = frame - deck->origin;
  if (deck->rise && since < deck->rise) share = sinf(0.5f * TS_PI * (float)since / (float)deck->rise);
  if (frame >= deck->end) {
    int64_t gone = frame - deck->end;
    if (gone >= deck->fall) return 0;
    share *= cosf(0.5f * TS_PI * (float)gone / (float)deck->fall);
  }
  return share;
}

/// Adds a deck's frames to the score, or only counts them when nobody listens.
static void sound_deck(TSRaidMix *mix, TSDeck *deck, uint32_t frames, bool heard) {
  int64_t at = mix->next - deck->origin;
  if (at + (int64_t)frames <= 0 && mix->next < deck->end) return;
  uint32_t first = at < 0 ? (uint32_t)(-at < (int64_t)frames ? -at : (int64_t)frames) : 0;
  if (heard) {
    int64_t written = atomic_load_explicit(&deck->written, memory_order_acquire);
    int64_t have = written - (at + first);
    uint32_t last = first;
    if (have > 0) last = have < (int64_t)(frames - first) ? first + (uint32_t)have : frames;
    if (last < frames && mix->next < deck->end) atomic_fetch_add_explicit(&mix->said_starved, 1, memory_order_relaxed);
    float from = presence(deck, mix->next + first);
    for (uint32_t i = first; i < last;) {
      uint32_t count = least(last - i, TS_STEP);
      float to = presence(deck, mix->next + i + count);
      float slope = (to - from) / (float)count;
      for (uint32_t k = 0; k < count; k++) {
        const float *pair = deck->ring + (((at + i + k) & TS_RING_MASK) * 2);
        float share = from + slope * (float)k;
        mix->score_left[i + k] += pair[0] * share;
        mix->score_right[i + k] += pair[1] * share;
      }
      from = to;
      i += count;
    }
  }
  int64_t reached = at + frames;
  if (reached > 0) atomic_store_explicit(&deck->reached, reached, memory_order_release);
  if (mix->next + (int64_t)frames >= deck->end + (int64_t)deck->fall) {
    deck->playing = false;
    atomic_store_explicit(&deck->claimed, false, memory_order_release);
  }
}

/// The score's own bus: the wall it can be behind, how far it steps back for a blow, and how loud
/// the person wants it. Each is taken a step of samples at a time and drawn straight in between.
static void shape_score(TSRaidMix *mix, uint32_t frames) {
  for (uint32_t i = 0; i < frames; i += TS_STEP) {
    uint32_t count = least(frames - i, TS_STEP);
    float *left = mix->score_left + i, *right = mix->score_right + i;
    float amount = glide_by(&mix->muffle, count);
    if (amount > 0.0001f) {
      float cutoff = 19000.0f * powf(0.021f, amount);
      float g = tanf(TS_PI * cutoff / TS_MIX_RATE), k = 1.25f;
      float a1 = 1 / (1 + g * (g + k)), a2 = g * a1, a3 = g * a2;
      float wet = clampf(amount * 8, 0, 1), drop = 1 - 0.2f * amount;
      float *both[2] = {left, right};
      for (int c = 0; c < 2; c++) {
        float s1 = mix->low[c][0], s2 = mix->low[c][1];
        for (uint32_t n = 0; n < count; n++) {
          float in = both[c][n], v3 = in - s2, v1 = a1 * s1 + a2 * v3, v2 = s2 + a2 * s1 + a3 * v3;
          s1 = 2 * v1 - s1;
          s2 = 2 * v2 - s2;
          both[c][n] = (in + (v2 - in) * wet) * drop;
        }
        mix->low[c][0] = s1;
        mix->low[c][1] = s2;
      }
    } else {
      mix->low[0][0] = mix->low[0][1] = mix->low[1][0] = mix->low[1][1] = 0;
    }
    if (mix->duck_hold > 0) {
      mix->duck = fmaxf(mix->duck_goal, mix->duck - mix->duck_fall * (float)count);
      mix->duck_hold = mix->duck_hold > count ? mix->duck_hold - count : 0;
    } else if (mix->duck < 0) {
      mix->duck = fminf(0, mix->duck + mix->duck_rise * (float)count);
    }
    float goal = powf(10, mix->duck / 20) * glide_by(&mix->score_volume, count);
    float gain = mix->duck_gain, slope = (goal - gain) / (float)count;
    for (uint32_t n = 0; n < count; n++) {
      gain += slope;
      left[n] *= gain;
      right[n] *= gain;
    }
    mix->duck_gain = goal;
  }
}

static float peak_of(const float *a, const float *b, uint32_t frames) {
  float most = 0;
  for (uint32_t i = 0; i < frames; i++) {
    float l = fabsf(a[i]), r = fabsf(b[i]);
    most = l > most ? l : most;
    most = r > most ? r : most;
  }
  return most;
}

/// Lets nothing over the ceiling: every sample waits as long as the window, so the gain is already
/// down when a peak comes out, and comes back over an eighth of a second.
static void limit(TSRaidMix *mix, float *left, float *right, uint32_t frames) {
  TSLimiter *limiter = &mix->limiter;
  bool easy = limiter->calm >= 2 * TS_LOOK && limiter->gain > 0.9999f && peak_of(left, right, frames) <= TS_CEILING;
  uint32_t at = limiter->at;
  if (easy) {
    for (uint32_t i = 0; i < frames; i++) {
      uint32_t oldest = (at + 1) % TS_LOOK;
      limiter->held_left[at] = left[i];
      limiter->held_right[at] = right[i];
      left[i] = limiter->held_left[oldest];
      right[i] = limiter->held_right[oldest];
      at = oldest;
    }
    limiter->at = at;
    limiter->gain = 1;
    for (uint32_t i = 0; i < TS_LOOK; i++) limiter->need[i] = limiter->eased[i] = 1;
    limiter->sum = TS_LOOK;
    return;
  }
  for (uint32_t i = 0; i < frames; i++) {
    uint32_t oldest = (at + 1) % TS_LOOK;
    float loud = fmaxf(fabsf(left[i]), fabsf(right[i]));
    float need = loud > TS_CEILING ? TS_CEILING / loud : 1;
    limiter->calm = need < 1 ? 0 : least(limiter->calm + 1, 2 * TS_LOOK);
    limiter->need[at] = need;
    float low = 1;
    for (uint32_t k = 0; k < TS_LOOK; k++) low = limiter->need[k] < low ? limiter->need[k] : low;
    limiter->gain = low < limiter->gain ? low : limiter->gain + (low - limiter->gain) * limiter->recover;
    limiter->sum += (double)limiter->gain - (double)limiter->eased[at];
    limiter->eased[at] = limiter->gain;
    limiter->held_left[at] = left[i];
    limiter->held_right[at] = right[i];
    float gain = (float)(limiter->sum / TS_LOOK);
    left[i] = clampf(limiter->held_left[oldest] * gain, -TS_CEILING, TS_CEILING);
    right[i] = clampf(limiter->held_right[oldest] * gain, -TS_CEILING, TS_CEILING);
    at = oldest;
  }
  limiter->at = at;
}

static float ease_level(float held, const float *left, const float *right, uint32_t frames) {
  float sum = 0;
  for (uint32_t i = 0; i < frames; i++) sum += left[i] * left[i] + right[i] * right[i];
  float level = sqrtf(sum / (2 * (float)frames));
  float pull = level > held ? 0.5f : 0.06f;
  return held + (level - held) * pull;
}

static void start_due(TSRaidMix *mix, uint32_t frames, bool heard) {
  for (uint32_t i = 0; i < mix->pending_count;) {
    TSMixVoice *voice = &mix->pending[i];
    int64_t wait = voice->start - mix->next;
    if (wait >= (int64_t)frames) {
      i++;
      continue;
    }
    if (heard) begin(mix, voice, wait > 0 ? (uint32_t)wait : 0, frames);
    mix->pending[i] = mix->pending[--mix->pending_count];
  }
}

static void pass(TSRaidMix *mix, uint32_t frames) {
  for (uint32_t i = 0; i < TS_SLOTS; i++) mix->slots[i].sounding = false;
  start_due(mix, frames, false);
  for (int d = 0; d < TS_MIX_DECKS; d++) {
    if (mix->decks[d].playing) sound_deck(mix, &mix->decks[d], frames, false);
  }
  glide_by(&mix->muffle, frames);
  glide_by(&mix->score_volume, frames);
  glide_by(&mix->effects_volume, frames);
  mix->duck_hold = mix->duck_hold > frames ? mix->duck_hold - frames : 0;
  if (mix->duck_hold == 0) mix->duck = 0;
  mix->loud_score = mix->loud_effects = 0;
}

static void block(TSRaidMix *mix, float *left, float *right, uint32_t stride, uint32_t frames) {
  size_t bytes = frames * sizeof(float);
  memset(mix->score_left, 0, bytes);
  memset(mix->score_right, 0, bytes);
  memset(mix->effects_left, 0, bytes);
  memset(mix->effects_right, 0, bytes);
  uint32_t voices = 0;
  for (uint32_t i = 0; i < TS_SLOTS; i++) {
    if (!mix->slots[i].sounding) continue;
    voices++;
    sound_voice(&mix->slots[i], mix->effects_left, mix->effects_right, frames);
  }
  start_due(mix, frames, true);
  bool wanted = mix->score_volume.now > 0 || mix->score_volume.goal > 0;
  for (int d = 0; d < TS_MIX_DECKS; d++) {
    if (mix->decks[d].playing) sound_deck(mix, &mix->decks[d], frames, wanted);
  }
  shape_score(mix, frames);
  float gain = mix->effects_volume.now, slope = (glide_by(&mix->effects_volume, frames) - gain) / (float)frames;
  for (uint32_t i = 0; i < frames; i++) {
    gain += slope;
    mix->effects_left[i] *= gain;
    mix->effects_right[i] *= gain;
  }
  mix->loud_score = ease_level(mix->loud_score, mix->score_left, mix->score_right, frames);
  mix->loud_effects = ease_level(mix->loud_effects, mix->effects_left, mix->effects_right, frames);
  for (uint32_t i = 0; i < frames; i++) {
    mix->score_left[i] += mix->effects_left[i];
    mix->score_right[i] += mix->effects_right[i];
  }
  limit(mix, mix->score_left, mix->score_right, frames);
  for (uint32_t i = 0; i < frames; i++) {
    left[(size_t)i * stride] = mix->score_left[i];
    right[(size_t)i * stride] = mix->score_right[i];
  }
  atomic_store_explicit(&mix->said_voices, voices, memory_order_relaxed);
}

/// The time went on while nobody played: the score joins it where it is, and what should have
/// sounded meanwhile is let go rather than sounded all at once.
static void jump(TSRaidMix *mix, int64_t frames) {
  mix->next += frames;
  for (uint32_t i = 0; i < mix->pending_count;) {
    if (mix->pending[i].start != 0 && mix->pending[i].start < mix->next - TS_TOO_LATE) {
      mix->pending[i] = mix->pending[--mix->pending_count];
    } else {
      i++;
    }
  }
}

/// Keeps the mapping to what the sink says: gently, because a sink's word on its own delay wanders
/// by milliseconds, and at once when it was silent or fell far behind. A sink that is still being
/// opened when the first track is asked for costs it nothing: until a frame has been mixed the
/// clock waits for the sink rather than going on without it.
static void settle(TSRaidMix *mix, double host, bool heard) {
  double expected = mix->anchor_host + (double)(mix->next - TS_MIX_DELAY - mix->anchor) / TS_MIX_RATE;
  if (!heard) {
    mix->sounding = false;
    mix->settled = 0;
    return;
  }
  double off = isnan(host) ? 0 : host - expected;
  double pull = 1;
  if (!mix->sounding || off > TS_OUT_OF_STEP) {
    int64_t ahead = llround(off * TS_MIX_RATE);
    if (ahead > 0 && (mix->next > 0 || off > TS_FIRST_WAIT)) {
      jump(mix, ahead);
      expected = mix->anchor_host + (double)(mix->next - TS_MIX_DELAY - mix->anchor) / TS_MIX_RATE;
      off = isnan(host) ? 0 : host - expected;
      if (mix->sounding) atomic_fetch_add_explicit(&mix->said_skipped, 1, memory_order_relaxed);
    }
    mix->settled = 0;
  } else if (off > -TS_OUT_OF_STEP) {
    mix->settled++;
    pull = fmax(0.02, 1.0 / (double)(mix->settled + 1));
  } else {
    mix->settled = 0;
  }
  mix->anchor = mix->next - TS_MIX_DELAY;
  mix->anchor_host = expected + off * pull;
  mix->sounding = true;
}

static void silence(float *left, float *right, uint32_t stride, uint32_t frames) {
  if (!left || !right) return;
  for (uint32_t i = 0; i < frames; i++) left[(size_t)i * stride] = right[(size_t)i * stride] = 0;
}

void ts_mix_render(
    TSRaidMix *mix, float *left, float *right, uint32_t stride, uint32_t frames, double host) {
  if (atomic_exchange_explicit(&mix->busy, true, memory_order_acquire)) {
    silence(left, right, stride, frames);
    return;
  }
  if (!atomic_load_explicit(&mix->awake, memory_order_acquire)) {
    silence(left, right, stride, frames);
    open_again(mix);
    return;
  }
  bool heard = left && right;
  settle(mix, host, heard);
  obey_all(mix);
  for (uint32_t done = 0; done < frames;) {
    uint32_t count = heard ? least(frames - done, TS_BLOCK) : frames - done;
    if (heard) {
      block(mix, left + (size_t)done * stride, right + (size_t)done * stride, stride, count);
    } else {
      pass(mix, count);
    }
    mix->next += count;
    done += count;
  }
  atomic_store_explicit(&mix->said_score, mix->loud_score, memory_order_relaxed);
  atomic_store_explicit(&mix->said_effects, mix->loud_effects, memory_order_relaxed);
  publish(mix);
  open_again(mix);
}
