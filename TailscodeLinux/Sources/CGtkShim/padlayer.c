#include "CGtkShim.h"
#include "padlayer.h"

#include <math.h>
#include <string.h>

#define PAD_CLICKS "tailscode-key-clicks"
#define PAD_MENU "tailscode-key-menu"
#define PAD_OVERLOOKED "tailscode-pad-overlooked"
#define PAD_GROUND "tailscode-pad-ground"
#define PAD_REACHED "tailscode-pad-reached"
#define PAD_ASKING "tailscode-pad-asking"
#define PAD_REFUSAL "tailscode-pad-refusal"

/// The least of a thing that has to be in sight for the ring to go to it.
static const float pad_least = 6;

void tailscode_pad_mark(GtkWidget *widget, gboolean menu) {
    g_object_set_data(G_OBJECT(widget), menu ? PAD_MENU : PAD_CLICKS, GINT_TO_POINTER(1));
}

void tailscode_pad_overlook(GtkWidget *widget) { g_object_set_data(G_OBJECT(widget), PAD_OVERLOOKED, GINT_TO_POINTER(1)); }

void tailscode_pad_reach(GtkWidget *widget) { g_object_set_data(G_OBJECT(widget), PAD_REACHED, GINT_TO_POINTER(1)); }

void tailscode_pad_set_ground(GtkWidget *widget, TailscodePadGround ground) {
    g_object_set_data(G_OBJECT(widget), PAD_GROUND, GINT_TO_POINTER(ground));
}

TailscodePadGround tailscode_pad_ground(GtkWidget *widget) {
    return (TailscodePadGround)GPOINTER_TO_INT(g_object_get_data(G_OBJECT(widget), PAD_GROUND));
}

/// The button is part of the card and goes with it, so nothing has to hold on to it.
void tailscode_pad_set_asking(GtkWidget *card, GtkWidget *no) {
    g_object_set_data(G_OBJECT(card), PAD_ASKING, GINT_TO_POINTER(1));
    g_object_set_data(G_OBJECT(card), PAD_REFUSAL, no);
}

GtkWidget *tailscode_pad_asks(GtkWidget *widget) {
    for (GtkWidget *up = widget; up; up = gtk_widget_get_parent(up))
        if (g_object_get_data(G_OBJECT(up), PAD_ASKING)) return up;
    return NULL;
}

GtkWidget *tailscode_pad_says_no(GtkWidget *widget) {
    GtkWidget *card = tailscode_pad_asks(widget);
    return card ? g_object_get_data(G_OBJECT(card), PAD_REFUSAL) : NULL;
}

static gboolean pad_is_heard(GtkWidget *widget, const char *signal) {
    guint id = g_signal_lookup(signal, G_OBJECT_TYPE(widget));
    return id && g_signal_has_handler_pending(widget, id, 0, FALSE);
}

/// What of a widget is pressed: of something that folds open only its title, and not all it has unfolded.
static GtkWidget *pad_face(GtkWidget *widget) {
    GtkWidget *within = GTK_IS_EXPANDER(widget) ? gtk_widget_get_first_child(widget) : NULL;
    GtkWidget *title = within ? gtk_widget_get_first_child(within) : NULL;
    return title ? title : widget;
}

/// Whether pressing a row does anything: it listens itself, it hands the press on, or its list listens.
static gboolean pad_row_answers(GtkWidget *widget) {
    GtkListBoxRow *row = GTK_LIST_BOX_ROW(widget);
    if (!gtk_list_box_row_get_activatable(row)) return FALSE;
    if (pad_is_heard(widget, "activate")) return TRUE;
    if (ADW_IS_ACTION_ROW(row)) {
        if (adw_action_row_get_activatable_widget(ADW_ACTION_ROW(row)) || pad_is_heard(widget, "activated")) return TRUE;
        if (gtk_widget_has_css_class(widget, "header") && gtk_widget_get_ancestor(widget, ADW_TYPE_EXPANDER_ROW)) return TRUE;
        return ADW_IS_COMBO_ROW(row) || gtk_actionable_get_action_name(GTK_ACTIONABLE(row)) != NULL;
    }
    if (ADW_IS_EXPANDER_ROW(row)) return FALSE;
    GtkWidget *list = gtk_widget_get_parent(widget);
    if (!list || !GTK_IS_LIST_BOX(list)) return FALSE;
    if (pad_is_heard(list, "row-activated")) return TRUE;
    return gtk_list_box_get_selection_mode(GTK_LIST_BOX(list)) != GTK_SELECTION_NONE &&
        (pad_is_heard(list, "row-selected") || pad_is_heard(list, "selected-rows-changed"));
}

