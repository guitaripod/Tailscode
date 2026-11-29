#pragma once
#include <gio/gio.h>

/// A KRunner runner served by the running app over D-Bus (org.kde.krunner1): Plasma's launcher
/// asks it for matches while a person types, and asks it to run the one they pick.

/// One `Match` answer being built.
typedef struct TailscodeRunnerReply TailscodeRunnerReply;

/// Adds a match to the answer: its id (handed back to `Run`), the line shown, the line under it,
/// an icon name, how relevant it is (0 to 1) and whether it is an exact match.
void tailscode_runner_add(TailscodeRunnerReply *reply, const char *identifier, const char *text,
                          const char *subtext, const char *icon, double relevance, int exact);

typedef void (*TailscodeRunnerMatch)(const char *query, TailscodeRunnerReply *reply, void *data);

/// `token` is the activation token the launcher handed over for this run, or NULL.
typedef void (*TailscodeRunnerRun)(const char *identifier, const char *token, void *data);

/// Sets what answers `Match` and `Run`. Main thread.
void tailscode_runner_handlers(TailscodeRunnerMatch match, TailscodeRunnerRun run, void *data);

/// Serves the runner at `path` on `connection`, calling back on the main loop. Main thread.
/// 1 when the object is registered.
int tailscode_runner_serve(GDBusConnection *connection, const char *path,
                           TailscodeRunnerMatch match, TailscodeRunnerRun run, void *data);

/// The answer `Match` would send for `query`, as GVariant text, for a check. Free with g_free.
char *tailscode_runner_answer_text(const char *query);
