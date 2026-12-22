#include "heap_count.h"
#include <stddef.h>

#if defined(__GLIBC__)

static _Thread_local long asked __attribute__((tls_model("initial-exec")));

extern void *__libc_malloc(size_t);
extern void *__libc_calloc(size_t, size_t);
extern void *__libc_realloc(void *, size_t);

void *malloc(size_t size) {
  asked += 1;
  return __libc_malloc(size);
}

void *calloc(size_t count, size_t size) {
  asked += 1;
  return __libc_calloc(count, size);
}

void *realloc(void *old, size_t size) {
  asked += 1;
  return __libc_realloc(old, size);
}

long ts_heap_asked(void) { return asked; }

#else

long ts_heap_asked(void) { return -1; }

#endif
