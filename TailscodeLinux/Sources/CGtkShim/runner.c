#include "runner.h"
#include <string.h>

static const char *runner_xml =
    "<node>"
    "  <interface name='org.kde.krunner1'>"
    "    <method name='Teardown'/>"
    "    <method name='Config'><arg name='config' type='a{sv}' direction='out'/></method>"
    "    <method name='Actions'><arg name='matches' type='a(sss)' direction='out'/></method>"
    "    <method name='SetActivationToken'><arg name='token' type='s' direction='in'/></method>"
    "    <method name='Run'>"
    "      <arg name='matchId' type='s' direction='in'/>"
    "      <arg name='actionId' type='s' direction='in'/>"
    "    </method>"
    "    <method name='Match'>"
    "      <arg name='query' type='s' direction='in'/>"
    "      <arg name='matches' type='a(sssida{sv})' direction='out'/>"
    "    </method>"
    "  </interface>"
    "</node>";

struct TailscodeRunnerReply {
    GVariantBuilder builder;
    int count;
};

typedef struct {
    TailscodeRunnerMatch match;
    TailscodeRunnerRun run;
    void *data;
    char *token;
} RunnerState;

static RunnerState runner_state;

void tailscode_runner_add(TailscodeRunnerReply *reply, const char *identifier, const char *text,
                          const char *subtext, const char *icon, double relevance, int exact) {
    if (!reply || !identifier || !text) return;
    GVariantBuilder properties;
    g_variant_builder_init(&properties, G_VARIANT_TYPE("a{sv}"));
    if (subtext && *subtext) {
        g_variant_builder_add(&properties, "{sv}", "subtext", g_variant_new_string(subtext));
    }
    g_variant_builder_add(&properties, "{sv}", "category", g_variant_new_string("Tailscode"));
    g_variant_builder_add(&properties, "{sv}", "actions", g_variant_new_strv(NULL, 0));
    g_variant_builder_add(&reply->builder, "(sssida{sv})", identifier, text, icon ? icon : "",
                          exact ? 100 : 30, relevance, &properties);
    reply->count++;
}

static void runner_method(GDBusConnection *connection, const gchar *sender, const gchar *path,
                          const gchar *interface, const gchar *method, GVariant *parameters,
                          GDBusMethodInvocation *invocation, gpointer user_data) {
    (void)connection;
    (void)sender;
    (void)path;
    (void)interface;
    (void)user_data;
    if (g_strcmp0(method, "Match") == 0) {
        const gchar *query = NULL;
        g_variant_get(parameters, "(&s)", &query);
        TailscodeRunnerReply reply;
        g_variant_builder_init(&reply.builder, G_VARIANT_TYPE("a(sssida{sv})"));
        reply.count = 0;
        if (runner_state.match && query) runner_state.match(query, &reply, runner_state.data);
        g_dbus_method_invocation_return_value(
            invocation, g_variant_new("(a(sssida{sv}))", &reply.builder));
        return;
    }
    if (g_strcmp0(method, "Run") == 0) {
        const gchar *identifier = NULL;
        const gchar *action = NULL;
        g_variant_get(parameters, "(&s&s)", &identifier, &action);
        char *token = runner_state.token;
        runner_state.token = NULL;
        if (runner_state.run && identifier) runner_state.run(identifier, token, runner_state.data);
        g_free(token);
        g_dbus_method_invocation_return_value(invocation, NULL);
        return;
    }
    if (g_strcmp0(method, "SetActivationToken") == 0) {
        const gchar *token = NULL;
        g_variant_get(parameters, "(&s)", &token);
        g_free(runner_state.token);
        runner_state.token = (token && *token) ? g_strdup(token) : NULL;
        g_dbus_method_invocation_return_value(invocation, NULL);
        return;
    }
    if (g_strcmp0(method, "Actions") == 0) {
        GVariantBuilder none;
        g_variant_builder_init(&none, G_VARIANT_TYPE("a(sss)"));
        g_dbus_method_invocation_return_value(invocation, g_variant_new("(a(sss))", &none));
        return;
    }
    if (g_strcmp0(method, "Config") == 0) {
        GVariantBuilder config;
        g_variant_builder_init(&config, G_VARIANT_TYPE("a{sv}"));
        g_variant_builder_add(&config, "{sv}", "MinLetterCount", g_variant_new_int32(3));
        g_dbus_method_invocation_return_value(invocation, g_variant_new("(a{sv})", &config));
        return;
    }
    if (g_strcmp0(method, "Teardown") == 0) {
        g_dbus_method_invocation_return_value(invocation, NULL);
        return;
    }
    g_dbus_method_invocation_return_error(invocation, G_DBUS_ERROR, G_DBUS_ERROR_UNKNOWN_METHOD,
                                          "No such method: %s", method);
}

static const GDBusInterfaceVTable runner_vtable = {runner_method, NULL, NULL, {0}};

void tailscode_runner_handlers(TailscodeRunnerMatch match, TailscodeRunnerRun run, void *data) {
    runner_state.match = match;
    runner_state.run = run;
    runner_state.data = data;
}

char *tailscode_runner_answer_text(const char *query) {
    TailscodeRunnerReply reply;
    g_variant_builder_init(&reply.builder, G_VARIANT_TYPE("a(sssida{sv})"));
    reply.count = 0;
    if (runner_state.match && query) runner_state.match(query, &reply, runner_state.data);
    GVariant *value = g_variant_ref_sink(g_variant_new("(a(sssida{sv}))", &reply.builder));
    char *text = g_variant_print(value, TRUE);
    g_variant_unref(value);
    return text;
}

int tailscode_runner_serve(GDBusConnection *connection, const char *path,
                           TailscodeRunnerMatch match, TailscodeRunnerRun run, void *data) {
    static GDBusNodeInfo *info = NULL;
    static guint registration = 0;
    if (!connection || !path) return 0;
    if (!info) info = g_dbus_node_info_new_for_xml(runner_xml, NULL);
    if (!info || !info->interfaces || !info->interfaces[0]) return 0;
    tailscode_runner_handlers(match, run, data);
    if (registration) return 1;
    registration = g_dbus_connection_register_object(connection, path, info->interfaces[0],
                                                     &runner_vtable, NULL, NULL, NULL);
    return registration > 0;
}
