#pragma once
#include <glib.h>

/// What the app's icon in a taskbar or a dock says while a window is not being looked at: how far
/// along the work in hand is and how many things are owed. `com.canonical.Unity.LauncherEntry` on
/// the session bus, which Plasma's task manager, Dash to Dock and Unity all read; a desktop with
/// none of them hears nothing and nothing is lost.
///
/// `desktop_id` is the desktop entry's name without its suffix. A negative `progress` takes the bar
/// away, and a `count` of zero the number. The desktop drops both by itself when the app leaves the
/// bus. Main thread; returns without waiting for anybody.
void tailscode_launcher_update(const char *desktop_id, double progress, gint64 count);
