#include "CGtkShim.h"
#include "keylayer.h"

#include <string.h>

#define KEY_TAG "tailscode-key-id"
#define KEY_ENTERED "tailscode-key-entered"
#define KEY_CLICKS "tailscode-key-clicks"
#define KEY_MENU "tailscode-key-menu"
#define KEY_PART "tailscode-key-part"
#define KEY_MOVES "tailscode-key-moves"
#define KEY_HOME "tailscode-key-home"
#define KEY_COVER "tailscode-key-cover"

/// The least of a control that has to show for a label on it to point at anything.
static const float key_least = 6;

void tailscode_key_mark(GtkWidget *widget, gboolean menu) {
    g_object_set_data(G_OBJECT(widget), menu ? KEY_MENU : KEY_CLICKS, GINT_TO_POINTER(1));
}

gboolean tailscode_key_has_menu(GtkWidget *widget) { return g_object_get_data(G_OBJECT(widget), KEY_MENU) != NULL; }

void tailscode_key_set_part(GtkWidget *widget, TailscodeKeyPart part) {
    g_object_set_data(G_OBJECT(widget), KEY_PART, GINT_TO_POINTER(part));
}

TailscodeKeyPart tailscode_key_part(GtkWidget *widget) {
    return GPOINTER_TO_INT(g_object_get_data(G_OBJECT(widget), KEY_PART));
}

void tailscode_key_set_cover(GtkWidget *widget) {
    g_object_set_data(G_OBJECT(widget), KEY_COVER, GINT_TO_POINTER(1));
}

void tailscode_key_mark_moves(GtkWidget *widget) {
    g_object_set_data(G_OBJECT(widget), KEY_MOVES, GINT_TO_POINTER(1));
}

/// A list row or a flow box child does something when it is pressed only if somebody listens to the
/// container it stands in.
static gboolean key_is_heard(GtkWidget *container, const char *signal) {
    guint id = g_signal_lookup(signal, G_OBJECT_TYPE(container));
    return id && g_signal_has_handler_pending(container, id, 0, FALSE);
}

static gboolean key_row_answers(GtkWidget *widget) {
    GtkListBoxRow *row = GTK_LIST_BOX_ROW(widget);
    if (!gtk_list_box_row_get_activatable(row)) return FALSE;
    if (g_signal_has_handler_pending(row, g_signal_lookup("activate", GTK_TYPE_LIST_BOX_ROW), 0, FALSE)) return TRUE;
    if (ADW_IS_ACTION_ROW(row)) {
        if (adw_action_row_get_activatable_widget(ADW_ACTION_ROW(row))) return TRUE;
        if (key_is_heard(widget, "activated")) return TRUE;
        if (gtk_widget_has_css_class(widget, "header") && gtk_widget_get_ancestor(widget, ADW_TYPE_EXPANDER_ROW)) return TRUE;
        return ADW_IS_COMBO_ROW(row) || gtk_actionable_get_action_name(GTK_ACTIONABLE(row)) != NULL;
    }
    if (ADW_IS_EXPANDER_ROW(row)) return TRUE;
    GtkWidget *list = gtk_widget_get_parent(widget);
    if (!list || !GTK_IS_LIST_BOX(list)) return FALSE;
    if (key_is_heard(list, "row-activated")) return TRUE;
    return gtk_list_box_get_selection_mode(GTK_LIST_BOX(list)) != GTK_SELECTION_NONE &&
        (key_is_heard(list, "row-selected") || key_is_heard(list, "selected-rows-changed"));
}

/// Whether this is something drawn in one piece that is worked with keys of its own once it has the
/// keyboard.
static gboolean key_moves(GtkWidget *widget) {
    return gtk_widget_get_focusable(widget) && !gtk_widget_get_first_child(widget) &&
        (g_object_get_data(G_OBJECT(widget), "tailscode-keys") || g_object_get_data(G_OBJECT(widget), KEY_MOVES));
}

/// What pressing this very widget does, whatever is inside it or around it.
static TailscodeKeyDeed key_deed(GtkWidget *widget) {
    GtkWidget *parent = gtk_widget_get_parent(widget);
    if (GTK_IS_BUTTON(widget)) return parent && GTK_IS_MENU_BUTTON(parent) ? TAILSCODE_KEY_NONE : TAILSCODE_KEY_PRESS;
    if (GTK_IS_MENU_BUTTON(widget)) return TAILSCODE_KEY_OPEN;
    if (GTK_IS_SWITCH(widget)) return TAILSCODE_KEY_FLIP;
    if (GTK_IS_CHECK_BUTTON(widget) || GTK_IS_EXPANDER(widget)) return TAILSCODE_KEY_PRESS;
    if (GTK_IS_TEXT(widget)) return gtk_editable_get_editable(GTK_EDITABLE(widget)) ? TAILSCODE_KEY_FOCUS : TAILSCODE_KEY_NONE;
    if (GTK_IS_TEXT_VIEW(widget)) return gtk_text_view_get_editable(GTK_TEXT_VIEW(widget)) ? TAILSCODE_KEY_FOCUS : TAILSCODE_KEY_NONE;
    if (GTK_IS_RANGE(widget)) return gtk_widget_get_focusable(widget) ? TAILSCODE_KEY_FOCUS : TAILSCODE_KEY_NONE;
    if (GTK_IS_LIST_BOX_ROW(widget)) return key_row_answers(widget) ? TAILSCODE_KEY_PRESS : TAILSCODE_KEY_NONE;
    if (GTK_IS_FLOW_BOX_CHILD(widget)) {
        return parent && key_is_heard(parent, "child-activated") ? TAILSCODE_KEY_PRESS : TAILSCODE_KEY_NONE;
    }
    if (strcmp(G_OBJECT_TYPE_NAME(widget), "GtkModelButton") == 0) return TAILSCODE_KEY_PRESS;
    if (strcmp(G_OBJECT_TYPE_NAME(widget), "WebKitWebView") == 0) return TAILSCODE_KEY_FOCUS;
    if (parent && GTK_IS_LIST_BASE(parent) && strcmp(G_OBJECT_TYPE_NAME(widget), "GtkListItemWidget") == 0) return TAILSCODE_KEY_PRESS;
    if (g_object_get_data(G_OBJECT(widget), KEY_CLICKS)) return TAILSCODE_KEY_CLICK;
    return key_moves(widget) ? TAILSCODE_KEY_FOCUS : TAILSCODE_KEY_NONE;
}

/// Whether the pointer, put on the middle of what shows or a little to any side of it, would be on
/// this widget: a control under a sheet, a floating bar or a dimmed window is not reached. One that
/// stands in for what is drawn under it is reached where the pointer is on that.
static gboolean key_is_reached(GtkWidget *native, GtkWidget *widget, const graphene_rect_t *seen) {
    if (tailscode_key_part(widget) == TAILSCODE_KEY_STAND_IN) widget = gtk_widget_get_parent(widget);
    static const float along[] = {0.5f, 0.2f, 0.8f};
    for (guint i = 0; i < G_N_ELEMENTS(along) * G_N_ELEMENTS(along); i++) {
        double x = seen->origin.x + seen->size.width * along[i % G_N_ELEMENTS(along)];
        double y = seen->origin.y + seen->size.height * along[i / G_N_ELEMENTS(along)];
        GtkWidget *under = gtk_widget_pick(native, x, y, GTK_PICK_DEFAULT);
        if (under && (under == widget || gtk_widget_is_ancestor(under, widget))) return TRUE;
    }
    return FALSE;
}

