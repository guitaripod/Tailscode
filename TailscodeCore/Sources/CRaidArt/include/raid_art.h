#ifndef TAILSCODE_RAID_ART_H
#define TAILSCODE_RAID_ART_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Every file the raid ships, compiled into the binary, so no package on any platform carries a
/// folder that can be lost. Only an app links this library: an extension that did would grow by all
/// of it.
///
/// The bytes of the file called `name` ("music/battle.ogg"), 16-byte aligned and there for as long as
/// the process is, or NULL when there is no such file.
const uint8_t *tailscode_raid_art(const char *name, size_t *length);

/// How many files there are, and what the one at `index` is called.
size_t tailscode_raid_art_count(void);
const char *tailscode_raid_art_name(size_t index);

#ifdef __cplusplus
}
#endif

#endif