static TailscodePadDeed pad_deed(GtkWidget *widget) {
    GtkWidget *parent = gtk_widget_get_parent(widget);
    const char *kind = G_OBJECT_TYPE_NAME(widget);
    if (GTK_IS_BUTTON(widget)) return parent && GTK_IS_MENU_BUTTON(parent) ? TAILSCODE_PAD_NOTHING : TAILSCODE_PAD_PRESS;
    if (GTK_IS_MENU_BUTTON(widget)) return TAILSCODE_PAD_OPEN;
    if (GTK_IS_SWITCH(widget)) return TAILSCODE_PAD_FLIP;
    if (GTK_IS_CHECK_BUTTON(widget) || GTK_IS_EXPANDER(widget)) return TAILSCODE_PAD_PRESS;
    if (GTK_IS_TEXT(widget)) return gtk_editable_get_editable(GTK_EDITABLE(widget)) ? TAILSCODE_PAD_WRITE : TAILSCODE_PAD_NOTHING;
    if (GTK_IS_TEXT_VIEW(widget)) return gtk_text_view_get_editable(GTK_TEXT_VIEW(widget)) ? TAILSCODE_PAD_WRITE : TAILSCODE_PAD_NOTHING;
    if (GTK_IS_RANGE(widget)) return GTK_IS_SCROLLBAR(parent) ? TAILSCODE_PAD_NOTHING : TAILSCODE_PAD_TURN;
    if (GTK_IS_LIST_BOX_ROW(widget)) return pad_row_answers(widget) ? TAILSCODE_PAD_PRESS : TAILSCODE_PAD_NOTHING;
    if (GTK_IS_FLOW_BOX_CHILD(widget))
        return parent && pad_is_heard(parent, "child-activated") ? TAILSCODE_PAD_PRESS : TAILSCODE_PAD_NOTHING;
    if (g_str_equal(kind, "GtkModelButton")) return TAILSCODE_PAD_PRESS;
    if (g_str_equal(kind, "WebKitWebView") || g_str_equal(kind, "TailscodeTermView")) return TAILSCODE_PAD_FOCUS;
    if (parent && GTK_IS_LIST_BASE(parent) && g_str_equal(kind, "GtkListItemWidget")) return TAILSCODE_PAD_PRESS;
    return g_object_get_data(G_OBJECT(widget), PAD_CLICKS) ? TAILSCODE_PAD_CLICK : TAILSCODE_PAD_NOTHING;
}

/// Whether a pointer anywhere on what shows of it would be on it: what lies under a sheet, a floating bar or
/// a dimmed window is not reached. The middle nearly always answers at once.
static gboolean pad_is_reached(GtkWidget *native, GtkWidget *widget, const graphene_rect_t *seen) {
    static const float along[] = {0.5f, 0.2f, 0.8f};
    GtkWidget *answers = g_object_get_data(G_OBJECT(widget), PAD_REACHED) ? gtk_widget_get_parent(widget) : NULL;
    for (guint i = 0; i < G_N_ELEMENTS(along) * G_N_ELEMENTS(along); i++) {
        double x = seen->origin.x + seen->size.width * along[i % G_N_ELEMENTS(along)];
        double y = seen->origin.y + seen->size.height * along[i / G_N_ELEMENTS(along)];
        GtkWidget *under = gtk_widget_pick(native, x, y, GTK_PICK_DEFAULT);
        if (under && (under == widget || gtk_widget_is_ancestor(under, widget))) return TRUE;
        if (under && under == answers) return TRUE;
    }
    return FALSE;
}

typedef struct {
    GtkWidget *native;
    GArray *targets;
    GArray *areas;
} PadWalk;

/// What a subtree inherits on the way down.
typedef struct {
    graphene_rect_t clip;
    int area;
    gboolean menued;
    GtkWidget *spoken_for;
} PadPath;

static void pad_keep(
    PadWalk *walk, const PadPath *path, GtkWidget *widget, TailscodePadDeed deed, const graphene_rect_t *whole, gboolean has_menu,
    const char *link, int link_index) {
    graphene_rect_t seen;
    if (!graphene_rect_intersection(whole, &path->clip, &seen)) return;
    if (seen.size.width < pad_least || seen.size.height < pad_least || !pad_is_reached(walk->native, widget, &seen)) return;
    TailscodePadTarget target = {
        g_object_ref(widget), deed, whole->origin.x, whole->origin.y, whole->size.width, whole->size.height,
        path->area, has_menu, g_strdup(link), link_index};
    g_array_append_val(walk->targets, target);
}

typedef struct {
    int at, begins, count;
    char *link;
    PadWalk *walk;
    const PadPath *path;
    GtkWidget *label;
} PadMarkup;

static void pad_markup_start(
    GMarkupParseContext *context, const char *element, const char **names, const char **values, gpointer data, GError **error) {
    (void)context; (void)error;
    PadMarkup *markup = data;
    if (!g_str_equal(element, "a")) return;
    for (int i = 0; names[i]; i++) {
        if (!g_str_equal(names[i], "href")) continue;
        g_free(markup->link);
        markup->link = g_strdup(values[i]);
        markup->begins = markup->at;
    }
}

/// A link has ended, so where its first line is drawn is known.
static void pad_markup_end(GMarkupParseContext *context, const char *element, gpointer data, GError **error) {
    (void)context; (void)error;
    PadMarkup *markup = data;
    if (!g_str_equal(element, "a") || !markup->link) return;
    GtkLabel *label = GTK_LABEL(markup->label);
    PangoLayout *layout = gtk_label_get_layout(label);
    PangoRectangle first, last;
    int left = 0, top = 0;
    gtk_label_get_layout_offsets(label, &left, &top);
    pango_layout_index_to_pos(layout, markup->begins, &first);
    pango_layout_index_to_pos(layout, markup->at, &last);
    double x = left + first.x / (double)PANGO_SCALE, y = top + first.y / (double)PANGO_SCALE;
    double end = last.y == first.y ? left + last.x / (double)PANGO_SCALE : gtk_widget_get_width(markup->label);
    graphene_point_t in = GRAPHENE_POINT_INIT((float)x, (float)y), at;
    if (gtk_widget_compute_point(markup->label, markup->walk->native, &in, &at)) {
        graphene_rect_t whole = GRAPHENE_RECT_INIT(at.x, at.y, (float)MAX(end - x, pad_least), first.height / (float)PANGO_SCALE);
        pad_keep(
            markup->walk, markup->path, markup->label, TAILSCODE_PAD_LINK, &whole, markup->path->menued, markup->link, markup->count);
    }
    markup->count += 1;
    g_clear_pointer(&markup->link, g_free);
}

static void pad_markup_text(GMarkupParseContext *context, const char *text, gsize length, gpointer data, GError **error) {
    (void)context; (void)text; (void)error;
    ((PadMarkup *)data)->at += (int)length;
}