static gboolean key_keep(
    GArray *out, GtkWidget *native, GtkWidget *widget, TailscodeKeyDeed deed, TailscodeKeyPart part,
    const graphene_rect_t *seen, const char *link) {
    if (seen->size.width < key_least || seen->size.height < key_least) return FALSE;
    if (!key_is_reached(native, widget, seen)) return FALSE;
    TailscodeKeyTarget target = {
        g_object_ref(widget), deed, part, seen->origin.x, seen->origin.y, seen->size.width, seen->size.height,
        g_strdup(link)};
    g_array_append_val(out, target);
    return TRUE;
}

typedef struct {
    int at;
    int begins;
    char *link;
    GArray *spans;
} TailscodeKeyMarkup;

typedef struct {
    int begins;
    int ends;
    char *link;
} TailscodeKeySpan;

static void key_markup_start(
    GMarkupParseContext *context, const char *element, const char **names, const char **values, gpointer data,
    GError **error) {
    (void)context; (void)error;
    TailscodeKeyMarkup *markup = data;
    if (strcmp(element, "a") != 0) return;
    for (int i = 0; names[i]; i++) {
        if (strcmp(names[i], "href") != 0) continue;
        g_free(markup->link);
        markup->link = g_strdup(values[i]);
        markup->begins = markup->at;
    }
}

static void key_markup_end(GMarkupParseContext *context, const char *element, gpointer data, GError **error) {
    (void)context; (void)error;
    TailscodeKeyMarkup *markup = data;
    if (strcmp(element, "a") != 0 || !markup->link) return;
    TailscodeKeySpan span = {markup->begins, markup->at, markup->link};
    markup->link = NULL;
    g_array_append_val(markup->spans, span);
}

static void key_markup_text(
    GMarkupParseContext *context, const char *text, gsize length, gpointer data, GError **error) {
    (void)context; (void)text; (void)error;
    ((TailscodeKeyMarkup *)data)->at += (int)length;
}

/// The links of a label, each where its first line is drawn.
static void key_links(
    GtkWidget *widget, GtkWidget *native, const graphene_rect_t *clip, TailscodeKeyPart part, GArray *out) {
    GtkLabel *label = GTK_LABEL(widget);
    const char *words = gtk_label_get_label(label);
    if (!gtk_label_get_use_markup(label) || !strstr(words, "<a ")) return;
    static const GMarkupParser parser = {key_markup_start, key_markup_end, key_markup_text, NULL, NULL};
    TailscodeKeyMarkup markup = {0, 0, NULL, g_array_new(FALSE, FALSE, sizeof(TailscodeKeySpan))};
    GMarkupParseContext *context = g_markup_parse_context_new(&parser, 0, &markup, NULL);
    if (g_markup_parse_context_parse(context, "<markup>", -1, NULL) &&
        g_markup_parse_context_parse(context, words, -1, NULL)) {
        PangoLayout *layout = gtk_label_get_layout(label);
        int left = 0, top = 0;
        gtk_label_get_layout_offsets(label, &left, &top);
        for (guint i = 0; i < markup.spans->len; i++) {
            TailscodeKeySpan *span = &g_array_index(markup.spans, TailscodeKeySpan, i);
            PangoRectangle first, last;
            pango_layout_index_to_pos(layout, span->begins, &first);
            pango_layout_index_to_pos(layout, span->ends, &last);
            double x = left + first.x / (double)PANGO_SCALE;
            double y = top + first.y / (double)PANGO_SCALE;
            double end = last.y == first.y ? left + last.x / (double)PANGO_SCALE : gtk_widget_get_width(widget);
            graphene_point_t in = GRAPHENE_POINT_INIT((float)x, (float)y), at;
            graphene_rect_t seen;
            if (!gtk_widget_compute_point(widget, native, &in, &at)) continue;
            graphene_rect_t drawn = GRAPHENE_RECT_INIT(
                at.x, at.y, (float)MAX(end - x, key_least), first.height / (float)PANGO_SCALE);
            if (graphene_rect_intersection(&drawn, clip, &seen))
                key_keep(out, native, widget, TAILSCODE_KEY_LINK, part, &seen, span->link);
        }
    }
    g_markup_parse_context_free(context);
    for (guint i = 0; i < markup.spans->len; i++) g_free(g_array_index(markup.spans, TailscodeKeySpan, i).link);
    g_array_free(markup.spans, TRUE);
    g_free(markup.link);
}

/// Whether something can be done to a widget from here: a pointer reaches it, or it stands there for
/// the keys of something a pointer reaches under it.
static gboolean key_answers(GtkWidget *widget) {
    return gtk_widget_get_mapped(widget) && gtk_widget_is_sensitive(widget) &&
        (gtk_widget_get_can_target(widget) || tailscode_key_part(widget) == TAILSCODE_KEY_STAND_IN);
}

/// Walks what shows and nothing else: a subtree that is hidden, drawn on another surface or scrolled
/// out of sight is left at its root, so a conversation costs what is on screen of it.
static void key_walk(
    GtkWidget *widget, GtkWidget *native, graphene_rect_t clip, GtkWidget *spoken_for, gboolean menued,
    TailscodeKeyPart part, GArray *out) {
    if (!key_answers(widget)) return;
    if (widget != native && GTK_IS_NATIVE(widget)) return;
    graphene_rect_t bounds, seen;
    if (!gtk_widget_compute_bounds(widget, native, &bounds)) return;
    if (!graphene_rect_intersection(&bounds, &clip, &seen)) return;
    if (gtk_widget_get_overflow(widget) == GTK_OVERFLOW_HIDDEN) clip = seen;
    TailscodeKeyPart own = GTK_IS_WINDOW_CONTROLS(widget) ? TAILSCODE_KEY_FRAME : tailscode_key_part(widget);
    if (own != TAILSCODE_KEY_WHOLE && part != TAILSCODE_KEY_FRAME) part = own;
    if (widget != spoken_for && part != TAILSCODE_KEY_TWIN && part != TAILSCODE_KEY_GUARDED) {
        TailscodeKeyDeed deed = key_deed(widget);
        TailscodeKeyPart mine = part;
        if (deed) {
            gboolean kept = key_keep(out, native, widget, deed, mine, &seen, NULL);
            gboolean pressed = deed != TAILSCODE_KEY_FOCUS && deed != TAILSCODE_KEY_FLIP;
            if (kept && pressed && part == TAILSCODE_KEY_WHOLE) part = TAILSCODE_KEY_DETAIL;
        } else if (GTK_IS_LABEL(widget)) {
            key_links(widget, native, &clip, mine, out);
        }
        if (!menued && tailscode_key_has_menu(widget)) {
            menued = TRUE;
            if (!deed) key_keep(out, native, widget, TAILSCODE_KEY_MENU, mine, &seen, NULL);
        }
    }
    if (ADW_IS_ACTION_ROW(widget)) spoken_for = adw_action_row_get_activatable_widget(ADW_ACTION_ROW(widget));
    for (GtkWidget *child = gtk_widget_get_first_child(widget); child; child = gtk_widget_get_next_sibling(child))
        key_walk(child, native, clip, spoken_for, menued, part, out);
}

int tailscode_key_targets(GtkWidget *native, TailscodeKeyTarget **out) {
    GArray *found = g_array_new(FALSE, FALSE, sizeof(TailscodeKeyTarget));
    graphene_rect_t bounds;
    if (native && gtk_widget_compute_bounds(native, native, &bounds))
        key_walk(native, native, bounds, NULL, FALSE, TAILSCODE_KEY_WHOLE, found);
    int count = (int)found->len;
    *out = (TailscodeKeyTarget *)g_array_free(found, FALSE);
    return count;
}

