#include "include/CGtkShim.h"

#define COLUMNS_MAX 4

typedef struct {
    int minimum_column;
    int maximum_column;
    int maximum_columns;
    int gap;
} ColumnsSpec;

#define TAILSCODE_TYPE_COLUMNS_LAYOUT (tailscode_columns_layout_get_type())
G_DECLARE_FINAL_TYPE(
    TailscodeColumnsLayout, tailscode_columns_layout, TAILSCODE, COLUMNS_LAYOUT, GtkLayoutManager)

struct _TailscodeColumnsLayout {
    GtkLayoutManager parent_instance;
    ColumnsSpec spec;
    int columns;
};

G_DEFINE_FINAL_TYPE(TailscodeColumnsLayout, tailscode_columns_layout, GTK_TYPE_LAYOUT_MANAGER)

static const char *columns_span_key = "tailscode-columns-span";

static int columns_mode(GtkWidget *child) {
    return GPOINTER_TO_INT(g_object_get_data(G_OBJECT(child), columns_span_key));
}

static gboolean columns_spans(GtkWidget *child) { return columns_mode(child) == 1; }

static gboolean columns_follows(GtkWidget *child) { return columns_mode(child) == 2; }

static int columns_visible(GtkWidget *widget) {
    int count = 0;
    for (GtkWidget *child = gtk_widget_get_first_child(widget); child != NULL;
         child = gtk_widget_get_next_sibling(child))
        if (gtk_widget_should_layout(child)) count += 1;
    return count;
}

static int columns_for(const ColumnsSpec *spec, int width, int visible) {
    int fit = (width + spec->gap) / (spec->minimum_column + spec->gap);
    int limit = spec->maximum_columns < COLUMNS_MAX ? spec->maximum_columns : COLUMNS_MAX;
    if (fit > limit) fit = limit;
    if (fit > visible) fit = visible;
    return fit < 1 ? 1 : fit;
}

static int columns_width(const ColumnsSpec *spec, int width, int columns) {
    int each = (width - (columns - 1) * spec->gap) / columns;
    if (each > spec->maximum_column) each = spec->maximum_column;
    return each;
}

static int columns_child_height(GtkWidget *child, int width) {
    int minimum_width = 0;
    int minimum_height = 0;
    gtk_widget_measure(child, GTK_ORIENTATION_HORIZONTAL, -1, &minimum_width, NULL, NULL, NULL);
    gtk_widget_measure(
        child, GTK_ORIENTATION_VERTICAL, width > minimum_width ? width : minimum_width,
        &minimum_height, NULL, NULL, NULL);
    return minimum_height;
}

typedef void (*ColumnsPlace)(GtkWidget *child, int column, int y, int height, void *data);

/// Walks the children as the layout lays them: returns the height of everything, calling `place`
/// for each child with its column and top. The columns of a band are as tall as their tallest, and
/// a spanning child opens the next band.
static int columns_flow(
    const ColumnsSpec *spec, GtkWidget *widget, int width, int columns, int each, ColumnsPlace place,
    void *data) {
    int heights[COLUMNS_MAX] = {0};
    int counts[COLUMNS_MAX] = {0};
    int top = 0;
    int last = -1;
    for (GtkWidget *child = gtk_widget_get_first_child(widget); child != NULL;
         child = gtk_widget_get_next_sibling(child)) {
        if (!gtk_widget_should_layout(child)) continue;
        if (columns_spans(child)) {
            int tallest = 0;
            for (int i = 0; i < columns; i++) {
                if (counts[i] > 0 && heights[i] > tallest) tallest = heights[i];
                heights[i] = 0;
                counts[i] = 0;
            }
            last = -1;
            if (tallest > 0) top += tallest + spec->gap;
            int height = columns_child_height(child, width);
            if (place) place(child, -1, top, height, data);
            top += height + spec->gap;
            continue;
        }
        int shortest = 0;
        for (int i = 1; i < columns; i++)
            if (heights[i] < heights[shortest]) shortest = i;
        gboolean follow = columns_follows(child) && last >= 0;
        if (follow) shortest = last;
        int height = columns_child_height(child, each);
        int between = follow ? spec->gap / 2 : spec->gap;
        int y = top + heights[shortest] + (counts[shortest] > 0 ? between : 0);
        last = shortest;
        if (place) place(child, shortest, y, height, data);
        heights[shortest] = y - top + height;
        counts[shortest] += 1;
    }
    int tallest = 0;
    for (int i = 0; i < columns; i++)
        if (counts[i] > 0 && heights[i] > tallest) tallest = heights[i];
    int total = top + tallest;
    if (tallest == 0 && top > 0) total = top - spec->gap;
    return total;
}

