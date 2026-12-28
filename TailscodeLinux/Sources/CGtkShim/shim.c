#define _GNU_SOURCE
#include "include/CGtkShim.h"
#include <gdk/gdkcairo.h>
#include <gdk-pixbuf/gdk-pixbuf.h>
#include <pango/pangocairo.h>
#include <string.h>
#include <stdio.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <math.h>

/// How a Swift closure that a signal was holding is let go of.
///
/// The closure arrives here as a retained Swift object behind a raw pointer, and C cannot release
/// one. So Swift hands over the release once, at startup, and the shim calls it when GObject
/// finishes with the closure — which is when the handler is disconnected or the object it was on
/// is finalized, and by then nothing can call the handler again. Without it every signal
/// connection leaked its closure for the life of the process, and the transcript, the sidebar and
/// every popover connect a fresh one each time they are built.
static void (*tailscode_box_release)(void *) = NULL;

void tailscode_set_box_release(void (*release)(void *)) { tailscode_box_release = release; }

void tailscode_box_release_call(void *data) {
    if (data && tailscode_box_release) tailscode_box_release(data);
}

static void tailscode_box_destroy(gpointer data, GClosure *closure) {
    (void)closure;
    if (data && tailscode_box_release) tailscode_box_release(data);
}

void tailscode_connect(gpointer instance, const char *signal, GCallback handler, gpointer data) {
    g_signal_connect_data(instance, signal, handler, data, tailscode_box_destroy, 0);
}

/// How a handler with a record of its own lets go: the Swift closure behind it, then the record.
#define TAILSCODE_RECORD_DESTROY(name, Record)                          \
    static void name(gpointer raw, GClosure *closure) {                 \
        (void)closure;                                                  \
        Record *record = raw;                                           \
        if (!record) return;                                            \
        tailscode_box_release_call(record->data);                       \
        g_free(record);                                                 \
    }

typedef struct {
    void (*handler)(void *);
    void *data;
    gboolean counted;
} TailscodeIdle;

/// The soak's counters. Off until `tailscode_soak_enable`, and then each is one relaxed atomic
/// on a path that already allocates, so a measured run costs what an unmeasured one does.
static atomic_bool tailscode_soak_on = false;
static atomic_long tailscode_soak_pending = 0;
static atomic_long tailscode_soak_pending_max = 0;
static atomic_long tailscode_soak_parses = 0;
static atomic_long tailscode_soak_parse_hits = 0;
static atomic_long tailscode_soak_tick_runs = 0;
static atomic_long tailscode_soak_frames = 0;

#define TAILSCODE_SOAK_COUNT(counter) \
    if (atomic_load_explicit(&tailscode_soak_on, memory_order_relaxed)) \
        atomic_fetch_add_explicit(&(counter), 1, memory_order_relaxed)

/// Counts one reveal markup parse, or one answer served from the one-entry cache, for the soak.
void tailscode_soak_note_parse(int hit) {
    if (hit) {
        TAILSCODE_SOAK_COUNT(tailscode_soak_parse_hits);
    } else {
        TAILSCODE_SOAK_COUNT(tailscode_soak_parses);
    }
}

/// Set once the process is on its way out. Every main-loop callback the shim owns checks it
/// before it calls into Swift, because the loop keeps running idle sources while the application
/// shuts down and a callback that reaches a widget the toolkit has already finalised is a crash.
static atomic_bool tailscode_quitting = false;

void tailscode_set_quitting(gboolean quitting) {
    atomic_store_explicit(&tailscode_quitting, quitting != FALSE, memory_order_release);
}

gboolean tailscode_is_quitting(void) {
    return atomic_load_explicit(&tailscode_quitting, memory_order_acquire);
}

static gboolean tailscode_idle_trampoline(gpointer raw) {
    TailscodeIdle *box = raw;
    if (box->counted) atomic_fetch_sub_explicit(&tailscode_soak_pending, 1, memory_order_relaxed);
    if (!tailscode_is_quitting()) box->handler(box->data);
    g_free(box);
    return G_SOURCE_REMOVE;
}

/// Work handed to the main context — every arriving state, every stream update, every settle —
/// runs at `G_PRIORITY_DEFAULT`, above the frame clock rather than behind it.
///
/// A plain `g_idle_add` is `G_PRIORITY_DEFAULT_IDLE`, which sits *below* `GDK_PRIORITY_REDRAW`.
/// A live answer holds the frame clock at the display's rate for as long as it is being written,
/// and the only thing that ever stops it is a state arriving to say the turn is over — so at idle
/// priority the transcript queues behind the animation it is there to end, and a frame that runs
/// long enough starves it. That is a stream feeding a paint that outranks it, and it reads as an
/// answer stuck mid-sentence.
void tailscode_on_main(void (*handler)(void *), void *data) {
    TailscodeIdle *box = g_new0(TailscodeIdle, 1);
    box->handler = handler;
    box->data = data;
    box->counted = atomic_load_explicit(&tailscode_soak_on, memory_order_relaxed);
    if (box->counted) {
        long depth = atomic_fetch_add_explicit(&tailscode_soak_pending, 1, memory_order_relaxed) + 1;
        long peak = atomic_load_explicit(&tailscode_soak_pending_max, memory_order_relaxed);
        while (depth > peak && !atomic_compare_exchange_weak(&tailscode_soak_pending_max, &peak, depth)) {}
    }
    g_idle_add_full(G_PRIORITY_DEFAULT, tailscode_idle_trampoline, box, NULL);
}

/// Work that must see every event already queued and still make the frame about to be drawn: an
/// idle between `GDK_PRIORITY_EVENTS` and `GDK_PRIORITY_REDRAW`. Events are dispatched at
/// `G_PRIORITY_DEFAULT`, so this one runs only once the queue is empty, and it runs before the frame
/// clock paints, so what it changes is on the very next frame. A burst of presses that each ask for
/// the same thing is therefore answered once, by the last of them, with no frame added.
void tailscode_on_main_before_paint(void (*handler)(void *), void *data) {
    TailscodeIdle *box = g_new0(TailscodeIdle, 1);
    box->handler = handler;
    box->data = data;
    g_idle_add_full(G_PRIORITY_HIGH_IDLE + 10, tailscode_idle_trampoline, box, NULL);
}

#define TAILSCODE_SOAK_LAGS 4096

static GMutex tailscode_soak_lock;
static gint64 tailscode_soak_lag_last = 0;
static gint64 tailscode_soak_lags[TAILSCODE_SOAK_LAGS];
static int tailscode_soak_lag_count = 0;

/// A 100 ms timeout at the same priority as the posted work; how late it fires is how long the
/// main loop was busy with something else.
static gboolean tailscode_soak_lag_tick(gpointer unused) {
    (void)unused;
    gint64 now = g_get_monotonic_time();
    g_mutex_lock(&tailscode_soak_lock);
    if (tailscode_soak_lag_last != 0 && tailscode_soak_lag_count < TAILSCODE_SOAK_LAGS) {
        gint64 late = now - tailscode_soak_lag_last - 100000;
        tailscode_soak_lags[tailscode_soak_lag_count++] = late > 0 ? late : 0;
    }
    tailscode_soak_lag_last = now;
    g_mutex_unlock(&tailscode_soak_lock);
    return G_SOURCE_CONTINUE;
}

static void tailscode_soak_frame(GdkFrameClock *clock, gpointer unused) {
    (void)clock;
    (void)unused;
    TAILSCODE_SOAK_COUNT(tailscode_soak_frames);
}

void tailscode_soak_enable(void) {
    if (atomic_exchange(&tailscode_soak_on, true)) return;
    g_timeout_add_full(G_PRIORITY_DEFAULT, 100, tailscode_soak_lag_tick, NULL, NULL);
}

static gint64 tailscode_soak_cycle_began = 0;
static gint64 tailscode_soak_layout_ended = 0;
static atomic_long tailscode_soak_cycle_us = 0;
static atomic_long tailscode_soak_cycle_max_us = 0;
static atomic_long tailscode_soak_layout_us = 0;
static atomic_long tailscode_soak_paint_us = 0;

static void tailscode_soak_layout_done(GdkFrameClock *clock, gpointer unused) {
    (void)clock;
    (void)unused;
    if (tailscode_soak_cycle_began == 0) return;
    tailscode_soak_layout_ended = g_get_monotonic_time();
    atomic_fetch_add_explicit(
        &tailscode_soak_layout_us, tailscode_soak_layout_ended - tailscode_soak_cycle_began,
        memory_order_relaxed);
}

static void tailscode_soak_paint_done(GdkFrameClock *clock, gpointer unused) {
    (void)clock;
    (void)unused;
    if (tailscode_soak_layout_ended == 0) return;
    atomic_fetch_add_explicit(
        &tailscode_soak_paint_us, g_get_monotonic_time() - tailscode_soak_layout_ended,
        memory_order_relaxed);
    tailscode_soak_layout_ended = 0;
}

static void tailscode_soak_before_paint(GdkFrameClock *clock, gpointer unused) {
    (void)clock;
    (void)unused;
    tailscode_soak_cycle_began = g_get_monotonic_time();
}

static void tailscode_soak_after_paint(GdkFrameClock *clock, gpointer unused) {
    (void)clock;
    (void)unused;
    if (tailscode_soak_cycle_began == 0) return;
    gint64 cycle = g_get_monotonic_time() - tailscode_soak_cycle_began;
    atomic_fetch_add_explicit(&tailscode_soak_cycle_us, cycle, memory_order_relaxed);
    long worst = atomic_load_explicit(&tailscode_soak_cycle_max_us, memory_order_relaxed);
    while (cycle > worst
        && !atomic_compare_exchange_weak(&tailscode_soak_cycle_max_us, &worst, cycle)) {}
    tailscode_soak_cycle_began = 0;
}

/// Counts frames, and times each frame cycle from `before-paint` to `after-paint` — the ticks,
/// the layout and the paint together — which is the share of the main thread the toolkit spends
/// drawing rather than the app spends applying.
gboolean tailscode_soak_watch_frames(GtkWidget *widget) {
    GdkFrameClock *clock = widget ? gtk_widget_get_frame_clock(widget) : NULL;
    if (!clock) return FALSE;
    g_signal_connect(clock, "after-paint", G_CALLBACK(tailscode_soak_frame), NULL);
    g_signal_connect(clock, "before-paint", G_CALLBACK(tailscode_soak_before_paint), NULL);
    g_signal_connect_after(clock, "after-paint", G_CALLBACK(tailscode_soak_after_paint), NULL);
    g_signal_connect_after(clock, "layout", G_CALLBACK(tailscode_soak_layout_done), NULL);
    g_signal_connect_after(clock, "paint", G_CALLBACK(tailscode_soak_paint_done), NULL);
    return TRUE;
}

static int tailscode_soak_compare(const void *left, const void *right) {
    gint64 a = *(const gint64 *)left, b = *(const gint64 *)right;
    return (a > b) - (a < b);
}

void tailscode_soak_read(TailscodeSoakSample *out) {
    out->pending = atomic_load(&tailscode_soak_pending);
    out->pending_max = atomic_exchange(&tailscode_soak_pending_max, out->pending);
    out->parses = atomic_load(&tailscode_soak_parses);
    out->parse_hits = atomic_load(&tailscode_soak_parse_hits);
    out->tick_runs = atomic_load(&tailscode_soak_tick_runs);
    out->frames = atomic_load(&tailscode_soak_frames);
    out->frame_us = atomic_load(&tailscode_soak_cycle_us);
    out->frame_max_us = atomic_exchange(&tailscode_soak_cycle_max_us, 0);
    out->layout_us = atomic_load(&tailscode_soak_layout_us);
    out->paint_us = atomic_load(&tailscode_soak_paint_us);
    g_mutex_lock(&tailscode_soak_lock);
    int count = tailscode_soak_lag_count;
    gint64 *lags = g_memdup2(tailscode_soak_lags, sizeof(gint64) * (count > 0 ? count : 1));
    tailscode_soak_lag_count = 0;
    gint64 stalled = tailscode_soak_lag_last ? g_get_monotonic_time() - tailscode_soak_lag_last - 100000 : 0;
    g_mutex_unlock(&tailscode_soak_lock);
    qsort(lags, count, sizeof(gint64), tailscode_soak_compare);
    out->lag_samples = count;
    out->lag50_ms = count ? lags[count / 2] / 1000.0 : 0;
    out->lag95_ms = count ? lags[MIN(count - 1, (count * 95) / 100)] / 1000.0 : 0;
    double worst = count ? lags[count - 1] / 1000.0 : 0;
    out->lag_max_ms = MAX(worst, stalled / 1000.0);
    g_free(lags);
}

void tailscode_after(guint ms, void (*handler)(void *), void *data) {
    TailscodeIdle *box = g_new0(TailscodeIdle, 1);
    box->handler = handler;
    box->data = data;
    g_timeout_add(ms, tailscode_idle_trampoline, box);
}

typedef struct {
    void (*setup)(GtkListItem *, void *);
    void (*bind)(GtkListItem *, void *);
    void *data;
} TailscodeFactory;

static void tailscode_factory_setup(
    GtkSignalListItemFactory *factory, GtkListItem *item, gpointer raw) {
    (void)factory;
    TailscodeFactory *box = raw;
    box->setup(item, box->data);
}

static void tailscode_factory_bind(
    GtkSignalListItemFactory *factory, GtkListItem *item, gpointer raw) {
    (void)factory;
    TailscodeFactory *box = raw;
    box->bind(item, box->data);
}

GtkListItemFactory *tailscode_make_factory(
    void (*setup)(GtkListItem *, void *),
    void (*bind)(GtkListItem *, void *),
    void *data) {
    TailscodeFactory *box = g_new0(TailscodeFactory, 1);
    box->setup = setup;
    box->bind = bind;
    box->data = data;
    GtkListItemFactory *factory = gtk_signal_list_item_factory_new();
    g_signal_connect_data(
        factory, "setup", G_CALLBACK(tailscode_factory_setup), box, NULL, 0);
    g_signal_connect_data(
        factory, "bind", G_CALLBACK(tailscode_factory_bind), box, NULL, 0);
    return factory;
}

typedef struct {
    void (*handler)(guint keyval, guint state, void *);
    void *data;
} TailscodeKeyRelease;

/// Everyone on a widget who asked for keys being let go, and the last one they were told of.
typedef struct {
    GArray *handlers;
    guint keycode;
    guint32 time;
} TailscodeKeyReleases;

static void tailscode_key_releases_free(gpointer raw) {
    TailscodeKeyReleases *releases = raw;
    for (guint at = 0; at < releases->handlers->len; at++) {
        tailscode_box_release_call(g_array_index(releases->handlers, TailscodeKeyRelease, at).data);
    }
    g_array_unref(releases->handlers);
    g_free(releases);
}

/// The toolkit ends a key's release at whichever controller took its press, so every controller on
/// a widget passes on the ones it hears, and each release is told once. The widget is held for the
/// telling, because what a key let go of may be the very widget the list of handlers hangs on.
static void tailscode_key_let_go(
    GtkEventControllerKey *controller, guint keyval, guint keycode, GdkModifierType state, gpointer unused) {
    (void)unused;
    GtkWidget *widget = gtk_event_controller_get_widget(GTK_EVENT_CONTROLLER(controller));
    TailscodeKeyReleases *releases = widget ? g_object_get_data(G_OBJECT(widget), "tailscode-releases") : NULL;
    if (!releases) return;
    guint32 time = gtk_event_controller_get_current_event_time(GTK_EVENT_CONTROLLER(controller));
    if (time != GDK_CURRENT_TIME && time == releases->time && keycode == releases->keycode) return;
    releases->time = time;
    releases->keycode = keycode;
    g_object_ref(widget);
    for (guint at = 0; at < releases->handlers->len; at++) {
        TailscodeKeyRelease each = g_array_index(releases->handlers, TailscodeKeyRelease, at);
        each.handler(keyval, (guint)state, each.data);
    }
    g_object_unref(widget);
}

typedef struct {
    gboolean (*handler)(guint, guint, void *);
    void *data;
} TailscodeKey;

static gboolean tailscode_key_trampoline(
    GtkEventControllerKey *controller, guint keyval, guint keycode, GdkModifierType state,
    gpointer raw) {
    (void)keycode;
    GtkWidget *listener = gtk_event_controller_get_widget(GTK_EVENT_CONTROLLER(controller));
    if (tailscode_key_settles(listener, keyval, state)) return FALSE;
    TailscodeKey *box = raw;
    return box->handler(keyval, (guint)state, box->data);
}

static void tailscode_key_destroy(gpointer raw, GClosure *closure) {
    (void)closure;
    TailscodeKey *box = raw;
    if (!box) return;
    if (box->data && tailscode_box_release) tailscode_box_release(box->data);
    g_free(box);
}

static void tailscode_connect_key_in(
    GtkPropagationPhase phase, GtkWidget *widget, gboolean (*handler)(guint, guint, void *), void *data) {
    TailscodeKey *box = g_new0(TailscodeKey, 1);
    box->handler = handler;
    box->data = data;
    GtkEventController *controller = gtk_event_controller_key_new();
    gtk_event_controller_set_propagation_phase(controller, phase);
    g_signal_connect_data(
        controller, "key-pressed", G_CALLBACK(tailscode_key_trampoline), box,
        tailscode_key_destroy, 0);
    g_signal_connect(controller, "key-released", G_CALLBACK(tailscode_key_let_go), NULL);
    tailscode_key_replayable(controller);
    gtk_widget_add_controller(widget, controller);
}

void tailscode_connect_key(
    GtkWidget *widget, gboolean (*handler)(guint keyval, guint state, void *), void *data) {
    g_object_set_data(G_OBJECT(widget), "tailscode-keys", GINT_TO_POINTER(1));
    tailscode_connect_key_in(GTK_PHASE_CAPTURE, widget, handler, data);
}

void tailscode_connect_leftover_key(
    GtkWidget *widget, gboolean (*handler)(guint keyval, guint state, void *), void *data) {
    tailscode_connect_key_in(GTK_PHASE_BUBBLE, widget, handler, data);
}

void tailscode_text_tag_style(
    GtkWidget *view, const char *name, double red, double green, double blue, double alpha, gboolean strike) {
    GtkTextBuffer *buffer = gtk_text_view_get_buffer(GTK_TEXT_VIEW(view));
    GtkTextTagTable *table = gtk_text_buffer_get_tag_table(buffer);
    GtkTextTag *tag = gtk_text_tag_table_lookup(table, name);
    if (!tag) tag = gtk_text_buffer_create_tag(buffer, name, NULL);
    GdkRGBA ink = {(float)red, (float)green, (float)blue, (float)alpha};
    g_object_set(tag, "foreground-rgba", &ink, "strikethrough", strike, NULL);
}

void tailscode_text_tag_span(GtkWidget *view, const char *name, int start, int end) {
    GtkTextBuffer *buffer = gtk_text_view_get_buffer(GTK_TEXT_VIEW(view));
    GtkTextIter first, last;
    gtk_text_buffer_get_bounds(buffer, &first, &last);
    gtk_text_buffer_remove_tag_by_name(buffer, name, &first, &last);
    if (end <= start) return;
    GtkTextIter from, to;
    gtk_text_buffer_get_iter_at_offset(buffer, &from, start);
    gtk_text_buffer_get_iter_at_offset(buffer, &to, end);
    gtk_text_buffer_apply_tag_by_name(buffer, name, &from, &to);
}

guint tailscode_modifiers_held(GtkWidget *widget) {
    GdkSeat *seat = gdk_display_get_default_seat(gtk_widget_get_display(widget));
    GdkDevice *keyboard = seat ? gdk_seat_get_keyboard(seat) : NULL;
    return keyboard ? (guint)gdk_device_get_modifier_state(keyboard) : 0;
}

void tailscode_connect_key_release(
    GtkWidget *widget, void (*handler)(guint keyval, guint state, void *), void *data) {
    TailscodeKeyRelease each = {handler, data};
    TailscodeKeyReleases *releases = g_object_get_data(G_OBJECT(widget), "tailscode-releases");
    if (releases) {
        g_array_append_val(releases->handlers, each);
        return;
    }
    releases = g_new0(TailscodeKeyReleases, 1);
    releases->handlers = g_array_new(FALSE, FALSE, sizeof(TailscodeKeyRelease));
    g_array_append_val(releases->handlers, each);
    g_object_set_data_full(G_OBJECT(widget), "tailscode-releases", releases, tailscode_key_releases_free);
    GtkEventController *controller = gtk_event_controller_key_new();
    gtk_event_controller_set_propagation_phase(controller, GTK_PHASE_CAPTURE);
    g_signal_connect(controller, "key-released", G_CALLBACK(tailscode_key_let_go), NULL);
    gtk_widget_add_controller(widget, controller);
}

typedef struct {
    void (*begin)(double, double, void *);
    void (*update)(double, double, void *);
    void (*end)(double, double, void *);
    void (*cancel)(void *);
    void *data;
} TailscodePressDrag;

TAILSCODE_RECORD_DESTROY(tailscode_press_drag_destroy, TailscodePressDrag)

static void tailscode_press_drag_begin(GtkGestureDrag *gesture, double x, double y, gpointer raw) {
    gtk_gesture_set_state(GTK_GESTURE(gesture), GTK_EVENT_SEQUENCE_CLAIMED);
    TailscodePressDrag *box = raw;
    box->begin(x, y, box->data);
}

static void tailscode_press_drag_update(GtkGestureDrag *gesture, double dx, double dy, gpointer raw) {
    (void)gesture;
    TailscodePressDrag *box = raw;
    box->update(dx, dy, box->data);
}

static void tailscode_press_drag_end(GtkGestureDrag *gesture, double dx, double dy, gpointer raw) {
    (void)gesture;
    TailscodePressDrag *box = raw;
    box->end(dx, dy, box->data);
}

static void tailscode_press_drag_cancel(GtkGesture *gesture, GdkEventSequence *sequence, gpointer raw) {
    (void)gesture;
    (void)sequence;
    TailscodePressDrag *box = raw;
    box->cancel(box->data);
}

void tailscode_on_press_drag(
    GtkWidget *widget, void (*begin)(double x, double y, void *), void (*update)(double dx, double dy, void *),
    void (*end)(double dx, double dy, void *), void (*cancel)(void *), void *data) {
    TailscodePressDrag *box = g_new0(TailscodePressDrag, 1);
    box->begin = begin;
    box->update = update;
    box->end = end;
    box->cancel = cancel;
    box->data = data;
    GtkGesture *drag = gtk_gesture_drag_new();
    gtk_gesture_single_set_button(GTK_GESTURE_SINGLE(drag), GDK_BUTTON_PRIMARY);
    gtk_event_controller_set_propagation_phase(GTK_EVENT_CONTROLLER(drag), GTK_PHASE_CAPTURE);
    g_signal_connect(drag, "drag-begin", G_CALLBACK(tailscode_press_drag_begin), box);
    g_signal_connect(drag, "drag-update", G_CALLBACK(tailscode_press_drag_update), box);
    g_signal_connect(drag, "drag-end", G_CALLBACK(tailscode_press_drag_end), box);
    g_signal_connect_data(
        drag, "cancel", G_CALLBACK(tailscode_press_drag_cancel), box,
        tailscode_press_drag_destroy, 0);
    gtk_widget_add_controller(widget, GTK_EVENT_CONTROLLER(drag));
}

typedef struct {
    gboolean (*begin)(double, double, void *);
    void (*update)(double, double, void *);
    void (*end)(double, double, void *);
    void (*cancel)(void *);
    void *data;
} TailscodeShiftDrag;

static gboolean tailscode_shift_drag_held(GtkGestureDrag *gesture) {
    GdkEvent *event = gtk_event_controller_get_current_event(GTK_EVENT_CONTROLLER(gesture));
    if (event == NULL) return FALSE;
    return (gdk_event_get_modifier_state(event) & GDK_SHIFT_MASK) != 0;
}

static void tailscode_shift_drag_begin(GtkGestureDrag *gesture, double x, double y, gpointer raw) {
    TailscodeShiftDrag *box = raw;
    if (!tailscode_shift_drag_held(gesture) || !box->begin(x, y, box->data)) {
        gtk_gesture_set_state(GTK_GESTURE(gesture), GTK_EVENT_SEQUENCE_DENIED);
        return;
    }
    gtk_gesture_set_state(GTK_GESTURE(gesture), GTK_EVENT_SEQUENCE_CLAIMED);
}

static void tailscode_shift_drag_update(GtkGestureDrag *gesture, double dx, double dy, gpointer raw) {
    (void)gesture;
    TailscodeShiftDrag *box = raw;
    box->update(dx, dy, box->data);
}

static void tailscode_shift_drag_end(GtkGestureDrag *gesture, double dx, double dy, gpointer raw) {
    (void)gesture;
    TailscodeShiftDrag *box = raw;
    box->end(dx, dy, box->data);
}

static void tailscode_shift_drag_cancel(GtkGesture *gesture, GdkEventSequence *sequence, gpointer raw) {
    (void)gesture;
    (void)sequence;
    TailscodeShiftDrag *box = raw;
    box->cancel(box->data);
}

static void tailscode_shift_drag_destroy(gpointer raw, GClosure *closure) {
    (void)closure;
    TailscodeShiftDrag *box = raw;
    if (!box) return;
    if (box->data && tailscode_box_release) tailscode_box_release(box->data);
    g_free(box);
}

void tailscode_on_shift_drag(
    GtkWidget *widget, gboolean (*begin)(double x, double y, void *),
    void (*update)(double dx, double dy, void *), void (*end)(double dx, double dy, void *),
    void (*cancel)(void *), void *data) {
    TailscodeShiftDrag *box = g_new0(TailscodeShiftDrag, 1);
    box->begin = begin;
    box->update = update;
    box->end = end;
    box->cancel = cancel;
    box->data = data;
    GtkGesture *drag = gtk_gesture_drag_new();
    gtk_gesture_single_set_button(GTK_GESTURE_SINGLE(drag), GDK_BUTTON_PRIMARY);
    gtk_event_controller_set_propagation_phase(GTK_EVENT_CONTROLLER(drag), GTK_PHASE_CAPTURE);
    g_signal_connect(drag, "drag-begin", G_CALLBACK(tailscode_shift_drag_begin), box);
    g_signal_connect(drag, "drag-update", G_CALLBACK(tailscode_shift_drag_update), box);
    g_signal_connect(drag, "drag-end", G_CALLBACK(tailscode_shift_drag_end), box);
    g_signal_connect_data(
        drag, "cancel", G_CALLBACK(tailscode_shift_drag_cancel), box, tailscode_shift_drag_destroy, 0);
    gtk_widget_add_controller(widget, GTK_EVENT_CONTROLLER(drag));
}

typedef struct {
    gboolean (*begin)(void *);
    void (*moved)(double, double, void *);
    void *data;
    int state;
} TailscodeDragPan;

static void tailscode_drag_pan_begin(GtkGestureDrag *drag, double x, double y, gpointer raw) {
    (void)drag;
    (void)x;
    (void)y;
    ((TailscodeDragPan *)raw)->state = 0;
}

static void tailscode_drag_pan_update(GtkGestureDrag *drag, double dx, double dy, gpointer raw) {
    TailscodeDragPan *box = raw;
    if (box->state == 0 && ABS(dx) + ABS(dy) > 6) {
        box->state = box->begin(box->data) ? 1 : 2;
        gtk_gesture_set_state(
            GTK_GESTURE(drag), box->state == 1 ? GTK_EVENT_SEQUENCE_CLAIMED : GTK_EVENT_SEQUENCE_DENIED);
    }
    if (box->state == 1) box->moved(dx, dy, box->data);
}

static void tailscode_drag_pan_destroy(gpointer raw, GClosure *closure) {
    (void)closure;
    TailscodeDragPan *box = raw;
    if (!box) return;
    if (box->data && tailscode_box_release) tailscode_box_release(box->data);
    g_free(box);
}

void tailscode_on_drag_pan(
    GtkWidget *widget, gboolean (*begin)(void *), void (*moved)(double dx, double dy, void *), void *data) {
    TailscodeDragPan *box = g_new0(TailscodeDragPan, 1);
    box->begin = begin;
    box->moved = moved;
    box->data = data;
    GtkGesture *drag = gtk_gesture_drag_new();
    gtk_gesture_single_set_button(GTK_GESTURE_SINGLE(drag), GDK_BUTTON_PRIMARY);
    gtk_event_controller_set_propagation_phase(GTK_EVENT_CONTROLLER(drag), GTK_PHASE_CAPTURE);
    g_signal_connect(drag, "drag-begin", G_CALLBACK(tailscode_drag_pan_begin), box);
    g_signal_connect_data(
        drag, "drag-update", G_CALLBACK(tailscode_drag_pan_update), box, tailscode_drag_pan_destroy, 0);
    gtk_widget_add_controller(widget, GTK_EVENT_CONTROLLER(drag));
}

typedef struct {
    gboolean (*handler)(double, void *);
    void *data;
} TailscodeScroll;

static gboolean tailscode_scroll_trampoline(
    GtkEventControllerScroll *controller, double dx, double dy, gpointer raw) {
    (void)controller;
    (void)dx;
    TailscodeScroll *box = raw;
    return box->handler(dy, box->data);
}

static void tailscode_scroll_destroy(gpointer raw, GClosure *closure) {
    (void)closure;
    TailscodeScroll *box = raw;
    if (!box) return;
    if (box->data && tailscode_box_release) tailscode_box_release(box->data);
    g_free(box);
}

void tailscode_connect_scroll(
    GtkWidget *widget, gboolean (*handler)(double dy, void *), void *data) {
    TailscodeScroll *box = g_new0(TailscodeScroll, 1);
    box->handler = handler;
    box->data = data;
    GtkEventController *controller = gtk_event_controller_scroll_new(
        GTK_EVENT_CONTROLLER_SCROLL_VERTICAL | GTK_EVENT_CONTROLLER_SCROLL_DISCRETE);
    gtk_event_controller_set_propagation_phase(controller, GTK_PHASE_CAPTURE);
    g_signal_connect_data(
        controller, "scroll", G_CALLBACK(tailscode_scroll_trampoline), box,
        tailscode_scroll_destroy, 0);
    gtk_widget_add_controller(widget, controller);
}

typedef struct {
    void (*handler)(int, void *);
    void *data;
} TailscodePointerButton;

static void tailscode_pointer_button_pressed(
    GtkGestureClick *gesture, gint n_press, gdouble x, gdouble y, gpointer raw) {
    (void)n_press;
    (void)x;
    (void)y;
    TailscodePointerButton *box = raw;
    guint button = gtk_gesture_single_get_current_button(GTK_GESTURE_SINGLE(gesture));
    if (button < 8) return;
    gtk_gesture_set_state(GTK_GESTURE(gesture), GTK_EVENT_SEQUENCE_CLAIMED);
    box->handler((int)button, box->data);
}

static void tailscode_pointer_button_destroy(gpointer raw, GClosure *closure) {
    (void)closure;
    TailscodePointerButton *box = raw;
    if (!box) return;
    if (box->data && tailscode_box_release) tailscode_box_release(box->data);
    g_free(box);
}

void tailscode_connect_pointer_buttons(
    GtkWidget *widget, void (*handler)(int button, void *), void *data) {
    TailscodePointerButton *box = g_new0(TailscodePointerButton, 1);
    box->handler = handler;
    box->data = data;
    GtkGesture *click = gtk_gesture_click_new();
    gtk_gesture_single_set_button(GTK_GESTURE_SINGLE(click), 0);
    gtk_event_controller_set_propagation_phase(GTK_EVENT_CONTROLLER(click), GTK_PHASE_CAPTURE);
    g_signal_connect_data(
        click, "pressed", G_CALLBACK(tailscode_pointer_button_pressed), box,
        tailscode_pointer_button_destroy, 0);
    gtk_widget_add_controller(widget, GTK_EVENT_CONTROLLER(click));
}

gboolean tailscode_is_page(GtkWidget *widget) {
    return g_type_is_a(G_TYPE_FROM_INSTANCE(widget), g_type_from_name("WebKitWebView"));
}

static const char *tailscode_filling_key = "tailscode-fills-the-screen";

gboolean tailscode_page_fills_screen(GtkWidget *page) {
    return g_object_get_data(G_OBJECT(page), tailscode_filling_key) != NULL;
}

gboolean tailscode_focus_is_editable(GtkWidget *root) {
    GtkRoot *window = gtk_widget_get_root(root);
    if (!window) return FALSE;
    GtkWidget *focus = gtk_root_get_focus(window);
    if (!focus || GTK_IS_LIST_BOX_ROW(focus)) return FALSE;
    if (GTK_IS_TEXT_VIEW(focus)) return gtk_text_view_get_editable(GTK_TEXT_VIEW(focus));
    if (GTK_IS_EDITABLE(focus)) return gtk_editable_get_editable(GTK_EDITABLE(focus));
    return tailscode_is_page(focus);
}

GdkTexture *tailscode_texture_from_bytes(const void *data, gsize len) {
    GBytes *bytes = g_bytes_new(data, len);
    GdkTexture *texture = gdk_texture_new_from_bytes(bytes, NULL);
    g_bytes_unref(bytes);
    return texture;
}

static GdkPixbuf *tailscode_pixbuf_from_bytes(const void *data, gsize len, GError **error) {
    GdkPixbufLoader *loader = gdk_pixbuf_loader_new();
    if (!gdk_pixbuf_loader_write(loader, data, len, error)) {
        g_object_unref(loader);
        return NULL;
    }
    if (!gdk_pixbuf_loader_close(loader, error)) {
        g_object_unref(loader);
        return NULL;
    }
    GdkPixbuf *pixbuf = gdk_pixbuf_loader_get_pixbuf(loader);
    if (pixbuf) g_object_ref(pixbuf);
    g_object_unref(loader);
    return pixbuf;
}

static gboolean tailscode_pixbuf_is_clear_anywhere(GdkPixbuf *pixbuf) {
    if (!gdk_pixbuf_get_has_alpha(pixbuf) || gdk_pixbuf_get_n_channels(pixbuf) != 4) return FALSE;
    const guchar *pixels = gdk_pixbuf_read_pixels(pixbuf);
    int width = gdk_pixbuf_get_width(pixbuf);
    int height = gdk_pixbuf_get_height(pixbuf);
    int stride = gdk_pixbuf_get_rowstride(pixbuf);
    for (int y = 0; y < height; y++) {
        const guchar *row = pixels + (gsize)y * stride;
        for (int x = 0; x < width; x++)
            if (row[x * 4 + 3] != 255) return TRUE;
    }
    return FALSE;
}