void tailscode_key_targets_free(TailscodeKeyTarget *targets, int count) {
    for (int i = 0; i < count; i++) {
        g_object_unref(targets[i].widget);
        g_free(targets[i].link);
    }
    g_free(targets);
}

/// Sends a press and its release to every click gesture of a widget that listens for this button.
/// Whether there was one.
static gboolean key_click(GtkWidget *widget, guint button) {
    gboolean sent = FALSE;
    double x = gtk_widget_get_width(widget) / 2.0;
    double y = gtk_widget_get_height(widget) / 2.0;
    GListModel *controllers = gtk_widget_observe_controllers(widget);
    GPtrArray *gestures = g_ptr_array_new_with_free_func(g_object_unref);
    for (guint i = 0; i < g_list_model_get_n_items(controllers); i++) {
        gpointer each = g_list_model_get_item(controllers, i);
        if (GTK_IS_GESTURE_CLICK(each) && gtk_gesture_single_get_button(GTK_GESTURE_SINGLE(each)) == button)
            g_ptr_array_add(gestures, each);
        else
            g_object_unref(each);
    }
    g_object_unref(controllers);
    for (guint i = 0; i < gestures->len; i++) {
        g_signal_emit_by_name(gestures->pdata[i], "pressed", 1, x, y);
        g_signal_emit_by_name(gestures->pdata[i], "released", 1, x, y);
        sent = TRUE;
    }
    g_ptr_array_free(gestures, TRUE);
    return sent;
}

static gboolean key_unlit(gpointer raw) {
    GWeakRef *hold = raw;
    GtkWidget *widget = g_weak_ref_get(hold);
    if (widget) {
        if (!tailscode_is_quitting()) gtk_widget_unset_state_flags(widget, GTK_STATE_FLAG_ACTIVE);
        g_object_unref(widget);
    }
    g_weak_ref_clear(hold);
    g_free(hold);
    return G_SOURCE_REMOVE;
}

/// Shows the control held down for a moment, the way a pointer would have left it.
static void key_light(GtkWidget *widget) {
    GWeakRef *hold = g_new0(GWeakRef, 1);
    g_weak_ref_init(hold, widget);
    gtk_widget_set_state_flags(widget, GTK_STATE_FLAG_ACTIVE, FALSE);
    g_timeout_add(110, key_unlit, hold);
}

void tailscode_key_press(GtkWidget *widget, TailscodeKeyDeed deed, const char *link) {
    g_object_ref(widget);
    gboolean handled = FALSE;
    switch (deed) {
        case TAILSCODE_KEY_PRESS:
            key_light(widget);
            if (GTK_IS_BUTTON(widget)) g_signal_emit_by_name(widget, "clicked");
            else gtk_widget_activate(widget);
            break;
        case TAILSCODE_KEY_OPEN: gtk_menu_button_popup(GTK_MENU_BUTTON(widget)); break;
        case TAILSCODE_KEY_FLIP:
            gtk_switch_set_active(GTK_SWITCH(widget), !gtk_switch_get_active(GTK_SWITCH(widget)));
            break;
        case TAILSCODE_KEY_FOCUS: gtk_widget_grab_focus(widget); break;
        case TAILSCODE_KEY_CLICK:
            key_light(widget);
            if (!key_click(widget, GDK_BUTTON_PRIMARY)) key_click(widget, 0);
            break;
        case TAILSCODE_KEY_LINK: g_signal_emit_by_name(widget, "activate-link", link, &handled); break;
        case TAILSCODE_KEY_MENU: tailscode_key_menu(widget); break;
        case TAILSCODE_KEY_NONE: break;
    }
    g_object_unref(widget);
}

/// The first thing in a widget that has a menu.
static GtkWidget *key_menued_in(GtkWidget *widget) {
    if (tailscode_key_has_menu(widget)) return widget;
    for (GtkWidget *child = gtk_widget_get_first_child(widget); child; child = gtk_widget_get_next_sibling(child)) {
        GtkWidget *found = key_menued_in(child);
        if (found) return found;
    }
    return NULL;
}

gboolean tailscode_key_menu(GtkWidget *widget) {
    for (GtkWidget *up = widget; up && !GTK_IS_NATIVE(up); up = gtk_widget_get_parent(up))
        if (tailscode_key_has_menu(up)) return key_click(up, GDK_BUTTON_SECONDARY);
    GtkWidget *within = key_menued_in(widget);
    return within && key_click(within, GDK_BUTTON_SECONDARY);
}

void tailscode_key_set_home(GtkWidget *row, const char *name) {
    g_object_set_data_full(G_OBJECT(row), KEY_HOME, g_strdup(name), g_free);
}

const char *tailscode_key_home(GtkWidget *widget) {
    for (GtkWidget *up = widget; up; up = gtk_widget_get_parent(up)) {
        const char *name = g_object_get_data(G_OBJECT(up), KEY_HOME);
        if (name) return name;
    }
    return NULL;
}

static GHashTable *key_tags;

static void key_untag(gpointer data, GObject *gone) {
    (void)data;
    g_hash_table_remove(key_tags, gone);
}

void tailscode_key_tag(GtkWidget *widget, const char *id) {
    if (!key_tags) key_tags = g_hash_table_new(NULL, NULL);
    if (id && g_hash_table_add(key_tags, widget)) g_object_weak_ref(G_OBJECT(widget), key_untag, NULL);
    g_object_set_data_full(G_OBJECT(widget), KEY_TAG, g_strdup(id), g_free);
}

const char *tailscode_key_tag_of(GtkWidget *widget) { return g_object_get_data(G_OBJECT(widget), KEY_TAG); }

/// Whether `widget` can be seen and pressed now, neither scrolled out of sight nor covered by a sheet,
/// and the part of it that shows.
static gboolean key_shows(GtkWidget *widget, GtkWidget *native, graphene_rect_t *seen) {
    if (!key_answers(widget)) return FALSE;
    if (!gtk_widget_compute_bounds(widget, native, seen)) return FALSE;
    for (GtkWidget *up = gtk_widget_get_parent(widget); up; up = gtk_widget_get_parent(up)) {
        graphene_rect_t bounds;
        if (!gtk_widget_get_can_target(up)) return FALSE;
        if (up != native && gtk_widget_get_overflow(up) != GTK_OVERFLOW_HIDDEN) continue;
        if (!gtk_widget_compute_bounds(up, native, &bounds)) return FALSE;
        if (!graphene_rect_intersection(seen, &bounds, seen)) return FALSE;
        if (up == native) return seen->size.width >= key_least && seen->size.height >= key_least;
    }
    return FALSE;
}

gboolean tailscode_key_shows(
    GtkWidget *widget, GtkWidget *native, double *x, double *y, double *width, double *height) {
    graphene_rect_t seen;
    if (!key_shows(widget, native, &seen)) return FALSE;
    *x = seen.origin.x;
    *y = seen.origin.y;
    *width = seen.size.width;
    *height = seen.size.height;
    return TRUE;
}

void tailscode_key_set_surface(GtkWidget *widget) {
    g_object_set_data(G_OBJECT(widget), "tailscode-key-surface", widget);
}

gboolean tailscode_key_same_surface(GtkWidget *one, GtkWidget *other) {
    GtkWidget *found[2] = {one, other};
    for (int i = 0; i < 2; i++)
        while (found[i] && !g_object_get_data(G_OBJECT(found[i]), "tailscode-key-surface") && gtk_widget_get_parent(found[i]))
            found[i] = gtk_widget_get_parent(found[i]);
    return found[0] == found[1];
}

