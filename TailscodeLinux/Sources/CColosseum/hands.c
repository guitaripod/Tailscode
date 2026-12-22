#include "hands.h"

/// The listeners of one widget. Each controller holds it, and the last one to go lets go of `data`.
typedef struct {
    gint refs;
    TailscodeHands hands;
    void *data;
    GDestroyNotify release;
} Hands;

static void hands_unref(gpointer raw, GClosure *closure) {
    (void)closure;
    Hands *hands = raw;
    if (!g_atomic_int_dec_and_test(&hands->refs)) return;
    if (hands->release) hands->release(hands->data);
    g_free(hands);
}

static void listen(Hands *hands, gpointer controller, const char *signal, GCallback handler) {
    g_atomic_int_inc(&hands->refs);
    g_signal_connect_data(controller, signal, handler, hands, hands_unref, 0);
}

static void moved(GtkEventController *controller, double x, double y, Hands *hands) {
    (void)controller;
    hands->hands.moved(x, y, hands->data);
}

static void left(GtkEventController *controller, Hands *hands) {
    (void)controller;
    hands->hands.left(hands->data);
}

static void pressed(GtkGestureClick *click, int count, double x, double y, Hands *hands) {
    (void)count;
    unsigned button = gtk_gesture_single_get_current_button(GTK_GESTURE_SINGLE(click));
    hands->hands.pressed(x, y, button ? button : 1, hands->data);
}

static void released(GtkGestureClick *click, int count, double x, double y, Hands *hands) {
    (void)count;
    if (gtk_gesture_single_get_current_button(GTK_GESTURE_SINGLE(click)) > 1) return;
    hands->hands.released(x, y, hands->data);
}

static void taken(GtkGesture *gesture, GdkEventSequence *sequence, Hands *hands) {
    (void)gesture;
    (void)sequence;
    hands->hands.taken(hands->data);
}

static void spread(GtkGestureZoom *zoom, double share, Hands *hands) {
    (void)zoom;
    hands->hands.pinched(share, 0, hands->data);
}

static void spread_ended(GtkGesture *gesture, GdkEventSequence *sequence, Hands *hands) {
    (void)sequence;
    hands->hands.pinched(gtk_gesture_zoom_get_scale_delta(GTK_GESTURE_ZOOM(gesture)), 1, hands->data);
}

static void spread_taken(GtkGesture *gesture, GdkEventSequence *sequence, Hands *hands) {
    (void)sequence;
    hands->hands.pinched(gtk_gesture_zoom_get_scale_delta(GTK_GESTURE_ZOOM(gesture)), 2, hands->data);
}

void tailscode_hands_lay(GtkWidget *widget, TailscodeHands wanted, void *data, GDestroyNotify release) {
    Hands *hands = g_new0(Hands, 1);
    hands->refs = 1;
    hands->hands = wanted;
    hands->data = data;
    hands->release = release;
    if (wanted.moved && wanted.left) {
        GtkEventController *motion = gtk_event_controller_motion_new();
        gtk_event_controller_set_propagation_phase(motion, GTK_PHASE_CAPTURE);
        listen(hands, motion, "enter", G_CALLBACK(moved));
        listen(hands, motion, "motion", G_CALLBACK(moved));
        listen(hands, motion, "leave", G_CALLBACK(left));
        gtk_widget_add_controller(widget, motion);
    }
    if (wanted.pressed && wanted.released && wanted.taken) {
        GtkGesture *click = gtk_gesture_click_new();
        gtk_gesture_single_set_button(GTK_GESTURE_SINGLE(click), 0);
        gtk_event_controller_set_propagation_phase(GTK_EVENT_CONTROLLER(click), GTK_PHASE_CAPTURE);
        listen(hands, click, "pressed", G_CALLBACK(pressed));
        listen(hands, click, "released", G_CALLBACK(released));
        listen(hands, click, "cancel", G_CALLBACK(taken));
        gtk_widget_add_controller(widget, GTK_EVENT_CONTROLLER(click));
    }
    if (wanted.pinched) {
        GtkGesture *zoom = gtk_gesture_zoom_new();
        gtk_event_controller_set_propagation_phase(GTK_EVENT_CONTROLLER(zoom), GTK_PHASE_CAPTURE);
        listen(hands, zoom, "scale-changed", G_CALLBACK(spread));
        listen(hands, zoom, "end", G_CALLBACK(spread_ended));
        listen(hands, zoom, "cancel", G_CALLBACK(spread_taken));
        gtk_widget_add_controller(widget, GTK_EVENT_CONTROLLER(zoom));
    }
    hands_unref(hands, NULL);
}