/// Any picture this desktop can open, written once more as one every image library reads: a PNG where
/// something shows through it, else a JPEG, upright and with no side longer than `longest`. The caller
/// frees it with g_free.
void *tailscode_picture_redrawn(const void *data, gsize len, int longest, gsize *written) {
    *written = 0;
    GdkPixbuf *opened = tailscode_pixbuf_from_bytes(data, len, NULL);
    if (!opened) return NULL;
    GdkPixbuf *picture = gdk_pixbuf_apply_embedded_orientation(opened);
    g_object_unref(opened);
    if (!picture) return NULL;
    int width = gdk_pixbuf_get_width(picture);
    int height = gdk_pixbuf_get_height(picture);
    int side = MAX(width, height);
    if (side > longest) {
        double scale = (double)longest / side;
        GdkPixbuf *smaller = gdk_pixbuf_scale_simple(
            picture, MAX(1, (int)(width * scale)), MAX(1, (int)(height * scale)), GDK_INTERP_BILINEAR);
        g_object_unref(picture);
        if (!smaller) return NULL;
        picture = smaller;
    }
    gchar *buffer = NULL;
    gboolean kept = tailscode_pixbuf_is_clear_anywhere(picture)
        ? gdk_pixbuf_save_to_buffer(picture, &buffer, written, "png", NULL, NULL)
        : gdk_pixbuf_save_to_buffer(picture, &buffer, written, "jpeg", NULL, "quality", "92", NULL);
    g_object_unref(picture);
    if (kept) return buffer;
    *written = 0;
    return NULL;
}

GdkPixbuf *tailscode_pixbuf_from_jpeg(const void *data, gsize len) {
    return tailscode_pixbuf_from_bytes(data, len, NULL);
}

GdkTexture *tailscode_texture_from_pixbuf(GdkPixbuf *pixbuf) {
    if (!pixbuf) return NULL;
    return gdk_texture_new_for_pixbuf(pixbuf);
}

#define TAILSCODE_SURFACE_KEY "tailscode-preview-surface"

/// The pixels of a texture as cairo's own surface. ARGB32 is premultiplied BGRA on little-endian,
/// which is exactly `GDK_MEMORY_DEFAULT`, so the download is a straight row copy and the surface
/// can later be wrapped by a memory texture without converting anything.
static cairo_surface_t *tailscode_surface_from_texture(GdkTexture *texture) {
    int width = gdk_texture_get_width(texture);
    int height = gdk_texture_get_height(texture);
    cairo_surface_t *surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, width, height);
    if (cairo_surface_status(surface) != CAIRO_STATUS_SUCCESS) {
        cairo_surface_destroy(surface);
        return NULL;
    }
    cairo_surface_flush(surface);
    gdk_texture_download(
        texture, cairo_image_surface_get_data(surface),
        (gsize)cairo_image_surface_get_stride(surface));
    cairo_surface_mark_dirty(surface);
    return surface;
}

/// The same conversion for a decoder that only gives pixbufs: straight RGB(A) in, premultiplied
/// native-endian ARGB out.
static cairo_surface_t *tailscode_surface_from_pixbuf(GdkPixbuf *pixbuf) {
    int width = gdk_pixbuf_get_width(pixbuf);
    int height = gdk_pixbuf_get_height(pixbuf);
    int channels = gdk_pixbuf_get_n_channels(pixbuf);
    if ((channels != 3 && channels != 4) || gdk_pixbuf_get_bits_per_sample(pixbuf) != 8)
        return NULL;
    cairo_surface_t *surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, width, height);
    if (cairo_surface_status(surface) != CAIRO_STATUS_SUCCESS) {
        cairo_surface_destroy(surface);
        return NULL;
    }
    cairo_surface_flush(surface);
    const guchar *pixels = gdk_pixbuf_read_pixels(pixbuf);
    int src_stride = gdk_pixbuf_get_rowstride(pixbuf);
    guchar *out = cairo_image_surface_get_data(surface);
    int stride = cairo_image_surface_get_stride(surface);
    for (int row = 0; row < height; row++) {
        const guchar *from = pixels + (gsize)row * (gsize)src_stride;
        guint32 *to = (guint32 *)(out + (gsize)row * (gsize)stride);
        for (int col = 0; col < width; col++) {
            guint32 red = from[0], green = from[1], blue = from[2];
            guint32 alpha = channels == 4 ? from[3] : 0xff;
            if (alpha != 0xff) {
                red = (red * alpha + 127) / 255;
                green = (green * alpha + 127) / 255;
                blue = (blue * alpha + 127) / 255;
            }
            to[col] = (alpha << 24) | (red << 16) | (green << 8) | blue;
            from += channels;
        }
    }
    cairo_surface_mark_dirty(surface);
    return surface;
}

/// `source` scaled to `width` by `height` with cairo's box-averaging filter for reductions, edges
/// padded so the border does not fade into transparency. NULL when the target cannot be made.
static cairo_surface_t *tailscode_surface_scaled(
    cairo_surface_t *source, int source_width, int source_height, int width, int height) {
    cairo_surface_t *out = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, width, height);
    if (cairo_surface_status(out) != CAIRO_STATUS_SUCCESS) {
        cairo_surface_destroy(out);
        return NULL;
    }
    cairo_t *cr = cairo_create(out);
    cairo_scale(cr, (double)width / (double)source_width, (double)height / (double)source_height);
    cairo_set_source_surface(cr, source, 0, 0);
    cairo_pattern_set_filter(cairo_get_source(cr), CAIRO_FILTER_GOOD);
    cairo_pattern_set_extend(cairo_get_source(cr), CAIRO_EXTEND_PAD);
    cairo_set_operator(cr, CAIRO_OPERATOR_SOURCE);
    cairo_paint(cr);
    cairo_destroy(cr);
    cairo_surface_flush(out);
    return out;
}

/// A memory texture over the surface's own bytes, with the surface attached to it. The bytes are
/// shared, never copied: the texture's `GBytes` holds a reference to the surface, so the pixels
/// live exactly as long as the texture or any picture widget drawing from the attached surface.
/// Consumes the caller's reference to `surface`.
static GdkTexture *tailscode_texture_over_surface(cairo_surface_t *surface) {
    int width = cairo_image_surface_get_width(surface);
    int height = cairo_image_surface_get_height(surface);
    int stride = cairo_image_surface_get_stride(surface);
    GBytes *bytes = g_bytes_new_with_free_func(
        cairo_image_surface_get_data(surface), (gsize)stride * (gsize)height,
        (GDestroyNotify)cairo_surface_destroy, cairo_surface_reference(surface));
    GdkTexture *texture =
        gdk_memory_texture_new(width, height, GDK_MEMORY_DEFAULT, bytes, (gsize)stride);
    g_bytes_unref(bytes);
    g_object_set_data_full(
        G_OBJECT(texture), TAILSCODE_SURFACE_KEY, surface, (GDestroyNotify)cairo_surface_destroy);
    return texture;
}

/// The surface a texture's picture widgets draw from under the cairo renderer: the one attached
/// when the preview was made, or, for a texture some other caller built, a download made once
/// and attached so every later widget shares it. Main thread only for that fallback.
static cairo_surface_t *tailscode_texture_surface(GdkTexture *texture) {
    cairo_surface_t *surface = g_object_get_data(G_OBJECT(texture), TAILSCODE_SURFACE_KEY);
    if (surface) return surface;
    surface = tailscode_surface_from_texture(texture);
    if (!surface) return NULL;
    g_object_set_data_full(
        G_OBJECT(texture), TAILSCODE_SURFACE_KEY, surface, (GDestroyNotify)cairo_surface_destroy);
    return surface;
}

/// Decodes on the calling thread, which is a worker: GTK's own loaders first (PNG, JPEG and TIFF
/// are built in, so no sandboxed loader process is spawned per image the way gdk-pixbuf's glycin
/// route does), then gdk-pixbuf for what GTK cannot read. The pixels are downloaded once into a
/// premultiplied cairo surface and, past `max_dim`, reduced into a surface of the final size, so
/// peak memory is bounded and what is returned is the preview itself — a memory texture over that
/// surface's bytes, which picture widgets share instead of copying.
GdkTexture *tailscode_texture_scaled(
    const void *data, gsize len, int max_dim, int *out_orig_w, int *out_orig_h) {
    GBytes *bytes = g_bytes_new_static(data, len);
    GdkTexture *decoded = gdk_texture_new_from_bytes(bytes, NULL);
    g_bytes_unref(bytes);
    cairo_surface_t *surface = NULL;
    if (decoded) {
        surface = tailscode_surface_from_texture(decoded);
        g_object_unref(decoded);
    } else {
        GError *error = NULL;
        GdkPixbuf *pixbuf = tailscode_pixbuf_from_bytes(data, len, &error);
        g_clear_error(&error);
        if (!pixbuf) return NULL;
        surface = tailscode_surface_from_pixbuf(pixbuf);
        g_object_unref(pixbuf);
    }
    if (!surface) return NULL;
    int width = cairo_image_surface_get_width(surface);
    int height = cairo_image_surface_get_height(surface);
    if (out_orig_w) *out_orig_w = width;
    if (out_orig_h) *out_orig_h = height;
    if (max_dim > 0 && (width > max_dim || height > max_dim)) {
        double scale = (double)max_dim / (width > height ? width : height);
        cairo_surface_t *reduced = tailscode_surface_scaled(
            surface, width, height, MAX(1, (int)(width * scale)), MAX(1, (int)(height * scale)));
        cairo_surface_destroy(surface);
        if (!reduced) return NULL;
        surface = reduced;
    }
    return tailscode_texture_over_surface(surface);
}

gboolean tailscode_texture_held_elsewhere(GdkTexture *texture) {
    return g_atomic_int_get(&G_OBJECT(texture)->ref_count) > 1;
}

static atomic_int tailscode_picture_gpu = 0;

void tailscode_set_picture_renderer(const char *name) {
    int gpu = name != NULL && strstr(name, "Cairo") == NULL;
    atomic_store_explicit(&tailscode_picture_gpu, gpu, memory_order_relaxed);
}

#define TAILSCODE_TYPE_SURFACE_PAINTABLE (tailscode_surface_paintable_get_type())
G_DECLARE_FINAL_TYPE(
    TailscodeSurfacePaintable, tailscode_surface_paintable, TAILSCODE, SURFACE_PAINTABLE, GObject)

/// A picture drawn from a shared preview texture. Under a GPU renderer the texture is appended as
/// a scaled texture node, which GSK uploads once and caches by the texture's identity. Under the
/// cairo renderer a texture node is downloaded again on every render pass — even fully outside
/// the damage clip, because the download happens before cairo ever sees the paint — so every
/// animation anywhere in the window costs a full copy of every picture in the scene, every frame;
/// there the picture is a cairo node replaying against the one surface the texture carries, where
/// clipped-out is free. Neither path copies pixels per widget.
struct _TailscodeSurfacePaintable {
    GObject parent_instance;
    GdkTexture *texture;
    int width, height;
    int intrinsic_width, intrinsic_height;
};

static void tailscode_surface_paintable_snapshot(
    GdkPaintable *paintable, GdkSnapshot *snapshot, double width, double height) {
    TailscodeSurfacePaintable *self = TAILSCODE_SURFACE_PAINTABLE(paintable);
    if (!self->texture || self->width <= 0 || self->height <= 0) return;
    graphene_rect_t bounds = GRAPHENE_RECT_INIT(0, 0, (float)width, (float)height);
    if (atomic_load_explicit(&tailscode_picture_gpu, memory_order_relaxed)) {
        tailscode_snap_texture(GTK_SNAPSHOT(snapshot), self->texture, 0, 0, width, height);
        return;
    }
    cairo_surface_t *surface = tailscode_texture_surface(self->texture);
    if (!surface) return;
    cairo_t *cr = gtk_snapshot_append_cairo(GTK_SNAPSHOT(snapshot), &bounds);
    cairo_scale(cr, width / (double)self->width, height / (double)self->height);
    cairo_set_source_surface(cr, surface, 0, 0);
    cairo_pattern_set_filter(cairo_get_source(cr), CAIRO_FILTER_GOOD);
    cairo_paint(cr);
    cairo_destroy(cr);
}

static int tailscode_surface_paintable_intrinsic_width(GdkPaintable *paintable) {
    TailscodeSurfacePaintable *self = TAILSCODE_SURFACE_PAINTABLE(paintable);
    return self->intrinsic_width > 0 ? self->intrinsic_width : self->width;
}

static int tailscode_surface_paintable_intrinsic_height(GdkPaintable *paintable) {
    TailscodeSurfacePaintable *self = TAILSCODE_SURFACE_PAINTABLE(paintable);
    return self->intrinsic_height > 0 ? self->intrinsic_height : self->height;
}

static double tailscode_surface_paintable_intrinsic_aspect(GdkPaintable *paintable) {
    TailscodeSurfacePaintable *self = TAILSCODE_SURFACE_PAINTABLE(paintable);
    return self->height > 0 ? (double)self->width / (double)self->height : 0.0;
}

static GdkPaintableFlags tailscode_surface_paintable_flags(GdkPaintable *paintable) {
    (void)paintable;
    return GDK_PAINTABLE_STATIC_SIZE | GDK_PAINTABLE_STATIC_CONTENTS;
}

static void tailscode_surface_paintable_iface_init(GdkPaintableInterface *iface) {
    iface->snapshot = tailscode_surface_paintable_snapshot;
    iface->get_intrinsic_width = tailscode_surface_paintable_intrinsic_width;
    iface->get_intrinsic_height = tailscode_surface_paintable_intrinsic_height;
    iface->get_intrinsic_aspect_ratio = tailscode_surface_paintable_intrinsic_aspect;
    iface->get_flags = tailscode_surface_paintable_flags;
}

G_DEFINE_TYPE_WITH_CODE(
    TailscodeSurfacePaintable, tailscode_surface_paintable, G_TYPE_OBJECT,
    G_IMPLEMENT_INTERFACE(GDK_TYPE_PAINTABLE, tailscode_surface_paintable_iface_init))

static void tailscode_surface_paintable_finalize(GObject *object) {
    TailscodeSurfacePaintable *self = TAILSCODE_SURFACE_PAINTABLE(object);
    g_clear_object(&self->texture);
    G_OBJECT_CLASS(tailscode_surface_paintable_parent_class)->finalize(object);
}

static void tailscode_surface_paintable_class_init(TailscodeSurfacePaintableClass *class) {
    G_OBJECT_CLASS(class)->finalize = tailscode_surface_paintable_finalize;
}

static void tailscode_surface_paintable_init(TailscodeSurfacePaintable *self) {
    (void)self;
}

/// A picture over `texture` that already knows the size it is to be laid out at. A paintable that
/// declares a static size may never announce a change of it, so the size is decided before the
/// picture first reads it, never corrected afterwards.
static GtkWidget *tailscode_picture_with_intrinsic(GdkTexture *texture, int width, int height) {
    TailscodeSurfacePaintable *paintable =
        g_object_new(TAILSCODE_TYPE_SURFACE_PAINTABLE, NULL);
    paintable->width = gdk_texture_get_width(texture);
    paintable->height = gdk_texture_get_height(texture);
    paintable->intrinsic_width = width;
    paintable->intrinsic_height = height;
    paintable->texture = g_object_ref(texture);
    GtkWidget *picture = gtk_picture_new_for_paintable(GDK_PAINTABLE(paintable));
    g_object_unref(paintable);
    gtk_picture_set_content_fit(GTK_PICTURE(picture), GTK_CONTENT_FIT_SCALE_DOWN);
    gtk_picture_set_can_shrink(GTK_PICTURE(picture), TRUE);
    return picture;
}

GtkWidget *tailscode_picture_for_texture(GdkTexture *texture) {
    return tailscode_picture_with_intrinsic(texture, 0, 0);
}

GtkWidget *tailscode_picture_for_texture_sized(GdkTexture *texture, int width, int height) {
    return tailscode_picture_with_intrinsic(texture, width, height);
}

static gboolean (*tailscode_label_link_hook)(const char *uri) = NULL;

void tailscode_label_set_link_hook(gboolean (*hook)(const char *uri)) {
    tailscode_label_link_hook = hook;
}

static gboolean tailscode_label_link_activated(GtkLabel *label, const char *uri, gpointer data) {
    (void)data;
    if (uri == NULL || *uri == '\0') { return TRUE; }
    if (tailscode_label_link_hook != NULL && tailscode_label_link_hook(uri)) { return TRUE; }
    GtkRoot *root = gtk_widget_get_root(GTK_WIDGET(label));
    GtkWindow *parent = GTK_IS_WINDOW(root) ? GTK_WINDOW(root) : NULL;
    GtkUriLauncher *launcher = gtk_uri_launcher_new(uri);
    gtk_uri_launcher_launch(launcher, parent, NULL, NULL, NULL);
    g_object_unref(launcher);
    return TRUE;
}

void tailscode_label_open_links(GtkWidget *label) {
    g_signal_connect(label, "activate-link", G_CALLBACK(tailscode_label_link_activated), NULL);
}

void tailscode_open_uri(GtkWidget *anchor, const char *uri) {
    if (uri == NULL || *uri == '\0') { return; }
    tailscode_export_display_env();
    GtkWindow *parent = NULL;
    if (anchor != NULL) {
        GtkRoot *root = gtk_widget_get_root(anchor);
        parent = GTK_IS_WINDOW(root) ? GTK_WINDOW(root) : NULL;
    }
    GtkUriLauncher *launcher = gtk_uri_launcher_new(uri);
    gtk_uri_launcher_launch(launcher, parent, NULL, NULL, NULL);
    g_object_unref(launcher);
}

void tailscode_export_display_env(void) {
    const char *x11 = g_getenv("DISPLAY");
    const char *wayland = g_getenv("WAYLAND_DISPLAY");
    if ((x11 != NULL && *x11 != '\0') || (wayland != NULL && *wayland != '\0')) { return; }
    GdkDisplay *display = gdk_display_get_default();
    if (display == NULL) { return; }
    const char *name = gdk_display_get_name(display);
    if (name == NULL || *name == '\0') { return; }
    g_setenv(name[0] == ':' ? "DISPLAY" : "WAYLAND_DISPLAY", name, FALSE);
}

int tailscode_texture_width(GdkTexture *texture) {
    return gdk_texture_get_width(texture);
}

int tailscode_texture_height(GdkTexture *texture) {
    return gdk_texture_get_height(texture);
}

typedef struct {
    void (*handler)(const char *const *paths, int count, void *data);
    void *data;
} TailscodeFileOpen;

static void tailscode_file_open_done(GObject *source, GAsyncResult *result, gpointer raw) {
    TailscodeFileOpen *box = raw;
    GListModel *files =
        gtk_file_dialog_open_multiple_finish(GTK_FILE_DIALOG(source), result, NULL);
    if (!files) {
        box->handler(NULL, 0, box->data);
        g_free(box);
        return;
    }
    guint total = g_list_model_get_n_items(files);
    char **paths = g_new0(char *, total ? total : 1);
    int count = 0;
    for (guint i = 0; i < total; i++) {
        GFile *file = g_list_model_get_item(files, i);
        char *path = g_file_get_path(file);
        if (path) paths[count++] = path;
        g_object_unref(file);
    }
    g_object_unref(files);
    box->handler((const char *const *)paths, count, box->data);
    for (int i = 0; i < count; i++) g_free(paths[i]);
    g_free(paths);
    g_free(box);
}

void tailscode_file_open(
    GtkWindow *parent, void (*handler)(const char *const *paths, int count, void *data),
    void *data) {
    TailscodeFileOpen *box = g_new0(TailscodeFileOpen, 1);
    box->handler = handler;
    box->data = data;
    GtkFileDialog *dialog = gtk_file_dialog_new();
    gtk_file_dialog_open_multiple(dialog, parent, NULL, tailscode_file_open_done, box);
    g_object_unref(dialog);
}

typedef struct {
    void (*handler)(const char *path, void *data);
    void *data;
} TailscodeFolderPick;

static void tailscode_folder_pick_done(GObject *source, GAsyncResult *result, gpointer raw) {
    TailscodeFolderPick *box = raw;
    GFile *folder = gtk_file_dialog_select_folder_finish(GTK_FILE_DIALOG(source), result, NULL);
    if (!folder) {
        box->handler(NULL, box->data);
        g_free(box);
        return;
    }
    char *path = g_file_get_path(folder);
    box->handler(path, box->data);
    g_free(path);
    g_object_unref(folder);
    g_free(box);
}

void tailscode_select_folder(
    GtkWindow *parent, const char *initial,
    void (*handler)(const char *path, void *data), void *data) {
    TailscodeFolderPick *box = g_new0(TailscodeFolderPick, 1);
    box->handler = handler;
    box->data = data;
    GtkFileDialog *dialog = gtk_file_dialog_new();
    if (initial && *initial) {
        GFile *folder = g_file_new_for_path(initial);
        gtk_file_dialog_set_initial_folder(dialog, folder);
        g_object_unref(folder);
    }
    gtk_file_dialog_select_folder(dialog, parent, NULL, tailscode_folder_pick_done, box);
    g_object_unref(dialog);
}

typedef struct {
    void (*handler)(const void *bytes, gsize len, const char *mime, void *data);
    void *data;
    GdkClipboard *clipboard;
    char *mime;
} TailscodeClipboardRead;

static const char *const tailscode_clipboard_picture_mimes[] = {
    "image/png", "image/jpeg", "image/webp", "image/gif", NULL};

static void tailscode_clipboard_read_finish(TailscodeClipboardRead *box, GBytes *bytes) {
    gsize len = 0;
    const void *raw = bytes ? g_bytes_get_data(bytes, &len) : NULL;
    box->handler(len > 0 ? raw : NULL, len, box->mime ? box->mime : "image/png", box->data);
    if (bytes) g_bytes_unref(bytes);
    g_object_unref(box->clipboard);
    g_free(box->mime);
    g_free(box);
}

static void tailscode_clipboard_png_encode(
    GTask *task, gpointer source, gpointer texture, GCancellable *cancellable) {
    g_task_return_pointer(
        task, gdk_texture_save_to_png_bytes(GDK_TEXTURE(texture)), (GDestroyNotify)g_bytes_unref);
}

static void tailscode_clipboard_png_done(GObject *source, GAsyncResult *result, gpointer raw) {
    tailscode_clipboard_read_finish(raw, g_task_propagate_pointer(G_TASK(result), NULL));
}

static void tailscode_clipboard_texture_done(GObject *source, GAsyncResult *result, gpointer raw) {
    TailscodeClipboardRead *box = raw;
    GdkTexture *texture =
        gdk_clipboard_read_texture_finish(GDK_CLIPBOARD(source), result, NULL);
    if (!texture) {
        tailscode_clipboard_read_finish(box, NULL);
        return;
    }
    g_free(box->mime);
    box->mime = g_strdup("image/png");
    GTask *task = g_task_new(NULL, NULL, tailscode_clipboard_png_done, box);
    g_task_set_task_data(task, texture, g_object_unref);
    g_task_run_in_thread(task, tailscode_clipboard_png_encode);
    g_object_unref(task);
}

static void tailscode_clipboard_read_texture(TailscodeClipboardRead *box) {
    gdk_clipboard_read_texture_async(box->clipboard, NULL, tailscode_clipboard_texture_done, box);
}

static gboolean tailscode_clipboard_bytes_are(GBytes *bytes, const char *mime) {
    gsize len = 0;
    const guchar *b = g_bytes_get_data(bytes, &len);
    if (!b) return FALSE;
    if (g_strcmp0(mime, "image/png") == 0)
        return len >= 8 && memcmp(b, "\x89PNG\r\n\x1a\n", 8) == 0;
    if (g_strcmp0(mime, "image/jpeg") == 0)
        return len >= 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF;
    if (g_strcmp0(mime, "image/gif") == 0) return len >= 4 && memcmp(b, "GIF8", 4) == 0;
    if (g_strcmp0(mime, "image/webp") == 0)
        return len >= 12 && memcmp(b, "RIFF", 4) == 0 && memcmp(b + 8, "WEBP", 4) == 0;
    return FALSE;
}

static void tailscode_clipboard_spliced(GObject *source, GAsyncResult *result, gpointer raw) {
    TailscodeClipboardRead *box = raw;
    GOutputStream *sink = G_OUTPUT_STREAM(source);
    GBytes *bytes = NULL;
    if (g_output_stream_splice_finish(sink, result, NULL) > 0) {
        bytes = g_memory_output_stream_steal_as_bytes(G_MEMORY_OUTPUT_STREAM(sink));
    }
    g_object_unref(sink);
    if (bytes && !tailscode_clipboard_bytes_are(bytes, box->mime)) {
        g_bytes_unref(bytes);
        bytes = NULL;
    }
    if (!bytes) {
        tailscode_clipboard_read_texture(box);
        return;
    }
    tailscode_clipboard_read_finish(box, bytes);
}

static void tailscode_clipboard_raw_done(GObject *source, GAsyncResult *result, gpointer raw) {
    TailscodeClipboardRead *box = raw;
    const char *mime = NULL;
    GInputStream *stream =
        gdk_clipboard_read_finish(GDK_CLIPBOARD(source), result, &mime, NULL);
    if (!stream) {
        tailscode_clipboard_read_texture(box);
        return;
    }
    box->mime = g_strdup(mime);
    GOutputStream *sink = g_memory_output_stream_new_resizable();
    g_output_stream_splice_async(
        sink, stream,
        G_OUTPUT_STREAM_SPLICE_CLOSE_SOURCE | G_OUTPUT_STREAM_SPLICE_CLOSE_TARGET,
        G_PRIORITY_DEFAULT, NULL, tailscode_clipboard_spliced, box);
    g_object_unref(stream);
}

void tailscode_clipboard_read_image(
    void (*handler)(const void *bytes, gsize len, const char *mime, void *data), void *data) {
    GdkDisplay *display = gdk_display_get_default();
    GdkClipboard *clipboard = display ? gdk_display_get_clipboard(display) : NULL;
    if (!clipboard) {
        handler(NULL, 0, "image/png", data);
        return;
    }
    TailscodeClipboardRead *box = g_new0(TailscodeClipboardRead, 1);
    box->handler = handler;
    box->data = data;
    box->clipboard = g_object_ref(clipboard);
    gdk_clipboard_read_async(
        clipboard, (const char **)tailscode_clipboard_picture_mimes, G_PRIORITY_DEFAULT, NULL,
        tailscode_clipboard_raw_done, box);
}

static GdkClipboard *tailscode_clipboard(void) {
    GdkDisplay *display = gdk_display_get_default();
    return display ? gdk_display_get_clipboard(display) : NULL;
}

gboolean tailscode_clipboard_has_files(void) {
    GdkClipboard *clipboard = tailscode_clipboard();
    if (!clipboard) return FALSE;
    GdkContentFormats *formats = gdk_clipboard_get_formats(clipboard);
    if (!formats) return FALSE;
    return gdk_content_formats_contain_gtype(formats, GDK_TYPE_FILE_LIST) ||
           gdk_content_formats_contain_mime_type(formats, "text/uri-list");
}

gboolean tailscode_clipboard_has_image(void) {
    GdkClipboard *clipboard = tailscode_clipboard();
    if (!clipboard) return FALSE;
    GdkContentFormats *formats = gdk_clipboard_get_formats(clipboard);
    if (!formats) return FALSE;
    return gdk_content_formats_contain_gtype(formats, GDK_TYPE_TEXTURE) ||
           gdk_content_formats_contain_mime_type(formats, "image/png") ||
           gdk_content_formats_contain_mime_type(formats, "image/jpeg") ||
           gdk_content_formats_contain_mime_type(formats, "image/webp") ||
           gdk_content_formats_contain_mime_type(formats, "image/gif");
}

gboolean tailscode_clipboard_has_words(void) {
    GdkClipboard *clipboard = tailscode_clipboard();
    if (!clipboard) return FALSE;
    GdkContentFormats *formats = gdk_clipboard_get_formats(clipboard);
    if (!formats) return FALSE;
    return gdk_content_formats_contain_gtype(formats, G_TYPE_STRING) ||
           gdk_content_formats_contain_mime_type(formats, "text/plain;charset=utf-8") ||
           gdk_content_formats_contain_mime_type(formats, "text/plain");
}

typedef struct {
    void (*handler)(const char *const *paths, gsize count, void *data);
    void *data;
} TailscodeFileListRead;

static void tailscode_clipboard_uris_spliced(GObject *source, GAsyncResult *result, gpointer raw) {
    TailscodeFileListRead *box = raw;
    GOutputStream *memory = G_OUTPUT_STREAM(source);
    char **uris = NULL;
    if (g_output_stream_splice_finish(memory, result, NULL) >= 0) {
        GBytes *bytes = g_memory_output_stream_steal_as_bytes(G_MEMORY_OUTPUT_STREAM(memory));
        char *text = g_strndup(g_bytes_get_data(bytes, NULL), g_bytes_get_size(bytes));
        uris = g_uri_list_extract_uris(text);
        g_free(text);
        g_bytes_unref(bytes);
    }
    guint total = uris ? g_strv_length(uris) : 0;
    char **paths = g_new0(char *, total + 1);
    guint found = 0;
    for (guint index = 0; index < total; index++) {
        char *path = g_filename_from_uri(uris[index], NULL, NULL);
        if (path) paths[found++] = path;
    }
    box->handler((const char *const *)paths, found, box->data);
    g_strfreev(paths);
    g_strfreev(uris);
    g_object_unref(memory);
    g_free(box);
}

static void tailscode_clipboard_uris_done(GObject *source, GAsyncResult *result, gpointer raw) {
    TailscodeFileListRead *box = raw;
    GInputStream *stream =
        gdk_clipboard_read_finish(GDK_CLIPBOARD(source), result, NULL, NULL);
    if (!stream) {
        box->handler(NULL, 0, box->data);
        g_free(box);
        return;
    }
    g_output_stream_splice_async(
        g_memory_output_stream_new_resizable(), stream,
        G_OUTPUT_STREAM_SPLICE_CLOSE_SOURCE | G_OUTPUT_STREAM_SPLICE_CLOSE_TARGET,
        G_PRIORITY_DEFAULT, NULL, tailscode_clipboard_uris_spliced, box);
    g_object_unref(stream);
}

/// GTK asks the document portal for the files first and gives up when the portal refuses, which it
/// does for a copy made by a program that never spoke to it. The plain list of addresses is on the
/// clipboard beside it, and is read then.
static void tailscode_clipboard_files_done(GObject *source, GAsyncResult *result, gpointer raw) {
    TailscodeFileListRead *box = raw;
    const GValue *value =
        gdk_clipboard_read_value_finish(GDK_CLIPBOARD(source), result, NULL);
    if (!value || !G_VALUE_HOLDS(value, GDK_TYPE_FILE_LIST)) {
        const char *plain[] = {"text/uri-list", NULL};
        gdk_clipboard_read_async(
            GDK_CLIPBOARD(source), plain, G_PRIORITY_DEFAULT, NULL,
            tailscode_clipboard_uris_done, box);
        return;
    }
    GSList *list = g_value_get_boxed(value);
    guint total = g_slist_length(list);
    char **paths = g_new0(char *, total ? total : 1);
    guint found = 0;
    for (GSList *node = list; node; node = node->next) {
        char *path = g_file_get_path(G_FILE(node->data));
        if (path) paths[found++] = path;
    }
    box->handler((const char *const *)paths, found, box->data);
    for (guint index = 0; index < found; index++) g_free(paths[index]);
    g_free(paths);
    g_free(box);
}

void tailscode_clipboard_read_files(
    void (*handler)(const char *const *paths, gsize count, void *data), void *data) {
    GdkClipboard *clipboard = tailscode_clipboard();
    if (!clipboard) {
        handler(NULL, 0, data);
        return;
    }
    TailscodeFileListRead *box = g_new0(TailscodeFileListRead, 1);
    box->handler = handler;
    box->data = data;
    gdk_clipboard_read_value_async(
        clipboard, GDK_TYPE_FILE_LIST, G_PRIORITY_DEFAULT, NULL,
        tailscode_clipboard_files_done, box);
}

typedef struct {
    void (*handler)(const char *text, void *data);
    void *data;
} TailscodeTextRead;

static void tailscode_clipboard_text_done(GObject *source, GAsyncResult *result, gpointer raw) {
    TailscodeTextRead *box = raw;
    char *text = gdk_clipboard_read_text_finish(GDK_CLIPBOARD(source), result, NULL);
    box->handler(text, box->data);
    g_free(text);
    g_free(box);
}

void tailscode_clipboard_read_text(
    void (*handler)(const char *text, void *data), void *data) {
    GdkClipboard *clipboard = tailscode_clipboard();
    if (!clipboard) {
        handler(NULL, data);
        return;
    }
    TailscodeTextRead *box = g_new0(TailscodeTextRead, 1);
    box->handler = handler;
    box->data = data;
    gdk_clipboard_read_text_async(clipboard, NULL, tailscode_clipboard_text_done, box);
}

static const char *tailscode_accessible_label_key = "tailscode-accessible-label";

void tailscode_set_accessible_label(GtkWidget *widget, const char *label) {
    const char *said = g_object_get_data(G_OBJECT(widget), tailscode_accessible_label_key);
    if (said && label && strcmp(said, label) == 0) return;
    g_object_set_data_full(G_OBJECT(widget), tailscode_accessible_label_key, g_strdup(label), g_free);
    gtk_accessible_update_property(
        GTK_ACCESSIBLE(widget), GTK_ACCESSIBLE_PROPERTY_LABEL, label, -1);
    if (label && *label) tailscode_tip_follow_name(widget);
}

double tailscode_widget_offset_y(GtkWidget *widget, GtkWidget *ancestor) {
    graphene_rect_t bounds;
    if (!gtk_widget_compute_bounds(widget, ancestor, &bounds)) return -1;
    return bounds.origin.y;
}

GtkWidget *tailscode_focused_widget(GtkWidget *root) {
    GtkRoot *window = gtk_widget_get_root(root);
    if (!window) return NULL;
    return gtk_root_get_focus(window);
}

gboolean tailscode_widget_bounds_in(
    GtkWidget *widget, GtkWidget *ancestor, double *x, double *y, double *width, double *height) {
    graphene_rect_t bounds;
    if (!gtk_widget_compute_bounds(widget, ancestor, &bounds)) return FALSE;
    if (x) *x = bounds.origin.x;
    if (y) *y = bounds.origin.y;
    if (width) *width = bounds.size.width;
    if (height) *height = bounds.size.height;
    return TRUE;
}

static gpointer tailscode_chat_ref_copy(gpointer boxed) { return g_strdup(boxed); }
static void tailscode_chat_ref_free(gpointer boxed) { g_free(boxed); }

GType tailscode_chat_ref_get_type(void) {
    static gsize once = 0;
    if (g_once_init_enter(&once)) {
        GType registered = g_boxed_type_register_static(
            "TailscodeChatRef", tailscode_chat_ref_copy, tailscode_chat_ref_free);
        g_once_init_leave(&once, registered);
    }
    return (GType)once;
}