void tailscode_key_tagged(GtkWidget *native, TailscodeKeyVisit visit, void *data) {
    if (!key_tags) return;
    GHashTableIter iter;
    gpointer each;
    g_hash_table_iter_init(&iter, key_tags);
    while (g_hash_table_iter_next(&iter, &each, NULL)) {
        const char *id = tailscode_key_tag_of(each);
        graphene_rect_t seen;
        if (!id || GTK_WIDGET(gtk_widget_get_native(each)) != native || !key_shows(each, native, &seen)) continue;
        visit(each, id, seen.origin.x, seen.origin.y, seen.size.width, seen.size.height, data);
    }
}

GtkWidget *tailscode_key_named(GtkWidget *native, const char *id) {
    if (!key_tags) return NULL;
    GHashTableIter iter;
    gpointer each;
    g_hash_table_iter_init(&iter, key_tags);
    while (g_hash_table_iter_next(&iter, &each, NULL)) {
        const char *name = tailscode_key_tag_of(each);
        if (!name || strcmp(name, id) || !gtk_widget_get_mapped(each) || !gtk_widget_is_sensitive(each)) continue;
        if (GTK_WIDGET(gtk_widget_get_native(each)) == native) return each;
    }
    return NULL;
}

gboolean tailscode_key_enter_is_taken(GtkWidget *widget) {
    GtkRoot *root = gtk_widget_get_root(widget);
    GtkWidget *focus = root ? gtk_root_get_focus(root) : NULL;
    if (!focus || focus == widget || gtk_widget_is_ancestor(focus, widget)) return FALSE;
    return GTK_IS_BUTTON(focus) || GTK_IS_CHECK_BUTTON(focus) || GTK_IS_EXPANDER(focus) || GTK_IS_SWITCH(focus)
        || GTK_IS_DROP_DOWN(focus)
        || (gtk_widget_get_parent(focus) && GTK_IS_MENU_BUTTON(gtk_widget_get_parent(focus)));
}

/// The largest drawing that is taken for a picture among the words. A larger one is a ground or a
/// ring, and what is on it is not known.
static const float key_picture_wide = 160, key_picture_tall = 72;

/// How much more room than its words a label can have and still be a badge, drawn to its edges.
static const float key_badge_wide = 24, key_badge_tall = 14;

/// Where a label's words are, which is seldom the whole of the room it was given. `seen` comes in
/// as that room.
static gboolean key_written(GtkWidget *widget, GtkWidget *native, graphene_rect_t *seen) {
    GtkLabel *label = GTK_LABEL(widget);
    PangoRectangle words;
    int left = 0, top = 0;
    pango_layout_get_pixel_extents(gtk_label_get_layout(label), &words, NULL);
    if (words.width <= 0) return FALSE;
    gtk_label_get_layout_offsets(label, &left, &top);
    if (seen->size.width <= words.width + key_badge_wide && seen->size.height <= words.height + key_badge_tall) return TRUE;
    graphene_point_t in = GRAPHENE_POINT_INIT((float)(left + words.x), (float)(top + words.y)), at;
    if (!gtk_widget_compute_point(widget, native, &in, &at)) return FALSE;
    graphene_rect_init(seen, at.x, at.y, (float)words.width, (float)words.height);
    return TRUE;
}

/// A picture among the words, or a small drawing such as a gauge.
static gboolean key_drawn(GtkWidget *widget, const graphene_rect_t *bounds) {
    if (bounds->size.width > key_picture_wide || bounds->size.height > key_picture_tall) return FALSE;
    const char *kind = G_OBJECT_TYPE_NAME(widget);
    if (gtk_widget_has_css_class(widget, "gauge-track") || gtk_widget_has_css_class(widget, "dial-meter") ||
        g_str_equal(kind, "TailscodeMeterBar") || g_str_equal(kind, "GtkBuiltinIcon"))
        return TRUE;
    return !gtk_widget_get_first_child(widget) &&
        (GTK_IS_IMAGE(widget) || GTK_IS_PICTURE(widget) || GTK_IS_DRAWING_AREA(widget));
}

/// What a look around some controls is after, and who hears of what it finds.
typedef struct {
    GtkWidget *native;
    const TailscodeKeyArea *near;
    int count;
    double reach;
    TailscodeKeySight sight;
    void *data;
} TailscodeKeyLook;

static gboolean key_is_close(const TailscodeKeyLook *look, const graphene_rect_t *bounds) {
    for (int i = 0; i < look->count; i++) {
        const TailscodeKeyArea *near = &look->near[i];
        if (bounds->origin.x < near->x + near->width + look->reach && bounds->origin.y < near->y + near->height + look->reach &&
            bounds->origin.x + bounds->size.width > near->x - look->reach &&
            bounds->origin.y + bounds->size.height > near->y - look->reach)
            return TRUE;
    }
    return FALSE;
}

static void key_tell(
    const TailscodeKeyLook *look, TailscodeKeyMatter matter, const graphene_rect_t *bounds, const graphene_rect_t *clip) {
    graphene_rect_t seen;
    if (graphene_rect_intersection(bounds, clip, &seen))
        look->sight(matter, seen.origin.x, seen.origin.y, seen.size.width, seen.size.height, look->data);
}

/// `clip` is the part of the surface that can be seen here: what a list has scrolled out of sight
/// is still where it says it is, under something else.
static void key_ink_walk(GtkWidget *widget, graphene_rect_t clip, const TailscodeKeyLook *look) {
    GtkWidget *native = look->native;
    if (!gtk_widget_get_mapped(widget) || (widget != native && GTK_IS_NATIVE(widget))) return;
    graphene_rect_t bounds;
    if (!gtk_widget_compute_bounds(widget, native, &bounds)) return;
    if (gtk_widget_get_overflow(widget) == GTK_OVERFLOW_HIDDEN && !graphene_rect_intersection(&bounds, &clip, &clip)) return;
    if (!key_is_close(look, &bounds) || tailscode_key_part(widget) == TAILSCODE_KEY_DETAIL) return;
    if (g_object_get_data(G_OBJECT(widget), KEY_COVER)) key_tell(look, TAILSCODE_KEY_COVER, &bounds, &clip);
    if (GTK_IS_BUTTON(widget)) key_tell(look, TAILSCODE_KEY_BUTTON, &bounds, &clip);
    else if (GTK_IS_LABEL(widget) ? key_written(widget, native, &bounds) : key_drawn(widget, &bounds))
        key_tell(look, TAILSCODE_KEY_INK, &bounds, &clip);
    for (GtkWidget *child = gtk_widget_get_first_child(widget); child; child = gtk_widget_get_next_sibling(child))
        key_ink_walk(child, clip, look);
}

void tailscode_key_ground(
    GtkWidget *native, const TailscodeKeyArea *near, int count, double reach, TailscodeKeySight sight, void *data) {
    TailscodeKeyLook look = {native, near, count, reach, sight, data};
    graphene_rect_t whole;
    if (gtk_widget_compute_bounds(native, native, &whole)) key_ink_walk(native, whole, &look);
}

static TailscodeKeyLayer key_layer;
static gboolean key_lit;

typedef void (*TailscodeSnapshot)(GtkWidget *, GtkSnapshot *);

static GQuark key_original_quark(void) { return g_quark_from_static_string("tailscode-key-snapshot"); }

/// The surface being drawn and the type whose own drawing is under way for it. A type's drawing may
/// call its parent's, which was taken over here as well: that call goes on up from the type that
/// made it, and the layer draws once, when the outermost one is done.
static GtkWidget *key_drawing;
static GType key_drawing_as;

