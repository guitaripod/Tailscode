#include "CGtkShim.h"

typedef struct {
    GtkBox parent_instance;
} TailscodeKeyWell;

typedef struct {
    GtkBoxClass parent_class;
} TailscodeKeyWellClass;

G_DEFINE_TYPE(TailscodeKeyWell, tailscode_key_well, GTK_TYPE_BOX)

static gboolean key_well_focus(GtkWidget *widget, GtkDirectionType direction) {
    (void)direction;
    return !gtk_widget_is_focus(widget) && gtk_widget_grab_focus(widget);
}

static void tailscode_key_well_class_init(TailscodeKeyWellClass *type) {
    GTK_WIDGET_CLASS(type)->focus = key_well_focus;
}

static void tailscode_key_well_init(TailscodeKeyWell *well) {
    gtk_widget_set_focusable(GTK_WIDGET(well), TRUE);
}

GtkWidget *tailscode_key_well_new(int spacing) {
    return g_object_new(
        tailscode_key_well_get_type(), "orientation", GTK_ORIENTATION_VERTICAL, "spacing", spacing, NULL);
}

gboolean tailscode_key_is_on(GtkWidget *widget) {
    return gtk_widget_get_root(widget) != NULL && gtk_widget_is_focus(widget);
}