GType tailscode_pane_ref_get_type(void) {
    static gsize once = 0;
    if (g_once_init_enter(&once)) {
        GType registered = g_boxed_type_register_static(
            "TailscodePaneRef", tailscode_chat_ref_copy, tailscode_chat_ref_free);
        g_once_init_leave(&once, registered);
    }
    return (GType)once;
}

GType tailscode_party_ref_get_type(void) {
    static gsize once = 0;
    if (g_once_init_enter(&once)) {
        GType registered = g_boxed_type_register_static(
            "TailscodePartyRef", tailscode_chat_ref_copy, tailscode_chat_ref_free);
        g_once_init_leave(&once, registered);
    }
    return (GType)once;
}

/// A widget the pointer can pick up, carrying `payload` under `type`. The content provider is made
/// with a reference of its own, and the drag source takes one more rather than taking that one
/// over — so it has to be let go of here, or every chat row the sidebar builds leaves a provider
/// and its payload behind, and the sidebar builds all of them again on every list change.
static void tailscode_make_drag_source(GtkWidget *widget, GType type, const char *payload) {
    GtkDragSource *source = gtk_drag_source_new();
    gtk_drag_source_set_actions(source, GDK_ACTION_COPY);
    GdkContentProvider *content = gdk_content_provider_new_typed(type, payload);
    gtk_drag_source_set_content(source, content);
    g_object_unref(content);
    GdkPaintable *ghost = gtk_widget_paintable_new(widget);
    gtk_drag_source_set_icon(source, ghost, 0, 0);
    g_object_unref(ghost);
    gtk_widget_add_controller(widget, GTK_EVENT_CONTROLLER(source));
}

void tailscode_make_chat_drag_source(GtkWidget *widget, const char *payload) {
    tailscode_make_drag_source(widget, tailscode_chat_ref_get_type(), payload);
}

void tailscode_make_pane_drag_source(GtkWidget *widget, const char *payload) {
    tailscode_make_drag_source(widget, tailscode_pane_ref_get_type(), payload);
}

typedef struct {
    void (*lift)(int lifted, void *data);
    void *data;
} TailscodePartyDrag;

static void tailscode_party_drag_begin(GtkDragSource *source, GdkDrag *drag, gpointer raw) {
    (void)source; (void)drag;
    TailscodePartyDrag *box = raw;
    box->lift(1, box->data);
}

static void tailscode_party_drag_end(
    GtkDragSource *source, GdkDrag *drag, gboolean delete_data, gpointer raw) {
    (void)source; (void)drag; (void)delete_data;
    TailscodePartyDrag *box = raw;
    box->lift(0, box->data);
}

static void tailscode_party_drag_destroy(gpointer raw, GClosure *closure) {
    (void)closure;
    TailscodePartyDrag *box = raw;
    if (!box) return;
    if (box->data && tailscode_box_release) tailscode_box_release(box->data);
    g_free(box);
}

void tailscode_make_party_drag_source(
    GtkWidget *widget, const char *payload, void (*lift)(int lifted, void *data), void *data) {
    TailscodePartyDrag *box = g_new0(TailscodePartyDrag, 1);
    box->lift = lift;
    box->data = data;
    GtkDragSource *source = gtk_drag_source_new();
    gtk_drag_source_set_actions(source, GDK_ACTION_COPY);
    GdkContentProvider *content = gdk_content_provider_new_typed(tailscode_party_ref_get_type(), payload);
    gtk_drag_source_set_content(source, content);
    g_object_unref(content);
    g_signal_connect_data(source, "drag-begin", G_CALLBACK(tailscode_party_drag_begin), box, NULL, 0);
    g_signal_connect_data(
        source, "drag-end", G_CALLBACK(tailscode_party_drag_end), box, tailscode_party_drag_destroy, 0);
    GdkPaintable *ghost = gtk_widget_paintable_new(widget);
    gtk_drag_source_set_icon(source, ghost, 0, 0);
    g_object_unref(ghost);
    gtk_widget_add_controller(widget, GTK_EVENT_CONTROLLER(source));
}

typedef struct {
    char *(*resolve)(void *data);
    void *data;
} TailscodeFileDrag;

/// The longest side of what travels with the pointer.
static const double TAILSCODE_DRAG_ICON_SIDE = 180;

/// A tile travels as itself. Something as large as a whole stage travels as a small copy, held where
/// it was taken hold of, or it would cover everything it could be dropped on.
static void tailscode_file_drag_shrink(GtkDragSource *source, double x, double y) {
    GtkWidget *widget = gtk_event_controller_get_widget(GTK_EVENT_CONTROLLER(source));
    double width = gtk_widget_get_width(widget);
    double height = gtk_widget_get_height(widget);
    double longest = MAX(width, height);
    if (longest <= TAILSCODE_DRAG_ICON_SIDE) return;
    double scale = TAILSCODE_DRAG_ICON_SIDE / longest;
    graphene_size_t size = GRAPHENE_SIZE_INIT((float)(width * scale), (float)(height * scale));
    GdkPaintable *live = gtk_widget_paintable_new(widget);
    GtkSnapshot *snapshot = gtk_snapshot_new();
    gdk_paintable_snapshot(live, GDK_SNAPSHOT(snapshot), size.width, size.height);
    g_object_unref(live);
    GdkPaintable *small = gtk_snapshot_free_to_paintable(snapshot, &size);
    if (!small) return;
    gtk_drag_source_set_icon(source, small, (int)(x * scale), (int)(y * scale));
    g_object_unref(small);
}

/// Asked at the moment the pointer has moved far enough to be a drag: the file goes out as a
/// file list, which GTK offers a file manager as `text/uri-list` and another GTK app as the list
/// itself. A tile whose bytes are not on this device yet answers NULL and the press stays a click.
static GdkContentProvider *tailscode_file_drag_prepare(
    GtkDragSource *source, double x, double y, gpointer raw) {
    TailscodeFileDrag *box = raw;
    char *path = box->resolve(box->data);
    if (!path) return NULL;
    tailscode_file_drag_shrink(source, x, y);
    GFile *file = g_file_new_for_path(path);
    g_free(path);
    GSList *list = g_slist_append(NULL, file);
    GValue value = G_VALUE_INIT;
    g_value_init(&value, GDK_TYPE_FILE_LIST);
    g_value_set_boxed(&value, list);
    GdkContentProvider *content = gdk_content_provider_new_for_value(&value);
    g_value_unset(&value);
    g_slist_free_full(list, g_object_unref);
    return content;
}

static void tailscode_file_drag_destroy(gpointer raw, GClosure *closure) {
    (void)closure;
    TailscodeFileDrag *box = raw;
    if (!box) return;
    if (box->data && tailscode_box_release) tailscode_box_release(box->data);
    g_free(box);
}

void tailscode_make_file_drag_source(
    GtkWidget *widget, char *(*resolve)(void *data), void *data) {
    TailscodeFileDrag *box = g_new0(TailscodeFileDrag, 1);
    box->resolve = resolve;
    box->data = data;
    GtkDragSource *source = gtk_drag_source_new();
    gtk_drag_source_set_actions(source, GDK_ACTION_COPY);
    g_signal_connect_data(
        source, "prepare", G_CALLBACK(tailscode_file_drag_prepare), box,
        tailscode_file_drag_destroy, 0);
    GdkPaintable *ghost = gtk_widget_paintable_new(widget);
    gtk_drag_source_set_icon(source, ghost, 0, 0);
    g_object_unref(ghost);
    gtk_widget_add_controller(widget, GTK_EVENT_CONTROLLER(source));
}

static void tailscode_css_note(
    GtkCssProvider *provider, GtkCssSection *section, GError *error, gpointer data) {
    (void)provider;
    GString *log = data;
    const GtkCssLocation *start = gtk_css_section_get_start_location(section);
    g_string_append_printf(
        log, "%u:%u %s\n", start ? start->lines + 1 : 0, start ? start->line_chars + 1 : 0,
        error ? error->message : "?");
}

/// A picture in straight RGBA as the text of a `data:` address a stylesheet can name, so a
/// background a theme paints procedurally is part of the sheet itself rather than a file beside
/// it that can go stale or missing. Encoded by GDK's own PNG writer and decoded by its own
/// reader; the caller frees the text.
GdkTexture *tailscode_rgba_texture(const unsigned char *rgba, int width, int height) {
    if (!rgba || width <= 0 || height <= 0) return NULL;
    GBytes *pixels = g_bytes_new(rgba, (gsize)width * (gsize)height * 4);
    GdkTexture *texture = gdk_memory_texture_new(
        width, height, GDK_MEMORY_R8G8B8A8, pixels, (gsize)width * 4);
    g_bytes_unref(pixels);
    return texture;
}

char *tailscode_rgba_data_url(const unsigned char *rgba, int width, int height) {
    GdkTexture *texture = tailscode_rgba_texture(rgba, width, height);
    if (!texture) return NULL;
    GBytes *png = gdk_texture_save_to_png_bytes(texture);
    g_object_unref(texture);
    if (!png) return NULL;
    gsize length = 0;
    const guchar *data = g_bytes_get_data(png, &length);
    char *encoded = g_base64_encode(data, length);
    g_bytes_unref(png);
    char *address = g_strconcat("data:image/png;base64,", encoded, NULL);
    g_free(encoded);
    return address;
}

char *tailscode_css_problems(const char *css) {
    GtkCssProvider *provider = gtk_css_provider_new();
    GString *log = g_string_new(NULL);
    g_signal_connect(provider, "parsing-error", G_CALLBACK(tailscode_css_note), log);
    gtk_css_provider_load_from_string(provider, css);
    g_object_unref(provider);
    return g_string_free(log, log->len == 0);
}

void tailscode_emit_clicked(GtkWidget *button) {
    g_signal_emit_by_name(button, "clicked");
}

gboolean tailscode_accessible_has_label(GtkWidget *widget, const char *expected) {
    GtkAccessible *accessible = GTK_ACCESSIBLE(widget);
    if (!gtk_test_accessible_has_property(accessible, GTK_ACCESSIBLE_PROPERTY_LABEL)) return FALSE;
    char *problem =
        gtk_test_accessible_check_property(accessible, GTK_ACCESSIBLE_PROPERTY_LABEL, expected);
    gboolean matches = problem == NULL;
    g_free(problem);
    return matches;
}

gboolean tailscode_accessible_state_is(GtkWidget *widget, int which, int value) {
    GtkAccessible *accessible = GTK_ACCESSIBLE(widget);
    GtkAccessibleState state = which == 0   ? GTK_ACCESSIBLE_STATE_EXPANDED
                               : which == 1 ? GTK_ACCESSIBLE_STATE_PRESSED
                                            : GTK_ACCESSIBLE_STATE_CHECKED;
    if (!gtk_test_accessible_has_state(accessible, state)) return FALSE;
    char *problem = which == 0 ? gtk_test_accessible_check_state(accessible, state, value != 0)
                               : gtk_test_accessible_check_state(
                                     accessible, state,
                                     value ? GTK_ACCESSIBLE_TRISTATE_TRUE
                                           : GTK_ACCESSIBLE_TRISTATE_FALSE);
    gboolean matches = problem == NULL;
    g_free(problem);
    return matches;
}

void tailscode_set_accessible_menu(GtkWidget *widget) {
    gtk_accessible_update_property(GTK_ACCESSIBLE(widget), GTK_ACCESSIBLE_PROPERTY_HAS_POPUP, TRUE, -1);
}

void tailscode_set_accessible_active(GtkWidget *field, GtkWidget *row) {
    gtk_accessible_update_relation(
        GTK_ACCESSIBLE(field), GTK_ACCESSIBLE_RELATION_ACTIVE_DESCENDANT, GTK_ACCESSIBLE(row), -1);
}

void tailscode_set_accessible_expanded(GtkWidget *widget, gboolean expanded) {
    gtk_accessible_update_state(
        GTK_ACCESSIBLE(widget), GTK_ACCESSIBLE_STATE_EXPANDED, expanded, -1);
}

void tailscode_set_accessible_pressed(GtkWidget *widget, gboolean pressed) {
    gtk_accessible_update_state(
        GTK_ACCESSIBLE(widget), GTK_ACCESSIBLE_STATE_PRESSED,
        pressed ? GTK_ACCESSIBLE_TRISTATE_TRUE : GTK_ACCESSIBLE_TRISTATE_FALSE, -1);
}

void tailscode_set_accessible_checked(GtkWidget *widget, gboolean checked) {
    gtk_accessible_update_state(
        GTK_ACCESSIBLE(widget), GTK_ACCESSIBLE_STATE_CHECKED,
        checked ? GTK_ACCESSIBLE_TRISTATE_TRUE : GTK_ACCESSIBLE_TRISTATE_FALSE, -1);
}

gboolean tailscode_can_announce(void) {
#if GTK_CHECK_VERSION(4, 14, 0)
    return gtk_check_version(4, 14, 0) == NULL;
#else
    return FALSE;
#endif
}

void tailscode_accessible_announce(GtkWidget *widget, const char *message, gboolean assertive) {
#if GTK_CHECK_VERSION(4, 14, 0)
    if (!message || !*message || gtk_check_version(4, 14, 0) != NULL) return;
    gtk_accessible_announce(
        GTK_ACCESSIBLE(widget), message,
        assertive ? GTK_ACCESSIBLE_ANNOUNCEMENT_PRIORITY_HIGH
                  : GTK_ACCESSIBLE_ANNOUNCEMENT_PRIORITY_MEDIUM);
#else
    (void)widget;
    (void)message;
    (void)assertive;
#endif
}

void tailscode_set_accessible_hidden(GtkWidget *widget, gboolean hidden) {
    gtk_accessible_update_state(
        GTK_ACCESSIBLE(widget), GTK_ACCESSIBLE_STATE_HIDDEN, hidden, -1);
}

typedef struct {
    void (*motion)(const char *payload, double x, double y, void *data);
    void (*leave)(void *data);
    gboolean (*drop)(const char *payload, double x, double y, void *data);
    void *data;
} TailscodeChatDrop;

static const char *tailscode_chat_ref_value(const GValue *value) {
    if (!value) return NULL;
    if (!G_VALUE_HOLDS(value, tailscode_chat_ref_get_type())
        && !G_VALUE_HOLDS(value, tailscode_pane_ref_get_type())
        && !G_VALUE_HOLDS(value, tailscode_party_ref_get_type()))
        return NULL;
    return g_value_get_boxed(value);
}

static GdkDragAction tailscode_chat_motion(
    GtkDropTarget *target, double x, double y, gpointer raw) {
    TailscodeChatDrop *box = raw;
    const char *payload = tailscode_chat_ref_value(gtk_drop_target_get_value(target));
    box->motion(payload, x, y, box->data);
    return GDK_ACTION_COPY;
}

static void tailscode_chat_leave(GtkDropTarget *target, gpointer raw) {
    (void)target;
    TailscodeChatDrop *box = raw;
    box->leave(box->data);
}

static gboolean tailscode_chat_dropped(
    GtkDropTarget *target, const GValue *value, double x, double y, gpointer raw) {
    (void)target;
    TailscodeChatDrop *box = raw;
    const char *payload = tailscode_chat_ref_value(value);
    if (!payload) return FALSE;
    return box->drop(payload, x, y, box->data);
}

static void tailscode_accept_drops(
    GtkWidget *widget, GType type,
    void (*motion)(const char *payload, double x, double y, void *data),
    void (*leave)(void *data),
    gboolean (*drop)(const char *payload, double x, double y, void *data),
    void *data) {
    TailscodeChatDrop *box = g_new0(TailscodeChatDrop, 1);
    box->motion = motion;
    box->leave = leave;
    box->drop = drop;
    box->data = data;
    GtkDropTarget *target = gtk_drop_target_new(type, GDK_ACTION_COPY);
    gtk_drop_target_set_preload(target, TRUE);
    g_signal_connect_data(target, "motion", G_CALLBACK(tailscode_chat_motion), box, NULL, 0);
    g_signal_connect_data(target, "enter", G_CALLBACK(tailscode_chat_motion), box, NULL, 0);
    g_signal_connect_data(target, "leave", G_CALLBACK(tailscode_chat_leave), box, NULL, 0);
    g_signal_connect_data(target, "drop", G_CALLBACK(tailscode_chat_dropped), box, NULL, 0);
    gtk_widget_add_controller(widget, GTK_EVENT_CONTROLLER(target));
}

void tailscode_accept_chat_drops(
    GtkWidget *widget,
    void (*motion)(const char *payload, double x, double y, void *data),
    void (*leave)(void *data),
    gboolean (*drop)(const char *payload, double x, double y, void *data),
    void *data) {
    tailscode_accept_drops(widget, tailscode_chat_ref_get_type(), motion, leave, drop, data);
}

void tailscode_accept_pane_drops(
    GtkWidget *widget,
    void (*motion)(const char *payload, double x, double y, void *data),
    void (*leave)(void *data),
    gboolean (*drop)(const char *payload, double x, double y, void *data),
    void *data) {
    tailscode_accept_drops(widget, tailscode_pane_ref_get_type(), motion, leave, drop, data);
}

void tailscode_accept_party_drops(
    GtkWidget *widget,
    void (*motion)(const char *payload, double x, double y, void *data),
    void (*leave)(void *data),
    gboolean (*drop)(const char *payload, double x, double y, void *data),
    void *data) {
    tailscode_accept_drops(widget, tailscode_party_ref_get_type(), motion, leave, drop, data);
}

typedef struct {
    void (*handler)(const char *const *paths, int count, void *data);
    void *data;
} TailscodeDrop;

static gboolean tailscode_drop_received(
    GtkDropTarget *target, const GValue *value, double x, double y, gpointer raw) {
    (void)target;
    (void)x;
    (void)y;
    TailscodeDrop *box = raw;
    if (!G_VALUE_HOLDS(value, GDK_TYPE_FILE_LIST)) return FALSE;
    GSList *files = g_value_get_boxed(value);
    guint total = g_slist_length(files);
    char **paths = g_new0(char *, total ? total : 1);
    int count = 0;
    for (GSList *item = files; item; item = item->next) {
        char *path = g_file_get_path(item->data);
        if (path) paths[count++] = path;
    }
    box->handler((const char *const *)paths, count, box->data);
    for (int i = 0; i < count; i++) g_free(paths[i]);
    g_free(paths);
    return count > 0;
}

void tailscode_accept_file_drops(
    GtkWidget *widget, void (*handler)(const char *const *paths, int count, void *data),
    void *data) {
    TailscodeDrop *box = g_new0(TailscodeDrop, 1);
    box->handler = handler;
    box->data = data;
    GtkDropTarget *target = gtk_drop_target_new(GDK_TYPE_FILE_LIST, GDK_ACTION_COPY);
    g_signal_connect_data(target, "drop", G_CALLBACK(tailscode_drop_received), box, NULL, 0);
    gtk_widget_add_controller(widget, GTK_EVENT_CONTROLLER(target));
}

typedef struct {
    void (*handler)(void *);
    void *data;
} TailscodeNotify;

static void tailscode_notify_trampoline(GObject *object, GParamSpec *pspec, gpointer raw) {
    (void)object;
    (void)pspec;
    TailscodeNotify *box = raw;
    box->handler(box->data);
}

TAILSCODE_RECORD_DESTROY(tailscode_notify_destroy, TailscodeNotify)

void tailscode_connect_notify(
    gpointer instance, const char *property, void (*handler)(void *), void *data) {
    TailscodeNotify *box = g_new0(TailscodeNotify, 1);
    box->handler = handler;
    box->data = data;
    char *signal = g_strdup_printf("notify::%s", property);
    g_signal_connect_data(
        instance, signal, G_CALLBACK(tailscode_notify_trampoline), box, tailscode_notify_destroy,
        0);
    g_free(signal);
}

void tailscode_set_text_scale(double scale) {
    GtkSettings *settings = gtk_settings_get_default();
    if (!settings) return;
    g_object_set(settings, "gtk-xft-dpi", (gint)(96.0 * 1024.0 * scale), NULL);
}

void tailscode_keep_label_selections(void) {
    GtkSettings *settings = gtk_settings_get_default();
    if (settings) g_object_set(settings, "gtk-label-select-on-focus", FALSE, NULL);
}

typedef struct {
    void (*handler)(void *);
    void *data;
} TailscodeClick;

TAILSCODE_RECORD_DESTROY(tailscode_click_destroy, TailscodeClick)

static void tailscode_click_released(
    GtkGestureClick *gesture, gint n_press, gdouble x, gdouble y, gpointer raw) {
    (void)gesture; (void)n_press; (void)x; (void)y;
    TailscodeClick *box = raw;
    box->handler(box->data);
}

void tailscode_on_release(GtkWidget *widget, void (*handler)(void *), void *data) {
    tailscode_pad_mark(widget, FALSE);
    TailscodeClick *box = g_new0(TailscodeClick, 1);
    box->handler = handler;
    box->data = data;
    GtkGesture *click = gtk_gesture_click_new();
    g_signal_connect_data(click, "released", G_CALLBACK(tailscode_click_released), box,
                          tailscode_click_destroy, 0);
    gtk_widget_add_controller(widget, GTK_EVENT_CONTROLLER(click));
    tailscode_key_mark(widget, FALSE);
}

void tailscode_on_primary_release(GtkWidget *widget, void (*handler)(void *), void *data) {
    tailscode_pad_mark(widget, FALSE);
    TailscodeClick *box = g_new0(TailscodeClick, 1);
    box->handler = handler;
    box->data = data;
    GtkGesture *click = gtk_gesture_click_new();
    gtk_gesture_single_set_button(GTK_GESTURE_SINGLE(click), GDK_BUTTON_PRIMARY);
    g_signal_connect_data(click, "released", G_CALLBACK(tailscode_click_released), box,
                          tailscode_click_destroy, 0);
    gtk_widget_add_controller(widget, GTK_EVENT_CONTROLLER(click));
    tailscode_key_mark(widget, FALSE);
}

static void tailscode_claimed_pressed(
    GtkGestureClick *gesture, gint n_press, gdouble x, gdouble y, gpointer raw) {
    (void)n_press; (void)x; (void)y; (void)raw;
    gtk_gesture_set_state(GTK_GESTURE(gesture), GTK_EVENT_SEQUENCE_CLAIMED);
}

void tailscode_on_claimed_click(GtkWidget *widget, void (*handler)(void *), void *data) {
    tailscode_pad_mark(widget, FALSE);
    TailscodeClick *box = g_new0(TailscodeClick, 1);
    box->handler = handler;
    box->data = data;
    GtkGesture *click = gtk_gesture_click_new();
    gtk_gesture_single_set_button(GTK_GESTURE_SINGLE(click), GDK_BUTTON_PRIMARY);
    gtk_event_controller_set_propagation_phase(GTK_EVENT_CONTROLLER(click), GTK_PHASE_CAPTURE);
    g_signal_connect(click, "pressed", G_CALLBACK(tailscode_claimed_pressed), NULL);
    g_signal_connect_data(click, "released", G_CALLBACK(tailscode_click_released), box,
                          tailscode_click_destroy, 0);
    gtk_widget_add_controller(widget, GTK_EVENT_CONTROLLER(click));
    tailscode_key_mark(widget, FALSE);
}

static void tailscode_claimed_press_acts(
    GtkGestureClick *gesture, gint n_press, gdouble x, gdouble y, gpointer raw) {
    (void)n_press; (void)x; (void)y;
    TailscodeClick *box = raw;
    gtk_gesture_set_state(GTK_GESTURE(gesture), GTK_EVENT_SEQUENCE_CLAIMED);
    box->handler(box->data);
}

void tailscode_on_claimed_press(GtkWidget *widget, void (*handler)(void *), void *data) {
    TailscodeClick *box = g_new0(TailscodeClick, 1);
    box->handler = handler;
    box->data = data;
    GtkGesture *click = gtk_gesture_click_new();
    gtk_gesture_single_set_button(GTK_GESTURE_SINGLE(click), GDK_BUTTON_PRIMARY);
    gtk_event_controller_set_propagation_phase(GTK_EVENT_CONTROLLER(click), GTK_PHASE_CAPTURE);
    g_signal_connect_data(click, "pressed", G_CALLBACK(tailscode_claimed_press_acts), box,
                          tailscode_click_destroy, 0);
    gtk_widget_add_controller(widget, GTK_EVENT_CONTROLLER(click));
}

typedef struct {
    void (*handler)(double x, double y, void *);
    void *data;
} TailscodePoint;

TAILSCODE_RECORD_DESTROY(tailscode_point_destroy, TailscodePoint)

static void tailscode_press_captured(
    GtkGestureClick *gesture, gint n_press, gdouble x, gdouble y, gpointer raw) {
    (void)gesture; (void)n_press;
    TailscodePoint *box = raw;
    box->handler(x, y, box->data);
}

void tailscode_on_press_capture(
    GtkWidget *widget, void (*handler)(double x, double y, void *), void *data) {
    TailscodePoint *box = g_new0(TailscodePoint, 1);
    box->handler = handler;
    box->data = data;
    GtkGesture *click = gtk_gesture_click_new();
    gtk_gesture_single_set_button(GTK_GESTURE_SINGLE(click), 0);
    gtk_event_controller_set_propagation_phase(GTK_EVENT_CONTROLLER(click), GTK_PHASE_CAPTURE);
    g_signal_connect_data(click, "pressed", G_CALLBACK(tailscode_press_captured), box,
                          tailscode_point_destroy, 0);
    gtk_widget_add_controller(widget, GTK_EVENT_CONTROLLER(click));
}

typedef struct {
    void (*down)(void *);
    void (*up)(void *);
    void *data;
    gboolean held;
} TailscodeHold;

TAILSCODE_RECORD_DESTROY(tailscode_hold_destroy, TailscodeHold)

static void tailscode_hold_end(TailscodeHold *box) {
    if (!box->held) return;
    box->held = FALSE;
    box->up(box->data);
}

/// Every button over the widget, read off the events themselves. A click gesture does not do: a
/// selectable label claims the press, and a gesture above it that loses the sequence is told
/// neither that the button came up nor that it was cancelled. A drag of selected words takes the
/// release with it, so a pointer that moves with no button down says the press is over as well.
static gboolean tailscode_hold_event(
    GtkEventControllerLegacy *controller, GdkEvent *event, gpointer raw) {
    (void)controller;
    TailscodeHold *box = raw;
    const GdkModifierType buttons = GDK_BUTTON1_MASK | GDK_BUTTON2_MASK | GDK_BUTTON3_MASK
        | GDK_BUTTON4_MASK | GDK_BUTTON5_MASK;
    switch (gdk_event_get_event_type(event)) {
    case GDK_BUTTON_PRESS:
    case GDK_TOUCH_BEGIN:
        box->held = TRUE;
        box->down(box->data);
        break;
    case GDK_BUTTON_RELEASE:
    case GDK_TOUCH_END:
    case GDK_TOUCH_CANCEL:
    case GDK_GRAB_BROKEN:
        tailscode_hold_end(box);
        break;
    case GDK_MOTION_NOTIFY:
    case GDK_ENTER_NOTIFY:
        if (!(gdk_event_get_modifier_state(event) & buttons)) tailscode_hold_end(box);
        break;
    default:
        break;
    }
    return GDK_EVENT_PROPAGATE;
}

void tailscode_on_press_hold(
    GtkWidget *widget, void (*down)(void *), void (*up)(void *), void *data) {
    TailscodeHold *box = g_new0(TailscodeHold, 1);
    box->down = down;
    box->up = up;
    box->data = data;
    GtkEventController *watch = gtk_event_controller_legacy_new();
    gtk_event_controller_set_propagation_phase(watch, GTK_PHASE_CAPTURE);
    g_signal_connect_data(watch, "event", G_CALLBACK(tailscode_hold_event), box,
                          tailscode_hold_destroy, 0);
    gtk_widget_add_controller(widget, watch);
}

typedef struct {
    void (*move)(double x, double y, void *data);
    void (*leave)(void *data);
    void *data;
} TailscodePointerWatch;

TAILSCODE_RECORD_DESTROY(tailscode_pointer_watch_destroy, TailscodePointerWatch)

static void tailscode_pointer_moved(
    GtkEventControllerMotion *controller, gdouble x, gdouble y, gpointer raw) {
    (void)controller;
    TailscodePointerWatch *watch = raw;
    watch->move(x, y, watch->data);
}

static void tailscode_pointer_left(GtkEventControllerMotion *controller, gpointer raw) {
    (void)controller;
    TailscodePointerWatch *watch = raw;
    watch->leave(watch->data);
}

void tailscode_on_pointer(
    GtkWidget *widget, void (*move)(double x, double y, void *data), void (*leave)(void *data),
    void *data) {
    TailscodePointerWatch *watch = g_new0(TailscodePointerWatch, 1);
    watch->move = move;
    watch->leave = leave;
    watch->data = data;
    GtkEventController *motion = gtk_event_controller_motion_new();
    gtk_event_controller_set_propagation_phase(motion, GTK_PHASE_CAPTURE);
    g_signal_connect_data(motion, "motion", G_CALLBACK(tailscode_pointer_moved), watch, NULL, 0);
    g_signal_connect_data(motion, "enter", G_CALLBACK(tailscode_pointer_moved), watch, NULL, 0);
    g_signal_connect_data(motion, "leave", G_CALLBACK(tailscode_pointer_left), watch,
                          tailscode_pointer_watch_destroy, 0);
    gtk_widget_add_controller(widget, motion);
}

typedef struct {
    void (*handler)(void *);
    void *data;
    guint32 last_press;
    double last_point;
} TailscodePanedClick;

TAILSCODE_RECORD_DESTROY(tailscode_paned_click_destroy, TailscodePanedClick)

/// The gap between a paned's two children — where the handle is drawn — along the axis it splits.
static gboolean tailscode_paned_gap(
    GtkPaned *paned, gboolean *horizontal, double *low, double *high, double *across) {
    GtkWidget *start = gtk_paned_get_start_child(paned);
    GtkWidget *end = gtk_paned_get_end_child(paned);
    if (!start || !end) return FALSE;
    graphene_rect_t first, second;
    if (!gtk_widget_compute_bounds(start, GTK_WIDGET(paned), &first)) return FALSE;
    if (!gtk_widget_compute_bounds(end, GTK_WIDGET(paned), &second)) return FALSE;
    *horizontal =
        gtk_orientable_get_orientation(GTK_ORIENTABLE(paned)) == GTK_ORIENTATION_HORIZONTAL;
    *low = *horizontal ? first.origin.x + first.size.width : first.origin.y + first.size.height;
    *high = *horizontal ? second.origin.x : second.origin.y;
    *across = *horizontal ? gtk_widget_get_height(GTK_WIDGET(paned)) / 2.0
                          : gtk_widget_get_width(GTK_WIDGET(paned)) / 2.0;
    return TRUE;
}

gboolean tailscode_paned_handle_center(GtkWidget *widget, double *x, double *y) {
    if (!widget || !GTK_IS_PANED(widget)) return FALSE;
    gboolean horizontal = FALSE;
    double low = 0, high = 0, across = 0;
    if (!tailscode_paned_gap(GTK_PANED(widget), &horizontal, &low, &high, &across)) return FALSE;
    double middle = (low + high) / 2.0;
    *x = horizontal ? middle : across;
    *y = horizontal ? across : middle;
    return TRUE;
}

/// The handle a `GtkPaned` draws between its children: the one child that is neither the start
/// nor the end. GTK keeps it private, but it is an ordinary child in the widget tree, and it is
/// the thing a keyboard focuses and a screen reader announces as the splitter.
static GtkWidget *tailscode_paned_handle(GtkPaned *paned) {
    GtkWidget *start = gtk_paned_get_start_child(paned);
    GtkWidget *end = gtk_paned_get_end_child(paned);
    for (GtkWidget *child = gtk_widget_get_first_child(GTK_WIDGET(paned)); child;
         child = gtk_widget_get_next_sibling(child)) {
        if (child != start && child != end) return child;
    }
    return NULL;
}

static gboolean tailscode_point_in_paned_handle(GtkPaned *paned, double x, double y) {
    gboolean horizontal = FALSE;
    double low = 0, high = 0, across = 0;
    if (!tailscode_paned_gap(paned, &horizontal, &low, &high, &across)) return FALSE;
    double point = horizontal ? x : y;
    return point >= low - 4.0 && point <= high + 4.0;
}

/// Counts the presses itself rather than trusting `n_press`: the child under a thin handle claims
/// the sequence on the first press, which cancels this gesture and resets GTK's own count, so a
/// second press on the same spot inside the desktop's double-click time is the signal.
static void tailscode_paned_double_click_pressed(
    GtkGestureClick *gesture, gint n_press, gdouble x, gdouble y, gpointer raw) {
    (void)n_press;
    GtkWidget *widget = gtk_event_controller_get_widget(GTK_EVENT_CONTROLLER(gesture));
    if (!widget || !GTK_IS_PANED(widget)) return;
    if (!tailscode_point_in_paned_handle(GTK_PANED(widget), x, y)) return;
    GtkWidget *handle = tailscode_paned_handle(GTK_PANED(widget));
    if (handle) gtk_widget_grab_focus(handle);
    gboolean horizontal =
        gtk_orientable_get_orientation(GTK_ORIENTABLE(widget)) == GTK_ORIENTATION_HORIZONTAL;
    double point = horizontal ? x : y;
    guint32 now = gtk_event_controller_get_current_event_time(GTK_EVENT_CONTROLLER(gesture));
    int interval = 400;
    GtkSettings *settings = gtk_widget_get_settings(widget);
    if (settings) g_object_get(settings, "gtk-double-click-time", &interval, NULL);
    TailscodePanedClick *box = raw;
    gboolean again = box->last_press != 0 && now > box->last_press
        && now - box->last_press <= (guint32)interval && ABS(point - box->last_point) <= 8.0;
    box->last_press = now;
    box->last_point = point;
    if (!again) return;
    box->last_press = 0;
    gtk_gesture_set_state(GTK_GESTURE(gesture), GTK_EVENT_SEQUENCE_CLAIMED);
    box->handler(box->data);
}

void tailscode_on_paned_handle_double_click(
    GtkWidget *paned, void (*handler)(void *), void *data) {
    TailscodePanedClick *box = g_new0(TailscodePanedClick, 1);
    box->handler = handler;
    box->data = data;
    GtkGesture *click = gtk_gesture_click_new();
    gtk_event_controller_set_propagation_phase(GTK_EVENT_CONTROLLER(click), GTK_PHASE_CAPTURE);
    g_signal_connect_data(click, "pressed", G_CALLBACK(tailscode_paned_double_click_pressed), box,
                          tailscode_paned_click_destroy, 0);
    gtk_widget_add_controller(paned, GTK_EVENT_CONTROLLER(click));
}

typedef struct {
    void (*handler)(double x, double y, void *);
    void *data;
} TailscodePress;

