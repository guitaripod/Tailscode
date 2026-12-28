#include "include/sway.h"

G_DECLARE_FINAL_TYPE(TailscodeSway, tailscode_sway, TAILSCODE, SWAY, GtkWidget)

struct _TailscodeSway {
    GtkWidget parent_instance;
    double y;
};

G_DEFINE_FINAL_TYPE(TailscodeSway, tailscode_sway, GTK_TYPE_WIDGET)

static void sway_snapshot(GtkWidget *widget, GtkSnapshot *snapshot) {
    GtkWidget *child = gtk_widget_get_first_child(widget);
    if (!child) return;
    double y = TAILSCODE_SWAY(widget)->y;
    if (y == 0) return gtk_widget_snapshot_child(widget, child, snapshot);
    gtk_snapshot_save(snapshot);
    gtk_snapshot_translate(snapshot, &GRAPHENE_POINT_INIT(0, (float) y));
    gtk_widget_snapshot_child(widget, child, snapshot);
    gtk_snapshot_restore(snapshot);
}

static void sway_dispose(GObject *object) {
    GtkWidget *child = gtk_widget_get_first_child(GTK_WIDGET(object));
    if (child) gtk_widget_unparent(child);
    G_OBJECT_CLASS(tailscode_sway_parent_class)->dispose(object);
}

static void tailscode_sway_class_init(TailscodeSwayClass *klass) {
    GTK_WIDGET_CLASS(klass)->snapshot = sway_snapshot;
    G_OBJECT_CLASS(klass)->dispose = sway_dispose;
    gtk_widget_class_set_layout_manager_type(GTK_WIDGET_CLASS(klass), GTK_TYPE_BIN_LAYOUT);
}

static void tailscode_sway_init(TailscodeSway *self) { (void) self; }

GtkWidget *tailscode_sway_new(GtkWidget *child) {
    GtkWidget *sway = g_object_new(tailscode_sway_get_type(), NULL);
    if (child) gtk_widget_set_parent(child, sway);
    return sway;
}

gboolean tailscode_is_sway(GtkWidget *widget) { return widget && TAILSCODE_IS_SWAY(widget); }

void tailscode_sway_set(GtkWidget *sway, double y) {
    if (!tailscode_is_sway(sway) || TAILSCODE_SWAY(sway)->y == y) return;
    TAILSCODE_SWAY(sway)->y = y;
    gtk_widget_queue_draw(sway);
}

double tailscode_sway_get(GtkWidget *sway) {
    return tailscode_is_sway(sway) ? TAILSCODE_SWAY(sway)->y : 0;
}
