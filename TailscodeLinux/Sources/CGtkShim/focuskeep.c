#include "focuskeep.h"

#include "CGtkShim.h"

#include <string.h>

/// One step of the way down to a thing: which of its siblings it was, and the first words in it.
typedef struct {
    guint turn;
    char *words;
} PlaceStep;

/// The way from a box down to what had the keyboard in it, and what that was: enough to know the same
/// thing again once the box has been emptied and filled.
struct TailscodeFocusPlace {
    GWeakRef within;
    GArray *steps;
    GType type;
    char *classes;
    char *words;
    int caret;
    GWeakRef landed;
};

static char *place_words(GtkWidget *widget) {
    if (GTK_IS_LABEL(widget)) return g_strdup(gtk_label_get_text(GTK_LABEL(widget)));
    for (GtkWidget *child = gtk_widget_get_first_child(widget); child; child = gtk_widget_get_next_sibling(child)) {
        char *words = place_words(child);
        if (words) return words;
    }
    return NULL;
}

static char *place_classes(GtkWidget *widget) {
    char **names = gtk_widget_get_css_classes(widget);
    char *classes = g_strjoinv(" ", names);
    g_strfreev(names);
    return classes;
}

static guint place_turn(GtkWidget *widget) {
    guint turn = 0;
    for (GtkWidget *before = gtk_widget_get_prev_sibling(widget); before; before = gtk_widget_get_prev_sibling(before)) turn++;
    return turn;
}

/// Whether the person can see it: something scrolled away is not brought back by a page that draws
/// itself again. A page that has not been laid out yet has nothing out of sight.
static gboolean place_in_sight(GtkWidget *widget) {
    for (GtkWidget *around = gtk_widget_get_parent(widget); around; around = gtk_widget_get_parent(around)) {
        if (!GTK_IS_SCROLLED_WINDOW(around) || gtk_widget_get_height(around) <= 0) continue;
        graphene_rect_t bounds;
        if (!gtk_widget_compute_bounds(widget, around, &bounds)) return FALSE;
        if (bounds.origin.y + bounds.size.height <= 0 || bounds.origin.y >= gtk_widget_get_height(around)) return FALSE;
    }
    return TRUE;
}

static GtkWidget *place_focus(GtkWidget *within) {
    GtkRoot *root = gtk_widget_get_root(within);
    return root ? gtk_root_get_focus(root) : NULL;
}

static void place_step_clear(gpointer raw) { g_free(((PlaceStep *)raw)->words); }

static void place_free(gpointer raw) {
    TailscodeFocusPlace *place = raw;
    g_weak_ref_clear(&place->within);
    g_weak_ref_clear(&place->landed);
    g_array_unref(place->steps);
    g_free(place->classes);
    g_free(place->words);
    g_free(place);
}

TailscodeFocusPlace *tailscode_focus_note(GtkWidget *within) {
    GtkWidget *focus = place_focus(within);
    if (!focus || focus == within || !gtk_widget_is_ancestor(focus, within) || !place_in_sight(focus)) return NULL;
    TailscodeFocusPlace *place = g_new0(TailscodeFocusPlace, 1);
    g_weak_ref_init(&place->within, within);
    g_weak_ref_init(&place->landed, NULL);
    place->steps = g_array_new(FALSE, FALSE, sizeof(PlaceStep));
    g_array_set_clear_func(place->steps, place_step_clear);
    for (GtkWidget *at = focus; at && at != within; at = gtk_widget_get_parent(at)) {
        PlaceStep step = {place_turn(at), place_words(at)};
        g_array_prepend_val(place->steps, step);
    }
    place->type = G_OBJECT_TYPE(focus);
    place->classes = place_classes(focus);
    place->words = place_words(focus);
    if (GTK_IS_EDITABLE(focus)) place->caret = gtk_editable_get_position(GTK_EDITABLE(focus));
    return place;
}

/// Whether this is the same thing made again. A row or a field is by standing where it stood; a
/// button has to look or read the same, so the key that pressed one thing never presses another.
static gboolean place_is(GtkWidget *widget, const TailscodeFocusPlace *place) {
    if (G_OBJECT_TYPE(widget) != place->type || !gtk_widget_get_mapped(widget) || !gtk_widget_is_sensitive(widget)) return FALSE;
    if (GTK_IS_EDITABLE(widget) || GTK_IS_TEXT_VIEW(widget) || GTK_IS_LIST_BOX_ROW(widget)) return TRUE;
    char *classes = place_classes(widget);
    char *words = place_words(widget);
    gboolean same = g_strcmp0(classes, place->classes) == 0 || (words && g_strcmp0(words, place->words) == 0);
    g_free(classes);
    g_free(words);
    return same;
}

/// The child that begins with the same words, wherever among its siblings it stands now. One that is
/// gone, or says something else, is whatever took its place, or the end of a list that has become
/// shorter than that.
static GtkWidget *place_child(GtkWidget *around, const PlaceStep *step) {
    GtkWidget *there = NULL;
    GtkWidget *named = NULL;
    guint nearest = G_MAXUINT;
    guint turn = 0;
    for (GtkWidget *child = gtk_widget_get_first_child(around); child; child = gtk_widget_get_next_sibling(child), turn++) {
        if (turn <= step->turn) there = child;
        guint away = turn > step->turn ? turn - step->turn : step->turn - turn;
        char *words = step->words && away < nearest ? place_words(child) : NULL;
        if (words && strcmp(words, step->words) == 0) {
            named = child;
            nearest = away;
        }
        g_free(words);
    }
    return named ? named : there;
}

static GtkWidget *place_again(GtkWidget *within, const TailscodeFocusPlace *place) {
    GtkWidget *at = within;
    for (guint index = 0; at && index < place->steps->len; index++) at = place_child(at, &g_array_index(place->steps, PlaceStep, index));
    return at;
}

/// Gives the keyboard back unless it has been put somewhere meanwhile: to the same thing made again, or
/// else to where emptying the box had dropped it.
static gboolean place_give_back(gpointer raw) {
    TailscodeFocusPlace *place = raw;
    GtkWidget *within = g_weak_ref_get(&place->within);
    GtkWidget *landed = g_weak_ref_get(&place->landed);
    GtkRoot *root = within ? gtk_widget_get_root(within) : NULL;
    if (!root && landed) root = gtk_widget_get_root(landed);
    if (root && !tailscode_is_quitting() && !gtk_root_get_focus(root)) {
        GtkWidget *again = within && gtk_widget_get_mapped(within) ? place_again(within, place) : NULL;
        if (again && place_is(again, place)) {
            tailscode_key_back_to(again);
            if (GTK_IS_TEXT(again)) gtk_editable_set_position(GTK_EDITABLE(again), place->caret);
        } else if (landed && gtk_widget_get_mapped(landed)) {
            tailscode_key_back_to(landed);
        }
    }
    g_clear_object(&landed);
    g_clear_object(&within);
    return G_SOURCE_REMOVE;
}

void tailscode_focus_give_back(TailscodeFocusPlace *place) {
    if (!place) return;
    GtkWidget *within = g_weak_ref_get(&place->within);
    GtkWidget *landed = within ? place_focus(within) : NULL;
    g_weak_ref_set(&place->landed, landed);
    if (landed) gtk_root_set_focus(gtk_widget_get_root(within), NULL);
    g_clear_object(&within);
    g_idle_add_full(G_PRIORITY_HIGH - 10, place_give_back, place, place_free);
}