static void pad_links(PadWalk *walk, const PadPath *path, GtkWidget *widget) {
    const char *words = gtk_label_get_label(GTK_LABEL(widget));
    if (!gtk_label_get_use_markup(GTK_LABEL(widget)) || !strstr(words, "<a ")) return;
    static const GMarkupParser parser = {pad_markup_start, pad_markup_end, pad_markup_text, NULL, NULL};
    PadMarkup markup = {.walk = walk, .path = path, .label = widget};
    GMarkupParseContext *context = g_markup_parse_context_new(&parser, 0, &markup, NULL);
    if (g_markup_parse_context_parse(context, "<markup>", -1, NULL)) g_markup_parse_context_parse(context, words, -1, NULL);
    g_markup_parse_context_free(context);
    g_free(markup.link);
}

static gboolean pad_has_room(GtkAdjustment *runs, gboolean after) {
    if (!runs) return FALSE;
    double at = gtk_adjustment_get_value(runs);
    return after ? at < gtk_adjustment_get_upper(runs) - gtk_adjustment_get_page_size(runs) - 1 : at > gtk_adjustment_get_lower(runs) + 1;
}

static int pad_enter_area(PadWalk *walk, GtkWidget *widget, const graphene_rect_t *seen, int within) {
    GtkScrolledWindow *scroller = GTK_SCROLLED_WINDOW(widget);
    GtkAdjustment *across = gtk_scrolled_window_get_hadjustment(scroller), *along = gtk_scrolled_window_get_vadjustment(scroller);
    TailscodePadArea area = {
        g_object_ref(widget), seen->origin.x, seen->origin.y, seen->size.width, seen->size.height, within,
        pad_has_room(along, FALSE), pad_has_room(along, TRUE), pad_has_room(across, FALSE), pad_has_room(across, TRUE)};
    if (!area.up && !area.down && !area.left && !area.right) {
        g_object_unref(widget);
        return within;
    }
    g_array_append_val(walk->areas, area);
    return (int)walk->areas->len - 1;
}

/// Walks what shows and nothing else: a subtree that is hidden, faded out, drawn on another surface or
/// scrolled out of sight is left at its root, so a conversation costs what is on screen of it.
static void pad_walk(PadWalk *walk, PadPath path, GtkWidget *widget) {
    if (!gtk_widget_get_mapped(widget) || !gtk_widget_is_sensitive(widget)) return;
    if (!gtk_widget_get_can_target(widget) && !g_object_get_data(G_OBJECT(widget), PAD_REACHED)) return;
    if (gtk_widget_get_opacity(widget) < 0.05 || GTK_IS_WINDOW_CONTROLS(widget)) return;
    if (widget != walk->native && GTK_IS_NATIVE(widget)) return;
    graphene_rect_t bounds, seen;
    if (!gtk_widget_compute_bounds(widget, walk->native, &bounds)) return;
    if (!graphene_rect_intersection(&bounds, &path.clip, &seen)) return;
    if (gtk_widget_get_overflow(widget) == GTK_OVERFLOW_HIDDEN) path.clip = seen;
    if (GTK_IS_SCROLLED_WINDOW(widget)) {
        path.clip = seen;
        path.area = pad_enter_area(walk, widget, &seen, path.area);
    }
    gboolean own_menu = g_object_get_data(G_OBJECT(widget), PAD_MENU) != NULL;
    if (widget != path.spoken_for && !g_object_get_data(G_OBJECT(widget), PAD_OVERLOOKED)) {
        TailscodePadDeed deed = pad_deed(widget);
        graphene_rect_t face = bounds;
        if (deed && pad_face(widget) != widget && !gtk_widget_compute_bounds(pad_face(widget), walk->native, &face)) face = bounds;
        if (deed) pad_keep(walk, &path, widget, deed, &face, own_menu || path.menued, NULL, 0);
        else if (GTK_IS_LABEL(widget)) pad_links(walk, &path, widget);
        if (own_menu && !path.menued && !deed) pad_keep(walk, &path, widget, TAILSCODE_PAD_MENU, &bounds, TRUE, NULL, 0);
    }
    path.menued = path.menued || own_menu;
    if (ADW_IS_ACTION_ROW(widget)) path.spoken_for = adw_action_row_get_activatable_widget(ADW_ACTION_ROW(widget));
    for (GtkWidget *child = gtk_widget_get_first_child(widget); child; child = gtk_widget_get_next_sibling(child))
        pad_walk(walk, path, child);
}

TailscodePadSight *tailscode_pad_look(GtkWidget *native) {
    PadWalk walk = {native, g_array_new(FALSE, FALSE, sizeof(TailscodePadTarget)), g_array_new(FALSE, FALSE, sizeof(TailscodePadArea))};
    PadPath path = {.area = -1};
    if (gtk_widget_compute_bounds(native, native, &path.clip)) pad_walk(&walk, path, native);
    TailscodePadSight *sight = g_new0(TailscodePadSight, 1);
    sight->count = (int)walk.targets->len;
    sight->area_count = (int)walk.areas->len;
    sight->targets = (TailscodePadTarget *)g_array_free(walk.targets, FALSE);
    sight->areas = (TailscodePadArea *)g_array_free(walk.areas, FALSE);
    return sight;
}

void tailscode_pad_look_free(TailscodePadSight *sight) {
    for (int i = 0; i < sight->count; i++) {
        g_object_unref(sight->targets[i].widget);
        g_free(sight->targets[i].link);
    }
    for (int i = 0; i < sight->area_count; i++) g_object_unref(sight->areas[i].widget);
    g_free(sight->targets);
    g_free(sight->areas);
    g_free(sight);
}