static void key_snapshot(GtkWidget *widget, GtkSnapshot *snapshot) {
    GtkWidget *outer = key_drawing;
    GType outer_as = key_drawing_as;
    gboolean nested = outer == widget;
    TailscodeSnapshot original = NULL;
    GType type = nested ? g_type_parent(outer_as) : G_OBJECT_TYPE(widget);
    for (; type; type = g_type_parent(type)) {
        original = (TailscodeSnapshot)g_type_get_qdata(type, key_original_quark());
        if (original) break;
    }
    key_drawing = widget;
    key_drawing_as = type;
    if (original) original(widget, snapshot);
    key_drawing = outer;
    key_drawing_as = outer_as;
    if (!nested && key_lit && key_layer.paint && !tailscode_is_quitting()) key_layer.paint(widget, snapshot);
}

/// Takes over the drawing of a kind of surface once, so what the layer draws lies over everything in
/// it and nothing has to be laid out again to make room. Whether it has is read from the kind and
/// never from the drawing in place: the controller's ring takes the same drawing over, and taking it
/// back from the ring for a second window makes each call the other and neither the window.
static void key_take_over(GtkWidget *native) {
    GtkWidgetClass *class = GTK_WIDGET_GET_CLASS(native);
    if (class->snapshot == key_snapshot || g_type_get_qdata(G_OBJECT_TYPE(native), key_original_quark())) return;
    g_type_set_qdata(G_OBJECT_TYPE(native), key_original_quark(), (gpointer)class->snapshot);
    class->snapshot = key_snapshot;
}

static gboolean key_is_within(GtkWidget *widget, GtkWidget *around) {
    return widget && (widget == around || gtk_widget_is_ancestor(widget, around));
}

/// The menus that are open, the last one opened first.
static GList *key_menus;

/// Sees that an open menu has the keyboard. One that is filled only once it is open had nothing to
/// give it to, and one that draws itself again loses what had it: either way the next key would act
/// on the window behind.
static gboolean key_menu_takes(gpointer raw) {
    GtkWidget *popover = g_weak_ref_get(raw);
    if (popover && !tailscode_is_quitting()) {
        GtkRoot *root = gtk_widget_get_root(popover);
        if (root && gtk_widget_get_mapped(popover) && !key_is_within(gtk_root_get_focus(root), popover))
            gtk_widget_child_focus(popover, GTK_DIR_TAB_FORWARD);
    }
    g_clear_object(&popover);
    return G_SOURCE_REMOVE;
}

static void key_hold_free(gpointer raw) {
    g_weak_ref_clear(raw);
    g_free(raw);
}

static void key_menu_should_take(GtkWidget *popover) {
    GWeakRef *hold = g_new0(GWeakRef, 1);
    g_weak_ref_init(hold, popover);
    g_idle_add_full(G_PRIORITY_HIGH, key_menu_takes, hold, key_hold_free);
}

/// What had the keyboard in a window last, menus aside.
static GtkWidget *key_last_focus(GtkWidget *window) {
    GWeakRef *last = g_object_get_data(G_OBJECT(window), "tailscode-key-last");
    return last ? g_weak_ref_get(last) : NULL;
}

static void key_remember_focus(GtkWidget *window, GtkWidget *focus) {
    if (!focus || (GtkWidget *)gtk_widget_get_native(focus) != window) return;
    GWeakRef *last = g_object_get_data(G_OBJECT(window), "tailscode-key-last");
    if (last) return g_weak_ref_set(last, focus);
    last = g_new0(GWeakRef, 1);
    g_weak_ref_init(last, focus);
    g_object_set_data_full(G_OBJECT(window), "tailscode-key-last", last, key_hold_free);
}

static gboolean key_lets_go(gpointer held) {
    g_object_unref(held);
    return G_SOURCE_REMOVE;
}

/// Holds on to what has the keyboard until it has moved on and the move is over. GTK lets go of it first and asks
/// about it afterwards: a label that can be selected looks whether what had the keyboard before was a part of it,
/// and by then something that was taken out of the window is gone.
static void key_hold_focus(GtkWidget *window, GtkWidget *focus) {
    GtkWidget *held = g_object_steal_data(G_OBJECT(window), "tailscode-key-held");
    if (held) g_idle_add(key_lets_go, held);
    if (focus) g_object_set_data_full(G_OBJECT(window), "tailscode-key-held", g_object_ref(focus), g_object_unref);
}

void tailscode_key_focus_moved(GtkWidget *window) {
    GtkWidget *focus = gtk_root_get_focus(GTK_ROOT(window));
    key_hold_focus(window, focus);
    key_remember_focus(window, focus);
    for (GList *each = key_menus; each; each = each->next) {
        if ((GtkWidget *)gtk_widget_get_root(each->data) != window) continue;
        if (!key_is_within(gtk_root_get_focus(GTK_ROOT(window)), each->data)) key_menu_should_take(each->data);
        return;
    }
}

static void key_menu_unmapped(GtkWidget *popover, gpointer data) {
    (void)data;
    key_menus = g_list_remove(key_menus, popover);
}

static gboolean key_menu_unread(
    GtkEventControllerKey *keys, guint keyval, guint keycode, GdkModifierType state, gpointer data) {
    (void)keycode;
    (void)data;
    return key_layer.unread && key_layer.unread(gtk_event_controller_get_widget(GTK_EVENT_CONTROLLER(keys)), keyval, state);
}

/// What had the keyboard when a menu opened, and what the menu hangs from.
typedef struct {
    GWeakRef before;
    GWeakRef parent;
} TailscodeKeyReturn;

static void key_return_free(gpointer raw) {
    TailscodeKeyReturn *home = raw;
    g_weak_ref_clear(&home->before);
    g_weak_ref_clear(&home->parent);
    g_free(home);
}

/// Whether the keyboard is where the toolkit leaves it when a menu closes: nowhere, on something the
/// menu was part of, or on the button that opened it.
static gboolean key_left_over(GtkWidget *focus, GtkWidget *parent) {
    if (!focus || !gtk_widget_get_mapped(focus)) return TRUE;
    return parent && (key_is_within(parent, focus) || (GTK_IS_MENU_BUTTON(parent) && key_is_within(focus, parent)));
}

/// Gives the keyboard back to what had it before a menu opened, unless something else has taken it
/// since. Where the toolkit leaves it the next key means something other than what it did before.
static gboolean key_menu_gives_back(gpointer raw) {
    TailscodeKeyReturn *home = raw;
    GtkWidget *before = g_weak_ref_get(&home->before);
    GtkWidget *parent = g_weak_ref_get(&home->parent);
    GtkRoot *root = before && !tailscode_is_quitting() ? gtk_widget_get_root(before) : NULL;
    if (root && gtk_widget_get_mapped(before) && key_left_over(gtk_root_get_focus(root), parent)) tailscode_key_back_to(before);
    g_clear_object(&before);
    g_clear_object(&parent);
    return G_SOURCE_REMOVE;
}

/// The toolkit moves the keyboard itself once the menu is gone, so it is given back just after that
/// and before the next key is read.
static void key_menu_closed(GtkWidget *popover, gpointer data) {
    (void)data;
    TailscodeKeyReturn *home = g_object_steal_data(G_OBJECT(popover), "tailscode-key-return");
    if (home) g_idle_add_full(G_PRIORITY_HIGH, key_menu_gives_back, home, key_return_free);
}

