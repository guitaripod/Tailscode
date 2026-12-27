#ifndef TAILSCODE_SPEECH_ENGINE_H
#define TAILSCODE_SPEECH_ENGINE_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// The door to the speech engine (tinyasr, GPL-3.0-or-later). No client holds an engine type, and a build
/// without the engine still links: every call then answers that there is none.
///
/// One model hears one or more languages; a take hears exactly one of them, in mono float at 16 kHz.
/// A take is used from one thread at a time, and is freed before its model.

typedef struct TSSpeechModel TSSpeechModel;
typedef struct TSSpeechTake TSSpeechTake;

/// The engine's version, or 0 where this build has none.
uint32_t ts_speech_version(void);

/// Reads a language pack and the voice detector from disk. NULL with the reason in `error` when either is
/// missing or damaged. Bigger steps are shared by `threads` threads, with the same words for any number.
TSSpeechModel *ts_speech_model_open(const char *pack, const char *detector, uint32_t threads, char *error,
                                    size_t error_length);
void ts_speech_model_free(TSSpeechModel *model);

/// A take that says words while they are spoken: `push` and `finish` answer a JSON array of events.
TSSpeechTake *ts_speech_take_live(TSSpeechModel *model, const char *language, char *error, size_t error_length);

/// A take that hears a sentence at a time, for a fraction of the work: `next` answers a JSON array of words
/// for each sentence that is ready, and NULL when there is none.
TSSpeechTake *ts_speech_take_whole(TSSpeechModel *model, const char *language, char *error, size_t error_length);

/// Words the take should expect. Given before the first `push`.
void ts_speech_take_expect(TSSpeechTake *take, const char *words);

/// What is answered belongs to the take and lasts until its next call.
const char *ts_speech_take_push(TSSpeechTake *take, const float *samples, size_t count);
const char *ts_speech_take_finish(TSSpeechTake *take);
const char *ts_speech_take_next(TSSpeechTake *take);
void ts_speech_take_free(TSSpeechTake *take);

/// SHA-256, for a download that is checked before it is used.
typedef struct {
  uint32_t hash[8];
  uint64_t length;
  uint8_t block[64];
  size_t filled;
} TSDigest;

void ts_digest_begin(TSDigest *digest);
void ts_digest_add(TSDigest *digest, const uint8_t *bytes, size_t count);
void ts_digest_end(TSDigest *digest, uint8_t out[32]);

#ifdef __cplusplus
}
#endif

#endif
