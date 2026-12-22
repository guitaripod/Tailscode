#include "launcher.h"
#include <gio/gio.h>

static GDBusConnection *launcher_bus = NULL;

void tailscode_launcher_update(const char *desktop_id, double progress, gint64 count) {
    if (!desktop_id || !*desktop_id) return;
    if (!launcher_bus) launcher_bus = g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, NULL);
    if (!launcher_bus) return;
    char *uri = g_strdup_printf("application://%s.desktop", desktop_id);
    char *path = g_strdup_printf("/com/canonical/unity/launcherentry/%u", g_str_hash(uri));
    GVariantBuilder state;
    g_variant_builder_init(&state, G_VARIANT_TYPE("a{sv}"));
    g_variant_builder_add(
        &state, "{sv}", "progress", g_variant_new_double(CLAMP(progress, 0.0, 1.0)));
    g_variant_builder_add(&state, "{sv}", "progress-visible", g_variant_new_boolean(progress >= 0));
    g_variant_builder_add(&state, "{sv}", "count", g_variant_new_int64(count));
    g_variant_builder_add(&state, "{sv}", "count-visible", g_variant_new_boolean(count > 0));
    g_dbus_connection_emit_signal(
        launcher_bus, NULL, path, "com.canonical.Unity.LauncherEntry", "Update",
        g_variant_new("(sa{sv})", uri, &state), NULL);
    g_free(path);
    g_free(uri);
}