/// Follows a menu as it opens. A card that leaves the keyboard where it is is no menu. One that
/// takes the keyboard before it shows has it already.
static void key_menu_opened(GtkWidget *popover) {
    if (!gtk_popover_get_autohide(GTK_POPOVER(popover))) return;
    if (!g_object_get_data(G_OBJECT(popover), "tailscode-key-menu-watched")) {
        g_object_set_data(G_OBJECT(popover), "tailscode-key-menu-watched", GINT_TO_POINTER(1));
        g_signal_connect(popover, "unmap", G_CALLBACK(key_menu_unmapped), NULL);
        g_signal_connect(popover, "closed", G_CALLBACK(key_menu_closed), NULL);
        GtkEventController *keys = gtk_event_controller_key_new();
        g_signal_connect(keys, "key-pressed", G_CALLBACK(key_menu_unread), NULL);
        tailscode_key_replayable(keys);
        gtk_widget_add_controller(popover, keys);
    }
    if (!g_list_find(key_menus, popover)) key_menus = g_list_prepend(key_menus, popover);
    key_menu_should_take(popover);
    GtkRoot *root = gtk_widget_get_root(popover);
    GtkWidget *focus = root ? gtk_root_get_focus(root) : NULL;
    if (!focus) return;
    GtkWidget *before = key_is_within(focus, popover) ? key_last_focus(GTK_WIDGET(root)) : g_object_ref(focus);
    if (!before) return;
    TailscodeKeyReturn *home = g_new0(TailscodeKeyReturn, 1);
    g_weak_ref_init(&home->before, before);
    g_weak_ref_init(&home->parent, gtk_widget_get_parent(popover));
    g_object_set_data_full(G_OBJECT(popover), "tailscode-key-return", home, key_return_free);
    g_object_unref(before);
}

char *tailscode_key_place(GtkWidget *menu) {
    GtkRoot *root = gtk_widget_get_root(menu);
    GtkWidget *focus = root ? gtk_root_get_focus(root) : NULL;
    return key_is_within(focus, menu) ? g_strdup(gtk_widget_get_name(focus)) : NULL;
}

void tailscode_key_go_to(GtkWidget *within, const char *name) {
    for (GtkWidget *child = gtk_widget_get_first_child(within); child; child = gtk_widget_get_next_sibling(child)) {
        if (g_strcmp0(gtk_widget_get_name(child), name) == 0 && gtk_widget_grab_focus(child)) return;
        tailscode_key_go_to(child, name);
    }
}

/// A box that flows puts a wrapper of its own around every button in it, and the wrapper takes the
/// keyboard first: a stop where Return does nothing. Only what is in it is left to stop at.
static void key_wrapper_steps_aside(GtkWidget *wrapper) {
    GtkWidget *held = gtk_flow_box_child_get_child(GTK_FLOW_BOX_CHILD(wrapper));
    if (held && gtk_widget_get_focusable(held)) gtk_widget_set_focusable(wrapper, FALSE);
}

static gboolean key_on_any_map(GSignalInvocationHint *hint, guint count, const GValue *values, gpointer data) {
    (void)hint;
    (void)data;
    if (count < 1 || tailscode_is_quitting()) return TRUE;
    GtkWidget *widget = g_value_get_object(&values[0]);
    if (GTK_IS_FLOW_BOX_CHILD(widget)) key_wrapper_steps_aside(widget);
    if (!GTK_IS_WINDOW(widget) && !GTK_IS_POPOVER(widget)) return TRUE;
    key_take_over(widget);
    if (GTK_IS_POPOVER(widget)) key_menu_opened(widget);
    if (!GTK_IS_WINDOW(widget) || g_object_get_data(G_OBJECT(widget), "tailscode-key-window")) return TRUE;
    g_object_set_data(G_OBJECT(widget), "tailscode-key-window", GINT_TO_POINTER(1));
    if (key_layer.opened) key_layer.opened(widget);
    return TRUE;
}

void tailscode_keylayer_install(TailscodeKeyLayer layer) {
    gboolean first = !key_layer.paint;
    key_layer = layer;
    if (!first) return;
    g_type_class_ref(GTK_TYPE_WIDGET);
    g_signal_add_emission_hook(g_signal_lookup("map", GTK_TYPE_WIDGET), 0, key_on_any_map, NULL, NULL);
}

void tailscode_keylayer_light(gboolean lit) { key_lit = lit; }

GtkWidget *tailscode_key_focus(GtkWidget *window) {
    GtkRoot *root = gtk_widget_get_root(window);
    return root ? gtk_root_get_focus(root) : NULL;
}

gboolean tailscode_key_has_words(GtkWidget *field) {
    if (tailscode_is_page(field)) return TRUE;
    if (GTK_IS_TEXT_VIEW(field)) return gtk_text_buffer_get_char_count(gtk_text_view_get_buffer(GTK_TEXT_VIEW(field))) > 0;
    if (!GTK_IS_EDITABLE(field)) return FALSE;
    const char *words = gtk_editable_get_text(GTK_EDITABLE(field));
    return words && *words;
}

gboolean tailscode_key_swallows_escape(GtkWidget *window) {
    GtkWidget *focus = tailscode_key_focus(window);
    if (focus && tailscode_is_page(focus)) return !tailscode_page_fills_screen(focus);
    GtkWidget *search = focus ? gtk_widget_get_ancestor(focus, GTK_TYPE_SEARCH_ENTRY) : NULL;
    return search && !g_signal_has_handler_pending(search, g_signal_lookup("stop-search", GTK_TYPE_SEARCH_ENTRY), 0, FALSE);
}

void tailscode_key_back_to(GtkWidget *field) {
    if (GTK_IS_TEXT(field)) gtk_text_grab_focus_without_selecting(GTK_TEXT(field));
    else gtk_widget_grab_focus(field);
}

GtkWidget *tailscode_key_popover(GtkWidget *window) {
    GtkWidget *focus = tailscode_key_focus(window);
    GtkWidget *native = focus ? GTK_WIDGET(gtk_widget_get_native(focus)) : NULL;
    return native && GTK_IS_POPOVER(native) ? native : NULL;
}

/// The first two things in a row that can be worked, the words that can be selected aside.
static void key_row_parts(GtkWidget *widget, GtkWidget **found) {
    for (GtkWidget *child = gtk_widget_get_first_child(widget); child && !found[1]; child = gtk_widget_get_next_sibling(child)) {
        if (!gtk_widget_get_mapped(child) || !gtk_widget_is_sensitive(child) || GTK_IS_NATIVE(child)) continue;
        if (gtk_widget_get_focusable(child) && !GTK_IS_LABEL(child)) found[found[0] ? 1 : 0] = child;
        else key_row_parts(child, found);
    }
}

static gboolean key_is_field(GtkWidget *widget) {
    return GTK_IS_TEXT(widget) || (GTK_IS_TEXT_VIEW(widget) && gtk_text_view_get_editable(GTK_TEXT_VIEW(widget)));
}

static GtkWidget *key_field_in(GtkWidget *widget) {
    if (!gtk_widget_get_mapped(widget) || !gtk_widget_is_sensitive(widget) || GTK_IS_NATIVE(widget)) return NULL;
    if (key_is_field(widget)) return widget;
    GtkWidget *found = NULL;
    for (GtkWidget *child = gtk_widget_get_first_child(widget); child && !found; child = gtk_widget_get_next_sibling(child))
        found = key_field_in(child);
    return found;
}

/// Puts the keyboard on a row itself. One that holds a field hands it on to that, where the next
/// letter of a hand walking down the list would be written.
static gboolean key_stand_on(GtkWidget *row) {
    GtkRoot *root = gtk_widget_get_root(row);
    gtk_widget_grab_focus(row);
    if (root && gtk_root_get_focus(root) != row) gtk_root_set_focus(root, row);
    return TRUE;
}

