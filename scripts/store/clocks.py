"""What time it is on a picture."""

import time


def zone_at(clock: str, when: float | None = None) -> str:
    """The time zone in which it is this late now, or will be at `when`, for the clocks that are really read."""
    hour, minute = map(int, clock.split(":"))
    then = time.gmtime(when)
    ahead = (hour * 60 + minute - then.tm_hour * 60 - then.tm_min) % 1440
    sign, off = ("+", ahead) if ahead <= 840 else ("-", 1440 - ahead)
    return f"GMT{sign}{off // 60:02d}{off % 60:02d}"
