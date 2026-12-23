#include "keycompose.h"

#include "keylayer.h"

static const char *const compose_watched = "tailscode-compose-watched";
static const char *const compose_going = "tailscode-compose-going";

static void compose_changed(GtkWidget *field, const char *sign, gpointer nothing) {
    (void)nothing;
    g_object_set_data(G_OBJECT(field), compose_going, GINT_TO_POINTER(sign && *sign));
}

gboolean tailscode_key_composes(GtkWidget *within) {
    GtkWidget *field = tailscode_key_focus(within);
    if (!field || (!GTK_IS_TEXT(field) && !GTK_IS_TEXT_VIEW(field))) return FALSE;
    if (!g_object_get_data(G_OBJECT(field), compose_watched)) {
        g_object_set_data(G_OBJECT(field), compose_watched, GINT_TO_POINTER(1));
        g_signal_connect(field, "preedit-changed", G_CALLBACK(compose_changed), NULL);
    }
    return g_object_get_data(G_OBJECT(field), compose_going) != NULL;
}

gboolean tailscode_key_settles(GtkWidget *within, guint keyval, GdkModifierType state) {
    if (!tailscode_key_composes(within)) return FALSE;
    if (state & (GDK_CONTROL_MASK | GDK_ALT_MASK | GDK_SUPER_MASK)) return TRUE;
    gunichar sign = gdk_keyval_to_unicode(keyval);
    return sign <= 0x20 || sign == 0x7f;
}

void tailscode_key_compose(GtkWidget *field, const char *sign) { g_signal_emit_by_name(field, "preedit-changed", sign); }