gboolean tailscode_key_on_row(GtkWidget *window) { return GTK_IS_LIST_BOX_ROW(tailscode_key_focus(window)); }

gboolean tailscode_key_steps_back(GtkWidget *window) {
    GtkWidget *focus = tailscode_key_focus(window);
    GtkWidget *row = focus && !GTK_IS_LIST_BOX_ROW(focus) ? gtk_widget_get_ancestor(focus, GTK_TYPE_LIST_BOX_ROW) : NULL;
    if (!row || !g_object_get_data(G_OBJECT(row), KEY_ENTERED)) return FALSE;
    g_object_set_data(G_OBJECT(row), KEY_ENTERED, NULL);
    return key_stand_on(row);
}

void tailscode_key_let_go_of_focus(GtkWidget *window) {
    GtkWidget *focus = tailscode_key_focus(window);
    GtkWidget *row = focus ? gtk_widget_get_ancestor(focus, GTK_TYPE_LIST_BOX_ROW) : NULL;
    if (row && row != focus) key_stand_on(row);
    else if (GTK_IS_WINDOW(window)) gtk_window_set_focus(GTK_WINDOW(window), NULL);
}

gboolean tailscode_key_enters_row(GtkWidget *window) {
    GtkWidget *focus = tailscode_key_focus(window);
    if (!GTK_IS_LIST_BOX_ROW(focus)) return FALSE;
    GtkWidget *field = key_field_in(focus);
    if (field) {
        g_object_set_data(G_OBJECT(focus), KEY_ENTERED, field);
        return gtk_widget_grab_focus(field);
    }
    if (gtk_list_box_row_get_activatable(GTK_LIST_BOX_ROW(focus))) return FALSE;
    GtkWidget *found[2] = {NULL, NULL};
    key_row_parts(focus, found);
    if (!found[0]) return FALSE;
    gboolean pressed = GTK_IS_BUTTON(found[0]) || GTK_IS_SWITCH(found[0]) || GTK_IS_CHECK_BUTTON(found[0]);
    if (found[1] || !pressed || gtk_widget_has_css_class(found[0], "destructive-action")) return gtk_widget_grab_focus(found[0]);
    return gtk_widget_activate(found[0]);
}

static GtkWidget *key_end(GtkWidget *widget, gboolean last) {
    if (!gtk_widget_get_mapped(widget) || !gtk_widget_is_sensitive(widget) || !gtk_widget_get_can_focus(widget)) return NULL;
    if (tailscode_key_part(widget) == TAILSCODE_KEY_DETAIL) return NULL;
    GtkWidget *found = NULL;
    GtkWidget *child = last ? gtk_widget_get_last_child(widget) : gtk_widget_get_first_child(widget);
    for (; child && !found; child = last ? gtk_widget_get_prev_sibling(child) : gtk_widget_get_next_sibling(child))
        found = key_end(child, last);
    return found ? found : gtk_widget_get_focusable(widget) ? widget : NULL;
}

void tailscode_key_focus_end(GtkWidget *within, gboolean last) {
    GtkWidget *end = key_end(within, last);
    if (end) gtk_widget_grab_focus(end);
}

static gboolean key_scrolls(GtkWidget *widget) {
    if (!GTK_IS_SCROLLED_WINDOW(widget)) return FALSE;
    GtkAdjustment *way = gtk_scrolled_window_get_vadjustment(GTK_SCROLLED_WINDOW(widget));
    return way && gtk_adjustment_get_upper(way) - gtk_adjustment_get_lower(way) > gtk_adjustment_get_page_size(way) + 1;
}

static void key_largest_scroller(GtkWidget *widget, GtkWidget **best, double *size) {
    if (!gtk_widget_get_mapped(widget)) return;
    if (key_scrolls(widget)) {
        double area = (double)gtk_widget_get_width(widget) * gtk_widget_get_height(widget);
        if (area > *size) {
            *best = widget;
            *size = area;
        }
    }
    for (GtkWidget *child = gtk_widget_get_first_child(widget); child; child = gtk_widget_get_next_sibling(child))
        key_largest_scroller(child, best, size);
}

GtkWidget *tailscode_key_scroller(GtkWidget *window) {
    for (GtkWidget *up = tailscode_key_focus(window); up; up = gtk_widget_get_parent(up))
        if (key_scrolls(up)) return up;
    GtkWidget *best = NULL;
    double size = 0;
    key_largest_scroller(window, &best, &size);
    return best;
}

GtkWidget *tailscode_key_page(GtkWidget *within) {
    if (!gtk_widget_get_mapped(within)) return NULL;
    if (tailscode_is_page(within)) return within;
    GtkWidget *found = NULL;
    for (GtkWidget *child = gtk_widget_get_first_child(within); child && !found; child = gtk_widget_get_next_sibling(child))
        found = tailscode_key_page(child);
    return found;
}

/// The next button down or up a column of them, such as the answers of a search, or NULL.
static GtkWidget *key_next_in_column(GtkWidget *button, gboolean down) {
    GtkWidget *column = button ? gtk_widget_get_parent(button) : NULL;
    if (!GTK_IS_BUTTON(button) || !GTK_IS_BOX(column)) return NULL;
    if (gtk_orientable_get_orientation(GTK_ORIENTABLE(column)) != GTK_ORIENTATION_VERTICAL) return NULL;
    GtkWidget *next = button;
    do next = down ? gtk_widget_get_next_sibling(next) : gtk_widget_get_prev_sibling(next);
    while (next && !(GTK_IS_BUTTON(next) && gtk_widget_get_mapped(next) && gtk_widget_is_sensitive(next)));
    return next;
}

/// Every row and every grid of buttons in sight that the keyboard can go to, top to bottom. A row that
/// unfolds into more of them counts as those.
static void key_stops(GtkWidget *widget, GPtrArray *stops) {
    if (!gtk_widget_get_mapped(widget) || !gtk_widget_is_sensitive(widget)) return;
    if (GTK_IS_FLOW_BOX(widget)) {
        if (key_end(widget, FALSE)) g_ptr_array_add(stops, widget);
        return;
    }
    guint before = stops->len;
    for (GtkWidget *child = gtk_widget_get_first_child(widget); child; child = gtk_widget_get_next_sibling(child))
        key_stops(child, stops);
    if (GTK_IS_LIST_BOX_ROW(widget) && stops->len == before) g_ptr_array_add(stops, widget);
}

/// Goes from one of those to the next one down or up the page. Whether there was one. Within a list it
/// goes the way an arrow does, which also moves the choice of a list that has one.
static gboolean key_walk_stops(GtkWidget *stop, gboolean down) {
    GtkWidget *list = gtk_widget_get_parent(stop);
    GtkWidget *page = gtk_widget_get_ancestor(list, GTK_TYPE_SCROLLED_WINDOW);
    g_autoptr(GPtrArray) stops = g_ptr_array_new();
    key_stops(page ? page : list, stops);
    guint at;
    if (!g_ptr_array_find(stops, stop, &at) || (down ? at + 1 >= stops->len : at == 0)) return FALSE;
    GtkWidget *next = g_ptr_array_index(stops, down ? at + 1 : at - 1);
    if (GTK_IS_FLOW_BOX(next)) return gtk_widget_grab_focus(key_end(next, !down));
    if (!GTK_IS_LIST_BOX(list) || gtk_widget_get_parent(next) != list) return key_stand_on(next);
    if (!gtk_widget_is_focus(stop)) key_stand_on(stop);
    g_signal_emit_by_name(list, "move-cursor", GTK_MOVEMENT_DISPLAY_LINES, down ? 1 : -1, FALSE, FALSE);
    return key_stand_on(next);
}

