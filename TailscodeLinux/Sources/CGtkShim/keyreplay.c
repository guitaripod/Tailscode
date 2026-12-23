#include "keyreplay.h"

#include "keylayer.h"

static const char *const replay_name = "tailscode-keys";

void tailscode_key_replayable(GtkEventController *keys) { gtk_event_controller_set_static_name(keys, replay_name); }

static gboolean replay_is_ours(GtkEventController *each, GtkPropagationPhase phase) {
    return GTK_IS_EVENT_CONTROLLER_KEY(each) && gtk_event_controller_get_propagation_phase(each) == phase &&
        g_strcmp0(gtk_event_controller_get_name(each), replay_name) == 0;
}

static gboolean replay_on(GtkWidget *widget, GtkPropagationPhase phase, guint keyval, GdkModifierType state) {
    g_autoptr(GListModel) controllers = gtk_widget_observe_controllers(widget);
    gboolean taken = FALSE;
    for (guint at = 0; !taken && at < g_list_model_get_n_items(controllers); at++) {
        g_autoptr(GtkEventController) each = g_list_model_get_item(controllers, at);
        if (replay_is_ours(each, phase)) g_signal_emit_by_name(each, "key-pressed", keyval, 0, state, &taken);
    }
    return taken;
}

gboolean tailscode_key_replay(GtkWidget *window, gboolean on_the_way_in, guint keyval, GdkModifierType state) {
    GtkWidget *focus = tailscode_key_focus(window);
    g_autoptr(GPtrArray) way = g_ptr_array_new_with_free_func(g_object_unref);
    for (GtkWidget *up = focus ? focus : window; up; up = gtk_widget_get_parent(up)) g_ptr_array_add(way, g_object_ref(up));
    GtkPropagationPhase phase = on_the_way_in ? GTK_PHASE_CAPTURE : GTK_PHASE_BUBBLE;
    for (guint at = 0; at < way->len; at++) {
        if (replay_on(g_ptr_array_index(way, on_the_way_in ? way->len - 1 - at : at), phase, keyval, state)) return TRUE;
    }
    return FALSE;
}

gboolean tailscode_key_enters(GtkWidget *field) {
    if (!GTK_IS_TEXT(field)) return FALSE;
    g_signal_emit_by_name(field, "activate");
    return TRUE;
}