TAILSCODE_RECORD_DESTROY(tailscode_press_destroy, TailscodePress)

static void tailscode_right_click_pressed(
    GtkGestureClick *gesture, gint n_press, gdouble x, gdouble y, gpointer raw) {
    (void)n_press; (void)x; (void)y; (void)raw;
    gtk_gesture_set_state(GTK_GESTURE(gesture), GTK_EVENT_SEQUENCE_CLAIMED);
}

static void tailscode_right_click_released(
    GtkGestureClick *gesture, gint n_press, gdouble x, gdouble y, gpointer raw) {
    (void)gesture; (void)n_press;
    TailscodePress *box = raw;
    box->handler(x, y, box->data);
}

void tailscode_on_right_click(
    GtkWidget *widget, void (*handler)(double x, double y, void *), void *data) {
    tailscode_pad_mark(widget, TRUE);
    TailscodePress *box = g_new0(TailscodePress, 1);
    box->handler = handler;
    box->data = data;
    GtkGesture *click = gtk_gesture_click_new();
    gtk_gesture_single_set_button(GTK_GESTURE_SINGLE(click), GDK_BUTTON_SECONDARY);
    g_signal_connect_data(click, "pressed", G_CALLBACK(tailscode_right_click_pressed), NULL,
                          NULL, 0);
    g_signal_connect_data(click, "released", G_CALLBACK(tailscode_right_click_released), box,
                          tailscode_press_destroy, 0);
    gtk_widget_add_controller(widget, GTK_EVENT_CONTROLLER(click));
    tailscode_key_mark(widget, TRUE);
}

void tailscode_on_words_menu(
    GtkWidget *widget, void (*handler)(double x, double y, void *), void *data) {
    TailscodePress *box = g_new0(TailscodePress, 1);
    box->handler = handler;
    box->data = data;
    GtkGesture *click = gtk_gesture_click_new();
    gtk_gesture_single_set_button(GTK_GESTURE_SINGLE(click), GDK_BUTTON_SECONDARY);
    gtk_event_controller_set_propagation_phase(
        GTK_EVENT_CONTROLLER(click), GTK_PHASE_CAPTURE);
    g_signal_connect_data(click, "pressed", G_CALLBACK(tailscode_right_click_pressed), NULL,
                          NULL, 0);
    g_signal_connect_data(click, "released", G_CALLBACK(tailscode_right_click_released), box,
                          tailscode_press_destroy, 0);
    gtk_widget_add_controller(widget, GTK_EVENT_CONTROLLER(click));
}

void tailscode_on_right_click_capture(
    GtkWidget *widget, void (*handler)(double x, double y, void *), void *data) {
    tailscode_pad_mark(widget, TRUE);
    tailscode_on_words_menu(widget, handler, data);
    tailscode_key_mark(widget, TRUE);
}

GtkWidget *tailscode_label_under(GtkWidget *root, double x, double y, int *character) {
    *character = -1;
    GtkWidget *found = gtk_widget_pick(root, x, y, GTK_PICK_DEFAULT);
    while (found && found != root && !GTK_IS_LABEL(found)) found = gtk_widget_get_parent(found);
    if (!found || !GTK_IS_LABEL(found)) return NULL;
    graphene_point_t point;
    if (!gtk_widget_compute_point(root, found, &GRAPHENE_POINT_INIT((float)x, (float)y), &point))
        return found;
    int left = 0, top = 0, index = 0, trailing = 0;
    PangoLayout *layout = gtk_label_get_layout(GTK_LABEL(found));
    gtk_label_get_layout_offsets(GTK_LABEL(found), &left, &top);
    if (pango_layout_xy_to_index(
            layout, (int)((point.x - left) * PANGO_SCALE), (int)((point.y - top) * PANGO_SCALE),
            &index, &trailing)) {
        const char *text = pango_layout_get_text(layout);
        *character = (int)g_utf8_pointer_to_offset(text, text + index);
    }
    return found;
}

const char *tailscode_label_markup(GtkWidget *label) {
    return GTK_IS_LABEL(label) && gtk_label_get_use_markup(GTK_LABEL(label))
        ? gtk_label_get_label(GTK_LABEL(label)) : NULL;
}

char *tailscode_label_selection(GtkWidget *widget) {
    if (!widget || !GTK_IS_LABEL(widget)) return NULL;
    int start = 0, end = 0;
    if (!gtk_label_get_selection_bounds(GTK_LABEL(widget), &start, &end)) return NULL;
    const char *text = gtk_label_get_text(GTK_LABEL(widget));
    if (!text) return NULL;
    return g_utf8_substring(text, start, end);
}

gboolean tailscode_is_label(GtkWidget *widget) {
    return widget && GTK_IS_LABEL(widget);
}

gboolean tailscode_label_has_selection(GtkWidget *widget) {
    if (!widget || !GTK_IS_LABEL(widget)) return FALSE;
    int start = 0, end = 0;
    return gtk_label_get_selection_bounds(GTK_LABEL(widget), &start, &end);
}

gboolean tailscode_animations_enabled(void) {
    GtkSettings *settings = gtk_settings_get_default();
    if (!settings) return TRUE;
    gboolean enabled = TRUE;
    g_object_get(settings, "gtk-enable-animations", &enabled, NULL);
    return enabled;
}

#define TAILSCODE_ANIMATION_WATCH "tailscode-animation-watch"

typedef struct {
    void (*handler)(void *);
    void *data;
} TailscodeAnimationWatch;

static void tailscode_animation_watch_free(gpointer raw) {
    TailscodeAnimationWatch *box = raw;
    if (!box) return;
    if (box->data && tailscode_box_release) tailscode_box_release(box->data);
    g_free(box);
}

static void tailscode_animations_changed(GObject *settings, GParamSpec *spec, gpointer raw) {
    (void)settings;
    (void)spec;
    TailscodeAnimationWatch *box = g_object_get_data(G_OBJECT(raw), TAILSCODE_ANIMATION_WATCH);
    if (box && box->handler) box->handler(box->data);
}

void tailscode_watch_animations(GtkWidget *lifetime, void (*handler)(void *), void *data) {
    GtkSettings *settings = gtk_settings_get_default();
    if (!lifetime || !settings) return;
    gboolean connected =
        g_object_get_data(G_OBJECT(lifetime), TAILSCODE_ANIMATION_WATCH) != NULL;
    TailscodeAnimationWatch *box = g_new0(TailscodeAnimationWatch, 1);
    box->handler = handler;
    box->data = data;
    g_object_set_data_full(
        G_OBJECT(lifetime), TAILSCODE_ANIMATION_WATCH, box, tailscode_animation_watch_free);
    if (connected) return;
    g_signal_connect_object(
        settings, "notify::gtk-enable-animations", G_CALLBACK(tailscode_animations_changed),
        lifetime, 0);
}

/// Tells every motion watcher to decide again without changing the desk's setting: the shed level
/// took the pulses away or gave them back.
void tailscode_notify_animations(void) {
    GtkSettings *settings = gtk_settings_get_default();
    if (settings) g_object_notify(G_OBJECT(settings), "gtk-enable-animations");
}

void tailscode_set_animations_enabled(gboolean enabled) {
    GtkSettings *settings = gtk_settings_get_default();
    if (!settings) return;
    g_object_set(settings, "gtk-enable-animations", enabled, NULL);
}

typedef struct {
    void (*handler)(void *);
    gboolean (*owned)(void *);
    void *data;
} TailscodeTick;

static int tailscode_tick_count = 0;

static gboolean tailscode_tick_trampoline(
    GtkWidget *widget, GdkFrameClock *clock, gpointer raw) {
    (void)widget;
    (void)clock;
    TailscodeTick *box = raw;
    if (tailscode_is_quitting()) return G_SOURCE_REMOVE;
    TAILSCODE_SOAK_COUNT(tailscode_soak_tick_runs);
    if (box->owned) return box->owned(box->data) ? G_SOURCE_CONTINUE : G_SOURCE_REMOVE;
    box->handler(box->data);
    return G_SOURCE_CONTINUE;
}

/// Every road a clock leaves by ends here — lifted, torn down with its widget, or ended by its own
/// handler — so this is where the count comes down, and where an owned clock lets go of its box.
static void tailscode_tick_free(gpointer raw) {
    TailscodeTick *box = raw;
    if (!box) return;
    if (box->owned && box->data && tailscode_box_release) tailscode_box_release(box->data);
    tailscode_tick_count -= 1;
    g_free(box);
}

static guint tailscode_add_tick_box(GtkWidget *widget, TailscodeTick *box) {
    guint id = gtk_widget_add_tick_callback(
        widget, tailscode_tick_trampoline, box, tailscode_tick_free);
    if (id != 0) tailscode_tick_count += 1;
    return id;
}

guint tailscode_add_tick(GtkWidget *widget, void (*handler)(void *), void *data) {
    if (!widget) return 0;
    TailscodeTick *box = g_new0(TailscodeTick, 1);
    box->handler = handler;
    box->data = data;
    return tailscode_add_tick_box(widget, box);
}

guint tailscode_add_owned_tick(GtkWidget *widget, gboolean (*handler)(void *), void *data) {
    if (!widget) {
        if (data && tailscode_box_release) tailscode_box_release(data);
        return 0;
    }
    TailscodeTick *box = g_new0(TailscodeTick, 1);
    box->owned = handler;
    box->data = data;
    return tailscode_add_tick_box(widget, box);
}

void tailscode_remove_tick(GtkWidget *widget, guint id) {
    if (!widget || id == 0) return;
    gtk_widget_remove_tick_callback(widget, id);
}

int tailscode_live_ticks(void) { return tailscode_tick_count; }

#define TAILSCODE_RADAR_RINGS 4
#define TAILSCODE_RADAR_SPARKS 64
#define TAILSCODE_RADAR_WEDGES 48
#define TAILSCODE_RADAR_INKS 4

typedef struct {
    double sweep;
    double sweep_light;
    double ping;
    double ping_light;
    double rings[TAILSCODE_RADAR_RINGS];
    int ring_count;
    /// angle, radius, light, scale, tone — five per spark, in Core's order.
    double sparks[TAILSCODE_RADAR_SPARKS * 5];
    int spark_count;
    /// grid, ready, locked, pending, as RGB triples.
    double ink[TAILSCODE_RADAR_INKS * 3];
} TailscodeRadar;

/// Screen coordinates for a place on the dial. Angle zero is straight up and the sweep turns the
/// way a clock does, because that is the only radar anybody has ever seen.
static void tailscode_radar_point(
    double cx, double cy, double reach, double angle, double radius, double *x, double *y) {
    *x = cx + sin(angle) * reach * radius;
    *y = cy - cos(angle) * reach * radius;
}

/// The dial: rings at the distances Core named, and a faint cross so an empty tailnet still looks
/// like an instrument rather than a blank circle.
static void tailscode_radar_grid(
    cairo_t *cr, const TailscodeRadar *radar, double cx, double cy, double reach) {
    const double *ink = &radar->ink[0];
    cairo_set_line_width(cr, 1.0);
    for (int index = 0; index < radar->ring_count; index++) {
        double r = reach * radar->rings[index];
        if (r <= 0.5) continue;
        cairo_set_source_rgba(cr, ink[0], ink[1], ink[2], 0.22);
        cairo_arc(cr, cx, cy, r, 0, 2 * G_PI);
        cairo_stroke(cr);
    }
    cairo_set_source_rgba(cr, ink[0], ink[1], ink[2], 0.13);
    for (int spoke = 0; spoke < 4; spoke++) {
        double x, y;
        tailscode_radar_point(cx, cy, reach, spoke * G_PI / 2, 0.98, &x, &y);
        cairo_move_to(cr, cx, cy);
        cairo_line_to(cr, x, y);
    }
    cairo_stroke(cr);
}

/// The arm and the light it drags behind it. cairo cannot run a gradient along an arc, so the
/// wake is laid down as narrow wedges whose alpha falls off the way Core's blip light does — the
/// same curve, so the arm and the machines it crosses agree about where it has been.
static void tailscode_radar_sweep(
    cairo_t *cr, const TailscodeRadar *radar, double cx, double cy, double reach) {
    if (radar->sweep_light <= 0) return;
    const double *ink = &radar->ink[3];
    double span = 1.5;
    for (int wedge = 0; wedge < TAILSCODE_RADAR_WEDGES; wedge++) {
        double from = (double)wedge / TAILSCODE_RADAR_WEDGES * span;
        double to = (double)(wedge + 1) / TAILSCODE_RADAR_WEDGES * span;
        double alpha = exp(-from / 0.62) * 0.20 * radar->sweep_light;
        if (alpha < 0.002) break;
        cairo_set_source_rgba(cr, ink[0], ink[1], ink[2], alpha);
        cairo_move_to(cr, cx, cy);
        cairo_arc(
            cr, cx, cy, reach * 0.98, radar->sweep - to - G_PI / 2,
            radar->sweep - from - G_PI / 2);
        cairo_close_path(cr);
        cairo_fill(cr);
    }
    double x, y;
    tailscode_radar_point(cx, cy, reach, radar->sweep, 0.98, &x, &y);
    cairo_set_line_width(cr, 1.4);
    cairo_set_source_rgba(cr, ink[0], ink[1], ink[2], 0.85 * radar->sweep_light);
    cairo_move_to(cr, cx, cy);
    cairo_line_to(cr, x, y);
    cairo_stroke(cr);
}

/// One machine: a filled dot inside its own soft halo, in the ink its state earns.
static void tailscode_radar_sparks(
    cairo_t *cr, const TailscodeRadar *radar, double cx, double cy, double reach) {
    for (int index = 0; index < radar->spark_count; index++) {
        const double *spark = &radar->sparks[index * 5];
        int tone = (int)spark[4];
        if (tone < 0 || tone > 2) tone = 0;
        const double *ink = &radar->ink[(tone + 1) * 3];
        double light = spark[2];
        double size = 3.2 * spark[3];
        double x, y;
        tailscode_radar_point(cx, cy, reach, spark[0], spark[1], &x, &y);
        cairo_set_source_rgba(cr, ink[0], ink[1], ink[2], 0.18 * light);
        cairo_arc(cr, x, y, size * 2.8, 0, 2 * G_PI);
        cairo_fill(cr);
        cairo_set_source_rgba(cr, ink[0], ink[1], ink[2], light);
        cairo_arc(cr, x, y, size, 0, 2 * G_PI);
        cairo_fill(cr);
    }
}

static void tailscode_radar_draw(
    GtkDrawingArea *area, cairo_t *cr, int width, int height, gpointer raw) {
    (void)area;
    TailscodeRadar *radar = raw;
    double cx = width / 2.0, cy = height / 2.0;
    double reach = (width < height ? width : height) / 2.0 - 3.0;
    if (reach <= 4) return;
    cairo_set_line_cap(cr, CAIRO_LINE_CAP_ROUND);
    tailscode_radar_grid(cr, radar, cx, cy, reach);
    tailscode_radar_sweep(cr, radar, cx, cy, reach);
    if (radar->ping_light > 0) {
        const double *ink = &radar->ink[3];
        cairo_set_line_width(cr, 1.2);
        cairo_set_source_rgba(cr, ink[0], ink[1], ink[2], radar->ping_light);
        cairo_arc(cr, cx, cy, reach * radar->ping, 0, 2 * G_PI);
        cairo_stroke(cr);
    }
    tailscode_radar_sparks(cr, radar, cx, cy, reach);
}

GtkWidget *tailscode_radar_new(void) {
    GtkWidget *area = gtk_drawing_area_new();
    TailscodeRadar *radar = g_new0(TailscodeRadar, 1);
    for (int index = 0; index < TAILSCODE_RADAR_INKS * 3; index++) radar->ink[index] = 0.5;
    g_object_set_data_full(G_OBJECT(area), "tailscode-radar", radar, g_free);
    gtk_drawing_area_set_draw_func(GTK_DRAWING_AREA(area), tailscode_radar_draw, radar, NULL);
    gtk_widget_set_can_target(area, FALSE);
    gtk_widget_set_can_focus(area, FALSE);
    return area;
}

void tailscode_radar_ink(GtkWidget *area, const double *rgb, int colour_count) {
    if (!area || !rgb) return;
    TailscodeRadar *radar = g_object_get_data(G_OBJECT(area), "tailscode-radar");
    if (!radar) return;
    int count = colour_count > TAILSCODE_RADAR_INKS ? TAILSCODE_RADAR_INKS : colour_count;
    for (int index = 0; index < count * 3; index++) radar->ink[index] = rgb[index];
}

void tailscode_radar_set(
    GtkWidget *area, double sweep, double sweep_light, double ping, double ping_light,
    const double *rings, int ring_count, const double *sparks, int spark_count) {
    if (!area) return;
    TailscodeRadar *radar = g_object_get_data(G_OBJECT(area), "tailscode-radar");
    if (!radar) return;
    radar->sweep = sweep;
    radar->sweep_light = sweep_light;
    radar->ping = ping;
    radar->ping_light = ping_light;
    radar->ring_count = 0;
    if (rings) {
        int count = ring_count > TAILSCODE_RADAR_RINGS ? TAILSCODE_RADAR_RINGS : ring_count;
        for (int index = 0; index < count; index++) radar->rings[index] = rings[index];
        radar->ring_count = count;
    }
    radar->spark_count = 0;
    if (sparks) {
        int count = spark_count > TAILSCODE_RADAR_SPARKS ? TAILSCODE_RADAR_SPARKS : spark_count;
        for (int index = 0; index < count * 5; index++) radar->sparks[index] = sparks[index];
        radar->spark_count = count;
    }
    gtk_widget_queue_draw(area);
}

typedef struct {
    double fraction;
    double ink[3];
    double stroke;
    double track;
} TailscodeRing;

static void tailscode_ring_draw(
    GtkDrawingArea *area, cairo_t *cr, int width, int height, gpointer raw) {
    TailscodeRing *ring = raw;
    double stroke = ring->stroke > 0 ? ring->stroke : 2.0;
    double cx = width / 2.0;
    double cy = height / 2.0;
    double radius = MIN(width, height) / 2.0 - stroke / 2.0 - 0.5;
    if (radius <= 0) return;
    cairo_set_line_width(cr, stroke);
    cairo_set_line_cap(cr, CAIRO_LINE_CAP_ROUND);
    cairo_set_source_rgba(cr, ring->ink[0], ring->ink[1], ring->ink[2], ring->track);
    cairo_arc(cr, cx, cy, radius, 0, 2 * G_PI);
    cairo_stroke(cr);
    double fraction = CLAMP(ring->fraction, 0.0, 1.0);
    if (fraction <= 0) return;
    double start = -G_PI / 2;
    cairo_set_source_rgb(cr, ring->ink[0], ring->ink[1], ring->ink[2]);
    cairo_arc(cr, cx, cy, radius, start, start + fraction * 2 * G_PI);
    cairo_stroke(cr);
}

GtkWidget *tailscode_ring_new(void) {
    GtkWidget *area = gtk_drawing_area_new();
    TailscodeRing *ring = g_new0(TailscodeRing, 1);
    ring->ink[0] = ring->ink[1] = ring->ink[2] = 0.5;
    ring->stroke = 2.0;
    ring->track = 0.22;
    g_object_set_data_full(G_OBJECT(area), "tailscode-ring", ring, g_free);
    gtk_drawing_area_set_draw_func(GTK_DRAWING_AREA(area), tailscode_ring_draw, ring, NULL);
    gtk_widget_set_can_target(area, FALSE);
    return area;
}

void tailscode_ring_set(
    GtkWidget *area, double fraction, const double *rgb, double stroke, double track) {
    if (!area) return;
    TailscodeRing *ring = g_object_get_data(G_OBJECT(area), "tailscode-ring");
    if (!ring) return;
    ring->fraction = fraction;
    if (rgb) {
        ring->ink[0] = rgb[0];
        ring->ink[1] = rgb[1];
        ring->ink[2] = rgb[2];
    }
    ring->stroke = stroke;
    ring->track = track;
    gtk_widget_queue_draw(area);
}

#define TAILSCODE_EDGE_STROKES 12

typedef struct {
    double ink[3];
    double track;
    double radius;
    double width;
    int count;
    double starts[TAILSCODE_EDGE_STROKES];
    double lengths[TAILSCODE_EDGE_STROKES];
    double intensities[TAILSCODE_EDGE_STROKES];
} TailscodeEdge;

/// The control's edge as one closed path that begins at the top centre and runs clockwise, so a
/// fraction of the perimeter is the same place on every desk and in every client.
static void tailscode_edge_path(cairo_t *cr, double x, double y, double w, double h, double r) {
    cairo_new_path(cr);
    cairo_move_to(cr, x + w / 2.0, y);
    cairo_line_to(cr, x + w - r, y);
    cairo_arc(cr, x + w - r, y + r, r, -G_PI / 2, 0);
    cairo_line_to(cr, x + w, y + h - r);
    cairo_arc(cr, x + w - r, y + h - r, r, 0, G_PI / 2);
    cairo_line_to(cr, x + r, y + h);
    cairo_arc(cr, x + r, y + h - r, r, G_PI / 2, G_PI);
    cairo_line_to(cr, x, y + r);
    cairo_arc(cr, x + r, y + r, r, G_PI, 3 * G_PI / 2);
    cairo_close_path(cr);
}

static void tailscode_edge_draw(
    GtkDrawingArea *area, cairo_t *cr, int width, int height, gpointer raw) {
    TailscodeEdge *edge = raw;
    double line = edge->width > 0 ? edge->width : 2.0;
    double w = width - line;
    double h = height - line;
    if (w <= 0 || h <= 0) return;
    double r = MIN(edge->radius, MIN(w, h) / 2.0);
    double x = line / 2.0;
    double y = line / 2.0;
    double perimeter = 2 * (w - 2 * r) + 2 * (h - 2 * r) + 2 * G_PI * r;
    cairo_set_line_width(cr, line);
    cairo_set_line_cap(cr, CAIRO_LINE_CAP_ROUND);
    if (edge->track > 0) {
        tailscode_edge_path(cr, x, y, w, h, r);
        cairo_set_source_rgba(cr, edge->ink[0], edge->ink[1], edge->ink[2], edge->track);
        cairo_stroke(cr);
    }
    for (int index = 0; index < edge->count; index++) {
        double length = edge->lengths[index] * perimeter;
        if (length <= 0) continue;
        tailscode_edge_path(cr, x, y, w, h, r);
        cairo_set_source_rgba(
            cr, edge->ink[0], edge->ink[1], edge->ink[2], CLAMP(edge->intensities[index], 0.0, 1.0));
        if (edge->lengths[index] >= 0.9995) {
            cairo_set_dash(cr, NULL, 0, 0);
        } else {
            double dashes[2] = {length, perimeter * 2};
            double period = dashes[0] + dashes[1];
            cairo_set_dash(cr, dashes, 2, fmod(period - edge->starts[index] * perimeter, period));
        }
        cairo_stroke(cr);
    }
    cairo_set_dash(cr, NULL, 0, 0);
}

GtkWidget *tailscode_edge_new(void) {
    GtkWidget *area = gtk_drawing_area_new();
    TailscodeEdge *edge = g_new0(TailscodeEdge, 1);
    edge->ink[0] = edge->ink[1] = edge->ink[2] = 0.5;
    edge->radius = 7.0;
    edge->width = 2.0;
    g_object_set_data_full(G_OBJECT(area), "tailscode-edge", edge, g_free);
    gtk_drawing_area_set_draw_func(GTK_DRAWING_AREA(area), tailscode_edge_draw, edge, NULL);
    gtk_widget_set_can_target(area, FALSE);
    gtk_widget_set_can_focus(area, FALSE);
    return area;
}

void tailscode_edge_set(
    GtkWidget *area, const double *rgb, double track, int count, const double *starts,
    const double *lengths, const double *intensities, double radius, double width) {
    if (!area) return;
    TailscodeEdge *edge = g_object_get_data(G_OBJECT(area), "tailscode-edge");
    if (!edge) return;
    if (rgb) {
        edge->ink[0] = rgb[0];
        edge->ink[1] = rgb[1];
        edge->ink[2] = rgb[2];
    }
    edge->track = track;
    edge->radius = radius;
    edge->width = width;
    edge->count = 0;
    if (starts && lengths && intensities) {
        int n = count > TAILSCODE_EDGE_STROKES ? TAILSCODE_EDGE_STROKES : count;
        for (int index = 0; index < n; index++) {
            edge->starts[index] = starts[index];
            edge->lengths[index] = lengths[index];
            edge->intensities[index] = intensities[index];
        }
        edge->count = n;
    }
    gtk_widget_queue_draw(area);
}

typedef struct {
    double ink[3];
    double progress;
    double radius;
    double peak;
} TailscodeSheen;

static void tailscode_sheen_draw(
    GtkDrawingArea *area, cairo_t *cr, int width, int height, gpointer raw) {
    TailscodeSheen *sheen = raw;
    if (sheen->progress < 0 || width <= 0 || height <= 0) return;
    double w = width;
    double h = height;
    double r = MIN(sheen->radius, MIN(w, h) / 2.0);
    cairo_new_sub_path(cr);
    cairo_arc(cr, w - r, r, r, -G_PI / 2, 0);
    cairo_arc(cr, w - r, h - r, r, 0, G_PI / 2);
    cairo_arc(cr, r, h - r, r, G_PI / 2, G_PI);
    cairo_arc(cr, r, r, r, G_PI, 3 * G_PI / 2);
    cairo_close_path(cr);
    cairo_clip(cr);
    double half = MAX(h * 1.1, 12.0);
    double center = -half + CLAMP(sheen->progress, 0.0, 1.0) * (w + 2 * half);
    cairo_pattern_t *band = cairo_pattern_create_linear(center - half, 0, center + half, h * 0.6);
    cairo_pattern_add_color_stop_rgba(band, 0.0, sheen->ink[0], sheen->ink[1], sheen->ink[2], 0.0);
    cairo_pattern_add_color_stop_rgba(
        band, 0.5, sheen->ink[0], sheen->ink[1], sheen->ink[2], CLAMP(sheen->peak, 0.0, 1.0));
    cairo_pattern_add_color_stop_rgba(band, 1.0, sheen->ink[0], sheen->ink[1], sheen->ink[2], 0.0);
    cairo_set_source(cr, band);
    cairo_paint(cr);
    cairo_pattern_destroy(band);
}

GtkWidget *tailscode_sheen_new(void) {
    GtkWidget *area = gtk_drawing_area_new();
    TailscodeSheen *sheen = g_new0(TailscodeSheen, 1);
    sheen->ink[0] = sheen->ink[1] = sheen->ink[2] = 1.0;
    sheen->progress = -1;
    sheen->radius = 999;
    sheen->peak = 0.5;
    g_object_set_data_full(G_OBJECT(area), "tailscode-sheen", sheen, g_free);
    gtk_drawing_area_set_draw_func(GTK_DRAWING_AREA(area), tailscode_sheen_draw, sheen, NULL);
    gtk_widget_set_can_target(area, FALSE);
    gtk_widget_set_can_focus(area, FALSE);
    return area;
}

void tailscode_sheen_set(GtkWidget *area, double progress, const double *rgb, double peak) {
    if (!area) return;
    TailscodeSheen *sheen = g_object_get_data(G_OBJECT(area), "tailscode-sheen");
    if (!sheen) return;
    if (rgb) {
        sheen->ink[0] = rgb[0];
        sheen->ink[1] = rgb[1];
        sheen->ink[2] = rgb[2];
    }
    sheen->progress = progress;
    sheen->peak = peak;
    gtk_widget_queue_draw(area);
}

#define TAILSCODE_AURA_STOPS 16
#define TAILSCODE_AURA_SEGMENTS 128
#define TAILSCODE_AURA_BOLT_STROKES 160
#define TAILSCODE_AURA_BOLT_POINTS 1024

typedef struct {
    double phase;
    double glow;
    double weight;
    double stops[TAILSCODE_AURA_STOPS * 3];
    int stop_count;
    double bolt_points[TAILSCODE_AURA_BOLT_POINTS * 2];
    int bolt_lengths[TAILSCODE_AURA_BOLT_STROKES];
    double bolt_lights[TAILSCODE_AURA_BOLT_STROKES];
    int bolt_count;
    double bolt_core[3];
    double bolt_glow[3];
} TailscodeAura;

/// The bolts of lightning alight on the ring this frame, each a run of points with how lit it is:
/// a faint halo and a wider stroke of the light it throws under a thin white-hot line.
static void tailscode_aura_bolts(cairo_t *cr, const TailscodeAura *aura) {
    if (aura->bolt_count <= 0) return;
    cairo_set_line_join(cr, CAIRO_LINE_JOIN_MITER);
    static const double widths[3] = {7.0, 3.0, 1.3};
    static const double alphas[3] = {0.2, 0.65, 1.0};
    for (int pass = 0; pass < 3; pass++) {
        const double *ink = pass < 2 ? aura->bolt_glow : aura->bolt_core;
        cairo_set_line_width(cr, widths[pass] * aura->weight);
        int offset = 0;
        for (int stroke = 0; stroke < aura->bolt_count; stroke++) {
            int length = aura->bolt_lengths[stroke];
            double light = aura->bolt_lights[stroke];
            if (length >= 2 && light > 0) {
                cairo_set_source_rgba(cr, ink[0], ink[1], ink[2], alphas[pass] * light);
                cairo_move_to(cr, aura->bolt_points[offset * 2], aura->bolt_points[offset * 2 + 1]);
                for (int point = 1; point < length; point++) {
                    cairo_line_to(
                        cr, aura->bolt_points[(offset + point) * 2], aura->bolt_points[(offset + point) * 2 + 1]);
                }
                cairo_stroke(cr);
            }
            offset += length;
        }
    }
}

/// Where a point sits on the rectangle's edge, `u` being how far around the perimeter it is.
static void tailscode_aura_point(
    double x, double y, double w, double h, double u, double *out_x, double *out_y) {
    double perimeter = 2 * (w + h);
    double distance = (u - floor(u)) * perimeter;
    if (distance < w) {
        *out_x = x + distance;
        *out_y = y;
        return;
    }
    distance -= w;
    if (distance < h) {
        *out_x = x + w;
        *out_y = y + distance;
        return;
    }
    distance -= h;
    if (distance < w) {
        *out_x = x + w - distance;
        *out_y = y + h;
        return;
    }
    distance -= w;
    *out_x = x;
    *out_y = y + h - distance;
}

/// The rainbow sampled at `t`, wrapping — the same walk over the same stops the shared
/// `StreamCascade.rainbow` does, so the edge of the prompt box and the writing in the transcript
/// are lit by one rainbow rather than two that merely resemble each other.
static void tailscode_aura_colour(
    const TailscodeAura *aura, double t, double *red, double *green, double *blue) {
    if (aura->stop_count < 2) {
        *red = *green = *blue = 1;
        return;
    }
    t = t - floor(t);
    double position = t * (double)(aura->stop_count - 1);
    int index = (int)position;
    if (index > aura->stop_count - 2) index = aura->stop_count - 2;
    double mix = position - (double)index;
    const double *from = &aura->stops[index * 3];
    const double *to = &aura->stops[(index + 1) * 3];
    *red = from[0] + (to[0] - from[0]) * mix;
    *green = from[1] + (to[1] - from[1]) * mix;
    *blue = from[2] + (to[2] - from[2]) * mix;
}

/// One lap of the rainbow around the rectangle `inset` in from the allocation, stroked `width`
/// wide at `alpha`. The perimeter is cut into the same short segments as ever, each one colour at
/// its own place in the sweep, but a straight side is one stroke with one gradient whose hard stops
/// are the segment boundaries: four strokes a lap instead of a hundred and twenty-eight, and a
/// segment that turns a corner keeps its one colour on both sides of it, as before. The lap is
/// laid down opaque in a group and composited once at `alpha`, so the round caps where two sides
/// meet overlap without darkening the corner twice.
static void tailscode_aura_lap(
    cairo_t *cr, const double *colours, int allocation_width, int allocation_height, double inset,
    double width, double alpha) {
    double x = inset, y = inset;
    double w = (double)allocation_width - inset * 2, h = (double)allocation_height - inset * 2;
    if (w <= 1 || h <= 1 || alpha <= 0) return;
    double perimeter = 2 * (w + h);
    double cuts[5] = {0, w / perimeter, (w + h) / perimeter, (2 * w + h) / perimeter, 1};
    double corners[4][4] = {{x, y, x + w, y}, {x + w, y, x + w, y + h}, {x + w, y + h, x, y + h},
                            {x, y + h, x, y}};
    double margin = width;
    double left = x - margin, top = y - margin;
    cairo_push_group(cr);
    cairo_rectangle(cr, left, top, w + 2 * margin, h + 2 * margin);
    cairo_clip(cr);
    cairo_set_line_width(cr, width);
    for (int edge = 0; edge < 4; edge++) {
        double from = cuts[edge], to = cuts[edge + 1];
        if (to - from <= 0) continue;
        cairo_pattern_t *gradient = cairo_pattern_create_linear(
            corners[edge][0], corners[edge][1], corners[edge][2], corners[edge][3]);
        int first = (int)floor(from * TAILSCODE_AURA_SEGMENTS);
        int last = (int)floor(to * TAILSCODE_AURA_SEGMENTS - 1e-9);
        if (first < 0) first = 0;
        if (last > TAILSCODE_AURA_SEGMENTS - 1) last = TAILSCODE_AURA_SEGMENTS - 1;
        for (int segment = first; segment <= last; segment++) {
            double lo = (double)segment / TAILSCODE_AURA_SEGMENTS;
            double hi = (double)(segment + 1) / TAILSCODE_AURA_SEGMENTS;
            if (lo < from) lo = from;
            if (hi > to) hi = to;
            if (hi <= lo) continue;
            double start = (lo - from) / (to - from);
            double end = (hi - from) / (to - from);
            const double *c = &colours[segment * 3];
            cairo_pattern_add_color_stop_rgb(gradient, start, c[0], c[1], c[2]);
            cairo_pattern_add_color_stop_rgb(gradient, end, c[0], c[1], c[2]);
        }
        cairo_set_source(cr, gradient);
        cairo_move_to(cr, corners[edge][0], corners[edge][1]);
        cairo_line_to(cr, corners[edge][2], corners[edge][3]);
        cairo_stroke(cr);
        cairo_pattern_destroy(gradient);
    }
    cairo_pop_group_to_source(cr);
    cairo_paint_with_alpha(cr, alpha);
}

