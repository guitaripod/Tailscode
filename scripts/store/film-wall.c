/// The time of day of an app that is filmed.
///
/// The scripts that film build this and have the app load it. A film takes minutes for its seconds, so whatever counts them
/// by the system's clock, "Working 8 s" as much as the time in a corner, would race in it. Everything in the process that asks
/// for the time of day is told the film's: it stands where `film_day_stands` put it, or goes on more slowly than the system's
/// from when `film_day_runs` was called, and it is the system's until then. `FilmDay` calls both. Clocks that only measure go
/// on as they do.

#include <stdatomic.h>
#include <sys/time.h>
#include <time.h>

#define SECOND 1000000000LL

/// A day that was `day` when the system's was `since`, and that has gone on so many times slower. At 0 it stands.
struct pace {
    long long day, since;
    double slower;
};

/// The last few paces, so that one is never written over while somebody still reads it.
static struct pace paces[64];
static atomic_uint made;
static _Atomic(const struct pace *) pace;

static long long system_day(void) {
    struct timespec now;
    clock_gettime(CLOCK_REALTIME, &now);
    return now.tv_sec * SECOND + now.tv_nsec;
}

static long long day_now(void) {
    const struct pace *now = atomic_load(&pace);
    if (!now) return system_day();
    return now->slower ? now->day + (long long)((double)(system_day() - now->since) / now->slower) : now->day;
}

static void keep(struct pace next) {
    struct pace *place = &paces[atomic_fetch_add(&made, 1) % 64];
    *place = next;
    atomic_store(&pace, place);
}

void film_day_stands(double seconds) { keep((struct pace){.day = (long long)(seconds * SECOND)}); }

void film_day_runs(double slower) { keep((struct pace){.day = day_now(), .since = system_day(), .slower = slower}); }

static int asked_clock(clockid_t clock, struct timespec *time) {
    if (clock != CLOCK_REALTIME || !atomic_load(&pace)) return clock_gettime(clock, time);
    long long now = day_now();
    *time = (struct timespec){.tv_sec = now / SECOND, .tv_nsec = now % SECOND};
    return 0;
}

static int asked_day(struct timeval *restrict time, void *restrict zone) {
    if (!time || !atomic_load(&pace)) return gettimeofday(time, zone);
    long long now = day_now();
    *time = (struct timeval){.tv_sec = now / SECOND, .tv_usec = (int)(now % SECOND / 1000)};
    return 0;
}

__attribute__((used, section("__DATA,__interpose"))) static const struct {
    const void *ours, *theirs;
} answers[] = {{asked_clock, clock_gettime}, {asked_day, gettimeofday}};