gboolean tailscode_pad_place(GtkWidget *widget, GtkWidget *native, double *x, double *y, double *width, double *height) {
    graphene_rect_t bounds;
    if (!gtk_widget_get_mapped(widget) || (GtkWidget *)gtk_widget_get_native(widget) != native) return FALSE;
    if (!gtk_widget_compute_bounds(pad_face(widget), native, &bounds)) return FALSE;
    *x = bounds.origin.x;
    *y = bounds.origin.y;
    *width = bounds.size.width;
    *height = bounds.size.height;
    return TRUE;
}

/// Sends a press and its release to every click gesture of a widget that listens for this button.
static gboolean pad_click(GtkWidget *widget, guint button) {
    double x = gtk_widget_get_width(widget) / 2.0, y = gtk_widget_get_height(widget) / 2.0;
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
    gboolean sent = gestures->len > 0;
    for (guint i = 0; i < gestures->len; i++) {
        g_signal_emit_by_name(gestures->pdata[i], "pressed", 1, x, y);
        g_signal_emit_by_name(gestures->pdata[i], "released", 1, x, y);
    }
    g_ptr_array_free(gestures, TRUE);
    return sent;
}

gboolean tailscode_pad_press(GtkWidget *widget, TailscodePadDeed deed, const char *link) {
    gboolean done = TRUE;
    g_object_ref(widget);
    switch (deed) {
        case TAILSCODE_PAD_PRESS:
            if (GTK_IS_BUTTON(widget)) g_signal_emit_by_name(widget, "clicked");
            else done = gtk_widget_activate(widget);
            break;
        case TAILSCODE_PAD_OPEN: gtk_menu_button_popup(GTK_MENU_BUTTON(widget)); break;
        case TAILSCODE_PAD_FLIP: gtk_switch_set_active(GTK_SWITCH(widget), !gtk_switch_get_active(GTK_SWITCH(widget))); break;
        case TAILSCODE_PAD_WRITE:
        case TAILSCODE_PAD_FOCUS: done = gtk_widget_grab_focus(widget); break;
        case TAILSCODE_PAD_CLICK: done = pad_click(widget, GDK_BUTTON_PRIMARY) || pad_click(widget, 0); break;
        case TAILSCODE_PAD_LINK: g_signal_emit_by_name(widget, "activate-link", link, &done); break;
        case TAILSCODE_PAD_MENU: done = tailscode_pad_menu(widget); break;
        case TAILSCODE_PAD_TURN:
        case TAILSCODE_PAD_NOTHING: done = FALSE; break;
    }
    g_object_unref(widget);
    return done;
}

void tailscode_pad_light(GtkWidget *widget, gboolean down) {
    if (down) gtk_widget_set_state_flags(widget, GTK_STATE_FLAG_ACTIVE, FALSE);
    else gtk_widget_unset_state_flags(widget, GTK_STATE_FLAG_ACTIVE);
}

void tailscode_pad_hover(GtkWidget *widget) {
    static GPtrArray *under;
    GPtrArray *now = g_ptr_array_new_with_free_func(g_object_unref);
    for (GtkWidget *up = widget; up && !GTK_IS_NATIVE(up); up = gtk_widget_get_parent(up)) g_ptr_array_add(now, g_object_ref(up));
    for (guint i = 0; under && i < under->len; i++)
        if (!g_ptr_array_find(now, under->pdata[i], NULL)) gtk_widget_unset_state_flags(under->pdata[i], GTK_STATE_FLAG_PRELIGHT);
    for (guint i = 0; i < now->len; i++) gtk_widget_set_state_flags(now->pdata[i], GTK_STATE_FLAG_PRELIGHT, FALSE);
    if (under) g_ptr_array_unref(under);
    under = now;
}

static GtkWidget *pad_menued_in(GtkWidget *widget) {
    if (g_object_get_data(G_OBJECT(widget), PAD_MENU)) return widget;
    for (GtkWidget *child = gtk_widget_get_first_child(widget); child; child = gtk_widget_get_next_sibling(child)) {
        GtkWidget *found = pad_menued_in(child);
        if (found) return found;
    }
    return NULL;
}

gboolean tailscode_pad_menu(GtkWidget *widget) {
    for (GtkWidget *up = widget; up && !GTK_IS_NATIVE(up); up = gtk_widget_get_parent(up))
        if (g_object_get_data(G_OBJECT(up), PAD_MENU)) return pad_click(up, GDK_BUTTON_SECONDARY);
    GtkWidget *within = pad_menued_in(widget);
    return within && pad_click(within, GDK_BUTTON_SECONDARY);
}

gboolean tailscode_pad_turn(GtkWidget *widget, int steps) {
    if (!GTK_IS_RANGE(widget)) return FALSE;
    GtkAdjustment *runs = gtk_range_get_adjustment(GTK_RANGE(widget));
    double low = gtk_adjustment_get_lower(runs), high = gtk_adjustment_get_upper(runs) - gtk_adjustment_get_page_size(runs);
    double step = MAX(gtk_adjustment_get_step_increment(runs), (high - low) / 40);
    double before = gtk_range_get_value(GTK_RANGE(widget));
    double after = CLAMP(before + step * steps * (gtk_range_get_inverted(GTK_RANGE(widget)) ? -1 : 1), low, high);
    if (fabs(after - before) < 1e-9) return FALSE;
    gboolean taken = FALSE;
    g_signal_emit_by_name(widget, "change-value", GTK_SCROLL_JUMP, after, &taken);
    return TRUE;
}

/// The menus and popovers that are open and close when something else is pressed, the last one opened first.
static GList *pad_menus;

GtkWidget *tailscode_pad_menu_over(GtkWidget *window) {
    for (GList *each = pad_menus; each; each = each->next)
        if ((GtkWidget *)gtk_widget_get_root(each->data) == window && gtk_widget_get_mapped(each->data)) return each->data;
    return NULL;
}