/// The glow falls inside the line rather than around it: the area is laid over the prompt box and
/// gets exactly its allocation, so a halo centred on the edge would lose its outer half and the
/// breath would stop being visible at all. It has to stay shallow for the same reason — a prompt
/// box is one line tall to begin with, and a bloom deep enough to look generous on a wide window
/// meets itself in the middle and floods the box with colour instead of lighting its edge.
static void tailscode_aura_draw(
    GtkDrawingArea *area, cairo_t *cr, int width, int height, gpointer raw) {
    (void)area;
    TailscodeAura *aura = raw;
    double colours[TAILSCODE_AURA_SEGMENTS * 3];
    for (int segment = 0; segment < TAILSCODE_AURA_SEGMENTS; segment++) {
        tailscode_aura_colour(
            aura, (double)segment / TAILSCODE_AURA_SEGMENTS + aura->phase, &colours[segment * 3],
            &colours[segment * 3 + 1], &colours[segment * 3 + 2]);
    }
    cairo_set_line_cap(cr, CAIRO_LINE_CAP_ROUND);
    cairo_set_line_join(cr, CAIRO_LINE_JOIN_ROUND);
    double weight = aura->weight;
    tailscode_aura_lap(cr, colours, width, height, 4.0 * weight, 8.0 * weight, 0.10 * aura->glow);
    tailscode_aura_lap(cr, colours, width, height, 1.75 * weight, 3.5 * weight, 0.20 * aura->glow);
    tailscode_aura_lap(cr, colours, width, height, weight, 2.0 * weight, aura->glow);
    tailscode_aura_bolts(cr, aura);
}

/// The ultracode aura, drawn rather than themed.
///
/// A CSS gradient cannot travel around a box — its angle sweeps across the whole rectangle, so
/// the colour crosses the corners instead of running along the edge — and reloading a provider
/// every frame restyles the entire display to repaint one border. So the aura is its own drawing
/// area laid over the prompt box: the perimeter is walked in short segments, each stroked in the
/// rainbow colour at its own place in the sweep, under a wider soft pass that carries the glow.
/// It never takes input, so the prompt box underneath behaves exactly as it did without it.
GtkWidget *tailscode_aura_new(void) {
    GtkWidget *area = gtk_drawing_area_new();
    TailscodeAura *aura = g_new0(TailscodeAura, 1);
    aura->glow = 1.0;
    aura->weight = 1.0;
    g_object_set_data_full(G_OBJECT(area), "tailscode-aura", aura, g_free);
    gtk_drawing_area_set_draw_func(GTK_DRAWING_AREA(area), tailscode_aura_draw, aura, NULL);
    gtk_widget_set_can_target(area, FALSE);
    gtk_widget_set_can_focus(area, FALSE);
    return area;
}

void tailscode_aura_set(
    GtkWidget *area, double phase, double glow, const double *rgb, int stop_count) {
    if (!area) return;
    TailscodeAura *aura = g_object_get_data(G_OBJECT(area), "tailscode-aura");
    if (!aura) return;
    aura->phase = phase;
    aura->glow = glow;
    if (rgb && stop_count > 1) {
        int count = stop_count > TAILSCODE_AURA_STOPS ? TAILSCODE_AURA_STOPS : stop_count;
        for (int index = 0; index < count * 3; index++) aura->stops[index] = rgb[index];
        aura->stop_count = count;
    }
    gtk_widget_queue_draw(area);
}

void tailscode_aura_set_weight(GtkWidget *area, double weight) {
    if (!area) return;
    TailscodeAura *aura = g_object_get_data(G_OBJECT(area), "tailscode-aura");
    if (aura && weight > 0) aura->weight = weight;
}

void tailscode_aura_set_bolts(
    GtkWidget *area, const double *points, const int *lengths, const double *lights, int stroke_count,
    const double *core, const double *glow) {
    if (!area) return;
    TailscodeAura *aura = g_object_get_data(G_OBJECT(area), "tailscode-aura");
    if (!aura) return;
    int kept = 0, used = 0;
    for (int stroke = 0; stroke < stroke_count && kept < TAILSCODE_AURA_BOLT_STROKES; stroke++) {
        int length = lengths[stroke];
        if (length < 0 || used + length > TAILSCODE_AURA_BOLT_POINTS) break;
        for (int index = 0; index < length * 2; index++) {
            aura->bolt_points[used * 2 + index] = points[used * 2 + index];
        }
        aura->bolt_lengths[kept] = length;
        aura->bolt_lights[kept] = lights[stroke];
        used += length;
        kept++;
    }
    aura->bolt_count = kept;
    if (core) for (int index = 0; index < 3; index++) aura->bolt_core[index] = core[index];
    if (glow) for (int index = 0; index < 3; index++) aura->bolt_glow[index] = glow[index];
}

#include <math.h>

#define TAILSCODE_ORB_BLOBS 8
#define TAILSCODE_ORB_STOPS 8

typedef struct {
    float blobs[TAILSCODE_ORB_BLOBS * 4];
    int blob_count;
    float color[3];
    float energy, intensity, rainbow, rainbow_phase, rainbow_glow;
    float stops[TAILSCODE_ORB_STOPS * 3];
    int stop_count;
    cairo_surface_t *surface;
    int surface_width, surface_height;
    int drawn_x0, drawn_x1, drawn_y0, drawn_y1;
    float *columns;
    int columns_capacity;
} TailscodeOrb;

/// The creature, drawn by hand.
///
/// This was a fragment shader in a `GtkGLArea`, which is the obvious way to draw a field of
/// metaballs and, on at least one common driver, the wrong one: an animating GL area leaks about
/// seventy megabytes a minute inside the vendor's EGL stack, whatever the render callback does — a
/// thirty-line GTK program that only clears the screen leaks at the same rate. The orb never
/// settles while a turn is open, so it renders for as long as the app is being used, and a body
/// that costs four gigabytes an hour is not a body anyone can afford to wear.
///
/// So the same arithmetic runs on the CPU and lands in an image surface. Not an approximation of
/// the shader with gradients — the shader, line for line: the same smooth-min union, the same
/// edge, the same depth, the same halo and the same rim. The creature is a hundred pixels tall and
/// eight circles wide; a machine that can composite it can afford to compute it.
static float orb_smin(float a, float b, float k) {
    float h = 0.5f + 0.5f * (b - a) / k;
    h = h < 0.0f ? 0.0f : (h > 1.0f ? 1.0f : h);
    return (b + (a - b) * h) - k * h * (1.0f - h);
}

static float orb_smoothstep(float edge0, float edge1, float x) {
    float t = (x - edge0) / (edge1 - edge0);
    t = t < 0.0f ? 0.0f : (t > 1.0f ? 1.0f : t);
    return t * t * (3.0f - 2.0f * t);
}

static void orb_rainbow(const TailscodeOrb *orb, float t, float *out) {
    if (orb->stop_count < 2) {
        out[0] = out[1] = out[2] = 0.0f;
        return;
    }
    float span = t * (float)(orb->stop_count - 1);
    int low = (int)floorf(span);
    if (low < 0) low = 0;
    if (low > orb->stop_count - 1) low = orb->stop_count - 1;
    int high = low + 1 < orb->stop_count ? low + 1 : orb->stop_count - 1;
    float mix = span - floorf(span);
    for (int c = 0; c < 3; c++) {
        float a = orb->stops[low * 3 + c];
        float b = orb->stops[high * 3 + c];
        out[c] = a + (b - a) * mix;
    }
}

static unsigned char orb_byte(float value) {
    if (!(value > 0.0f)) return 0;
    if (value >= 1.0f) return 255;
    return (unsigned char)(value * 255.0f + 0.5f);
}

/// One frame into `orb->surface`, in the widget's device pixels.
///
/// The field reaches as far as the furthest circle plus the halo's own decay, and the sidebar is
/// far wider than the creature — so the rows and columns it cannot touch are cleared once and
/// never evaluated. Coordinates match the shader's: the origin is the middle, the shorter side is
/// two units across, and y counts upward.
///
/// Inside that square a pixel is evaluated only where it can show. The halo falls off as
/// `exp(-5.5 d)`, so past the distance at which it rounds to nothing a pixel is exactly the clear
/// one, and a circle about the middle that is that far from the furthest circle marks them without
/// measuring anything. Each row also skips the circles that cannot move the smooth union (a circle
/// the union is already `k` closer to than leaves it exactly as it was), the halo's exponential
/// where the pixel is inside the body or the halo is switched off, and the rainbow's angle
/// everywhere but the rim, where it is nothing. The result is the same bytes the whole square
/// would have produced, in a fraction of the work, and only what was drawn last time is cleared.
static void orb_clear(TailscodeOrb *orb, unsigned char *pixels, int stride, int width, int height) {
    int x0 = orb->drawn_x0 < 0 ? 0 : orb->drawn_x0;
    int x1 = orb->drawn_x1 > width ? width : orb->drawn_x1;
    int y0 = orb->drawn_y0 < 0 ? 0 : orb->drawn_y0;
    int y1 = orb->drawn_y1 > height ? height : orb->drawn_y1;
    if (x1 <= x0 || y1 <= y0) return;
    for (int row = y0; row < y1; row++)
        memset(pixels + (size_t)row * (size_t)stride + (size_t)x0 * 4, 0, (size_t)(x1 - x0) * 4);
}

static void orb_paint(TailscodeOrb *orb, int width, int height) {
    unsigned char *pixels = cairo_image_surface_get_data(orb->surface);
    int stride = cairo_image_surface_get_stride(orb->surface);
    cairo_surface_flush(orb->surface);
    orb_clear(orb, pixels, stride, width, height);
    orb->drawn_x0 = orb->drawn_x1 = orb->drawn_y0 = orb->drawn_y1 = 0;
    if (orb->blob_count <= 0) {
        cairo_surface_mark_dirty(orb->surface);
        return;
    }

    const float smoothing = 0.19f;
    float shorter = (float)(width < height ? width : height);
    float reach = 0.0f;
    for (int i = 0; i < orb->blob_count; i++) {
        const float *blob = &orb->blobs[i * 4];
        float centre = sqrtf(blob[0] * blob[0] + blob[1] * blob[1]);
        float extent = centre + blob[2];
        if (extent > reach) reach = extent;
    }
    float extent = reach;
    reach += 0.9f;

    int half = (int)(reach * shorter * 0.5f) + 2;
    int midX = width / 2;
    int midY = height / 2;
    int firstCol = midX - half < 0 ? 0 : midX - half;
    int lastCol = midX + half > width ? width : midX + half;
    int firstRow = midY - half < 0 ? 0 : midY - half;
    int lastRow = midY + half > height ? height : midY + half;
    orb->drawn_x0 = firstCol;
    orb->drawn_x1 = lastCol;
    orb->drawn_y0 = firstRow;
    orb->drawn_y1 = lastRow;

    float strength = 0.36f * orb->energy * orb->intensity;
    float strongest = orb->color[0];
    if (orb->color[1] > strongest) strongest = orb->color[1];
    if (orb->color[2] > strongest) strongest = orb->color[2];
    float visible = strength * strongest;
    int haloShows = visible > 0.0f;
    float haloReach = 0.0f;
    if (haloShows) {
        float ratio = visible / 0.0019f;
        haloReach = ratio > 1.0f ? logf(ratio) / 5.5f : 0.0f;
    }
    if (haloReach < 0.08f) haloReach = 0.08f;
    float cut = extent + haloReach + (float)(orb->blob_count - 1) * smoothing * 0.25f + 0.02f;
    float cutSquared = cut * cut;

    int span = lastCol - firstCol;
    if (orb->columns_capacity < span * orb->blob_count) {
        g_free(orb->columns);
        orb->columns_capacity = span * TAILSCODE_ORB_BLOBS;
        orb->columns = g_new(float, (gsize)orb->columns_capacity);
    }
    float *columns = orb->columns;
    float colX[TAILSCODE_ORB_BLOBS];
    for (int i = 0; i < orb->blob_count; i++) colX[i] = orb->blobs[i * 4];
    for (int col = firstCol; col < lastCol; col++) {
        float fragX = (float)col + 0.5f;
        float px = (2.0f * fragX - (float)width) / shorter;
        for (int i = 0; i < orb->blob_count; i++) {
            float dx = px - colX[i];
            columns[(size_t)i * (size_t)span + (size_t)(col - firstCol)] = dx * dx;
        }
    }

    for (int row = firstRow; row < lastRow; row++) {
        float fragY = (float)height - (float)row - 0.5f;
        float py = (2.0f * fragY - (float)height) / shorter;
        float rowY[TAILSCODE_ORB_BLOBS];
        for (int i = 0; i < orb->blob_count; i++) {
            float dy = py - orb->blobs[i * 4 + 1];
            rowY[i] = dy * dy;
        }
        float left = cutSquared - py * py;
        if (left <= 0.0f) continue;
        float reachX = sqrtf(left);
        float edgeLow = (float)width * 0.5f + (-reachX * shorter - 0.0f) * 0.5f - 0.5f;
        float edgeHigh = (float)width * 0.5f + (reachX * shorter) * 0.5f - 0.5f;
        int rowFirst = (int)floorf(edgeLow) - 1;
        int rowLast = (int)ceilf(edgeHigh) + 2;
        if (rowFirst < firstCol) rowFirst = firstCol;
        if (rowLast > lastCol) rowLast = lastCol;
        unsigned char *line = pixels + (size_t)row * (size_t)stride;
        for (int col = rowFirst; col < rowLast; col++) {
            float fragX = (float)col + 0.5f;
            float px = (2.0f * fragX - (float)width) / shorter;
            const float *dxs = columns + (size_t)(col - firstCol);

            float d;
            {
                const float *blob = &orb->blobs[0];
                d = sqrtf(dxs[0] + rowY[0]) - blob[2];
            }
            for (int i = 1; i < orb->blob_count; i++) {
                const float *blob = &orb->blobs[i * 4];
                float q = dxs[(size_t)i * (size_t)span] + rowY[i];
                float bound = d + smoothing + blob[2];
                if (bound <= 0.0f || q >= bound * bound) continue;
                float part = sqrtf(q) - blob[2];
                d = orb_smin(d, part, smoothing);
            }

            float body = 1.0f - orb_smoothstep(-0.008f, 0.012f, d);
            float depth = orb_smoothstep(0.0f, -0.34f, d);
            float lift = (1.08f + (0.72f - 1.08f) * depth) * (0.6f + 0.4f * orb->intensity);
            float halo = 0.0f;
            if (haloShows && d > -0.008f) halo = expf((d > 0.0f ? d : 0.0f) * -5.5f) * (1.0f - body);
            float glow = halo * 0.36f * orb->energy * orb->intensity;

            float shade[3];
            for (int c = 0; c < 3; c++) {
                shade[c] = orb->color[c] * lift * body + orb->color[c] * glow;
            }
            if (orb->rainbow > 0.001f && fabsf(d + 0.01f) < 0.05f) {
                float angle = atan2f(py, px) / 6.28318530718f + 0.5f + orb->rainbow_phase;
                angle -= floorf(angle);
                float rim = 1.0f - orb_smoothstep(0.0f, 0.05f, fabsf(d + 0.01f));
                float band[3];
                orb_rainbow(orb, angle, band);
                float amount = rim * orb->rainbow * orb->rainbow_glow * 0.9f;
                for (int c = 0; c < 3; c++) shade[c] += band[c] * amount;
            }

            if (body <= 0.0f && shade[0] <= 0.0f && shade[1] <= 0.0f && shade[2] <= 0.0f) continue;
            unsigned char *pixel = line + (size_t)col * 4;
            pixel[0] = orb_byte(shade[2]);
            pixel[1] = orb_byte(shade[1]);
            pixel[2] = orb_byte(shade[0]);
            pixel[3] = orb_byte(body);
        }
    }
    cairo_surface_mark_dirty(orb->surface);
}

static void tailscode_orb_draw(
    GtkDrawingArea *area, cairo_t *cr, int width, int height, gpointer raw) {
    TailscodeOrb *orb = raw;
    if (width <= 0 || height <= 0) return;
    int scale = gtk_widget_get_scale_factor(GTK_WIDGET(area));
    if (scale < 1) scale = 1;
    int pixelWidth = width * scale;
    int pixelHeight = height * scale;
    if (!orb->surface || orb->surface_width != pixelWidth || orb->surface_height != pixelHeight) {
        if (orb->surface) cairo_surface_destroy(orb->surface);
        orb->surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, pixelWidth, pixelHeight);
        orb->surface_width = pixelWidth;
        orb->surface_height = pixelHeight;
        orb->drawn_x0 = orb->drawn_x1 = orb->drawn_y0 = orb->drawn_y1 = 0;
    }
    if (cairo_surface_status(orb->surface) != CAIRO_STATUS_SUCCESS) return;
    orb_paint(orb, pixelWidth, pixelHeight);
    cairo_save(cr);
    cairo_scale(cr, 1.0 / (double)scale, 1.0 / (double)scale);
    cairo_set_source_surface(cr, orb->surface, 0, 0);
    cairo_paint(cr);
    cairo_restore(cr);
}

static void tailscode_orb_free(gpointer raw) {
    TailscodeOrb *orb = raw;
    if (orb->surface) cairo_surface_destroy(orb->surface);
    g_free(orb->columns);
    g_free(orb);
}

GtkWidget *tailscode_orb_new(void) {
    GtkWidget *area = gtk_drawing_area_new();
    TailscodeOrb *orb = g_new0(TailscodeOrb, 1);
    orb->blob_count = 0;
    orb->intensity = 1.0f;
    g_object_set_data_full(G_OBJECT(area), "tailscode-orb", orb, tailscode_orb_free);
    gtk_drawing_area_set_draw_func(GTK_DRAWING_AREA(area), tailscode_orb_draw, orb, NULL);
    gtk_widget_set_can_target(area, FALSE);
    gtk_widget_set_can_focus(area, FALSE);
    return area;
}

gboolean tailscode_orb_ready(GtkWidget *area) {
    if (!area) return FALSE;
    return g_object_get_data(G_OBJECT(area), "tailscode-orb") != NULL;
}

void tailscode_orb_set(
    GtkWidget *area, const float *blobs, int blob_count, const float *color, float energy,
    float intensity, float rainbow, float rainbow_phase, float rainbow_glow, const float *stops,
    int stop_count) {
    if (!area) return;
    TailscodeOrb *orb = g_object_get_data(G_OBJECT(area), "tailscode-orb");
    if (!orb) return;
    orb->blob_count = blob_count > TAILSCODE_ORB_BLOBS ? TAILSCODE_ORB_BLOBS : blob_count;
    if (blobs) memcpy(orb->blobs, blobs, (size_t)orb->blob_count * 4 * sizeof(float));
    if (color) memcpy(orb->color, color, 3 * sizeof(float));
    orb->energy = energy;
    orb->intensity = intensity;
    orb->rainbow = rainbow;
    orb->rainbow_phase = rainbow_phase;
    orb->rainbow_glow = rainbow_glow;
    if (stops && stop_count > 1) {
        int count = stop_count > TAILSCODE_ORB_STOPS ? TAILSCODE_ORB_STOPS : stop_count;
        memcpy(orb->stops, stops, (size_t)count * 3 * sizeof(float));
        orb->stop_count = count;
    }
    gtk_widget_queue_draw(area);
}

#ifdef TAILSCODE_HAS_MPV
#include <epoxy/egl.h>
#include <locale.h>
#include <epoxy/glx.h>
#include <mpv/client.h>
#include <mpv/render_gl.h>
#include <unistd.h>
#include <fcntl.h>
#include <gbm.h>
#ifdef GDK_WINDOWING_WAYLAND
#include <gdk/wayland/gdkwayland.h>
#endif
#ifdef GDK_WINDOWING_X11
#include <gdk/x11/gdkx.h>
#endif

#define TAILSCODE_MPV_BUFFERS 3
#ifndef EGL_DRM_RENDER_NODE_FILE_EXT
#define EGL_DRM_RENDER_NODE_FILE_EXT 0x3377
#endif

/// The lock and the wake-up the frame thread, the player and the textures it hands GTK share. A
/// texture can outlive the player that made it — GTK lets go of it after drawing the frame that
/// follows it — so this is counted rather than owned.
typedef struct {
    gint refs;
    GMutex lock;
    GCond cond;
} TailscodeMpvSync;

static TailscodeMpvSync *tailscode_mpv_sync_new(void) {
    TailscodeMpvSync *sync = g_new0(TailscodeMpvSync, 1);
    sync->refs = 1;
    g_mutex_init(&sync->lock);
    g_cond_init(&sync->cond);
    return sync;
}

static TailscodeMpvSync *tailscode_mpv_sync_ref(TailscodeMpvSync *sync) {
    g_atomic_int_inc(&sync->refs);
    return sync;
}

static void tailscode_mpv_sync_unref(TailscodeMpvSync *sync) {
    if (!g_atomic_int_dec_and_test(&sync->refs)) return;
    g_mutex_clear(&sync->lock);
    g_cond_clear(&sync->cond);
    g_free(sync);
}

/// One frame-sized dmabuf mpv draws into: a GL texture on the frame thread's context, exported once
/// as a dmabuf GTK reads without a copy. It is busy from the moment a frame in it is handed over
/// until GTK drops the texture made of it, and only a free one is drawn into again.
typedef struct {
    gint refs;
    gint busy;
    TailscodeMpvSync *sync;
    int fd;
    int stride;
    int offset;
    int width;
    int height;
    guint32 fourcc;
    guint64 modifier;
    GLuint texture;
    GLuint fbo;
    EGLImage image;
    struct gbm_bo *bo;
} TailscodeMpvBuffer;

static TailscodeMpvBuffer *tailscode_mpv_buffer_ref(TailscodeMpvBuffer *buffer) {
    g_atomic_int_inc(&buffer->refs);
    return buffer;
}

static void tailscode_mpv_buffer_unref(TailscodeMpvBuffer *buffer) {
    if (!g_atomic_int_dec_and_test(&buffer->refs)) return;
    if (buffer->fd >= 0) close(buffer->fd);
    tailscode_mpv_sync_unref(buffer->sync);
    g_free(buffer);
}

/// GTK is done with a frame: its buffer may be drawn into again.
static void tailscode_mpv_buffer_release(TailscodeMpvBuffer *buffer) {
    g_mutex_lock(&buffer->sync->lock);
    g_atomic_int_set(&buffer->busy, 0);
    g_cond_broadcast(&buffer->sync->cond);
    g_mutex_unlock(&buffer->sync->lock);
}

typedef struct {
    TailscodeMpvBuffer *buffer;
    int fd;
} TailscodeMpvHold;

static void tailscode_mpv_hold_done(gpointer raw) {
    TailscodeMpvHold *hold = raw;
    if (hold->fd >= 0) close(hold->fd);
    tailscode_mpv_buffer_release(hold->buffer);
    tailscode_mpv_buffer_unref(hold->buffer);
    g_free(hold);
}

struct TailscodeMpv {
    mpv_handle *mpv;
    mpv_render_context *render;
    GtkWidget *area;
    void (*event)(void *user, const char *kind, const char *text);
    void *user;
    gboolean disposed;
    gboolean playing;
    /// Held while either of the two marks after it is written or cleared.
    GMutex asked;
    guint pending_render;
    guint pending_events;
    guint64 renders;
    gint64 render_us;
    gint64 render_max_us;
    /// The frame path: mpv draws on `thread` into dmabufs `picture` shows, standing in a graphics
    /// offload so the compositor can put them on screen without GTK drawing them. Unset, the player
    /// draws into `area` as a GtkGLArea on GTK's own thread.
    gboolean frames;
    TailscodeMpvSync *sync;
    GThread *thread;
    EGLDisplay egl;
    GtkWidget *picture;
    GtkWidget *probe;
    int context_state;
    /// What to open once the frame thread has its context, and the turn of the main loop that opens it.
    char *held_url;
    guint pending_open;
    gboolean stop;
    gboolean wake;
    gboolean redraw;
    int want_width;
    int want_height;
    TailscodeMpvBuffer *ready;
    gboolean failed;
    guint pending_present;
    TailscodeMpvBuffer *pool[TAILSCODE_MPV_BUFFERS];
    int pool_width;
    int pool_height;
    struct gbm_device *gbm;
    int gbm_fd;
};

gboolean tailscode_mpv_available(void) { return TRUE; }

static const char *tailscode_mpv_error = "";

const char *tailscode_mpv_last_error(void) { return tailscode_mpv_error; }

/// libepoxy keeps its own resolver private, so the address comes from whichever backend GTK
/// actually opened — EGL under Wayland, GLX under X11.
static void *tailscode_mpv_proc(void *ctx, const char *name) {
    (void)ctx;
    void *address = NULL;
    if (epoxy_has_egl()) address = (void *)eglGetProcAddress(name);
    if (!address) address = (void *)glXGetProcAddressARB((const GLubyte *)name);
    return address;
}

/// Asks for a turn of the main loop from one of mpv's threads, one at a time. The mark is written and
/// cleared under a lock, because the loop can run the turn before `g_idle_add` has returned its name:
/// written after that, the mark stood for a turn that was over, nobody cleared it, and the player
/// never drew another frame or never heard another event.
static void tailscode_mpv_ask(TailscodeMpv *player, guint *pending, gint priority, GSourceFunc turn) {
    g_mutex_lock(&player->asked);
    if (!player->disposed && !*pending) *pending = g_idle_add_full(priority, turn, player, NULL);
    g_mutex_unlock(&player->asked);
}

static void tailscode_mpv_took(TailscodeMpv *player, guint *pending) {
    g_mutex_lock(&player->asked);
    *pending = 0;
    g_mutex_unlock(&player->asked);
}

/// Takes back a turn nobody is to run any more. mpv has been told not to call by then.
static void tailscode_mpv_take_back(TailscodeMpv *player, guint *pending) {
    g_mutex_lock(&player->asked);
    if (*pending) g_source_remove(*pending);
    *pending = 0;
    g_mutex_unlock(&player->asked);
}

static void tailscode_mpv_forget(TailscodeMpv *player) {
    g_mutex_clear(&player->asked);
    g_free(player);
}

static gboolean tailscode_mpv_queue_render(gpointer raw) {
    TailscodeMpv *player = raw;
    tailscode_mpv_took(player, &player->pending_render);
    if (!player->disposed && player->area) {
        gtk_gl_area_queue_render(GTK_GL_AREA(player->area));
    }
    return G_SOURCE_REMOVE;
}

/// mpv asks for a frame from its own thread. One idle at a time is enough — a second request
/// before the first has drawn is the same request — and it leaves nothing queued against a player
/// that is being torn down.
static void tailscode_mpv_update(void *raw) {
    TailscodeMpv *player = raw;
    tailscode_mpv_ask(player, &player->pending_render, G_PRIORITY_HIGH, tailscode_mpv_queue_render);
}

static void tailscode_mpv_report(TailscodeMpv *player, const char *kind, const char *text) {
    if (player->event && !player->disposed) {
        player->event(player->user, kind, text ? text : "");
    }
}

static gboolean tailscode_mpv_drain(gpointer raw) {
    TailscodeMpv *player = raw;
    tailscode_mpv_took(player, &player->pending_events);
    if (player->disposed || !player->mpv) return G_SOURCE_REMOVE;
    while (1) {
        mpv_event *event = mpv_wait_event(player->mpv, 0);
        if (!event || event->event_id == MPV_EVENT_NONE) break;
        switch (event->event_id) {
        case MPV_EVENT_FILE_LOADED:
            tailscode_mpv_report(player, "loaded", NULL);
            break;
        case MPV_EVENT_END_FILE: {
            mpv_event_end_file *end = event->data;
            if (end && end->reason == MPV_END_FILE_REASON_ERROR) {
                tailscode_mpv_report(player, "error", mpv_error_string(end->error));
            } else {
                tailscode_mpv_report(player, "end", NULL);
            }
            break;
        }
        case MPV_EVENT_PROPERTY_CHANGE: {
            mpv_event_property *property = event->data;
            if (!property || !property->data) break;
            if (property->format == MPV_FORMAT_STRING) {
                tailscode_mpv_report(player, "title", *(char **)property->data);
            } else if (property->format == MPV_FORMAT_FLAG) {
                int flag = *(int *)property->data;
                tailscode_mpv_report(player, property->name, flag ? "1" : "0");
            }
            break;
        }
        default:
            break;
        }
    }
    return G_SOURCE_REMOVE;
}

/// mpv's events outrank the frame clock, as everything `tailscode_on_main` carries does: at idle
/// priority a window that paints without a pause, which is every window on a machine drawing in
/// software, never came to them, so a clip that had opened was never told so.
static void tailscode_mpv_wakeup(void *raw) {
    TailscodeMpv *player = raw;
    tailscode_mpv_ask(player, &player->pending_events, G_PRIORITY_DEFAULT, tailscode_mpv_drain);
}

/// Whether the GL context current here is drawn by the processor.
static gboolean tailscode_mpv_draws_in_software(void) {
    const char *renderer = (const char *)glGetString(GL_RENDERER);
    if (!renderer) return FALSE;
    static const char *const names[] = {"llvmpipe", "softpipe", "swrast", "Software Rasterizer"};
    for (gsize index = 0; index < G_N_ELEMENTS(names); index++) {
        if (strstr(renderer, names[index])) return TRUE;
    }
    return FALSE;
}

/// Without a GPU mpv's own scaling is what a clip costs: at its defaults one 1080p60 clip took
/// fourteen cores, and on three it drew 8 frames a second where the plain scalers draw 46.
static void tailscode_mpv_spare_processor(TailscodeMpv *player) {
    if (!tailscode_mpv_draws_in_software()) return;
    const char *command[] = {"apply-profile", "fast", NULL};
    mpv_command_async(player->mpv, 0, command);
}

/// The tiling rebuilds its widget tree whenever a pane opens or closes, and GTK unrealizes every
/// pane's contents to do it — the GL context this pane was drawing into is gone by the time it
/// comes back. So the render context is rebuilt against the new one and the video chain is
/// re-selected: without that kick mpv keeps decoding into an output that no longer exists, and the
/// pane stays black for the rest of the stream.
static void tailscode_mpv_realize(GtkGLArea *area, gpointer raw) {
    TailscodeMpv *player = raw;
    gtk_gl_area_make_current(area);
    if (gtk_gl_area_get_error(area) != NULL) {
        tailscode_mpv_report(player, "error", "no OpenGL in this pane");
        return;
    }
    if (player->render) {
        mpv_render_context_set_update_callback(player->render, NULL, NULL);
        mpv_render_context_free(player->render);
        player->render = NULL;
    }
    tailscode_mpv_spare_processor(player);
    mpv_opengl_init_params gl = {.get_proc_address = tailscode_mpv_proc};
    int advanced = 0;
    mpv_render_param params[] = {
        {MPV_RENDER_PARAM_API_TYPE, (void *)MPV_RENDER_API_TYPE_OPENGL},
        {MPV_RENDER_PARAM_OPENGL_INIT_PARAMS, &gl},
        {MPV_RENDER_PARAM_ADVANCED_CONTROL, &advanced},
        {0, NULL}};
    if (mpv_render_context_create(&player->render, player->mpv, params) < 0) {
        player->render = NULL;
        tailscode_mpv_report(player, "error", "mpv could not use this pane's OpenGL");
        return;
    }
    mpv_render_context_set_update_callback(player->render, tailscode_mpv_update, player);
    if (player->playing) {
        mpv_set_property_string(player->mpv, "vid", "no");
        mpv_set_property_string(player->mpv, "vid", "auto");
    }
}

static gboolean tailscode_mpv_render(GtkGLArea *area, GdkGLContext *context, gpointer raw) {
    (void)context;
    TailscodeMpv *player = raw;
    if (!player->render) return FALSE;
    int scale = gtk_widget_get_scale_factor(GTK_WIDGET(area));
    int width = gtk_widget_get_width(GTK_WIDGET(area)) * scale;
    int height = gtk_widget_get_height(GTK_WIDGET(area)) * scale;
    if (width <= 0 || height <= 0) return TRUE;
    GLint fbo = 0;
    glGetIntegerv(GL_FRAMEBUFFER_BINDING, &fbo);
    mpv_opengl_fbo target = {.fbo = (int)fbo, .w = width, .h = height};
    int flip = 1;
    int block = 0;
    mpv_render_param params[] = {
        {MPV_RENDER_PARAM_OPENGL_FBO, &target},
        {MPV_RENDER_PARAM_FLIP_Y, &flip},
        {MPV_RENDER_PARAM_BLOCK_FOR_TARGET_TIME, &block},
        {0, NULL}};
    gint64 began = g_get_monotonic_time();
    mpv_render_context_render(player->render, params);
    gint64 spent = g_get_monotonic_time() - began;
    mpv_render_context_report_swap(player->render);
    player->renders++;
    player->render_us += spent;
    if (spent > player->render_max_us) player->render_max_us = spent;
    return TRUE;
}

const char *tailscode_mpv_text(TailscodeMpv *player, const char *name) {
    static char held[256];
    held[0] = 0;
    if (!player || !player->mpv) return held;
    char *value = mpv_get_property_string(player->mpv, name);
    if (value) {
        g_strlcpy(held, value, sizeof held);
        mpv_free(value);
    }
    return held;
}

void tailscode_mpv_take_render_stats(TailscodeMpv *player, guint64 *renders, gint64 *total_us, gint64 *max_us) {
    if (!player) return;
    if (renders) *renders = player->renders;
    if (total_us) *total_us = player->render_us;
    if (max_us) *max_us = player->render_max_us;
    player->renders = 0;
    player->render_us = 0;
    player->render_max_us = 0;
}

/// What a player may hold besides the frame on screen. mpv reads 150 MiB ahead and keeps 50 MiB
/// behind, and decodes in software on up to sixteen threads that each keep frames: a 4K clip
/// playing without a hardware decoder held 662 MB, and holds 348 MB under these bounds, a minute
/// or two of read-ahead at 1080p and eight decoding threads at most.
static void tailscode_mpv_bound(mpv_handle *mpv) {
    mpv_set_option_string(mpv, "demuxer-max-bytes", "64MiB");
    mpv_set_option_string(mpv, "demuxer-max-back-bytes", "16MiB");
    char threads[8];
    g_snprintf(threads, sizeof threads, "%u", MIN(g_get_num_processors(), 8u));
    mpv_set_option_string(mpv, "vd-lavc-threads", threads);
}

/// Whether a player may draw on a thread of its own into dmabufs GTK shows without a copy: the
/// display must speak EGL and export a GL texture as a dmabuf. Asked once; `TAILSCODE_MPV_GLAREA=1`
/// keeps every player on GTK's thread in a GtkGLArea, and a dmabuf GTK would not take moves every
/// later player there too.
static int tailscode_mpv_frames_ok = -1;

/// The layouts a frame buffer may be allocated in: the ones GTK says it can import for 8-bit RGBA,
/// with NVIDIA's compressed block-linear left out because GTK's Vulkan renderer cannot sample it and
/// would copy every such frame back through GL. Linear is always among them.
static guint64 tailscode_mpv_modifiers[64];
static int tailscode_mpv_modifier_count = 0;
static char tailscode_mpv_render_node[128] = "";

