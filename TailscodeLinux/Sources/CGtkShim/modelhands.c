#include "include/CGtkShim.h"
#include <math.h>

typedef struct {
    gint refs;
    void (*said)(int, double, double, void *);
    void *data;
    gboolean wheel_zooms;
    double x;
    double y;
    double scale;
    gboolean moved;
    gboolean slides;
} Hands;

static void hands_unref(gpointer raw, GClosure *closure) {
    (void)closure;
    Hands *hands = raw;
    if (--hands->refs > 0) return;
    if (hands->data) tailscode_box_release_call(hands->data);
    g_free(hands);
}

static void hears(gpointer from, const char *signal, GCallback callback, Hands *hands) {
    hands->refs += 1;
    g_signal_connect_data(from, signal, callback, hands, hands_unref, 0);
}

static void hovers(GtkEventControllerMotion *motion, double x, double y, gpointer raw) {
    (void)motion;
    Hands *hands = raw;
    hands->said(TAILSCODE_MODEL_HOVERS, x, y, hands->data);
}

static void leaves(GtkEventControllerMotion *motion, gpointer raw) {
    (void)motion;
    Hands *hands = raw;
    hands->said(TAILSCODE_MODEL_LEAVES, 0, 0, hands->data);
}

static void drag_begins(GtkGestureDrag *drag, double x, double y, gpointer raw) {
    (void)x;
    (void)y;
    Hands *hands = raw;
    GdkModifierType keys = gtk_event_controller_get_current_event_state(GTK_EVENT_CONTROLLER(drag));
    guint button = gtk_gesture_single_get_current_button(GTK_GESTURE_SINGLE(drag));
    hands->x = hands->y = 0;
    hands->moved = FALSE;
    hands->slides = button == GDK_BUTTON_MIDDLE || (keys & GDK_SHIFT_MASK);
    if (button != GDK_BUTTON_PRIMARY && button != GDK_BUTTON_MIDDLE) {
        gtk_gesture_set_state(GTK_GESTURE(drag), GTK_EVENT_SEQUENCE_DENIED);
    }
}

static void drag_moves(GtkGestureDrag *drag, double x, double y, gpointer raw) {
    Hands *hands = raw;
    if (!hands->moved) {
        if (hypot(x, y) < 4) return;
        hands->moved = TRUE;
        gtk_gesture_set_state(GTK_GESTURE(drag), GTK_EVENT_SEQUENCE_CLAIMED);
    }
    hands->said(
        hands->slides ? TAILSCODE_MODEL_SLIDES : TAILSCODE_MODEL_TURNS, x - hands->x, y - hands->y, hands->data);
    hands->x = x;
    hands->y = y;
}

static void drag_ends(GtkGestureDrag *drag, double x, double y, gpointer raw) {
    (void)drag;
    (void)x;
    (void)y;
    Hands *hands = raw;
    if (hands->moved) hands->said(TAILSCODE_MODEL_LETS_GO, 0, 0, hands->data);
}

static void click_ends(GtkGestureClick *click, int presses, double x, double y, gpointer raw) {
    (void)click;
    Hands *hands = raw;
    if (hands->moved) return;
    hands->said(presses == 2 ? TAILSCODE_MODEL_GOES_HOME : TAILSCODE_MODEL_TAPS, x, y, hands->data);
}

static gboolean wheel(GtkEventControllerScroll *scroll, double dx, double dy, gpointer raw) {
    (void)dx;
    Hands *hands = raw;
    GdkModifierType keys = gtk_event_controller_get_current_event_state(GTK_EVENT_CONTROLLER(scroll));
    if (!hands->wheel_zooms && !(keys & GDK_CONTROL_MASK)) return FALSE;
    double step = gtk_event_controller_scroll_get_unit(scroll) == GDK_SCROLL_UNIT_WHEEL ? 0.14 : 0.006;
    hands->said(TAILSCODE_MODEL_ZOOMS, exp(-dy * step), 0, hands->data);
    return TRUE;
}

static void pinch_begins(GtkGesture *pinch, GdkEventSequence *sequence, gpointer raw) {
    (void)pinch;
    (void)sequence;
    ((Hands *)raw)->scale = 1;
}

static void pinch_changes(GtkGestureZoom *pinch, double scale, gpointer raw) {
    Hands *hands = raw;
    if (scale <= 0 || hands->scale <= 0) return;
    gtk_gesture_set_state(GTK_GESTURE(pinch), GTK_EVENT_SEQUENCE_CLAIMED);
    hands->said(TAILSCODE_MODEL_ZOOMS, scale / hands->scale, 0, hands->data);
    hands->scale = scale;
}

void tailscode_model_hands(
    GtkWidget *widget, gboolean wheel_zooms, void (*said)(int what, double a, double b, void *), void *data) {
    Hands *hands = g_new0(Hands, 1);
    hands->said = said;
    hands->data = data;
    hands->wheel_zooms = wheel_zooms;

    GtkEventController *motion = gtk_event_controller_motion_new();
    hears(motion, "motion", G_CALLBACK(hovers), hands);
    hears(motion, "leave", G_CALLBACK(leaves), hands);
    gtk_widget_add_controller(widget, motion);

    GtkGesture *drag = gtk_gesture_drag_new();
    gtk_gesture_single_set_button(GTK_GESTURE_SINGLE(drag), 0);
    hears(drag, "drag-begin", G_CALLBACK(drag_begins), hands);
    hears(drag, "drag-update", G_CALLBACK(drag_moves), hands);
    hears(drag, "drag-end", G_CALLBACK(drag_ends), hands);
    gtk_widget_add_controller(widget, GTK_EVENT_CONTROLLER(drag));

    GtkGesture *click = gtk_gesture_click_new();
    hears(click, "released", G_CALLBACK(click_ends), hands);
    gtk_widget_add_controller(widget, GTK_EVENT_CONTROLLER(click));

    GtkEventController *scroll = gtk_event_controller_scroll_new(GTK_EVENT_CONTROLLER_SCROLL_VERTICAL);
    hears(scroll, "scroll", G_CALLBACK(wheel), hands);
    gtk_widget_add_controller(widget, scroll);

    GtkGesture *pinch = gtk_gesture_zoom_new();
    gtk_event_controller_set_propagation_phase(GTK_EVENT_CONTROLLER(pinch), GTK_PHASE_CAPTURE);
    hears(pinch, "begin", G_CALLBACK(pinch_begins), hands);
    hears(pinch, "scale-changed", G_CALLBACK(pinch_changes), hands);
    gtk_widget_add_controller(widget, GTK_EVENT_CONTROLLER(pinch));
}

typedef struct {
    gboolean (*step)(double, void *);
    void *data;
    gint64 last;
} Tick;

static gboolean ticks(GtkWidget *widget, GdkFrameClock *clock, gpointer raw) {
    (void)widget;
    Tick *tick = raw;
    gint64 now = gdk_frame_clock_get_frame_time(clock);
    double passed = tick->last ? (double)(now - tick->last) / G_USEC_PER_SEC : 0;
    tick->last = now;
    return tick->step(passed, tick->data) ? G_SOURCE_CONTINUE : G_SOURCE_REMOVE;
}

static void tick_free(gpointer raw) {
    Tick *tick = raw;
    if (tick->data) tailscode_box_release_call(tick->data);
    g_free(tick);
}

void tailscode_model_tick(GtkWidget *widget, gboolean (*step)(double seconds, void *), void *data) {
    Tick *tick = g_new0(Tick, 1);
    tick->step = step;
    tick->data = data;
    gtk_widget_add_tick_callback(widget, ticks, tick, tick_free);
}