static GtkWidget *pad_dialog_under(GtkWidget *widget, int depth) {
    if (!gtk_widget_get_mapped(widget)) return NULL;
    if (ADW_IS_DIALOG(widget)) return widget;
    if (depth == 0) return NULL;
    for (GtkWidget *child = gtk_widget_get_last_child(widget); child; child = gtk_widget_get_prev_sibling(child)) {
        GtkWidget *found = pad_dialog_under(child, depth - 1);
        if (found) return found;
    }
    return NULL;
}

GtkWidget *tailscode_pad_dialog_in(GtkWidget *window) {
    if (ADW_IS_WINDOW(window)) return GTK_WIDGET(adw_window_get_visible_dialog(ADW_WINDOW(window)));
    if (ADW_IS_APPLICATION_WINDOW(window))
        return GTK_WIDGET(adw_application_window_get_visible_dialog(ADW_APPLICATION_WINDOW(window)));
    return pad_dialog_under(window, 5);
}

GtkWidget *tailscode_pad_writing(GtkWidget *window) {
    GtkRoot *root = gtk_widget_get_root(window);
    GtkWidget *focus = root ? gtk_root_get_focus(root) : NULL;
    if (!focus || !gtk_widget_get_mapped(focus)) return NULL;
    if (GTK_IS_TEXT_VIEW(focus)) return gtk_text_view_get_editable(GTK_TEXT_VIEW(focus)) ? focus : NULL;
    return GTK_IS_TEXT(focus) && gtk_editable_get_editable(GTK_EDITABLE(focus)) ? focus : NULL;
}

gboolean tailscode_pad_has_words(GtkWidget *box) {
    if (GTK_IS_TEXT_VIEW(box)) return gtk_text_buffer_get_char_count(gtk_text_view_get_buffer(GTK_TEXT_VIEW(box))) > 0;
    const char *words = GTK_IS_EDITABLE(box) ? gtk_editable_get_text(GTK_EDITABLE(box)) : NULL;
    return words && *words;
}

void tailscode_pad_erase_word(GtkWidget *box) {
    if (GTK_IS_TEXT(box) || GTK_IS_TEXT_VIEW(box)) g_signal_emit_by_name(box, "delete-from-cursor", GTK_DELETE_WORD_ENDS, -1);
}

static int pad_caret(GtkWidget *box) {
    if (GTK_IS_EDITABLE(box)) return gtk_editable_get_position(GTK_EDITABLE(box));
    GtkTextIter at;
    GtkTextBuffer *buffer = gtk_text_view_get_buffer(GTK_TEXT_VIEW(box));
    gtk_text_buffer_get_iter_at_mark(buffer, &at, gtk_text_buffer_get_insert(buffer));
    return gtk_text_iter_get_offset(&at);
}

gboolean tailscode_pad_move_caret(GtkWidget *box, int letters, int lines) {
    if (!GTK_IS_TEXT(box) && !GTK_IS_TEXT_VIEW(box)) return FALSE;
    int before = pad_caret(box);
    if (letters) g_signal_emit_by_name(box, "move-cursor", GTK_MOVEMENT_VISUAL_POSITIONS, letters, FALSE);
    if (lines && GTK_IS_TEXT_VIEW(box)) g_signal_emit_by_name(box, "move-cursor", GTK_MOVEMENT_DISPLAY_LINES, lines, FALSE);
    return pad_caret(box) != before;
}

typedef void (*PadSnapshot)(GtkWidget *, GtkSnapshot *);

static TailscodePadHooks pad_hooks;
static gboolean pad_is_installed;
static gboolean pad_paints;

static GQuark pad_original_quark(void) { return g_quark_from_static_string("tailscode-pad-snapshot"); }

/// The surface being drawn, and the type whose own drawing is under way for it. A type's drawing may call its
/// parent's, which was taken over here as well: that call goes on up from the type that made it, and the ring
/// is drawn once, when the outermost one is done.
static GtkWidget *pad_drawing;
static GType pad_drawing_as;

static void pad_snapshot(GtkWidget *widget, GtkSnapshot *snapshot) {
    GtkWidget *outer = pad_drawing;
    GType outer_as = pad_drawing_as;
    gboolean is_nested = outer == widget;
    PadSnapshot original = NULL;
    GType type = is_nested ? g_type_parent(outer_as) : G_OBJECT_TYPE(widget);
    for (; type; type = g_type_parent(type)) {
        original = (PadSnapshot)g_type_get_qdata(type, pad_original_quark());
        if (original) break;
    }
    pad_drawing = widget;
    pad_drawing_as = type;
    if (original) original(widget, snapshot);
    pad_drawing = outer;
    pad_drawing_as = outer_as;
    if (!is_nested && pad_paints && !tailscode_is_quitting()) pad_hooks.paint(widget, snapshot);
}

/// Takes over the drawing of a kind of surface once, so the ring lies over everything in it and nothing has to
/// be laid out again to make room.
static void pad_take_over(GtkWidget *native) {
    GtkWidgetClass *class = GTK_WIDGET_GET_CLASS(native);
    if (g_type_get_qdata(G_OBJECT_TYPE(native), pad_original_quark())) return;
    g_type_set_qdata(G_OBJECT_TYPE(native), pad_original_quark(), (gpointer)class->snapshot);
    class->snapshot = pad_snapshot;
}

static void pad_menu_gone(GtkWidget *popover, gpointer data) {
    (void)data;
    pad_menus = g_list_remove(pad_menus, popover);
}