static void tailscode_mpv_learn_modifiers(GdkDisplay *display) {
    tailscode_mpv_modifier_count = 0;
    tailscode_mpv_modifiers[tailscode_mpv_modifier_count++] = 0;
    GdkDmabufFormats *formats = gdk_display_get_dmabuf_formats(display);
    if (!formats) return;
    gsize count = gdk_dmabuf_formats_get_n_formats(formats);
    for (gsize index = 0; index < count && tailscode_mpv_modifier_count < 64; index++) {
        guint32 fourcc = 0;
        guint64 modifier = 0;
        gdk_dmabuf_formats_get_format(formats, index, &fourcc, &modifier);
        if (fourcc != GBM_FORMAT_ABGR8888 || modifier == 0 || modifier == ((1ULL << 56) - 1)) continue;
        if ((modifier >> 56) == 0x03 && ((modifier >> 23) & 0x7) != 0) continue;
        tailscode_mpv_modifiers[tailscode_mpv_modifier_count++] = modifier;
    }
}

/// The GPU GTK's EGL display draws with, by its render node, which is where the frame buffers are
/// allocated. A display with none — a software renderer — keeps the GL area.
static gboolean tailscode_mpv_learn_render_node(EGLDisplay egl) {
    EGLAttrib device = 0;
    if (!eglQueryDisplayAttribEXT(egl, EGL_DEVICE_EXT, &device) || !device) return FALSE;
    const char *node = eglQueryDeviceStringEXT((EGLDeviceEXT)device, EGL_DRM_RENDER_NODE_FILE_EXT);
    if (!node || !*node) return FALSE;
    g_strlcpy(tailscode_mpv_render_node, node, sizeof tailscode_mpv_render_node);
    return TRUE;
}

static EGLDisplay tailscode_mpv_egl_display(GdkDisplay *display) {
#ifdef GDK_WINDOWING_WAYLAND
    if (GDK_IS_WAYLAND_DISPLAY(display)) return gdk_wayland_display_get_egl_display(display);
#endif
#ifdef GDK_WINDOWING_X11
    if (GDK_IS_X11_DISPLAY(display)) {
        G_GNUC_BEGIN_IGNORE_DEPRECATIONS
        return gdk_x11_display_get_egl_display(display);
        G_GNUC_END_IGNORE_DEPRECATIONS
    }
#endif
    return EGL_NO_DISPLAY;
}

static gboolean tailscode_mpv_has_extension(const char *list, const char *name) {
    if (!list) return FALSE;
    size_t length = strlen(name);
    for (const char *at = strstr(list, name); at; at = strstr(at + length, name)) {
        if ((at == list || at[-1] == ' ') && (at[length] == ' ' || at[length] == 0)) return TRUE;
    }
    return FALSE;
}

static EGLDisplay tailscode_mpv_frames_display(void) {
    if (tailscode_mpv_frames_ok == 0) return EGL_NO_DISPLAY;
    GdkDisplay *display = gdk_display_get_default();
    if (!display) return EGL_NO_DISPLAY;
    if (tailscode_mpv_frames_ok < 0) {
        tailscode_mpv_frames_ok = 0;
        if (g_strcmp0(g_getenv("TAILSCODE_MPV_GLAREA"), "1") == 0) return EGL_NO_DISPLAY;
        GError *error = NULL;
        if (!gdk_display_prepare_gl(display, &error)) {
            g_clear_error(&error);
            return EGL_NO_DISPLAY;
        }
        EGLDisplay egl = tailscode_mpv_egl_display(display);
        if (egl == EGL_NO_DISPLAY) return EGL_NO_DISPLAY;
        const char *extensions = eglQueryString(egl, EGL_EXTENSIONS);
        if (!tailscode_mpv_has_extension(extensions, "EGL_EXT_image_dma_buf_import_modifiers") ||
            !tailscode_mpv_has_extension(extensions, "EGL_KHR_surfaceless_context")) {
            return EGL_NO_DISPLAY;
        }
        const char *client = eglQueryString(EGL_NO_DISPLAY, EGL_EXTENSIONS);
        if (!tailscode_mpv_has_extension(client, "EGL_EXT_device_query") ||
            !tailscode_mpv_learn_render_node(egl)) {
            return EGL_NO_DISPLAY;
        }
        tailscode_mpv_learn_modifiers(display);
        tailscode_mpv_frames_ok = 1;
    }
    return tailscode_mpv_egl_display(display);
}

static void *tailscode_mpv_egl_proc(void *ctx, const char *name) {
    (void)ctx;
    return (void *)eglGetProcAddress(name);
}

static void tailscode_mpv_buffer_drop_gl(TailscodeMpv *player, TailscodeMpvBuffer *buffer) {
    if (buffer->fbo) glDeleteFramebuffers(1, &buffer->fbo);
    if (buffer->texture) glDeleteTextures(1, &buffer->texture);
    if (buffer->image != EGL_NO_IMAGE) eglDestroyImage(player->egl, buffer->image);
    if (buffer->bo) gbm_bo_destroy(buffer->bo);
    buffer->fbo = 0;
    buffer->texture = 0;
    buffer->image = EGL_NO_IMAGE;
    buffer->bo = NULL;
}

/// A frame-sized dmabuf allocated where GTK can read it, made a GL texture with a framebuffer on
/// the frame thread's context for mpv to draw into.
static TailscodeMpvBuffer *tailscode_mpv_buffer_new(TailscodeMpv *player, int width, int height) {
    TailscodeMpvBuffer *buffer = g_new0(TailscodeMpvBuffer, 1);
    buffer->refs = 1;
    buffer->fd = -1;
    buffer->image = EGL_NO_IMAGE;
    buffer->sync = tailscode_mpv_sync_ref(player->sync);
    buffer->width = width;
    buffer->height = height;
    buffer->fourcc = GBM_FORMAT_ABGR8888;
    buffer->bo = gbm_bo_create_with_modifiers2(
        player->gbm, (uint32_t)width, (uint32_t)height, GBM_FORMAT_ABGR8888, tailscode_mpv_modifiers,
        (unsigned)tailscode_mpv_modifier_count, GBM_BO_USE_RENDERING);
    if (!buffer->bo) {
        buffer->bo = gbm_bo_create(
            player->gbm, (uint32_t)width, (uint32_t)height, GBM_FORMAT_ABGR8888,
            GBM_BO_USE_RENDERING | GBM_BO_USE_LINEAR);
    }
    if (!buffer->bo || gbm_bo_get_plane_count(buffer->bo) != 1) goto failed;
    buffer->fd = gbm_bo_get_fd_for_plane(buffer->bo, 0);
    buffer->stride = (int)gbm_bo_get_stride_for_plane(buffer->bo, 0);
    buffer->offset = (int)gbm_bo_get_offset(buffer->bo, 0);
    buffer->modifier = gbm_bo_get_modifier(buffer->bo);
    if (buffer->fd < 0) goto failed;
    EGLAttrib attributes[] = {
        EGL_WIDTH, width, EGL_HEIGHT, height,
        EGL_LINUX_DRM_FOURCC_EXT, GBM_FORMAT_ABGR8888,
        EGL_DMA_BUF_PLANE0_FD_EXT, buffer->fd,
        EGL_DMA_BUF_PLANE0_OFFSET_EXT, buffer->offset,
        EGL_DMA_BUF_PLANE0_PITCH_EXT, buffer->stride,
        EGL_DMA_BUF_PLANE0_MODIFIER_LO_EXT, (EGLAttrib)(buffer->modifier & 0xffffffffu),
        EGL_DMA_BUF_PLANE0_MODIFIER_HI_EXT, (EGLAttrib)(buffer->modifier >> 32),
        EGL_NONE};
    buffer->image = eglCreateImage(player->egl, EGL_NO_CONTEXT, EGL_LINUX_DMA_BUF_EXT, NULL, attributes);
    if (buffer->image == EGL_NO_IMAGE) goto failed;
    glGenTextures(1, &buffer->texture);
    glBindTexture(GL_TEXTURE_2D, buffer->texture);
    glEGLImageTargetTexture2DOES(GL_TEXTURE_2D, buffer->image);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glBindTexture(GL_TEXTURE_2D, 0);
    glGenFramebuffers(1, &buffer->fbo);
    glBindFramebuffer(GL_FRAMEBUFFER, buffer->fbo);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, buffer->texture, 0);
    gboolean complete = glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE;
    glBindFramebuffer(GL_FRAMEBUFFER, 0);
    if (!complete) goto failed;
    return buffer;
failed:
    tailscode_mpv_buffer_drop_gl(player, buffer);
    tailscode_mpv_buffer_unref(buffer);
    return NULL;
}

static void tailscode_mpv_pool_clear(TailscodeMpv *player) {
    for (int index = 0; index < TAILSCODE_MPV_BUFFERS; index++) {
        TailscodeMpvBuffer *buffer = player->pool[index];
        if (!buffer) continue;
        tailscode_mpv_buffer_drop_gl(player, buffer);
        tailscode_mpv_buffer_unref(buffer);
        player->pool[index] = NULL;
    }
    player->pool_width = 0;
    player->pool_height = 0;
}

static gboolean tailscode_mpv_pool_fit(TailscodeMpv *player, int width, int height) {
    if (player->pool_width == width && player->pool_height == height && player->pool[0]) return TRUE;
    tailscode_mpv_pool_clear(player);
    for (int index = 0; index < TAILSCODE_MPV_BUFFERS; index++) {
        player->pool[index] = tailscode_mpv_buffer_new(player, width, height);
        if (!player->pool[index]) {
            tailscode_mpv_pool_clear(player);
            return FALSE;
        }
    }
    player->pool_width = width;
    player->pool_height = height;
    return TRUE;
}

/// A buffer GTK is not showing, waited for a little while GTK draws; none means this frame is
/// skipped, which mpv counts as a drop and plays on from.
static TailscodeMpvBuffer *tailscode_mpv_free_buffer(TailscodeMpv *player) {
    gint64 until = g_get_monotonic_time() + 100 * G_TIME_SPAN_MILLISECOND;
    TailscodeMpvBuffer *found = NULL;
    g_mutex_lock(&player->sync->lock);
    while (!player->stop && !found) {
        for (int index = 0; index < TAILSCODE_MPV_BUFFERS; index++) {
            TailscodeMpvBuffer *buffer = player->pool[index];
            if (buffer && !g_atomic_int_get(&buffer->busy)) {
                found = buffer;
                break;
            }
        }
        if (!found && !g_cond_wait_until(&player->sync->cond, &player->sync->lock, until)) break;
    }
    if (found) g_atomic_int_set(&found->busy, 1);
    g_mutex_unlock(&player->sync->lock);
    return found;
}

/// On GTK's thread: the newest drawn frame becomes the picture. A frame that was overtaken by a
/// newer one before GTK got to it was released by the frame thread without ever being shown.
static gboolean tailscode_mpv_present(gpointer raw) {
    TailscodeMpv *player = raw;
    g_mutex_lock(&player->sync->lock);
    TailscodeMpvBuffer *buffer = player->ready;
    gboolean failed = player->failed;
    player->ready = NULL;
    player->pending_present = 0;
    player->failed = FALSE;
    g_mutex_unlock(&player->sync->lock);
    if (failed) {
        tailscode_mpv_frames_ok = 0;
        tailscode_mpv_report(player, "error", "mpv could not hand its frames to GTK");
    }
    if (!buffer) return G_SOURCE_REMOVE;
    if (player->disposed || !player->picture) {
        tailscode_mpv_buffer_release(buffer);
        tailscode_mpv_buffer_unref(buffer);
        return G_SOURCE_REMOVE;
    }
    TailscodeMpvHold *hold = g_new0(TailscodeMpvHold, 1);
    hold->buffer = buffer;
    hold->fd = dup(buffer->fd);
    GdkDmabufTextureBuilder *builder = gdk_dmabuf_texture_builder_new();
    gdk_dmabuf_texture_builder_set_display(builder, gtk_widget_get_display(player->picture));
    gdk_dmabuf_texture_builder_set_width(builder, (unsigned)buffer->width);
    gdk_dmabuf_texture_builder_set_height(builder, (unsigned)buffer->height);
    gdk_dmabuf_texture_builder_set_fourcc(builder, buffer->fourcc);
    gdk_dmabuf_texture_builder_set_modifier(builder, buffer->modifier);
    gdk_dmabuf_texture_builder_set_premultiplied(builder, TRUE);
    gdk_dmabuf_texture_builder_set_n_planes(builder, 1);
    gdk_dmabuf_texture_builder_set_fd(builder, 0, hold->fd);
    gdk_dmabuf_texture_builder_set_stride(builder, 0, (unsigned)buffer->stride);
    gdk_dmabuf_texture_builder_set_offset(builder, 0, (unsigned)buffer->offset);
    GError *error = NULL;
    GdkTexture *texture = gdk_dmabuf_texture_builder_build(builder, tailscode_mpv_hold_done, hold, &error);
    g_object_unref(builder);
    if (!texture) {
        tailscode_mpv_frames_ok = 0;
        tailscode_mpv_report(player, "error", error ? error->message : "GTK took no dmabuf");
        g_clear_error(&error);
        tailscode_mpv_hold_done(hold);
        return G_SOURCE_REMOVE;
    }
    gtk_picture_set_paintable(GTK_PICTURE(player->picture), GDK_PAINTABLE(texture));
    g_object_unref(texture);
    return G_SOURCE_REMOVE;
}

static void tailscode_mpv_frames_update(void *raw) {
    TailscodeMpv *player = raw;
    g_mutex_lock(&player->sync->lock);
    player->wake = TRUE;
    g_cond_broadcast(&player->sync->cond);
    g_mutex_unlock(&player->sync->lock);
}

static gboolean tailscode_mpv_frames_context(TailscodeMpv *player, EGLContext *made) {
    eglBindAPI(EGL_OPENGL_API);
    const EGLint attributes[] = {
        EGL_CONTEXT_MAJOR_VERSION, 3, EGL_CONTEXT_MINOR_VERSION, 2,
        EGL_CONTEXT_OPENGL_PROFILE_MASK, EGL_CONTEXT_OPENGL_CORE_PROFILE_BIT, EGL_NONE};
    EGLConfig config = EGL_NO_CONFIG_KHR;
    if (!tailscode_mpv_has_extension(eglQueryString(player->egl, EGL_EXTENSIONS), "EGL_KHR_no_config_context")) {
        const EGLint wanted[] = {EGL_RENDERABLE_TYPE, EGL_OPENGL_BIT, EGL_NONE};
        EGLint count = 0;
        if (!eglChooseConfig(player->egl, wanted, &config, 1, &count) || count < 1) return FALSE;
    }
    *made = eglCreateContext(player->egl, config, EGL_NO_CONTEXT, attributes);
    if (*made == EGL_NO_CONTEXT) return FALSE;
    if (!eglMakeCurrent(player->egl, EGL_NO_SURFACE, EGL_NO_SURFACE, *made)) {
        eglDestroyContext(player->egl, *made);
        *made = EGL_NO_CONTEXT;
        return FALSE;
    }
    return TRUE;
}

static void tailscode_mpv_load(TailscodeMpv *player, const char *url) {
    const char *command[] = {"loadfile", url, "replace", NULL};
    mpv_command_async(player->mpv, 0, command);
}

/// On GTK's thread, once the frame thread knows whether it has a context: what was asked for in the
/// meantime is opened, or refused. A context that could not be had moves later players to a GL area.
static gboolean tailscode_mpv_frames_opened(gpointer raw) {
    TailscodeMpv *player = raw;
    g_mutex_lock(&player->sync->lock);
    player->pending_open = 0;
    int state = player->context_state;
    g_mutex_unlock(&player->sync->lock);
    char *url = player->held_url;
    player->held_url = NULL;
    if (player->disposed) {
        g_free(url);
        return G_SOURCE_REMOVE;
    }
    if (state != 1) {
        tailscode_mpv_frames_ok = 0;
        tailscode_mpv_report(player, "error", "mpv could not use this pane's OpenGL");
    } else if (url) {
        tailscode_mpv_load(player, url);
    }
    g_free(url);
    return G_SOURCE_REMOVE;
}