typedef struct {
    int offset;
    int each;
    int gap;
    int width;
} ColumnsAt;

static void columns_allocate_one(GtkWidget *child, int column, int y, int height, void *data) {
    const ColumnsAt *at = data;
    int x = column < 0 ? 0 : at->offset + column * (at->each + at->gap);
    int width = column < 0 ? at->width : at->each;
    int minimum_width = 0;
    gtk_widget_measure(child, GTK_ORIENTATION_HORIZONTAL, -1, &minimum_width, NULL, NULL, NULL);
    if (width < minimum_width) width = minimum_width;
    graphene_point_t origin = GRAPHENE_POINT_INIT((float)x, (float)y);
    GskTransform *transform = gsk_transform_translate(NULL, &origin);
    gtk_widget_allocate(child, width, height, -1, transform);
}

static void tailscode_columns_layout_measure(
    GtkLayoutManager *manager, GtkWidget *widget, GtkOrientation orientation, int for_size,
    int *minimum, int *natural, int *minimum_baseline, int *natural_baseline) {
    TailscodeColumnsLayout *self = TAILSCODE_COLUMNS_LAYOUT(manager);
    *minimum_baseline = -1;
    *natural_baseline = -1;
    if (orientation == GTK_ORIENTATION_HORIZONTAL) {
        int least = 0;
        int most = 0;
        for (GtkWidget *child = gtk_widget_get_first_child(widget); child != NULL;
             child = gtk_widget_get_next_sibling(child)) {
            if (!gtk_widget_should_layout(child)) continue;
            int child_minimum = 0;
            int child_natural = 0;
            gtk_widget_measure(
                child, GTK_ORIENTATION_HORIZONTAL, -1, &child_minimum, &child_natural, NULL, NULL);
            if (child_minimum > least) least = child_minimum;
            if (child_natural > most) most = child_natural;
        }
        *minimum = least;
        *natural = most;
        return;
    }
    int width = for_size < 0 ? self->spec.maximum_column : for_size;
    int visible = columns_visible(widget);
    int columns = columns_for(&self->spec, width, visible);
    int each = columns_width(&self->spec, width, columns);
    int height = columns_flow(&self->spec, widget, width, columns, each, NULL, NULL);
    *minimum = height;
    *natural = height;
}

static void tailscode_columns_layout_allocate(
    GtkLayoutManager *manager, GtkWidget *widget, int width, int height, int baseline) {
    (void)height;
    (void)baseline;
    TailscodeColumnsLayout *self = TAILSCODE_COLUMNS_LAYOUT(manager);
    int visible = columns_visible(widget);
    int columns = columns_for(&self->spec, width, visible);
    int each = columns_width(&self->spec, width, columns);
    int block = columns * each + (columns - 1) * self->spec.gap;
    ColumnsAt at = {
        .offset = (width - block) / 2, .each = each, .gap = self->spec.gap, .width = width};
    self->columns = columns;
    columns_flow(&self->spec, widget, width, columns, each, columns_allocate_one, &at);
}

static void tailscode_columns_layout_class_init(TailscodeColumnsLayoutClass *class) {
    GtkLayoutManagerClass *manager = GTK_LAYOUT_MANAGER_CLASS(class);
    manager->measure = tailscode_columns_layout_measure;
    manager->allocate = tailscode_columns_layout_allocate;
}

static void tailscode_columns_layout_init(TailscodeColumnsLayout *self) {
    self->columns = 1;
}

void tailscode_columns_attach(
    GtkWidget *box, int minimum_column, int maximum_column, int maximum_columns, int gap) {
    TailscodeColumnsLayout *layout = g_object_new(TAILSCODE_TYPE_COLUMNS_LAYOUT, NULL);
    layout->spec.minimum_column = minimum_column;
    layout->spec.maximum_column = maximum_column;
    layout->spec.maximum_columns = maximum_columns;
    layout->spec.gap = gap;
    gtk_widget_set_layout_manager(box, GTK_LAYOUT_MANAGER(layout));
}

void tailscode_columns_place(GtkWidget *child, int mode) {
    g_object_set_data(G_OBJECT(child), columns_span_key, mode ? GINT_TO_POINTER(mode) : NULL);
    GtkWidget *parent = gtk_widget_get_parent(child);
    if (parent != NULL) gtk_widget_queue_resize(parent);
}

int tailscode_columns_count(GtkWidget *box) {
    GtkLayoutManager *manager = gtk_widget_get_layout_manager(box);
    if (!TAILSCODE_IS_COLUMNS_LAYOUT(manager)) return 0;
    return TAILSCODE_COLUMNS_LAYOUT(manager)->columns;
}
