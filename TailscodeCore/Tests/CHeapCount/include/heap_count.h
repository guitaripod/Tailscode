#ifndef TAILSCODE_HEAP_COUNT_H
#define TAILSCODE_HEAP_COUNT_H

/// How many times this thread has asked for memory since it began, or -1 where nobody can count.
long ts_heap_asked(void);

#endif
