#include "speech_engine.h"

#include <stdio.h>
#include <stdlib.h>

#if defined(TS_HAS_TINYASR) && defined(__APPLE__)
#include <TargetConditionals.h>
#if TARGET_OS_SIMULATOR && defined(__x86_64__)
#undef TS_HAS_TINYASR
#endif
#endif

#ifdef TS_HAS_TINYASR

#ifdef __APPLE__
#include <TinyASR/tinyasr.h>
#else
#include <tinyasr.h>
#endif

struct TSSpeechModel {
  tinyasr_models *models;
};

struct TSSpeechTake {
  tinyasr_session *live;
  tinyasr_file *whole;
};

uint32_t ts_speech_version(void) { return tinyasr_version(); }

TSSpeechModel *ts_speech_model_open(const char *pack, const char *detector, uint32_t threads, char *error,
                                    size_t error_length) {
  tinyasr_models *models = tinyasr_load_file(pack, detector, error, error_length);
  if (!models) return NULL;
  tinyasr_set_threads(models, threads);
  TSSpeechModel *model = malloc(sizeof *model);
  model->models = models;
  return model;
}

void ts_speech_model_free(TSSpeechModel *model) {
  if (!model) return;
  tinyasr_free(model->models);
  free(model);
}

static TSSpeechTake *take_with(tinyasr_session *live, tinyasr_file *whole) {
  if (!live && !whole) return NULL;
  TSSpeechTake *take = malloc(sizeof *take);
  take->live = live;
  take->whole = whole;
  return take;
}

TSSpeechTake *ts_speech_take_live(TSSpeechModel *model, const char *language, char *error, size_t error_length) {
  return model ? take_with(tinyasr_session_new(model->models, language, NULL, 0, 1, error, error_length), NULL) : NULL;
}

TSSpeechTake *ts_speech_take_whole(TSSpeechModel *model, const char *language, char *error, size_t error_length) {
  return model ? take_with(NULL, tinyasr_file_new(model->models, language, 0, error, error_length)) : NULL;
}

void ts_speech_take_expect(TSSpeechTake *take, const char *words) {
  if (!take || !words || !*words) return;
  if (take->live) tinyasr_session_set_context(take->live, words, NULL, NULL, 0);
  if (take->whole) tinyasr_file_set_context(take->whole, words, NULL, NULL, 0);
}

const char *ts_speech_take_push(TSSpeechTake *take, const float *samples, size_t count) {
  if (!take) return NULL;
  if (take->live) return tinyasr_session_push(take->live, samples, count);
  tinyasr_file_push(take->whole, samples, count);
  return NULL;
}

const char *ts_speech_take_finish(TSSpeechTake *take) {
  if (!take) return NULL;
  if (take->live) return tinyasr_session_finish(take->live);
  tinyasr_file_finish(take->whole);
  return NULL;
}

const char *ts_speech_take_next(TSSpeechTake *take) {
  return take && take->whole ? tinyasr_file_next(take->whole) : NULL;
}

void ts_speech_take_free(TSSpeechTake *take) {
  if (!take) return;
  if (take->live) tinyasr_session_free(take->live);
  if (take->whole) tinyasr_file_free(take->whole);
  free(take);
}

#else

uint32_t ts_speech_version(void) { return 0; }

static void *no_engine(char *error, size_t error_length) {
  if (error && error_length) snprintf(error, error_length, "this build has no speech engine");
  return NULL;
}

TSSpeechModel *ts_speech_model_open(const char *pack, const char *detector, uint32_t threads, char *error,
                                    size_t error_length) {
  return no_engine(error, error_length);
}

void ts_speech_model_free(TSSpeechModel *model) {}

TSSpeechTake *ts_speech_take_live(TSSpeechModel *model, const char *language, char *error, size_t error_length) {
  return no_engine(error, error_length);
}

TSSpeechTake *ts_speech_take_whole(TSSpeechModel *model, const char *language, char *error, size_t error_length) {
  return no_engine(error, error_length);
}

void ts_speech_take_expect(TSSpeechTake *take, const char *words) {}
const char *ts_speech_take_push(TSSpeechTake *take, const float *samples, size_t count) { return NULL; }
const char *ts_speech_take_finish(TSSpeechTake *take) { return NULL; }
const char *ts_speech_take_next(TSSpeechTake *take) { return NULL; }
void ts_speech_take_free(TSSpeechTake *take) {}

#endif