/// What stands below or above the keyboard in a grid of buttons, or NULL at its edge.
static GtkWidget *key_across_grid(GtkWidget *grid, GtkWidget *focus, gboolean down) {
    GtkWidget *here = focus;
    while (here && gtk_widget_get_parent(here) != grid) here = gtk_widget_get_parent(here);
    graphene_rect_t at, other;
    if (!here || !gtk_widget_compute_bounds(here, grid, &at)) return NULL;
    GtkWidget *best = NULL;
    double nearest = G_MAXDOUBLE;
    for (GtkWidget *child = gtk_widget_get_first_child(grid); child; child = gtk_widget_get_next_sibling(child)) {
        if (!gtk_widget_get_mapped(child) || !gtk_widget_compute_bounds(child, grid, &other)) continue;
        double rows = down ? other.origin.y - at.origin.y : at.origin.y - other.origin.y;
        if (rows < 1) continue;
        double away = rows * 10000 + fabs(other.origin.x - at.origin.x);
        GtkWidget *end = away < nearest ? key_end(child, FALSE) : NULL;
        if (!end) continue;
        best = end;
        nearest = away;
    }
    return best;
}

gboolean tailscode_key_enter(GtkWidget *page) {
    GtkWidget *first = key_end(page, FALSE);
    if (!first) return FALSE;
    GtkWidget *row = gtk_widget_get_ancestor(first, GTK_TYPE_LIST_BOX_ROW);
    return row ? key_stand_on(row) : gtk_widget_grab_focus(first);
}

gboolean tailscode_key_walk(GtkWidget *window, gboolean down) {
    GtkDirectionType way = down ? GTK_DIR_DOWN : GTK_DIR_UP;
    GtkWidget *focus = tailscode_key_focus(window);
    GtkWidget *beside = key_next_in_column(focus, down);
    if (beside) return gtk_widget_grab_focus(beside);
    GtkWidget *up = focus;
    while (up && !GTK_IS_LIST_BOX_ROW(up) && !GTK_IS_LIST_BASE(up) && !GTK_IS_FLOW_BOX(up)) up = gtk_widget_get_parent(up);
    if (!up) return FALSE;
    if (GTK_IS_LIST_BASE(up)) return gtk_widget_child_focus(up, way);
    GtkWidget *across = GTK_IS_FLOW_BOX(up) ? key_across_grid(up, focus, down) : NULL;
    return across ? gtk_widget_grab_focus(across) : key_walk_stops(up, down);
}

gboolean tailscode_key_menu_has(GtkWidget *widget) {
    return GTK_IS_WINDOW(widget) && tailscode_key_popover(widget);
}

gboolean tailscode_key_popover_speaks(GtkWidget *popover) {
    GtkRoot *root = gtk_widget_get_root(popover);
    for (GtkWidget *up = root ? gtk_root_get_focus(root) : NULL; up; up = gtk_widget_get_parent(up)) {
        if (g_object_get_data(G_OBJECT(up), "tailscode-keys")) return TRUE;
        if (up == popover) return FALSE;
    }
    return FALSE;
}

typedef struct {
    PangoLayout *layout;
    double width;
    double height;
} TailscodeKeyWords;

static GHashTable *key_words;
static int key_words_dpi;

static void key_words_free(gpointer raw) {
    TailscodeKeyWords *words = raw;
    g_object_unref(words->layout);
    g_free(words);
}

/// The words of a cap laid out once and kept until the type changes size: the same few dozen are
/// drawn on every frame the window draws.
static TailscodeKeyWords *key_words_for(GtkWidget *native, const char *text, double size) {
    int dpi = 0;
    GtkSettings *settings = gtk_settings_get_default();
    if (settings) g_object_get(settings, "gtk-xft-dpi", &dpi, NULL);
    if (!key_words) key_words = g_hash_table_new_full(g_str_hash, g_str_equal, g_free, key_words_free);
    if (dpi != key_words_dpi || g_hash_table_size(key_words) > 600) g_hash_table_remove_all(key_words);
    key_words_dpi = dpi;
    char *key = g_strdup_printf("%.2f %s", size, text);
    TailscodeKeyWords *words = g_hash_table_lookup(key_words, key);
    if (words) {
        g_free(key);
        return words;
    }
    words = g_new0(TailscodeKeyWords, 1);
    words->layout = gtk_widget_create_pango_layout(native, text);
    PangoFontDescription *font =
        pango_font_description_copy(pango_context_get_font_description(pango_layout_get_context(words->layout)));
    int height = pango_font_description_get_size(font);
    pango_font_description_set_family(font, "monospace");
    pango_font_description_set_weight(font, PANGO_WEIGHT_BOLD);
    if (pango_font_description_get_size_is_absolute(font)) pango_font_description_set_absolute_size(font, height * size);
    else pango_font_description_set_size(font, (int)(height * size));
    pango_layout_set_font_description(words->layout, font);
    pango_font_description_free(font);
    int wide = 0, tall = 0;
    pango_layout_get_size(words->layout, &wide, &tall);
    words->width = wide / (double)PANGO_SCALE;
    words->height = tall / (double)PANGO_SCALE;
    g_hash_table_insert(key_words, key, words);
    return words;
}

static GskRoundedRect key_shape(double x, double y, double width, double height, double radius) {
    GskRoundedRect shape;
    gsk_rounded_rect_init_from_rect(
        &shape, &GRAPHENE_RECT_INIT((float)x, (float)y, (float)width, (float)height), (float)radius);
    return shape;
}

void tailscode_key_fill(
    GtkSnapshot *snapshot, double x, double y, double width, double height, double radius, double red, double green,
    double blue, double alpha) {
    GskRoundedRect shape = key_shape(x, y, width, height, radius);
    GdkRGBA ink = {(float)red, (float)green, (float)blue, (float)alpha};
    gtk_snapshot_push_rounded_clip(snapshot, &shape);
    gtk_snapshot_append_color(snapshot, &ink, &shape.bounds);
    gtk_snapshot_pop(snapshot);
}

void tailscode_key_rim(
    GtkSnapshot *snapshot, double x, double y, double width, double height, double radius, double line, double red,
    double green, double blue, double alpha) {
    double half = line / 2;
    GskRoundedRect shape = key_shape(x - half, y - half, width + line, height + line, radius + half);
    GdkRGBA ink = {(float)red, (float)green, (float)blue, (float)alpha};
    float wide = (float)line;
    gtk_snapshot_append_border(snapshot, &shape, (float[4]){wide, wide, wide, wide}, (GdkRGBA[4]){ink, ink, ink, ink});
}

void tailscode_key_text_size(GtkWidget *native, const char *text, double size, double *width, double *height) {
    TailscodeKeyWords *words = key_words_for(native, text, size);
    *width = words->width;
    *height = words->height;
}

void tailscode_key_text(
    GtkSnapshot *snapshot, GtkWidget *native, const char *text, double size, double x, double y, double red,
    double green, double blue, double alpha) {
    TailscodeKeyWords *words = key_words_for(native, text, size);
    GdkRGBA ink = {(float)red, (float)green, (float)blue, (float)alpha};
    gtk_snapshot_save(snapshot);
    gtk_snapshot_translate(snapshot, &GRAPHENE_POINT_INIT((float)x, (float)y));
    gtk_snapshot_append_layout(snapshot, words->layout, &ink);
    gtk_snapshot_restore(snapshot);
}