/// The frame thread: mpv's GL context lives here, so drawing a frame — and waiting for the moment
/// it is due, which mpv does inside the render call — never holds GTK's thread. Each frame is drawn
/// into a free buffer, finished on the GPU, and handed to GTK as the newest one.
static gpointer tailscode_mpv_frames_run(gpointer raw) {
    TailscodeMpv *player = raw;
    EGLContext context = EGL_NO_CONTEXT;
    mpv_render_context *render = NULL;
    gboolean made = tailscode_mpv_frames_context(player, &context);
    player->gbm_fd = -1;
    if (made) {
        player->gbm_fd = open(tailscode_mpv_render_node, O_RDWR | O_CLOEXEC);
        player->gbm = player->gbm_fd >= 0 ? gbm_create_device(player->gbm_fd) : NULL;
        made = player->gbm != NULL;
    }
    if (made) {
        mpv_opengl_init_params gl = {.get_proc_address = tailscode_mpv_egl_proc};
        int advanced = 0;
        mpv_render_param params[] = {
            {MPV_RENDER_PARAM_API_TYPE, (void *)MPV_RENDER_API_TYPE_OPENGL},
            {MPV_RENDER_PARAM_OPENGL_INIT_PARAMS, &gl},
            {MPV_RENDER_PARAM_ADVANCED_CONTROL, &advanced},
            {0, NULL}};
        made = mpv_render_context_create(&render, player->mpv, params) >= 0;
    }
    g_mutex_lock(&player->sync->lock);
    player->context_state = made ? 1 : -1;
    if (!player->stop) {
        player->pending_open = g_idle_add_full(G_PRIORITY_DEFAULT, tailscode_mpv_frames_opened, player, NULL);
    }
    g_mutex_unlock(&player->sync->lock);
    if (made) mpv_render_context_set_update_callback(render, tailscode_mpv_frames_update, player);
    while (made) {
        g_mutex_lock(&player->sync->lock);
        while (!player->wake && !player->stop) g_cond_wait(&player->sync->cond, &player->sync->lock);
        gboolean stop = player->stop;
        gboolean redraw = player->redraw;
        int width = player->want_width;
        int height = player->want_height;
        player->wake = FALSE;
        player->redraw = FALSE;
        g_mutex_unlock(&player->sync->lock);
        if (stop) break;
        uint64_t flags = mpv_render_context_update(render);
        if (width <= 0 || height <= 0) continue;
        if (width != player->pool_width || height != player->pool_height) redraw = TRUE;
        if (!(flags & MPV_RENDER_UPDATE_FRAME) && !redraw) continue;
        if (!tailscode_mpv_pool_fit(player, width, height)) {
            g_mutex_lock(&player->sync->lock);
            player->failed = TRUE;
            if (!player->pending_present && !player->stop) {
                player->pending_present = g_idle_add_full(G_PRIORITY_HIGH, tailscode_mpv_present, player, NULL);
            }
            g_mutex_unlock(&player->sync->lock);
            break;
        }
        TailscodeMpvBuffer *buffer = tailscode_mpv_free_buffer(player);
        if (!buffer) continue;
        mpv_opengl_fbo target = {.fbo = (int)buffer->fbo, .w = width, .h = height, .internal_format = GL_RGBA8};
        int flip = 0;
        mpv_render_param frame[] = {
            {MPV_RENDER_PARAM_OPENGL_FBO, &target},
            {MPV_RENDER_PARAM_FLIP_Y, &flip},
            {0, NULL}};
        gint64 began = g_get_monotonic_time();
        mpv_render_context_render(render, frame);
        glFinish();
        gint64 spent = g_get_monotonic_time() - began;
        tailscode_mpv_buffer_ref(buffer);
        g_mutex_lock(&player->sync->lock);
        player->renders++;
        player->render_us += spent;
        if (spent > player->render_max_us) player->render_max_us = spent;
        TailscodeMpvBuffer *overtaken = player->ready;
        player->ready = buffer;
        if (!player->pending_present && !player->stop) {
            player->pending_present = g_idle_add_full(G_PRIORITY_HIGH, tailscode_mpv_present, player, NULL);
        }
        g_mutex_unlock(&player->sync->lock);
        if (overtaken) {
            tailscode_mpv_buffer_release(overtaken);
            tailscode_mpv_buffer_unref(overtaken);
        }
        mpv_render_context_report_swap(render);
    }
    if (render) {
        mpv_render_context_set_update_callback(render, NULL, NULL);
        mpv_render_context_free(render);
    }
    if (context != EGL_NO_CONTEXT) {
        tailscode_mpv_pool_clear(player);
        eglMakeCurrent(player->egl, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
        eglDestroyContext(player->egl, context);
    }
    if (player->gbm) gbm_device_destroy(player->gbm);
    player->gbm = NULL;
    if (player->gbm_fd >= 0) close(player->gbm_fd);
    player->gbm_fd = -1;
    eglReleaseThread();
    return NULL;
}

/// The pane's size in device pixels is the size every frame is drawn at, so GTK shows each one
/// pixel for pixel and mpv does the scaling it does best.
static void tailscode_mpv_frames_resize(GtkDrawingArea *area, int width, int height, gpointer raw) {
    TailscodeMpv *player = raw;
    double scale = gtk_widget_get_scale_factor(GTK_WIDGET(area));
    GtkNative *native = gtk_widget_get_native(GTK_WIDGET(area));
    GdkSurface *surface = native ? gtk_native_get_surface(native) : NULL;
    if (surface) scale = gdk_surface_get_scale(surface);
    g_mutex_lock(&player->sync->lock);
    player->want_width = (int)ceil(width * scale);
    player->want_height = (int)ceil(height * scale);
    player->wake = TRUE;
    player->redraw = TRUE;
    g_cond_broadcast(&player->sync->cond);
    g_mutex_unlock(&player->sync->lock);
}

/// The frame thread is started when the pane first exists on screen, as a GL area made its context
/// then. mpv opens a video only into a render context that is there, so what is played before the
/// thread has one is held for it (`tailscode_mpv_play`) and nobody waits: GTK's thread used to stand
/// still here for up to three seconds, and a machine too busy to make a context in that time had its
/// clip called unplayable while the context was still being made.
static void tailscode_mpv_frames_realize(GtkWidget *widget, gpointer raw) {
    (void)widget;
    TailscodeMpv *player = raw;
    if (player->thread) return;
    player->thread = g_thread_new("tailscode-mpv", tailscode_mpv_frames_run, player);
}

/// Keeps `url` for a frame thread that is still making its context. A player whose area was never on
/// screen has no thread and holds nothing: that is a song, which needs no context.
static gboolean tailscode_mpv_frames_hold(TailscodeMpv *player, const char *url) {
    if (!player->frames || !player->thread) return FALSE;
    g_mutex_lock(&player->sync->lock);
    gboolean waiting = player->context_state == 0 || player->pending_open;
    g_mutex_unlock(&player->sync->lock);
    if (!waiting) return FALSE;
    g_free(player->held_url);
    player->held_url = g_strdup(url);
    return TRUE;
}

TailscodeMpv *tailscode_mpv_new(
    void (*event)(void *user, const char *kind, const char *text), void *user) {
    TailscodeMpv *player = g_new0(TailscodeMpv, 1);
    g_mutex_init(&player->asked);
    player->event = event;
    player->user = user;
    /// libmpv refuses to start under a locale whose decimal separator is not a dot, and GTK sets
    /// the process locale from the environment before this runs.
    setlocale(LC_NUMERIC, "C");
    player->mpv = mpv_create();
    if (!player->mpv) {
        tailscode_mpv_error = "mpv could not be created";
        tailscode_mpv_forget(player);
        return NULL;
    }
    mpv_set_option_string(player->mpv, "terminal", "no");
    mpv_set_option_string(player->mpv, "msg-level", "all=no");
    mpv_set_option_string(player->mpv, "vo", "libmpv");
    mpv_set_option_string(player->mpv, "hwdec", "auto-safe");
    mpv_set_option_string(player->mpv, "ytdl", "yes");
    mpv_set_option_string(
        player->mpv, "ytdl-format",
        "bestvideo[height<=?1080]+bestaudio/best[height<=?1080]/best");
    mpv_set_option_string(player->mpv, "idle", "yes");
    mpv_set_option_string(player->mpv, "keep-open", "no");
    mpv_set_option_string(player->mpv, "cache", "yes");
    tailscode_mpv_bound(player->mpv);
    mpv_set_option_string(player->mpv, "input-default-bindings", "no");
    mpv_set_option_string(player->mpv, "input-vo-keyboard", "no");
    mpv_set_option_string(player->mpv, "osc", "no");
    const char *extra = g_getenv("TAILSCODE_MPV_OPTIONS");
    if (extra && *extra) {
        gchar **pairs = g_strsplit(extra, ",", -1);
        for (gchar **pair = pairs; *pair; pair++) {
            gchar **kv = g_strsplit(*pair, "=", 2);
            if (kv[0] && kv[1]) mpv_set_option_string(player->mpv, kv[0], kv[1]);
            g_strfreev(kv);
        }
        g_strfreev(pairs);
    }
    int started = mpv_initialize(player->mpv);
    if (started < 0) {
        tailscode_mpv_error = mpv_error_string(started);
        mpv_destroy(player->mpv);
        tailscode_mpv_forget(player);
        return NULL;
    }
    mpv_observe_property(player->mpv, 0, "media-title", MPV_FORMAT_STRING);
    mpv_observe_property(player->mpv, 0, "pause", MPV_FORMAT_FLAG);
    mpv_observe_property(player->mpv, 0, "mute", MPV_FORMAT_FLAG);
    mpv_set_wakeup_callback(player->mpv, tailscode_mpv_wakeup, player);

    EGLDisplay egl = tailscode_mpv_frames_display();
    if (egl != EGL_NO_DISPLAY) {
        player->frames = TRUE;
        player->egl = egl;
        player->sync = tailscode_mpv_sync_new();
        GtkWidget *stage = gtk_overlay_new();
        player->probe = gtk_drawing_area_new();
        gtk_widget_set_hexpand(player->probe, TRUE);
        gtk_widget_set_vexpand(player->probe, TRUE);
        gtk_overlay_set_child(GTK_OVERLAY(stage), player->probe);
        player->picture = gtk_picture_new();
        gtk_picture_set_content_fit(GTK_PICTURE(player->picture), GTK_CONTENT_FIT_FILL);
        gtk_picture_set_can_shrink(GTK_PICTURE(player->picture), TRUE);
        GtkWidget *offload = gtk_graphics_offload_new(player->picture);
#if GTK_CHECK_VERSION(4, 16, 0)
        gtk_graphics_offload_set_black_background(GTK_GRAPHICS_OFFLOAD(offload), TRUE);
#endif
        gtk_widget_set_halign(offload, GTK_ALIGN_FILL);
        gtk_widget_set_valign(offload, GTK_ALIGN_FILL);
        gtk_widget_set_can_target(offload, FALSE);
        gtk_overlay_add_overlay(GTK_OVERLAY(stage), offload);
        gtk_widget_set_hexpand(stage, TRUE);
        gtk_widget_set_vexpand(stage, TRUE);
        g_signal_connect(player->probe, "resize", G_CALLBACK(tailscode_mpv_frames_resize), player);
        g_signal_connect(stage, "realize", G_CALLBACK(tailscode_mpv_frames_realize), player);
        player->area = stage;
        return player;
    }

    player->area = gtk_gl_area_new();
    gtk_gl_area_set_has_depth_buffer(GTK_GL_AREA(player->area), FALSE);
    gtk_gl_area_set_has_stencil_buffer(GTK_GL_AREA(player->area), FALSE);
    gtk_widget_set_hexpand(player->area, TRUE);
    gtk_widget_set_vexpand(player->area, TRUE);
    g_signal_connect(player->area, "realize", G_CALLBACK(tailscode_mpv_realize), player);
    g_signal_connect(player->area, "render", G_CALLBACK(tailscode_mpv_render), player);
    return player;
}

GtkWidget *tailscode_mpv_area(TailscodeMpv *player) { return player ? player->area : NULL; }

void tailscode_mpv_play(TailscodeMpv *player, const char *url) {
    if (!player || !player->mpv) return;
    if (!tailscode_mpv_frames_hold(player, url)) tailscode_mpv_load(player, url);
    player->playing = TRUE;
}

void tailscode_mpv_command(TailscodeMpv *player, const char *const *args) {
    if (!player || !player->mpv || !args) return;
    mpv_command_async(player->mpv, 0, (const char **)args);
}

gboolean tailscode_mpv_flag(TailscodeMpv *player, const char *name) {
    if (!player || !player->mpv) return FALSE;
    int value = 0;
    if (mpv_get_property(player->mpv, name, MPV_FORMAT_FLAG, &value) < 0) return FALSE;
    return value ? TRUE : FALSE;
}

double tailscode_mpv_number(TailscodeMpv *player, const char *name) {
    if (!player || !player->mpv) return -1;
    double value = -1;
    if (mpv_get_property(player->mpv, name, MPV_FORMAT_DOUBLE, &value) < 0) return -1;
    return value;
}

void tailscode_mpv_numeric_locale(void) { setlocale(LC_NUMERIC, "C"); }

/// A file's length and, for a video, one frame of it. A probe reads no further than the frame it
/// was asked for, decodes on one thread and shows the key frame nearest a tenth of the way in:
/// with mpv's own read-ahead, a decoding thread for every core and every frame from the key frame
/// to the exact spot decoded and kept as a reference, one frame of a 4K clip cost an mpv of its
/// own 595 MB of resident memory for 0.6 s, and costs it 161 MB for 0.24 s this way, 95 MB of
/// which is mpv with nothing loaded.
int tailscode_mpv_probe(const char *url, const char *poster_dir, double timeout, double *duration) {
    if (duration) *duration = -1;
    if (!url) return -1;
    mpv_handle *mpv = mpv_create();
    if (!mpv) return -1;
    mpv_set_option_string(mpv, "terminal", "no");
    mpv_set_option_string(mpv, "msg-level", "all=no");
    mpv_set_option_string(mpv, "config", "no");
    mpv_set_option_string(mpv, "ytdl", "no");
    mpv_set_option_string(mpv, "ao", "null");
    mpv_set_option_string(mpv, "hwdec", "no");
    mpv_set_option_string(mpv, "vd-lavc-threads", "1");
    mpv_set_option_string(mpv, "cache", "no");
    mpv_set_option_string(mpv, "demuxer-max-bytes", "8MiB");
    mpv_set_option_string(mpv, "demuxer-max-back-bytes", "0");
    mpv_set_option_string(mpv, "demuxer-readahead-secs", "0");
    mpv_set_option_string(mpv, "network-timeout", "15");
    if (poster_dir) {
        mpv_set_option_string(mpv, "aid", "no");
        mpv_set_option_string(mpv, "vo", "image");
        mpv_set_option_string(mpv, "vo-image-format", "jpg");
        mpv_set_option_string(mpv, "vo-image-jpeg-quality", "85");
        mpv_set_option_string(mpv, "vo-image-outdir", poster_dir);
        mpv_set_option_string(mpv, "frames", "1");
        mpv_set_option_string(mpv, "start", "10%");
        mpv_set_option_string(mpv, "hr-seek", "no");
    } else {
        mpv_set_option_string(mpv, "vo", "null");
        mpv_set_option_string(mpv, "vid", "no");
        mpv_set_option_string(mpv, "pause", "yes");
    }
    if (mpv_initialize(mpv) < 0) {
        mpv_destroy(mpv);
        return -1;
    }
    const char *command[] = {"loadfile", url, "replace", NULL};
    mpv_command(mpv, command);
    int status = TAILSCODE_MPV_PROBE_LATE;
    gint64 deadline = g_get_monotonic_time() + (gint64)(timeout * G_USEC_PER_SEC);
    while (g_get_monotonic_time() < deadline) {
        mpv_event *event = mpv_wait_event(mpv, 0.25);
        if (!event || event->event_id == MPV_EVENT_NONE) continue;
        if (event->event_id == MPV_EVENT_FILE_LOADED) {
            status = 0;
            double length = -1;
            if (mpv_get_property(mpv, "duration", MPV_FORMAT_DOUBLE, &length) >= 0 && duration) {
                *duration = length;
            }
            if (!poster_dir) break;
        } else if (event->event_id == MPV_EVENT_END_FILE) {
            mpv_event_end_file *end = event->data;
            if (end && end->reason == MPV_END_FILE_REASON_ERROR) {
                status = end->error == MPV_ERROR_LOADING_FAILED ? TAILSCODE_MPV_PROBE_UNREAD : -1;
            }
            break;
        } else if (event->event_id == MPV_EVENT_SHUTDOWN) {
            break;
        }
    }
    mpv_terminate_destroy(mpv);
    return status;
}

/// One exact frame of a clip as a PNG at `out_path`: the one shown at `at` seconds, or the last one
/// where `at` is negative. A headless mpv of its own opens the clip paused on that moment, so no
/// window is needed and nothing that is playing is touched. Returns 0 once the file is written.
/// Blocking, so never on the main thread.
int tailscode_mpv_frame(const char *url, double at, const char *out_path, double timeout) {
    if (!url || !out_path) return -1;
    mpv_handle *mpv = mpv_create();
    if (!mpv) return -1;
    char start[G_ASCII_DTOSTR_BUF_SIZE];
    if (at < 0) {
        g_strlcpy(start, "100%", sizeof start);
    } else {
        g_ascii_formatd(start, sizeof start, "%.4f", at);
    }
    const char *options[][2] = {
        {"terminal", "no"},        {"msg-level", "all=no"},  {"config", "no"},
        {"ytdl", "no"},            {"ao", "null"},           {"vo", "null"},
        {"aid", "no"},             {"sid", "no"},            {"hwdec", "no"},
        {"pause", "yes"},          {"keep-open", "always"},  {"hr-seek", "yes"},
        {"start", start},          {"vd-lavc-threads", "2"}, {"cache", "no"},
        {"demuxer-max-bytes", "16MiB"},                      {"demuxer-max-back-bytes", "0"},
        {"demuxer-readahead-secs", "0"},                     {"network-timeout", "15"},
        {"screenshot-high-bit-depth", "no"},                 {"screenshot-tag-colorspace", "no"},
    };
    for (gsize index = 0; index < G_N_ELEMENTS(options); index++) {
        mpv_set_option_string(mpv, options[index][0], options[index][1]);
    }
    if (mpv_initialize(mpv) < 0) {
        mpv_destroy(mpv);
        return -1;
    }
    const char *load[] = {"loadfile", url, "replace", NULL};
    mpv_command(mpv, load);
    int status = -1;
    gint64 deadline = g_get_monotonic_time() + (gint64)(timeout * G_USEC_PER_SEC);
    while (g_get_monotonic_time() < deadline) {
        mpv_event *event = mpv_wait_event(mpv, 0.25);
        if (!event || event->event_id == MPV_EVENT_NONE) continue;
        if (event->event_id == MPV_EVENT_PLAYBACK_RESTART) {
            const char *shot[] = {"screenshot-to-file", out_path, "video", NULL};
            status = mpv_command(mpv, shot) < 0 ? -1 : 0;
            break;
        }
        if (event->event_id == MPV_EVENT_END_FILE || event->event_id == MPV_EVENT_SHUTDOWN) break;
    }
    mpv_terminate_destroy(mpv);
    return status;
}

/// Teardown in the only order that is safe: stop mpv calling back, take the widget out of the
/// tree so GTK can never render into a dead player, free the GL objects while their context is
/// still current, and only then let mpv go.
/// The frame path's teardown: the thread is stopped and joined first, so mpv's render context and
/// every GL object die on the thread that made them, and no frame is handed over after this.
static void tailscode_mpv_frames_free(TailscodeMpv *player) {
    g_mutex_lock(&player->sync->lock);
    player->stop = TRUE;
    g_cond_broadcast(&player->sync->cond);
    g_mutex_unlock(&player->sync->lock);
    if (player->thread) g_thread_join(player->thread);
    player->thread = NULL;
    if (player->pending_open) {
        g_source_remove(player->pending_open);
        player->pending_open = 0;
    }
    g_clear_pointer(&player->held_url, g_free);
    if (player->pending_present) {
        g_source_remove(player->pending_present);
        player->pending_present = 0;
    }
    if (player->ready) {
        tailscode_mpv_buffer_release(player->ready);
        tailscode_mpv_buffer_unref(player->ready);
        player->ready = NULL;
    }
    if (player->picture) gtk_picture_set_paintable(GTK_PICTURE(player->picture), NULL);
    GtkWidget *stage = player->area;
    player->area = NULL;
    player->picture = NULL;
    if (stage) {
        g_signal_handlers_disconnect_by_data(stage, player);
        if (player->probe) g_signal_handlers_disconnect_by_data(player->probe, player);
        if (gtk_widget_get_parent(stage)) gtk_widget_unparent(stage);
    }
    player->probe = NULL;
    tailscode_mpv_take_back(player, &player->pending_events);
    if (player->mpv) {
        mpv_destroy(player->mpv);
        player->mpv = NULL;
    }
    tailscode_mpv_sync_unref(player->sync);
    tailscode_mpv_forget(player);
}

void tailscode_mpv_free(TailscodeMpv *player) {
    if (!player) return;
    player->disposed = TRUE;
    player->event = NULL;
    if (player->frames) {
        if (player->mpv) mpv_set_wakeup_callback(player->mpv, NULL, NULL);
        tailscode_mpv_frames_free(player);
        return;
    }
    if (player->render) mpv_render_context_set_update_callback(player->render, NULL, NULL);
    if (player->mpv) mpv_set_wakeup_callback(player->mpv, NULL, NULL);
    tailscode_mpv_take_back(player, &player->pending_render);
    tailscode_mpv_take_back(player, &player->pending_events);
    GtkWidget *area = player->area;
    player->area = NULL;
    if (area) {
        g_signal_handlers_disconnect_by_data(area, player);
        if (player->render && gtk_widget_get_realized(area)) {
            gtk_gl_area_make_current(GTK_GL_AREA(area));
        }
    }
    if (player->render) {
        mpv_render_context_free(player->render);
        player->render = NULL;
    }
    if (area && gtk_widget_get_parent(area)) gtk_widget_unparent(area);
    if (player->mpv) {
        mpv_destroy(player->mpv);
        player->mpv = NULL;
    }
    tailscode_mpv_forget(player);
}

#else

gboolean tailscode_mpv_available(void) { return FALSE; }

const char *tailscode_mpv_text(TailscodeMpv *player, const char *name) {
    (void)player;
    (void)name;
    return "";
}

void tailscode_mpv_take_render_stats(TailscodeMpv *player, guint64 *renders, gint64 *total_us, gint64 *max_us) {
    (void)player;
    if (renders) *renders = 0;
    if (total_us) *total_us = 0;
    if (max_us) *max_us = 0;
}

double tailscode_mpv_number(TailscodeMpv *player, const char *name) {
    (void)player;
    (void)name;
    return -1;
}

void tailscode_mpv_numeric_locale(void) {}

int tailscode_mpv_probe(const char *url, const char *poster_dir, double timeout, double *duration) {
    (void)url;
    (void)poster_dir;
    (void)timeout;
    if (duration) *duration = -1;
    return -1;
}

int tailscode_mpv_frame(const char *url, double at, const char *out_path, double timeout) {
    (void)url;
    (void)at;
    (void)out_path;
    (void)timeout;
    return -1;
}

const char *tailscode_mpv_last_error(void) { return "this build has no libmpv"; }

TailscodeMpv *tailscode_mpv_new(
    void (*event)(void *user, const char *kind, const char *text), void *user) {
    (void)event;
    (void)user;
    return NULL;
}

GtkWidget *tailscode_mpv_area(TailscodeMpv *player) {
    (void)player;
    return NULL;
}

void tailscode_mpv_play(TailscodeMpv *player, const char *url) {
    (void)player;
    (void)url;
}

void tailscode_mpv_command(TailscodeMpv *player, const char *const *args) {
    (void)player;
    (void)args;
}

gboolean tailscode_mpv_flag(TailscodeMpv *player, const char *name) {
    (void)player;
    (void)name;
    return FALSE;
}

void tailscode_mpv_free(TailscodeMpv *player) { (void)player; }

#endif

#ifdef TAILSCODE_HAS_WEBKIT
#include <dlfcn.h>
#include <webkit/webkit.h>

struct TailscodeWeb {
    WebKitWebView *view;
    void (*event)(void *user, const char *kind, const char *text);
    void *user;
    gboolean disposed;
};

static gboolean tailscode_web_is_engine_folder(const char *folder) {
    char *process = g_build_filename(folder, "WebKitNetworkProcess", NULL);
    gboolean found = g_file_test(process, G_FILE_TEST_IS_EXECUTABLE);
    g_free(process);
    return found;
}

/// The library alone draws nothing: a page runs in WebKit's own programs, which a distribution keeps
/// beside the library or in libexec, and WebKit ends the whole app when it cannot start one. A copy
/// that carries the library without them, as the Steam Deck's does, has no browser.
static gboolean tailscode_web_finds_its_processes(void) {
    static const char *const known[] = {
        "/usr/lib/webkitgtk-6.0", "/usr/lib64/webkitgtk-6.0", "/usr/libexec/webkitgtk-6.0",
        "/usr/lib/x86_64-linux-gnu/webkitgtk-6.0", "/usr/lib/aarch64-linux-gnu/webkitgtk-6.0",
        "/app/libexec/webkitgtk-6.0", "/app/lib/webkitgtk-6.0",
    };
    for (gsize i = 0; i < G_N_ELEMENTS(known); i++) {
        if (tailscode_web_is_engine_folder(known[i])) return TRUE;
    }
    Dl_info library;
    if (dladdr((void *)webkit_web_view_new, &library) == 0 || library.dli_fname == NULL) return FALSE;
    char *beside = g_path_get_dirname(library.dli_fname);
    char *inside = g_build_filename(beside, "webkitgtk-6.0", NULL);
    char *libexec = g_build_filename(beside, "..", "libexec", "webkitgtk-6.0", NULL);
    gboolean found = tailscode_web_is_engine_folder(inside) || tailscode_web_is_engine_folder(libexec);
    g_free(libexec);
    g_free(inside);
    g_free(beside);
    return found;
}

gboolean tailscode_web_available(void) {
    static gsize answer = 0;
    if (g_once_init_enter(&answer)) {
        g_once_init_leave(&answer, tailscode_web_finds_its_processes() ? 1 : 2);
    }
    return answer == 1;
}

static void tailscode_web_report(TailscodeWeb *web, const char *kind, const char *text) {
    if (web->event && !web->disposed) web->event(web->user, kind, text ? text : "");
}

static void tailscode_web_history(TailscodeWeb *web) {
    char state[8];
    g_snprintf(
        state, sizeof state, "%d%d", webkit_web_view_can_go_back(web->view) ? 1 : 0,
        webkit_web_view_can_go_forward(web->view) ? 1 : 0);
    tailscode_web_report(web, "history", state);
}

static void tailscode_web_notify_title(GObject *object, GParamSpec *spec, gpointer raw) {
    (void)object;
    (void)spec;
    TailscodeWeb *web = raw;
    tailscode_web_report(web, "title", webkit_web_view_get_title(web->view));
}

static void tailscode_web_notify_uri(GObject *object, GParamSpec *spec, gpointer raw) {
    (void)object;
    (void)spec;
    TailscodeWeb *web = raw;
    tailscode_web_report(web, "uri", webkit_web_view_get_uri(web->view));
    tailscode_web_history(web);
}

static void tailscode_web_notify_progress(GObject *object, GParamSpec *spec, gpointer raw) {
    (void)object;
    (void)spec;
    TailscodeWeb *web = raw;
    char fraction[16];
    g_ascii_formatd(
        fraction, sizeof fraction, "%.3f", webkit_web_view_get_estimated_load_progress(web->view));
    tailscode_web_report(web, "progress", fraction);
}

static gboolean tailscode_web_failed(
    WebKitWebView *view, WebKitLoadEvent event, gchar *uri, GError *error, gpointer raw) {
    (void)view;
    (void)event;
    (void)uri;
    TailscodeWeb *web = raw;
    if (error && error->code == WEBKIT_NETWORK_ERROR_CANCELLED) return FALSE;
    tailscode_web_report(web, "error", error ? error->message : "that page would not open");
    return FALSE;
}

static void tailscode_web_load_changed(
    WebKitWebView *view, WebKitLoadEvent event, gpointer raw) {
    (void)view;
    TailscodeWeb *web = raw;
    if (event == WEBKIT_LOAD_FINISHED) {
        tailscode_web_report(web, "progress", "1");
        tailscode_web_report(web, "title", webkit_web_view_get_title(web->view));
        tailscode_web_history(web);
    }
}

/// A page that fills the screen has the keyboard to itself, Escape included, which is how it is left.
static gboolean tailscode_web_filled_screen(WebKitWebView *view, gpointer raw) {
    g_object_set_data(G_OBJECT(view), tailscode_filling_key, GINT_TO_POINTER(1));
    tailscode_web_report(raw, "fullscreen", "1");
    return FALSE;
}

static gboolean tailscode_web_left_screen(WebKitWebView *view, gpointer raw) {
    g_object_set_data(G_OBJECT(view), tailscode_filling_key, NULL);
    tailscode_web_report(raw, "fullscreen", "0");
    return FALSE;
}

/// WebKitGTK's Skia GPU worker dies inside NVIDIA's EGL when it tears down — a SIGSEGV in
/// libnvidia-eglcore under __call_tls_dtors on the SkiaGPUWorker thread, every time a page is
/// let go of — which takes the whole web process and the page with it. The proprietary driver is
/// the only one that does it, so on a machine running it the web process paints on the CPU
/// instead, before the first process is ever spawned; a person who has set the variable
/// themselves is left alone.
static void tailscode_web_prepare_process(void) {
    static gboolean prepared = FALSE;
    if (prepared) return;
    prepared = TRUE;
    if (g_getenv("WEBKIT_SKIA_ENABLE_CPU_RENDERING") != NULL) return;
    if (g_file_test("/proc/driver/nvidia/version", G_FILE_TEST_EXISTS)) {
        g_setenv("WEBKIT_SKIA_ENABLE_CPU_RENDERING", "1", FALSE);
    }
}

/// The web process died under the page. The page is gone with it, so whoever owns the view is
/// told and reloads what it was showing rather than leaving a blank pane.
static gboolean tailscode_web_terminated(
    WebKitWebView *view, WebKitWebProcessTerminationReason reason, gpointer raw) {
    (void)view;
    TailscodeWeb *web = raw;
    if (web == NULL || web->disposed || web->event == NULL) return TRUE;
    const char *why = reason == WEBKIT_WEB_PROCESS_CRASHED ? "crashed"
        : reason == WEBKIT_WEB_PROCESS_EXCEEDED_MEMORY_LIMIT ? "memory"
        : "terminated";
    web->event(web->user, "terminated", why);
    return TRUE;
}

TailscodeWeb *tailscode_web_new(
    void (*event)(void *user, const char *kind, const char *text), void *user) {
    tailscode_web_prepare_process();
    TailscodeWeb *web = g_new0(TailscodeWeb, 1);
    web->event = event;
    web->user = user;
    web->view = WEBKIT_WEB_VIEW(webkit_web_view_new());
    if (!web->view) {
        g_free(web);
        return NULL;
    }
    WebKitSettings *settings = webkit_web_view_get_settings(web->view);
    webkit_settings_set_enable_developer_extras(settings, TRUE);
    webkit_settings_set_enable_smooth_scrolling(settings, TRUE);
    webkit_settings_set_enable_webgl(settings, TRUE);
    webkit_settings_set_media_playback_requires_user_gesture(settings, FALSE);
    webkit_settings_set_javascript_can_open_windows_automatically(settings, FALSE);
    webkit_settings_set_hardware_acceleration_policy(
        settings, WEBKIT_HARDWARE_ACCELERATION_POLICY_ALWAYS);

    gtk_widget_set_hexpand(GTK_WIDGET(web->view), TRUE);
    gtk_widget_set_vexpand(GTK_WIDGET(web->view), TRUE);
    g_signal_connect(web->view, "notify::title", G_CALLBACK(tailscode_web_notify_title), web);
    g_signal_connect(web->view, "notify::uri", G_CALLBACK(tailscode_web_notify_uri), web);
    g_signal_connect(
        web->view, "notify::estimated-load-progress",
        G_CALLBACK(tailscode_web_notify_progress), web);
    g_signal_connect(web->view, "load-failed", G_CALLBACK(tailscode_web_failed), web);
    g_signal_connect(web->view, "load-changed", G_CALLBACK(tailscode_web_load_changed), web);
    g_signal_connect(web->view, "enter-fullscreen", G_CALLBACK(tailscode_web_filled_screen), web);
    g_signal_connect(web->view, "leave-fullscreen", G_CALLBACK(tailscode_web_left_screen), web);
    g_signal_connect(
        web->view, "web-process-terminated", G_CALLBACK(tailscode_web_terminated), web);
    return web;
}

GtkWidget *tailscode_web_widget(TailscodeWeb *web) {
    return web ? GTK_WIDGET(web->view) : NULL;
}

void tailscode_web_load(TailscodeWeb *web, const char *uri) {
    if (!web || !uri) return;
    webkit_web_view_load_uri(web->view, uri);
}

void tailscode_web_load_html(TailscodeWeb *web, const char *html, const char *base_uri) {
    if (!web || !html) return;
    webkit_web_view_load_html(web->view, html, base_uri);
}

void tailscode_web_verb(TailscodeWeb *web, const char *verb) {
    if (!web || !verb) return;
    if (g_strcmp0(verb, "back") == 0 && webkit_web_view_can_go_back(web->view)) {
        webkit_web_view_go_back(web->view);
    } else if (g_strcmp0(verb, "forward") == 0 && webkit_web_view_can_go_forward(web->view)) {
        webkit_web_view_go_forward(web->view);
    } else if (g_strcmp0(verb, "reload") == 0) {
        webkit_web_view_reload(web->view);
    } else if (g_strcmp0(verb, "stop") == 0) {
        webkit_web_view_stop_loading(web->view);
    }
}

/// Runs words of the app's own in the page, in a world where none of the page's names reach them.
void tailscode_page_run(GtkWidget *page, const char *script) {
    if (!page || !script || !tailscode_is_page(page)) return;
    webkit_web_view_evaluate_javascript(WEBKIT_WEB_VIEW(page), script, -1, "tailscode", NULL, NULL, NULL, NULL);
}

void tailscode_web_zoom(TailscodeWeb *web, double level) {
    if (!web) return;
    webkit_web_view_set_zoom_level(web->view, level);
}

void tailscode_web_free(TailscodeWeb *web) {
    if (!web) return;
    web->disposed = TRUE;
    web->event = NULL;
    if (web->view) {
        GtkWidget *widget = GTK_WIDGET(web->view);
        g_signal_handlers_disconnect_by_data(web->view, web);
        webkit_web_view_stop_loading(web->view);
        web->view = NULL;
        if (gtk_widget_get_parent(widget)) gtk_widget_unparent(widget);
    }
    g_free(web);
}

#else

gboolean tailscode_web_available(void) { return FALSE; }

TailscodeWeb *tailscode_web_new(
    void (*event)(void *user, const char *kind, const char *text), void *user) {
    (void)event;
    (void)user;
    return NULL;
}

GtkWidget *tailscode_web_widget(TailscodeWeb *web) {
    (void)web;
    return NULL;
}

void tailscode_web_load(TailscodeWeb *web, const char *uri) {
    (void)web;
    (void)uri;
}

void tailscode_web_load_html(TailscodeWeb *web, const char *html, const char *base_uri) {
    (void)web;
    (void)html;
    (void)base_uri;
}

void tailscode_web_verb(TailscodeWeb *web, const char *verb) {
    (void)web;
    (void)verb;
}

void tailscode_page_run(GtkWidget *page, const char *script) {
    (void)page;
    (void)script;
}

void tailscode_web_zoom(TailscodeWeb *web, double level) {
    (void)web;
    (void)level;
}

void tailscode_web_free(TailscodeWeb *web) { (void)web; }

#endif

static gboolean tailscode_hex_rgb(const char *hex, double *r, double *g, double *b) {
    if (!hex) return FALSE;
    if (hex[0] == '#') hex++;
    if (strlen(hex) < 6) return FALSE;
    unsigned int value = 0;
    if (sscanf(hex, "%06x", &value) != 1) return FALSE;
    *r = ((value >> 16) & 0xff) / 255.0;
    *g = ((value >> 8) & 0xff) / 255.0;
    *b = (value & 0xff) / 255.0;
    return TRUE;
}

static void tailscode_cairo_set_hex(cairo_t *cr, const char *hex, double alpha) {
    double r = 0.5, g = 0.5, b = 0.5;
    tailscode_hex_rgb(hex, &r, &g, &b);
    cairo_set_source_rgba(cr, r, g, b, alpha);
}

static void tailscode_cairo_round_rect(
    cairo_t *cr, double x, double y, double w, double h, double radius) {
    if (w <= 0 || h <= 0) return;
    if (radius > w / 2.0) radius = w / 2.0;
    if (radius > h / 2.0) radius = h / 2.0;
    if (radius <= 0) {
        cairo_rectangle(cr, x, y, w, h);
        return;
    }
    cairo_new_sub_path(cr);
    cairo_arc(cr, x + w - radius, y + radius, radius, -G_PI_2, 0);
    cairo_arc(cr, x + w - radius, y + h - radius, radius, 0, G_PI_2);
    cairo_arc(cr, x + radius, y + h - radius, radius, G_PI_2, G_PI);
    cairo_arc(cr, x + radius, y + radius, radius, G_PI, 3 * G_PI_2);
    cairo_close_path(cr);
}

static void tailscode_pango_font(PangoLayout *layout, int size, int weight) {
    PangoFontDescription *font = pango_font_description_new();
    pango_font_description_set_family(font, "Inter, Cantarell, sans-serif");
    pango_font_description_set_absolute_size(font, size * PANGO_SCALE);
    pango_font_description_set_weight(font, weight);
    pango_layout_set_font_description(layout, font);
    pango_font_description_free(font);
}

static cairo_status_t tailscode_png_write(void *closure, const unsigned char *data, unsigned int length) {
    g_byte_array_append((GByteArray *)closure, data, length);
    return CAIRO_STATUS_SUCCESS;
}

static void tailscode_plate_text(
    cairo_t *cr, PangoLayout *layout, const char *text, double cx, double cy, int size,
    int weight, const char *hex) {
    if (!text || !*text) return;
    pango_layout_set_attributes(layout, NULL);
    pango_layout_set_width(layout, -1);
    pango_layout_set_ellipsize(layout, PANGO_ELLIPSIZE_NONE);
    pango_layout_set_text(layout, text, -1);
    tailscode_pango_font(layout, size, weight);
    int width = 0, height = 0;
    pango_layout_get_pixel_size(layout, &width, &height);
    tailscode_cairo_set_hex(cr, hex, 1.0);
    cairo_move_to(cr, cx - width / 2.0, cy - height / 2.0);
    pango_cairo_show_layout(cr, layout);
}

static void tailscode_plate_squircle(cairo_t *cr, double side, double inset, double radius) {
    double box = side - 2.0 * inset;
    tailscode_cairo_round_rect(cr, inset, inset, box, box, radius);
}

unsigned char *tailscode_notification_plate_png(
    const char *tone, const char *ink, const char *canvas, const char *glyph,
    const void *picture, gsize picture_len, gsize *out_len) {
    if (out_len) *out_len = 0;
    if (!tone || !ink) return NULL;
    const int side = 512;
    const double inset = 10;
    const double radius = 112;
    cairo_surface_t *surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, side, side);
    if (cairo_surface_status(surface) != CAIRO_STATUS_SUCCESS) {
        cairo_surface_destroy(surface);
        return NULL;
    }
    cairo_t *cr = cairo_create(surface);
    cairo_set_operator(cr, CAIRO_OPERATOR_SOURCE);
    cairo_set_source_rgba(cr, 0, 0, 0, 0);
    cairo_paint(cr);
    cairo_set_operator(cr, CAIRO_OPERATOR_OVER);

    GdkPixbuf *pixbuf = NULL;
    if (picture && picture_len > 32) {
        GError *error = NULL;
        pixbuf = tailscode_pixbuf_from_bytes(picture, picture_len, &error);
        g_clear_error(&error);
    }

    PangoLayout *layout = pango_cairo_create_layout(cr);
    if (pixbuf) {
        cairo_save(cr);
        tailscode_plate_squircle(cr, side, inset, radius);
        cairo_clip(cr);
        int pw = gdk_pixbuf_get_width(pixbuf);
        int ph = gdk_pixbuf_get_height(pixbuf);
        double box = side - 2.0 * inset;
        double scale = (pw > 0 && ph > 0) ? box / (double)(pw < ph ? pw : ph) : 1;
        double dw = pw * scale;
        double dh = ph * scale;
        cairo_translate(cr, inset + (box - dw) / 2.0, inset + (box - dh) / 2.0);
        cairo_scale(cr, scale, scale);
        gdk_cairo_set_source_pixbuf(cr, pixbuf, 0, 0);
        cairo_paint(cr);
        cairo_restore(cr);
        g_object_unref(pixbuf);

        cairo_save(cr);
        tailscode_plate_squircle(cr, side, inset, radius);
        cairo_clip(cr);
        cairo_pattern_t *shade = cairo_pattern_create_radial(
            side * 0.78, side * 0.78, side * 0.05, side * 0.78, side * 0.78, side * 0.48);
        cairo_pattern_add_color_stop_rgba(shade, 0, 0, 0, 0, 0.42);
        cairo_pattern_add_color_stop_rgba(shade, 1, 0, 0, 0, 0);
        cairo_set_source(cr, shade);
        cairo_paint(cr);
        cairo_pattern_destroy(shade);
        cairo_restore(cr);

        double badge = 184;
        double cx = side - 36 - badge / 2.0;
        double cy = side - 36 - badge / 2.0;
        cairo_arc(cr, cx, cy, badge / 2.0 + 10, 0, 2 * G_PI);
        tailscode_cairo_set_hex(cr, canvas && *canvas ? canvas : "#111111", 1);
        cairo_fill(cr);
        cairo_arc(cr, cx, cy, badge / 2.0, 0, 2 * G_PI);
        tailscode_cairo_set_hex(cr, tone, 1);
        cairo_fill(cr);
        tailscode_plate_text(cr, layout, glyph, cx, cy, 104, 700, ink);
    } else {
        tailscode_plate_squircle(cr, side, inset, radius);
        tailscode_cairo_set_hex(cr, tone, 1);
        cairo_fill(cr);

        cairo_save(cr);
        tailscode_plate_squircle(cr, side, inset, radius);
        cairo_clip(cr);
        cairo_pattern_t *sheen = cairo_pattern_create_linear(0, inset, 0, side * 0.62);
        cairo_pattern_add_color_stop_rgba(sheen, 0, 1, 1, 1, 0.22);
        cairo_pattern_add_color_stop_rgba(sheen, 1, 1, 1, 1, 0);
        cairo_set_source(cr, sheen);
        cairo_paint(cr);
        cairo_pattern_destroy(sheen);
        cairo_restore(cr);

        cairo_save(cr);
        tailscode_cairo_round_rect(cr, 28, 28, side - 56, side - 56, radius - 16);
        cairo_set_source_rgba(cr, 1, 1, 1, 0.20);
        cairo_set_line_width(cr, 3);
        cairo_stroke(cr);
        cairo_restore(cr);

        tailscode_plate_text(cr, layout, glyph, side / 2.0, side / 2.0, 300, 700, ink);
    }

    g_object_unref(layout);
    cairo_destroy(cr);
    GByteArray *array = g_byte_array_new();
    cairo_status_t status = cairo_surface_write_to_png_stream(surface, tailscode_png_write, array);
    cairo_surface_destroy(surface);
    if (status != CAIRO_STATUS_SUCCESS || array->len == 0) {
        g_byte_array_free(array, TRUE);
        return NULL;
    }
    if (out_len) *out_len = array->len;
    return g_byte_array_free(array, FALSE);
}

void tailscode_clipboard_set_image_png(const void *bytes, gsize len) {
    if (!bytes || len == 0) return;
    GdkDisplay *display = gdk_display_get_default();
    GdkClipboard *clipboard = display ? gdk_display_get_clipboard(display) : NULL;
    if (!clipboard) return;
    GBytes *gbytes = g_bytes_new(bytes, len);
    GdkTexture *texture = gdk_texture_new_from_bytes(gbytes, NULL);
    g_bytes_unref(gbytes);
    if (!texture) return;
    gdk_clipboard_set_texture(clipboard, texture);
    g_object_unref(texture);
}

void tailscode_clipboard_set_text_and_image_png(const char *text, const void *bytes, gsize len) {
    GdkDisplay *display = gdk_display_get_default();
    GdkClipboard *clipboard = display ? gdk_display_get_clipboard(display) : NULL;
    if (!clipboard) return;
    GdkContentProvider *providers[2];
    int count = 0;
    if (text && *text) {
        providers[count++] = gdk_content_provider_new_typed(G_TYPE_STRING, text);
    }
    if (bytes && len > 0) {
        GBytes *gbytes = g_bytes_new(bytes, len);
        GdkTexture *texture = gdk_texture_new_from_bytes(gbytes, NULL);
        g_bytes_unref(gbytes);
        if (texture) {
            providers[count++] = gdk_content_provider_new_typed(GDK_TYPE_TEXTURE, texture);
            g_object_unref(texture);
        }
    }
    if (count == 0) return;
    if (count == 1) {
        gdk_clipboard_set_content(clipboard, providers[0]);
        g_object_unref(providers[0]);
        return;
    }
    GdkContentProvider *union_provider = gdk_content_provider_new_union(providers, count);
    gdk_clipboard_set_content(clipboard, union_provider);
    g_object_unref(union_provider);
}

typedef struct {
    void (*handler)(const char *path, void *data);
    void *data;
    GBytes *bytes;
} TailscodeFileSave;

static void tailscode_file_save_done(GObject *source, GAsyncResult *result, gpointer raw) {
    TailscodeFileSave *box = raw;
    GFile *file = gtk_file_dialog_save_finish(GTK_FILE_DIALOG(source), result, NULL);
    if (!file) {
        box->handler(NULL, box->data);
        g_bytes_unref(box->bytes);
        g_free(box);
        return;
    }
    gsize len = 0;
    const void *data = g_bytes_get_data(box->bytes, &len);
    GError *error = NULL;
    gboolean ok = g_file_replace_contents(
        file, data, len, NULL, FALSE, G_FILE_CREATE_REPLACE_DESTINATION, NULL, NULL, &error);
    if (error) g_error_free(error);
    char *path = ok ? g_file_get_path(file) : NULL;
    box->handler(path, box->data);
    g_free(path);
    g_object_unref(file);
    g_bytes_unref(box->bytes);
    g_free(box);
}

void tailscode_file_save(
    GtkWindow *parent, const char *suggested_name, const void *bytes, gsize len,
    void (*handler)(const char *path, void *data), void *data) {
    if (!bytes || len == 0) {
        handler(NULL, data);
        return;
    }
    TailscodeFileSave *box = g_new0(TailscodeFileSave, 1);
    box->handler = handler;
    box->data = data;
    box->bytes = g_bytes_new(bytes, len);
    GtkFileDialog *dialog = gtk_file_dialog_new();
    if (suggested_name && *suggested_name) {
        gtk_file_dialog_set_initial_name(dialog, suggested_name);
    }
    gtk_file_dialog_save(dialog, parent, NULL, tailscode_file_save_done, box);
    g_object_unref(dialog);
}

static GdkMonitor *tailscode_monitor_near(GtkWidget *near, gboolean *owned) {
    GdkDisplay *display = NULL;
    GdkMonitor *monitor = NULL;
    *owned = FALSE;
    if (near != NULL) {
        GtkRoot *root = gtk_widget_get_root(near);
        if (root != NULL) {
            GdkSurface *surface = gtk_native_get_surface(GTK_NATIVE(root));
            if (surface != NULL) {
                display = gdk_surface_get_display(surface);
                monitor = gdk_display_get_monitor_at_surface(display, surface);
            }
        }
    }
    if (monitor != NULL) return monitor;
    display = display != NULL ? display : gdk_display_get_default();
    if (display == NULL) return NULL;
    GListModel *monitors = gdk_display_get_monitors(display);
    if (monitors == NULL || g_list_model_get_n_items(monitors) == 0) return NULL;
    monitor = GDK_MONITOR(g_list_model_get_item(monitors, 0));
    *owned = monitor != NULL;
    return monitor;
}

void tailscode_monitor_size(GtkWidget *near, int *width, int *height) {
    *width = 0;
    *height = 0;
    gboolean owned = FALSE;
    GdkMonitor *monitor = tailscode_monitor_near(near, &owned);
    if (monitor == NULL) return;
    GdkRectangle area;
    gdk_monitor_get_geometry(monitor, &area);
    if (owned) g_object_unref(monitor);
    *width = area.width;
    *height = area.height;
}

int tailscode_monitor_workarea_height(GtkWidget *near) {
    GdkDisplay *display = NULL;
    GdkMonitor *monitor = NULL;

    if (near != NULL) {
        GtkRoot *root = gtk_widget_get_root(near);
        if (root != NULL) {
            GdkSurface *surface = gtk_native_get_surface(GTK_NATIVE(root));
            if (surface != NULL) {
                display = gdk_surface_get_display(surface);
                monitor = gdk_display_get_monitor_at_surface(display, surface);
            }
        }
    }
    if (monitor == NULL) {
        display = display != NULL ? display : gdk_display_get_default();
        if (display == NULL) return 0;
        GListModel *monitors = gdk_display_get_monitors(display);
        if (monitors == NULL || g_list_model_get_n_items(monitors) == 0) return 0;
        monitor = GDK_MONITOR(g_list_model_get_item(monitors, 0));
        if (monitor == NULL) return 0;
        GdkRectangle area;
        gdk_monitor_get_geometry(monitor, &area);
        g_object_unref(monitor);
        return area.height;
    }

    GdkRectangle area;
    gdk_monitor_get_geometry(monitor, &area);
    return area.height;
}

GtkWidget *tailscode_box_new_with_role(
    GtkOrientation orientation, int spacing, GtkAccessibleRole role) {
    return g_object_new(
        GTK_TYPE_BOX, "orientation", orientation, "spacing", spacing, "accessible-role", role,
        NULL);
}

void tailscode_fixed_place(GtkWidget *fixed, GtkWidget *child, double x, double y) {
    GskTransform *transform = gsk_transform_translate(
        NULL, &GRAPHENE_POINT_INIT((float)x, (float)y));
    gtk_fixed_set_child_transform(GTK_FIXED(fixed), child, transform);
    gsk_transform_unref(transform);
}

void tailscode_fixed_place_scaled(GtkWidget *fixed, GtkWidget *child, double x, double y, double scale) {
    GskTransform *transform = gsk_transform_translate(
        NULL, &GRAPHENE_POINT_INIT((float)x, (float)y));
    transform = gsk_transform_scale(transform, (float)scale, (float)scale);
    gtk_fixed_set_child_transform(GTK_FIXED(fixed), child, transform);
    gsk_transform_unref(transform);
}

/// Built from a move, a turn, a lean and a stretch, since GTK takes a bare matrix for one in space
/// and its software renderer paints such a child as a flat square.
void tailscode_fixed_place_mapped(
    GtkWidget *fixed, GtkWidget *child, double x, double y, double a, double b, double c, double d, double u,
    double v) {
    double across = MAX(hypot(a, b), 1e-4), area = a * d - b * c;
    double down = fabs(area) < 1e-6 ? 1e-4 : area / across;
    double lean = (a * c + b * d) / across / down;
    GskTransform *transform = gsk_transform_translate(NULL, &GRAPHENE_POINT_INIT((float)x, (float)y));
    transform = gsk_transform_rotate(transform, (float)(atan2(b, a) * 180 / G_PI));
    transform = gsk_transform_skew(transform, (float)(atan(lean) * 180 / G_PI), 0);
    transform = gsk_transform_scale(transform, (float)across, (float)down);
    transform = gsk_transform_translate(transform, &GRAPHENE_POINT_INIT((float)-u, (float)-v));
    gtk_fixed_set_child_transform(GTK_FIXED(fixed), child, transform);
    gsk_transform_unref(transform);
}

void tailscode_set_accessible_description(GtkWidget *widget, const char *text) {
    if (text && text[0] != '\0') {
        gtk_accessible_update_property(
            GTK_ACCESSIBLE(widget), GTK_ACCESSIBLE_PROPERTY_DESCRIPTION, text, -1);
    } else {
        gtk_accessible_reset_property(GTK_ACCESSIBLE(widget), GTK_ACCESSIBLE_PROPERTY_DESCRIPTION);
    }
}

int tailscode_accessible_role(GtkWidget *widget) {
    return (int)gtk_accessible_get_accessible_role(GTK_ACCESSIBLE(widget));
}

bool tailscode_ctrl_held(GtkWidget *near) {
    GdkDisplay *display = near != NULL ? gtk_widget_get_display(near) : NULL;
    if (display == NULL) display = gdk_display_get_default();
    if (display == NULL) return false;
    GdkSeat *seat = gdk_display_get_default_seat(display);
    if (seat == NULL) return false;
    GdkDevice *keyboard = gdk_seat_get_keyboard(seat);
    if (keyboard == NULL) return false;
    GdkModifierType state = gdk_device_get_modifier_state(keyboard);
    return (state & GDK_CONTROL_MASK) != 0;
}