static void pad_menu_came(GtkWidget *popover) {
    if (!gtk_popover_get_autohide(GTK_POPOVER(popover))) return;
    if (!g_object_get_data(G_OBJECT(popover), "tailscode-pad-watched")) {
        g_object_set_data(G_OBJECT(popover), "tailscode-pad-watched", GINT_TO_POINTER(1));
        g_signal_connect(popover, "unmap", G_CALLBACK(pad_menu_gone), NULL);
    }
    pad_menus = g_list_remove(pad_menus, popover);
    pad_menus = g_list_prepend(pad_menus, popover);
}

/// How far a pointer goes before a hand is on it: one that lies still is told of again whenever what is under
/// it moves.
static const double pad_nudge = 8;

/// Where the pointer was when it was last taken for lying still, and over which surface.
static struct {
    GdkSurface *over;
    double x, y;
} pad_pointer;

static gboolean pad_is_hand(GdkEvent *event) {
    double x = 0, y = 0;
    switch (gdk_event_get_event_type(event)) {
        case GDK_KEY_PRESS:
        case GDK_BUTTON_PRESS:
        case GDK_TOUCH_BEGIN:
        case GDK_SCROLL: return TRUE;
        case GDK_MOTION_NOTIFY: break;
        default: return FALSE;
    }
    if (!gdk_event_get_position(event, &x, &y)) return FALSE;
    GdkSurface *over = gdk_event_get_surface(event);
    if (over == pad_pointer.over && hypot(x - pad_pointer.x, y - pad_pointer.y) > pad_nudge) return TRUE;
    if (over != pad_pointer.over) {
        pad_pointer.over = over;
        pad_pointer.x = x;
        pad_pointer.y = y;
    }
    return FALSE;
}

static gboolean pad_on_event(GtkEventControllerLegacy *watch, GdkEvent *event, gpointer data) {
    (void)watch; (void)data;
    if (pad_paints && !tailscode_is_quitting() && pad_is_hand(event)) {
        pad_pointer.over = NULL;
        pad_hooks.hands();
    }
    return FALSE;
}

static gboolean pad_front_changed(gpointer data) {
    (void)data;
    if (!tailscode_is_quitting()) pad_hooks.front();
    return G_SOURCE_REMOVE;
}

/// One window gives the front up before the next has it, so who has it is asked once both have been told.
static void pad_active_changed(GObject *window, GParamSpec *spec, gpointer data) {
    (void)window; (void)spec; (void)data;
    g_idle_add(pad_front_changed, NULL);
}

static void pad_watch(GtkWidget *native) {
    if (g_object_get_data(G_OBJECT(native), "tailscode-pad-heard")) return;
    g_object_set_data(G_OBJECT(native), "tailscode-pad-heard", GINT_TO_POINTER(1));
    GtkEventController *watch = gtk_event_controller_legacy_new();
    gtk_event_controller_set_propagation_phase(watch, GTK_PHASE_CAPTURE);
    g_signal_connect(watch, "event", G_CALLBACK(pad_on_event), NULL);
    gtk_widget_add_controller(native, watch);
    if (GTK_IS_WINDOW(native)) g_signal_connect(native, "notify::is-active", G_CALLBACK(pad_active_changed), NULL);
}

static gboolean pad_on_any_map(GSignalInvocationHint *hint, guint count, const GValue *values, gpointer data) {
    (void)hint; (void)data;
    if (count < 1 || tailscode_is_quitting()) return TRUE;
    GtkWidget *widget = g_value_get_object(&values[0]);
    if (GTK_IS_WINDOW(widget) || GTK_IS_POPOVER(widget)) {
        pad_take_over(widget);
        pad_watch(widget);
    }
    if (GTK_IS_POPOVER(widget)) pad_menu_came(widget);
    return TRUE;
}

void tailscode_pad_install(TailscodePadHooks hooks) {
    pad_hooks = hooks;
    if (pad_is_installed) return;
    pad_is_installed = TRUE;
    g_type_class_ref(GTK_TYPE_WIDGET);
    g_signal_add_emission_hook(g_signal_lookup("map", GTK_TYPE_WIDGET), 0, pad_on_any_map, NULL, NULL);
}

GtkWidget *tailscode_pad_front(void) {
    GListModel *windows = gtk_window_get_toplevels();
    GtkWidget *front = NULL;
    for (guint i = 0; !front && i < g_list_model_get_n_items(windows); i++) {
        GtkWidget *window = g_list_model_get_item(windows, i);
        if (gtk_window_is_active(GTK_WINDOW(window)) && gtk_widget_get_mapped(window)) front = window;
        g_object_unref(window);
    }
    return front;
}

GtkWidget *tailscode_pad_filling(GtkWidget *window) {
    if (ADW_IS_WINDOW(window)) return adw_window_get_content(ADW_WINDOW(window));
    if (ADW_IS_APPLICATION_WINDOW(window)) return adw_application_window_get_content(ADW_APPLICATION_WINDOW(window));
    return gtk_window_get_child(GTK_WINDOW(window));
}

void tailscode_pad_set_painting(gboolean paints) {
    if (paints) pad_pointer.over = NULL;
    pad_paints = paints;
}

static void pad_round(GskRoundedRect *out, double x, double y, double width, double height, double radius) {
    graphene_rect_t box = GRAPHENE_RECT_INIT((float)x, (float)y, (float)width, (float)height);
    gsk_rounded_rect_init_from_rect(out, &box, (float)radius);
}

static void pad_trace(cairo_t *cr, double x, double y, double width, double height, double radius) {
    double r = MIN(radius, MIN(width, height) / 2);
    cairo_new_sub_path(cr);
    cairo_move_to(cr, x + width / 2, y);
    cairo_arc(cr, x + width - r, y + r, r, -G_PI_2, 0);
    cairo_arc(cr, x + width - r, y + height - r, r, 0, G_PI_2);
    cairo_arc(cr, x + r, y + height - r, r, G_PI_2, G_PI);
    cairo_arc(cr, x + r, y + r, r, G_PI, G_PI * 1.5);
    cairo_close_path(cr);
}