bool tailscode_shift_held(GtkWidget *near) {
    GdkDisplay *display = near != NULL ? gtk_widget_get_display(near) : NULL;
    if (display == NULL) display = gdk_display_get_default();
    if (display == NULL) return false;
    GdkSeat *seat = gdk_display_get_default_seat(display);
    if (seat == NULL) return false;
    GdkDevice *keyboard = gdk_seat_get_keyboard(seat);
    if (keyboard == NULL) return false;
    GdkModifierType state = gdk_device_get_modifier_state(keyboard);
    return (state & GDK_SHIFT_MASK) != 0;
}

#include <epoxy/gl.h>
#include <stdatomic.h>

/// The loop meter's ledger. Every field is touched only on the thread that runs the default main
/// context: the poll function runs there, and so does the once-a-second read.
static gint64 meter_slice_start = 0;
static gint64 meter_mark = 0;
static gint64 meter_busy = 0;
static gint64 meter_idle = 0;
static gint64 meter_worst = 0;
static gboolean meter_installed = FALSE;

/// Busy is everything outside `g_poll`: time spent dispatching, painting, laying out. A read in the
/// middle of a busy slice books what has run so far and leaves the slice open, so the worst slice
/// is still measured from where it really began.
static gint tailscode_meter_poll(GPollFD *fds, guint count, gint timeout) {
    gint64 enter = g_get_monotonic_time();
    if (meter_slice_start != 0) {
        gint64 slice = enter - meter_slice_start;
        if (slice > meter_worst) meter_worst = slice;
        meter_busy += enter - meter_mark;
    }
    gint result = g_poll(fds, count, timeout);
    gint64 out = g_get_monotonic_time();
    meter_idle += out - enter;
    meter_slice_start = out;
    meter_mark = out;
    return result;
}

void tailscode_loop_meter_install(void) {
    if (meter_installed) return;
    meter_installed = TRUE;
    gint64 now = g_get_monotonic_time();
    meter_slice_start = now;
    meter_mark = now;
    g_main_context_set_poll_func(g_main_context_default(), tailscode_meter_poll);
}

void tailscode_loop_meter_take(TailscodeLoopSample *out) {
    gint64 now = g_get_monotonic_time();
    if (meter_slice_start != 0) {
        meter_busy += now - meter_mark;
        gint64 open = now - meter_slice_start;
        if (open > meter_worst) meter_worst = open;
    }
    meter_mark = now;
    out->now_us = now;
    out->busy_us = meter_busy;
    out->idle_us = meter_idle;
    out->worst_us = meter_worst;
    meter_busy = 0;
    meter_idle = 0;
    meter_worst = 0;
}

static _Atomic gint64 watchdog_answer = 0;
static _Atomic int watchdog_pending = 0;

static gboolean tailscode_watchdog_pong(gpointer unused) {
    (void)unused;
    atomic_store(&watchdog_answer, g_get_monotonic_time());
    atomic_store(&watchdog_pending, 0);
    return G_SOURCE_REMOVE;
}

/// At most one ping is ever queued: a loop that has stopped answering is not handed a second one
/// to answer, so a long stall costs one idle source rather than one per half second.
void tailscode_watchdog_ping(void) {
    if (atomic_load(&watchdog_answer) == 0) atomic_store(&watchdog_answer, g_get_monotonic_time());
    if (atomic_exchange(&watchdog_pending, 1)) return;
    g_idle_add_full(G_PRIORITY_DEFAULT, tailscode_watchdog_pong, NULL, NULL);
}

gint64 tailscode_watchdog_answered(void) { return atomic_load(&watchdog_answer); }

typedef struct {
    void (*handler)(int visible, void *data);
    void *data;
    int last;
    GWeakRef window;
} TailscodeVisibility;

/// Mapped, and not minimised or suspended: the toplevel states a compositor reports when nothing
/// the window draws can be seen. A window with no surface yet is not visible.
static int tailscode_window_shown(GtkWidget *window) {
    if (!gtk_widget_get_mapped(window)) return 0;
    GdkSurface *surface = gtk_native_get_surface(GTK_NATIVE(window));
    if (surface == NULL || !GDK_IS_TOPLEVEL(surface)) return 0;
    GdkToplevelState state = gdk_toplevel_get_state(GDK_TOPLEVEL(surface));
    return (state & (GDK_TOPLEVEL_STATE_MINIMIZED | GDK_TOPLEVEL_STATE_SUSPENDED)) == 0;
}

/// The window is held through a weak reference because the surface outlives the widget for a
/// moment during teardown, and a state change in that moment must find nothing rather than a
/// widget that is being finalised.
static void tailscode_visibility_changed(TailscodeVisibility *watch) {
    if (tailscode_is_quitting()) return;
    GtkWidget *window = g_weak_ref_get(&watch->window);
    if (window == NULL) return;
    int shown = tailscode_window_shown(window);
    g_object_unref(window);
    if (shown == watch->last) return;
    watch->last = shown;
    watch->handler(shown, watch->data);
}

static void tailscode_visibility_widget(GtkWidget *window, gpointer raw) {
    (void)window;
    tailscode_visibility_changed(raw);
}

static void tailscode_visibility_surface(GObject *surface, GParamSpec *spec, gpointer raw) {
    (void)surface;
    (void)spec;
    tailscode_visibility_changed(raw);
}

gboolean tailscode_window_is_visible(GtkWidget *window) {
    return window != NULL && GTK_IS_NATIVE(window) && tailscode_window_shown(window);
}

void tailscode_window_watch_visibility(
    GtkWidget *window, void (*handler)(int visible, void *data), void *data) {
    if (window == NULL || !GTK_IS_NATIVE(window) || handler == NULL) return;
    TailscodeVisibility *watch = g_new0(TailscodeVisibility, 1);
    watch->handler = handler;
    watch->data = data;
    watch->last = tailscode_window_shown(window);
    g_weak_ref_init(&watch->window, window);
    g_signal_connect_data(window, "map", G_CALLBACK(tailscode_visibility_widget), watch, NULL, 0);
    g_signal_connect_data(window, "unmap", G_CALLBACK(tailscode_visibility_widget), watch, NULL, 0);
    GdkSurface *surface = gtk_native_get_surface(GTK_NATIVE(window));
    if (surface != NULL) {
        g_signal_connect_data(
            surface, "notify::state", G_CALLBACK(tailscode_visibility_surface), watch, NULL, 0);
    }
}

const char *tailscode_renderer_name(GtkWidget *window) {
    if (window == NULL || !GTK_IS_NATIVE(window)) return NULL;
    GskRenderer *renderer = gtk_native_get_renderer(GTK_NATIVE(window));
    return renderer ? G_OBJECT_TYPE_NAME(renderer) : NULL;
}

char *tailscode_gl_vendor(GtkWidget *window) {
    if (window == NULL || !GTK_IS_NATIVE(window)) return NULL;
    GdkSurface *surface = gtk_native_get_surface(GTK_NATIVE(window));
    if (surface == NULL) return NULL;
    GError *error = NULL;
    GdkGLContext *context = gdk_surface_create_gl_context(surface, &error);
    if (context == NULL) {
        g_clear_error(&error);
        return NULL;
    }
    char *vendor = NULL;
    if (gdk_gl_context_realize(context, &error)) {
        gdk_gl_context_make_current(context);
        const GLubyte *text = glGetString(GL_VENDOR);
        if (text) vendor = g_strdup((const char *)text);
        gdk_gl_context_clear_current();
    }
    g_clear_error(&error);
    g_object_unref(context);
    return vendor;
}

static GDBusConnection *notify_bus = NULL;
static guint notify_subscription = 0;
static void (*notify_action)(guint32 id, const char *action, void *data) = NULL;
static void (*notify_closed)(guint32 id, void *data) = NULL;
static void *notify_action_data = NULL;
static guint notify_closed_subscription = 0;
static gboolean notify_caps_known = FALSE;
static gboolean notify_markup = TRUE;
static gboolean notify_inline_reply = FALSE;
static gboolean notify_files = FALSE;
static void (*notify_replied)(guint32 id, const char *text, void *data) = NULL;
static guint notify_replied_subscription = 0;

static void tailscode_notify_ensure_bus(void) {
    if (notify_bus) return;
    GError *error = NULL;
    notify_bus = g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, &error);
    g_clear_error(&error);
}

static void tailscode_notify_read_caps(void) {
    if (notify_caps_known || !notify_bus) return;
    GError *error = NULL;
    GVariant *reply = g_dbus_connection_call_sync(
        notify_bus, "org.freedesktop.Notifications", "/org/freedesktop/Notifications",
        "org.freedesktop.Notifications", "GetCapabilities", g_variant_new("()"),
        G_VARIANT_TYPE("(as)"), G_DBUS_CALL_FLAGS_NONE, 1500, NULL, &error);
    g_clear_error(&error);
    notify_markup = FALSE;
    notify_inline_reply = FALSE;
    notify_files = FALSE;
    if (reply) {
        GVariant *list = g_variant_get_child_value(reply, 0);
        gsize count = list ? g_variant_n_children(list) : 0;
        for (gsize index = 0; index < count; index++) {
            GVariant *item = g_variant_get_child_value(list, index);
            const char *name = item ? g_variant_get_string(item, NULL) : NULL;
            if (name && strcmp(name, "body-markup") == 0) notify_markup = TRUE;
            if (name && strcmp(name, "inline-reply") == 0) notify_inline_reply = TRUE;
            if (name && strcmp(name, "x-kde-urls") == 0) notify_files = TRUE;
            if (item) g_variant_unref(item);
        }
        if (list) g_variant_unref(list);
        g_variant_unref(reply);
    }
    notify_caps_known = TRUE;
}

static void tailscode_notify_action_invoked(
    GDBusConnection *connection, const char *sender, const char *path, const char *interface,
    const char *signal, GVariant *parameters, gpointer user_data) {
    (void)connection;
    (void)sender;
    (void)path;
    (void)interface;
    (void)signal;
    (void)user_data;
    if (!notify_action || !parameters) return;
    guint32 id = 0;
    const char *action = "";
    if (!g_variant_is_of_type(parameters, G_VARIANT_TYPE("(us)"))) return;
    g_variant_get(parameters, "(us)", &id, &action);
    notify_action(id, action ? action : "", notify_action_data);
}

static void tailscode_notify_closed_signal(
    GDBusConnection *connection, const char *sender, const char *path, const char *interface,
    const char *signal, GVariant *parameters, gpointer user_data) {
    (void)connection;
    (void)sender;
    (void)path;
    (void)interface;
    (void)signal;
    (void)user_data;
    if (!notify_closed || !parameters) return;
    if (!g_variant_is_of_type(parameters, G_VARIANT_TYPE("(uu)"))) return;
    guint32 id = 0, reason = 0;
    g_variant_get(parameters, "(uu)", &id, &reason);
    notify_closed(id, notify_action_data);
}

static void tailscode_notify_replied_signal(
    GDBusConnection *connection, const char *sender, const char *path, const char *interface,
    const char *signal, GVariant *parameters, gpointer user_data) {
    (void)connection;
    (void)sender;
    (void)path;
    (void)interface;
    (void)signal;
    (void)user_data;
    if (!notify_replied || !parameters) return;
    if (!g_variant_is_of_type(parameters, G_VARIANT_TYPE("(us)"))) return;
    guint32 id = 0;
    const char *text = "";
    g_variant_get(parameters, "(u&s)", &id, &text);
    notify_replied(id, text ? text : "", notify_action_data);
}

void tailscode_desktop_notify_listen(
    void (*action)(guint32 id, const char *action, void *data),
    void (*closed)(guint32 id, void *data),
    void (*replied)(guint32 id, const char *text, void *data), void *data) {
    notify_action = action;
    notify_closed = closed;
    notify_replied = replied;
    notify_action_data = data;
    tailscode_notify_ensure_bus();
    if (!notify_bus) return;
    if (!notify_subscription) {
        notify_subscription = g_dbus_connection_signal_subscribe(
            notify_bus, "org.freedesktop.Notifications", "org.freedesktop.Notifications",
            "ActionInvoked", "/org/freedesktop/Notifications", NULL, G_DBUS_SIGNAL_FLAGS_NONE,
            tailscode_notify_action_invoked, NULL, NULL);
    }
    if (!notify_replied_subscription) {
        notify_replied_subscription = g_dbus_connection_signal_subscribe(
            notify_bus, "org.freedesktop.Notifications", "org.freedesktop.Notifications",
            "NotificationReplied", "/org/freedesktop/Notifications", NULL,
            G_DBUS_SIGNAL_FLAGS_NONE, tailscode_notify_replied_signal, NULL, NULL);
    }
    if (!notify_closed_subscription) {
        notify_closed_subscription = g_dbus_connection_signal_subscribe(
            notify_bus, "org.freedesktop.Notifications", "org.freedesktop.Notifications",
            "NotificationClosed", "/org/freedesktop/Notifications", NULL,
            G_DBUS_SIGNAL_FLAGS_NONE, tailscode_notify_closed_signal, NULL, NULL);
    }
}

gboolean tailscode_desktop_notify_takes_files(void) {
    tailscode_notify_ensure_bus();
    tailscode_notify_read_caps();
    return notify_files;
}

static GVariant *tailscode_notify_file_list(const char *path) {
    char *uri = g_filename_to_uri(path, NULL, NULL);
    if (!uri) return NULL;
    const char *const uris[] = {uri, NULL};
    GVariant *list = g_variant_new_strv(uris, 1);
    g_free(uri);
    return list;
}

guint32 tailscode_desktop_notify(
    const char *summary, const char *body_markup, const char *body_plain, const char *image_path,
    const char *sound_name, const char *category, const char *desktop_entry, const char *origin,
    unsigned char urgency, int resident, int timeout_ms, guint32 replaces_id,
    const char *const *actions, int action_count, const char *reply_placeholder,
    const char *file_path) {
    tailscode_notify_ensure_bus();
    if (!notify_bus) return 0;
    tailscode_notify_read_caps();
    const char *body = notify_markup && body_markup ? body_markup : (body_plain ? body_plain : "");
    GVariantBuilder hints;
    g_variant_builder_init(&hints, G_VARIANT_TYPE("a{sv}"));
    if (image_path && *image_path) {
        g_variant_builder_add(&hints, "{sv}", "image-path", g_variant_new_string(image_path));
        g_variant_builder_add(&hints, "{sv}", "image_path", g_variant_new_string(image_path));
    }
    if (sound_name && *sound_name) {
        g_variant_builder_add(&hints, "{sv}", "sound-name", g_variant_new_string(sound_name));
        g_variant_builder_add(&hints, "{sv}", "suppress-sound", g_variant_new_boolean(FALSE));
    } else {
        g_variant_builder_add(&hints, "{sv}", "suppress-sound", g_variant_new_boolean(TRUE));
    }
    if (notify_files && file_path && *file_path) {
        GVariant *files = tailscode_notify_file_list(file_path);
        if (files) g_variant_builder_add(&hints, "{sv}", "x-kde-urls", files);
    }
    if (category && *category)
        g_variant_builder_add(&hints, "{sv}", "category", g_variant_new_string(category));
    if (desktop_entry && *desktop_entry)
        g_variant_builder_add(
            &hints, "{sv}", "desktop-entry", g_variant_new_string(desktop_entry));
    if (origin && *origin)
        g_variant_builder_add(&hints, "{sv}", "x-kde-origin-name", g_variant_new_string(origin));
    if (notify_inline_reply && reply_placeholder && *reply_placeholder)
        g_variant_builder_add(
            &hints, "{sv}", "x-kde-reply-placeholder-text", g_variant_new_string(reply_placeholder));
    g_variant_builder_add(&hints, "{sv}", "urgency", g_variant_new_byte(urgency));
    g_variant_builder_add(&hints, "{sv}", "resident", g_variant_new_boolean(resident ? TRUE : FALSE));
    GVariantBuilder buttons;
    g_variant_builder_init(&buttons, G_VARIANT_TYPE("as"));
    for (int index = 0; index + 1 < action_count; index += 2) {
        if (!actions || !actions[index] || !actions[index + 1]) continue;
        if (!notify_inline_reply && strcmp(actions[index], "inline-reply") == 0) continue;
        g_variant_builder_add(&buttons, "s", actions[index]);
        g_variant_builder_add(&buttons, "s", actions[index + 1]);
    }
    GError *error = NULL;
    GVariant *reply = g_dbus_connection_call_sync(
        notify_bus, "org.freedesktop.Notifications", "/org/freedesktop/Notifications",
        "org.freedesktop.Notifications", "Notify",
        g_variant_new(
            "(susssasa{sv}i)", "Tailscode", replaces_id,
            desktop_entry && *desktop_entry ? desktop_entry : "", summary ? summary : "", body,
            &buttons, &hints, timeout_ms),
        G_VARIANT_TYPE("(u)"), G_DBUS_CALL_FLAGS_NONE, 2000, NULL, &error);
    if (!reply) {
        g_clear_error(&error);
        return 0;
    }
    guint32 id = 0;
    g_variant_get(reply, "(u)", &id);
    g_variant_unref(reply);
    return id;
}

void tailscode_desktop_notify_close(guint32 id) {
    if (!notify_bus || id == 0) return;
    GError *error = NULL;
    GVariant *reply = g_dbus_connection_call_sync(
        notify_bus, "org.freedesktop.Notifications", "/org/freedesktop/Notifications",
        "org.freedesktop.Notifications", "CloseNotification", g_variant_new("(u)", id), NULL,
        G_DBUS_CALL_FLAGS_NONE, 1500, NULL, &error);
    g_clear_error(&error);
    if (reply) g_variant_unref(reply);
}

gboolean tailscode_systemd_set_unit_properties(
    const char *unit, const char *const *names, const guint64 *values, int count, char **error_out) {
    GError *error = NULL;
    GDBusConnection *bus = g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, &error);
    if (bus == NULL) {
        if (error_out) *error_out = g_strdup(error ? error->message : "no session bus");
        g_clear_error(&error);
        return FALSE;
    }
    GVariantBuilder properties;
    g_variant_builder_init(&properties, G_VARIANT_TYPE("a(sv)"));
    for (int index = 0; index < count; index++) {
        g_variant_builder_add(&properties, "(sv)", names[index], g_variant_new_uint64(values[index]));
    }
    GVariant *reply = g_dbus_connection_call_sync(
        bus, "org.freedesktop.systemd1", "/org/freedesktop/systemd1",
        "org.freedesktop.systemd1.Manager", "SetUnitProperties",
        g_variant_new("(sba(sv))", unit, TRUE, &properties), NULL, G_DBUS_CALL_FLAGS_NONE, 5000,
        NULL, &error);
    g_object_unref(bus);
    if (reply == NULL) {
        if (error_out) *error_out = g_strdup(error ? error->message : "no reply");
        g_clear_error(&error);
        return FALSE;
    }
    g_variant_unref(reply);
    return TRUE;
}

#include <sys/prctl.h>
#include <sys/resource.h>

void tailscode_name_thread(const char *name) { prctl(PR_SET_NAME, name, 0, 0, 0); }

void tailscode_yield_thread(void) { setpriority(PRIO_PROCESS, 0, 19); }

typedef struct {
    gboolean (*handler)(int key, int large, void *);
    void *data;
} TailscodePanedKey;

static gboolean tailscode_paned_key_pressed(
    GtkEventControllerKey *controller, guint keyval, guint keycode, GdkModifierType state,
    gpointer raw) {
    (void)keycode;
    GtkWidget *paned = gtk_event_controller_get_widget(GTK_EVENT_CONTROLLER(controller));
    GtkWidget *handle = tailscode_paned_handle(GTK_PANED(paned));
    GtkRoot *root = gtk_widget_get_root(paned);
    GtkWidget *focus = root ? gtk_root_get_focus(root) : NULL;
    if (!focus || (focus != handle && focus != paned)) return FALSE;
    int key;
    switch (keyval) {
    case GDK_KEY_Left:
    case GDK_KEY_Up: key = 0; break;
    case GDK_KEY_Right:
    case GDK_KEY_Down: key = 1; break;
    case GDK_KEY_Home: key = 2; break;
    case GDK_KEY_End: key = 3; break;
    default: return FALSE;
    }
    if (state & (GDK_CONTROL_MASK | GDK_ALT_MASK | GDK_SUPER_MASK)) return FALSE;
    TailscodePanedKey *box = raw;
    return box->handler(key, (state & GDK_SHIFT_MASK) ? 1 : 0, box->data);
}

static void tailscode_paned_key_destroy(gpointer raw, GClosure *closure) {
    (void)closure;
    TailscodePanedKey *box = raw;
    if (!box) return;
    if (box->data && tailscode_box_release) tailscode_box_release(box->data);
    g_free(box);
}

void tailscode_paned_handle_keys(
    GtkWidget *paned, gboolean (*handler)(int key, int large, void *), void *data) {
    TailscodePanedKey *box = g_new0(TailscodePanedKey, 1);
    box->handler = handler;
    box->data = data;
    GtkEventController *controller = gtk_event_controller_key_new();
    gtk_event_controller_set_propagation_phase(controller, GTK_PHASE_CAPTURE);
    g_signal_connect_data(
        controller, "key-pressed", G_CALLBACK(tailscode_paned_key_pressed), box,
        tailscode_paned_key_destroy, 0);
    gtk_widget_add_controller(paned, controller);
    GtkWidget *handle = tailscode_paned_handle(GTK_PANED(paned));
    if (handle) gtk_widget_set_focusable(handle, TRUE);
}

void tailscode_paned_describe(
    GtkWidget *paned, const char *label, double minimum, double maximum, double now,
    const char *text) {
    GtkWidget *handle = tailscode_paned_handle(GTK_PANED(paned));
    gtk_accessible_update_property(GTK_ACCESSIBLE(paned), GTK_ACCESSIBLE_PROPERTY_LABEL, label, -1);
    if (!handle) return;
    gtk_accessible_update_property(
        GTK_ACCESSIBLE(handle), GTK_ACCESSIBLE_PROPERTY_LABEL, label,
        GTK_ACCESSIBLE_PROPERTY_VALUE_MIN, minimum, GTK_ACCESSIBLE_PROPERTY_VALUE_MAX, maximum,
        GTK_ACCESSIBLE_PROPERTY_VALUE_NOW, now, GTK_ACCESSIBLE_PROPERTY_VALUE_TEXT, text, -1);
}

gboolean tailscode_paned_focus_handle(GtkWidget *paned) {
    GtkWidget *handle = tailscode_paned_handle(GTK_PANED(paned));
    return handle ? gtk_widget_grab_focus(handle) : FALSE;
}

static const char *tailscode_property_verdict(
    GtkAccessible *accessible, GtkAccessibleProperty property, double expected) {
    if (!gtk_test_accessible_has_property(accessible, property)) return "missing";
    char *problem = gtk_test_accessible_check_property(accessible, property, expected);
    if (!problem) return "ok";
    g_free(problem);
    return "differs";
}

char *tailscode_paned_reading(
    GtkWidget *paned, const char *label, double minimum, double maximum, double now) {
    GtkWidget *handle = tailscode_paned_handle(GTK_PANED(paned));
    if (!handle) return g_strdup("no-handle");
    GtkAccessible *accessible = GTK_ACCESSIBLE(handle);
    GtkRoot *root = gtk_widget_get_root(paned);
    GtkWidget *focus = root ? gtk_root_get_focus(root) : NULL;
    GEnumClass *roles = g_type_class_ref(GTK_TYPE_ACCESSIBLE_ROLE);
    GEnumValue *name = g_enum_get_value(roles, gtk_accessible_get_accessible_role(accessible));
    const char *labelled = "missing";
    if (gtk_test_accessible_has_property(accessible, GTK_ACCESSIBLE_PROPERTY_LABEL)) {
        char *problem =
            gtk_test_accessible_check_property(accessible, GTK_ACCESSIBLE_PROPERTY_LABEL, label);
        labelled = problem ? "differs" : "ok";
        g_free(problem);
    }
    char *out = g_strdup_printf(
        "role=%s focused=%d label=%s min=%s max=%s now=%s", name ? name->value_nick : "?",
        focus == handle || focus == paned, labelled,
        tailscode_property_verdict(accessible, GTK_ACCESSIBLE_PROPERTY_VALUE_MIN, minimum),
        tailscode_property_verdict(accessible, GTK_ACCESSIBLE_PROPERTY_VALUE_MAX, maximum),
        tailscode_property_verdict(accessible, GTK_ACCESSIBLE_PROPERTY_VALUE_NOW, now));
    g_type_class_unref(roles);
    return out;
}

gboolean tailscode_focus_on_divider(GtkWidget *root) {
    GtkWidget *focus = tailscode_focused_widget(root);
    if (!focus) return FALSE;
    if (tailscode_tile_divider_is(focus)) return TRUE;
    GtkWidget *parent = gtk_widget_get_parent(focus);
    return parent && GTK_IS_PANED(parent) && tailscode_paned_handle(GTK_PANED(parent)) == focus;
}

/// The tiling drain's seat on the main context: one idle at `GDK_PRIORITY_REDRAW + 10`, below the
/// frame clock's paint, so applying the panes' newest states takes the gap between frames and can
/// never starve painting; and while it is pending, a 100 ms `G_PRIORITY_DEFAULT` guard that runs
/// one ready slot if the idle has not run by then, so a stream's ending state can never wait behind
/// an animation that outranks it. Requests are idempotent while one is pending and may come from
/// any thread. Settled means silent: with nothing requested there is no source at all.
struct TailscodeDrain {
    void (*run)(void *, int);
    void *data;
    GMutex lock;
    guint idle_id;
    guint guard_id;
};

static gboolean tailscode_drain_guard(gpointer raw) {
    TailscodeDrain *drain = raw;
    g_mutex_lock(&drain->lock);
    if (drain->idle_id == 0 || tailscode_is_quitting()) {
        drain->guard_id = 0;
        g_mutex_unlock(&drain->lock);
        return G_SOURCE_REMOVE;
    }
    g_mutex_unlock(&drain->lock);
    drain->run(drain->data, 1);
    return G_SOURCE_CONTINUE;
}

static gboolean tailscode_drain_idle(gpointer raw) {
    TailscodeDrain *drain = raw;
    g_mutex_lock(&drain->lock);
    drain->idle_id = 0;
    guint guard = drain->guard_id;
    drain->guard_id = 0;
    g_mutex_unlock(&drain->lock);
    if (guard) g_source_remove(guard);
    if (!tailscode_is_quitting()) drain->run(drain->data, 0);
    return G_SOURCE_REMOVE;
}

TailscodeDrain *tailscode_drain_new(void (*run)(void *, int), void *data) {
    TailscodeDrain *drain = g_new0(TailscodeDrain, 1);
    drain->run = run;
    drain->data = data;
    g_mutex_init(&drain->lock);
    return drain;
}

void tailscode_drain_request(TailscodeDrain *drain) {
    if (!drain) return;
    g_mutex_lock(&drain->lock);
    if (drain->idle_id == 0) {
        drain->idle_id = g_idle_add_full(GDK_PRIORITY_REDRAW + 10, tailscode_drain_idle, drain, NULL);
        if (drain->guard_id == 0)
            drain->guard_id = g_timeout_add_full(G_PRIORITY_DEFAULT, 100, tailscode_drain_guard, drain, NULL);
    }
    g_mutex_unlock(&drain->lock);
}

gboolean tailscode_drain_pending(TailscodeDrain *drain) {
    if (!drain) return FALSE;
    g_mutex_lock(&drain->lock);
    gboolean pending = drain->idle_id != 0;
    g_mutex_unlock(&drain->lock);
    return pending;
}

typedef struct {
    void (*handler)(void *);
    void *data;
    GdkFrameClock *clock;
    gulong signal;
} TailscodeAfterFrame;

static void tailscode_after_frame_fired(GdkFrameClock *clock, gpointer raw) {
    TailscodeAfterFrame *box = raw;
    g_signal_handler_disconnect(clock, box->signal);
    TailscodeIdle *idle = g_new0(TailscodeIdle, 1);
    idle->handler = box->handler;
    idle->data = box->data;
    g_idle_add_full(GDK_PRIORITY_REDRAW + 10, tailscode_idle_trampoline, idle, NULL);
    g_object_unref(box->clock);
    g_free(box);
}

/// Work for the gap after the next frame: a one-shot on the widget's frame clock `after-paint`
/// hands the work to an idle, so whatever came before it has been laid out and painted first, and
/// a frame is asked for so the wait is never longer than one. A first fill that adds its rows in
/// hops at the default priority added them all before the frame that laid them out — one slice the
/// size of the whole transcript, five of them for five panes. With no frame clock (an unrealized
/// widget) the work simply goes to an idle.
void tailscode_between_frames(GtkWidget *widget, void (*handler)(void *), void *data) {
    GdkFrameClock *clock = widget ? gtk_widget_get_frame_clock(widget) : NULL;
    if (!clock) {
        TailscodeIdle *idle = g_new0(TailscodeIdle, 1);
        idle->handler = handler;
        idle->data = data;
        g_idle_add_full(GDK_PRIORITY_REDRAW + 10, tailscode_idle_trampoline, idle, NULL);
        return;
    }
    TailscodeAfterFrame *box = g_new0(TailscodeAfterFrame, 1);
    box->handler = handler;
    box->data = data;
    box->clock = g_object_ref(clock);
    box->signal = g_signal_connect(clock, "after-paint", G_CALLBACK(tailscode_after_frame_fired), box);
    gdk_frame_clock_request_phase(clock, GDK_FRAME_CLOCK_PHASE_AFTER_PAINT);
}

#include <glib-unix.h>
#include <signal.h>

typedef struct {
    void (*handler)(void *);
    void *data;
} TailscodeTerminate;

static gboolean tailscode_terminate_fired(gpointer raw) {
    TailscodeTerminate *box = raw;
    box->handler(box->data);
    return G_SOURCE_REMOVE;
}

/// Runs `handler` on the main loop when the process is asked to stop: `SIGTERM` from the
/// installer, systemd or a session ending, `SIGINT` and `SIGHUP`. With no handler the default
/// action ends the process on the spot, nothing is written down and the ledger still says the
/// launch is running, so the next start reads an ordinary stop as a crash. A source fires once;
/// if the handler did not get the app out, a second signal takes the default action and ends it.
void tailscode_on_terminate(void (*handler)(void *), void *data) {
    static const int stops[] = {SIGTERM, SIGINT, SIGHUP};
    for (size_t index = 0; index < sizeof stops / sizeof stops[0]; index++) {
        TailscodeTerminate *box = g_new0(TailscodeTerminate, 1);
        box->handler = handler;
        box->data = data;
        g_unix_signal_add_full(G_PRIORITY_HIGH, stops[index], tailscode_terminate_fired, box, g_free);
    }
}

#include <malloc.h>

/// Bytes malloc reports in use, for the soak: growth here is retention, growth in RSS beside a
/// flat figure here is fragmentation.
long tailscode_heap_in_use(void) {
    struct mallinfo2 info = mallinfo2();
    return (long)info.uordblks;
}

/// Bytes malloc holds free inside its arenas: RSS that is not in use, the signature of
/// fragmentation.
long tailscode_heap_free(void) {
    struct mallinfo2 info = mallinfo2();
    return (long)info.fordblks;
}

/// Bytes in blocks malloc serves with their own mapping, which `heap` does not count.
long tailscode_heap_mapped(void) {
    struct mallinfo2 info = mallinfo2();
    return (long)info.hblkhd;
}

/// Gives the free tails of every arena back to the system; non-zero when memory was released.
int tailscode_heap_trim(void) {
    return malloc_trim(0);
}

/// glibc gives every thread that allocates up to eight times the core count's worth of arenas,
/// and a row build on one thread freed on the main thread leaves free chunks in an arena no one
/// else will reuse: measured, the resident size ran ahead of what malloc had in use by 40 MiB
/// after three minutes of one streaming pane. Two arenas keep the main thread's own and one for
/// every worker, which is enough for the row pumps and holds that gap to about a third.
/// `TAILSCODE_MALLOC_ARENAS` names another count, and 0 leaves glibc's own choice alone, which is
/// how the soak measures the difference.
void tailscode_malloc_tune(void) {
#ifdef M_ARENA_MAX
    const char *named = getenv("TAILSCODE_MALLOC_ARENAS");
    int arenas = named ? atoi(named) : 2;
    if (arenas > 0) mallopt(M_ARENA_MAX, arenas);
#endif
}


static atomic_long tailscode_soak_rows_alive = 0;

static void tailscode_soak_row_finalized(gpointer data, GObject *gone) {
    (void)data;
    (void)gone;
    atomic_fetch_sub_explicit(&tailscode_soak_rows_alive, 1, memory_order_relaxed);
}

/// Counts a transcript row widget until it is finalized, so the soak can tell rows that were
/// dropped from rows that were only removed from the screen.
void tailscode_soak_track_row(GtkWidget *widget) {
    if (!widget) return;
    atomic_fetch_add_explicit(&tailscode_soak_rows_alive, 1, memory_order_relaxed);
    g_object_weak_ref(G_OBJECT(widget), tailscode_soak_row_finalized, NULL);
}

long tailscode_soak_rows(void) { return atomic_load(&tailscode_soak_rows_alive); }

/// The child of a preferences page's box a group goes after to stand at `index` among the groups:
/// the page's description label and every group before that position stay above it, and NULL
/// means the very top of the box.
static GtkWidget *tailscode_preferences_group_anchor(GtkWidget *box, GtkWidget *group, int index) {
    GtkWidget *anchor = NULL;
    int groups = 0;
    for (GtkWidget *child = gtk_widget_get_first_child(box); child;
         child = gtk_widget_get_next_sibling(child)) {
        if (child == group) continue;
        if (ADW_IS_PREFERENCES_GROUP(child)) {
            if (groups == index) break;
            groups++;
        }
        anchor = child;
    }
    return anchor;
}

void tailscode_preferences_page_insert_placing(
    AdwPreferencesPage *page, AdwPreferencesGroup *group, int index) {
    adw_preferences_page_add(page, group);
    GtkWidget *box = gtk_widget_get_parent(GTK_WIDGET(group));
    if (index < 0 || !GTK_IS_BOX(box)) return;
    gtk_box_reorder_child_after(
        GTK_BOX(box), GTK_WIDGET(group),
        tailscode_preferences_group_anchor(box, GTK_WIDGET(group), index));
}

void tailscode_preferences_page_insert(
    AdwPreferencesPage *page, AdwPreferencesGroup *group, int index) {
#if ADW_CHECK_VERSION(1, 8, 0)
    adw_preferences_page_insert(page, group, index);
#else
    tailscode_preferences_page_insert_placing(page, group, index);
#endif
}