void tailscode_pad_draw_ring(GtkSnapshot *snapshot, const TailscodePadRing *ring) {
    if (ring->alpha <= 0.01 || ring->width <= 0 || ring->height <= 0) return;
    GskRoundedRect box;
    pad_round(&box, ring->x, ring->y, ring->width, ring->height, ring->radius);
    gtk_snapshot_push_opacity(snapshot, ring->alpha);
    GdkRGBA light = ring->colour;
    light.alpha *= 0.55f;
    gtk_snapshot_append_outset_shadow(snapshot, &box, &light, 0, 0, 0, (float)ring->glow);
    gtk_snapshot_append_outset_shadow(snapshot, &box, &ring->under, 0, 0, 1, 1);
    GdkRGBA dim = ring->colour;
    if (ring->share > 0) dim.alpha *= 0.35f;
    float line[4] = {(float)ring->line, (float)ring->line, (float)ring->line, (float)ring->line};
    GdkRGBA colours[4] = {dim, dim, dim, dim};
    gtk_snapshot_append_border(snapshot, &box, line, colours);
    if (ring->share > 0) {
        double inset = ring->line / 2, thick = ring->line + 1.5;
        graphene_rect_t room = GRAPHENE_RECT_INIT(
            (float)(ring->x - thick), (float)(ring->y - thick), (float)(ring->width + thick * 2), (float)(ring->height + thick * 2));
        cairo_t *cr = gtk_snapshot_append_cairo(snapshot, &room);
        double width = ring->width - ring->line, height = ring->height - ring->line;
        double radius = MIN(MAX(0, ring->radius - inset), MIN(width, height) / 2);
        double round = 2 * (width + height) - 8 * radius + 2 * G_PI * radius;
        double dash[2] = {round * MIN(1, ring->share), round * 2};
        pad_trace(cr, ring->x + inset, ring->y + inset, width, height, radius);
        cairo_set_dash(cr, dash, 2, 0);
        cairo_set_line_width(cr, thick);
        cairo_set_line_cap(cr, CAIRO_LINE_CAP_ROUND);
        gdk_cairo_set_source_rgba(cr, &ring->colour);
        cairo_stroke(cr);
        cairo_destroy(cr);
    }
    gtk_snapshot_pop(snapshot);
}

static PangoLayout *pad_layout(GtkWidget *widget, const char *words, double size, gboolean bold) {
    PangoLayout *layout = gtk_widget_create_pango_layout(widget, words);
    PangoFontDescription *font = pango_font_description_copy(pango_context_get_font_description(gtk_widget_get_pango_context(widget)));
    pango_font_description_set_absolute_size(font, size * PANGO_SCALE);
    pango_font_description_set_weight(font, bold ? PANGO_WEIGHT_BOLD : PANGO_WEIGHT_MEDIUM);
    pango_layout_set_font_description(layout, font);
    pango_font_description_free(font);
    return layout;
}

double tailscode_pad_words_width(GtkWidget *widget, const char *words, double size, gboolean bold) {
    PangoLayout *layout = pad_layout(widget, words, size, bold);
    int width = 0;
    pango_layout_get_pixel_size(layout, &width, NULL);
    g_object_unref(layout);
    return width;
}

void tailscode_pad_draw_words(
    GtkSnapshot *snapshot, GtkWidget *widget, const char *words, double x, double middle, double size, gboolean bold,
    const GdkRGBA *ink) {
    PangoLayout *layout = pad_layout(widget, words, size, bold);
    PangoRectangle box;
    pango_layout_get_pixel_extents(layout, NULL, &box);
    gtk_snapshot_save(snapshot);
    gtk_snapshot_translate(snapshot, &GRAPHENE_POINT_INIT((float)x, (float)(middle - box.height / 2.0)));
    gtk_snapshot_append_layout(snapshot, layout, ink);
    gtk_snapshot_restore(snapshot);
    g_object_unref(layout);
}

void tailscode_pad_draw_card(
    GtkSnapshot *snapshot, double x, double y, double width, double height, double radius, const GdkRGBA *ground, const GdkRGBA *rim) {
    GskRoundedRect box;
    pad_round(&box, x, y, width, height, radius);
    GdkRGBA shade = {0, 0, 0, 0.35f};
    gtk_snapshot_append_outset_shadow(snapshot, &box, &shade, 0, 3, 0, 14);
    gtk_snapshot_push_rounded_clip(snapshot, &box);
    gtk_snapshot_append_color(snapshot, ground, &box.bounds);
    gtk_snapshot_pop(snapshot);
    float line[4] = {1, 1, 1, 1};
    GdkRGBA colours[4] = {*rim, *rim, *rim, *rim};
    gtk_snapshot_append_border(snapshot, &box, line, colours);
}

double tailscode_pad_glyph_width(GtkWidget *widget, TailscodePadGlyph glyph, const char *letters, double height) {
    if (glyph != TAILSCODE_PAD_GLYPH_LONG) return height;
    return MAX(height * 1.35, tailscode_pad_words_width(widget, letters, height * 0.56, TRUE) + height * 0.66);
}

static void pad_arm(cairo_t *cr, double x, double y, double size, int turn, const GdkRGBA *ink) {
    double wide = size * 0.3, reach = size * 0.44;
    cairo_save(cr);
    cairo_translate(cr, x + size / 2, y + size / 2);
    for (int i = 0; i < 4; i++) {
        cairo_save(cr);
        cairo_rotate(cr, i * G_PI_2);
        GdkRGBA own = *ink;
        if (i != turn) own.alpha *= 0.36f;
        gdk_cairo_set_source_rgba(cr, &own);
        cairo_move_to(cr, -wide / 2, -wide / 2 - size * 0.02);
        cairo_line_to(cr, -wide / 2, -reach);
        cairo_line_to(cr, wide / 2, -reach);
        cairo_line_to(cr, wide / 2, -wide / 2 - size * 0.02);
        cairo_line_to(cr, 0, 0);
        cairo_close_path(cr);
        cairo_fill(cr);
        cairo_restore(cr);
    }
    cairo_restore(cr);
}

/// What is printed on a round button, in a box of 1 by 1 around its middle.
static void pad_print(cairo_t *cr, TailscodePadGlyph glyph) {
    switch (glyph) {
        case TAILSCODE_PAD_GLYPH_CROSS:
            cairo_move_to(cr, -0.2, -0.2); cairo_line_to(cr, 0.2, 0.2);
            cairo_move_to(cr, 0.2, -0.2); cairo_line_to(cr, -0.2, 0.2);
            break;
        case TAILSCODE_PAD_GLYPH_CIRCLE: cairo_arc(cr, 0, 0, 0.23, 0, 2 * G_PI); break;
        case TAILSCODE_PAD_GLYPH_SQUARE: cairo_rectangle(cr, -0.19, -0.19, 0.38, 0.38); break;
        case TAILSCODE_PAD_GLYPH_TRIANGLE:
            cairo_move_to(cr, 0, -0.26); cairo_line_to(cr, 0.24, 0.16); cairo_line_to(cr, -0.24, 0.16); cairo_close_path(cr);
            break;
        case TAILSCODE_PAD_GLYPH_LINES:
            for (int i = -1; i <= 1; i++) { cairo_move_to(cr, -0.22, i * 0.15); cairo_line_to(cr, 0.22, i * 0.15); }
            break;
        case TAILSCODE_PAD_GLYPH_SQUARES:
            cairo_rectangle(cr, -0.24, -0.1, 0.3, 0.3);
            cairo_move_to(cr, -0.08, -0.22); cairo_line_to(cr, 0.22, -0.22); cairo_line_to(cr, 0.22, 0.08);
            break;
        case TAILSCODE_PAD_GLYPH_PLUS:
            cairo_move_to(cr, 0, -0.23); cairo_line_to(cr, 0, 0.23);
            cairo_move_to(cr, -0.23, 0); cairo_line_to(cr, 0.23, 0);
            break;
        case TAILSCODE_PAD_GLYPH_MINUS: cairo_move_to(cr, -0.23, 0); cairo_line_to(cr, 0.23, 0); break;
        case TAILSCODE_PAD_GLYPH_SHARE:
            cairo_move_to(cr, 0, 0.12); cairo_line_to(cr, 0, -0.26);
            cairo_move_to(cr, -0.13, -0.13); cairo_line_to(cr, 0, -0.26); cairo_line_to(cr, 0.13, -0.13);
            cairo_move_to(cr, -0.22, 0.02); cairo_line_to(cr, -0.22, 0.24); cairo_line_to(cr, 0.22, 0.24); cairo_line_to(cr, 0.22, 0.02);
            break;
        default: break;
    }
}

void tailscode_pad_draw_glyph(
    GtkSnapshot *snapshot, GtkWidget *widget, TailscodePadGlyph glyph, const char *letters, double x, double y, double height,
    const GdkRGBA *face, const GdkRGBA *ink) {
    double width = tailscode_pad_glyph_width(widget, glyph, letters, height);
    graphene_rect_t room = GRAPHENE_RECT_INIT((float)x, (float)y, (float)width, (float)height);
    if (glyph >= TAILSCODE_PAD_GLYPH_ARM_UP && glyph <= TAILSCODE_PAD_GLYPH_ARM_RIGHT) {
        static const int turns[] = {0, 2, 3, 1};
        cairo_t *cr = gtk_snapshot_append_cairo(snapshot, &room);
        pad_arm(cr, x, y, height, turns[glyph - TAILSCODE_PAD_GLYPH_ARM_UP], face);
        cairo_destroy(cr);
        return;
    }
    GskRoundedRect box;
    pad_round(&box, x, y, width, height, glyph == TAILSCODE_PAD_GLYPH_LONG ? height * 0.34 : height / 2);
    gtk_snapshot_push_rounded_clip(snapshot, &box);
    gtk_snapshot_append_color(snapshot, face, &room);
    gtk_snapshot_pop(snapshot);
    if (glyph == TAILSCODE_PAD_GLYPH_ROUND || glyph == TAILSCODE_PAD_GLYPH_LONG) {
        double size = height * (glyph == TAILSCODE_PAD_GLYPH_LONG ? 0.56 : 0.64);
        double wide = tailscode_pad_words_width(widget, letters, size, TRUE);
        tailscode_pad_draw_words(snapshot, widget, letters, x + (width - wide) / 2, y + height / 2, size, TRUE, ink);
        return;
    }
    cairo_t *cr = gtk_snapshot_append_cairo(snapshot, &room);
    cairo_translate(cr, x + width / 2, y + height / 2);
    cairo_scale(cr, height, height);
    pad_print(cr, glyph);
    cairo_set_line_width(cr, 0.095);
    cairo_set_line_cap(cr, CAIRO_LINE_CAP_ROUND);
    cairo_set_line_join(cr, CAIRO_LINE_JOIN_ROUND);
    gdk_cairo_set_source_rgba(cr, ink);
    cairo_stroke(cr);
    cairo_destroy(cr);
}

gboolean tailscode_pad_is_chosen(GtkWidget *widget) {
    return GTK_IS_LIST_BOX_ROW(widget) && gtk_list_box_row_is_selected(GTK_LIST_BOX_ROW(widget));
}
