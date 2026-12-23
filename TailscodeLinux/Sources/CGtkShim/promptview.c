#include "promptview.h"

#include <math.h>

typedef struct {
    GtkTextView parent;
    TailscodeCaret caret;
    int offset;
    GdkRGBA fill;
    GdkRGBA ink;
} TailscodePromptView;

typedef struct {
    GtkTextViewClass parent;
} TailscodePromptViewClass;

G_DEFINE_TYPE(TailscodePromptView, tailscode_prompt_view, GTK_TYPE_TEXT_VIEW)

/// A character's cell in the buffer's own coordinates. A tab counts as its last space and a line's
/// end as one space after it, which is how wide vim draws a caret with nothing under it.
static void tailscode_prompt_view_cell(TailscodePromptView *self, GtkTextIter *at, GdkRectangle *cell) {
    GtkTextView *view = GTK_TEXT_VIEW(self);
    gtk_text_view_get_iter_location(view, at, cell);
    if (cell->width < 0) {
        cell->x += cell->width;
        cell->width = -cell->width;
    }
    gunichar under = gtk_text_iter_get_char(at);
    if (cell->width > 0 && under != '\t') return;
    PangoLayout *space = gtk_widget_create_pango_layout(GTK_WIDGET(self), " ");
    int width = 0;
    pango_layout_get_pixel_size(space, &width, NULL);
    g_object_unref(space);
    if (under == '\t') cell->x += MAX(0, cell->width - width);
    cell->width = MAX(2, width);
}

/// Draws the row a character is on again, in `ink` and only where the caret is, so the character
/// sits exactly where the text drew it whatever is on the row beside it.
static void tailscode_prompt_view_reink(
    TailscodePromptView *self, GtkSnapshot *snapshot, const GtkTextIter *at, const GdkRectangle *cell) {
    GtkTextView *view = GTK_TEXT_VIEW(self);
    GtkTextIter start = *at;
    GtkTextIter end = *at;
    if (!gtk_text_view_starts_display_line(view, &start)) gtk_text_view_backward_display_line_start(view, &start);
    if (!gtk_text_iter_ends_line(&end)) gtk_text_view_forward_display_line_end(view, &end);
    if (gtk_text_iter_equal(&end, at)) gtk_text_iter_forward_char(&end);
    GdkRectangle row;
    gtk_text_view_get_iter_location(view, &start, &row);
    char *words = gtk_text_iter_get_text(&start, &end);
    PangoLayout *layout = gtk_widget_create_pango_layout(GTK_WIDGET(self), words);
    pango_layout_set_single_paragraph_mode(layout, FALSE);
    gtk_snapshot_push_clip(snapshot, &GRAPHENE_RECT_INIT(cell->x, cell->y, cell->width, cell->height));
    gtk_snapshot_save(snapshot);
    gtk_snapshot_translate(snapshot, &GRAPHENE_POINT_INIT(row.x, row.y));
    gtk_snapshot_append_layout(snapshot, layout, &self->ink);
    gtk_snapshot_restore(snapshot);
    gtk_snapshot_pop(snapshot);
    g_object_unref(layout);
    g_free(words);
}

static gboolean tailscode_prompt_view_draws(TailscodePromptView *self) {
    return self->caret != TAILSCODE_CARET_BEAM && gtk_widget_has_focus(GTK_WIDGET(self));
}

static void tailscode_prompt_view_snapshot_layer(
    GtkTextView *view, GtkTextViewLayer layer, GtkSnapshot *snapshot) {
    TailscodePromptView *self = (TailscodePromptView *)view;
    if (layer != GTK_TEXT_VIEW_LAYER_ABOVE_TEXT || !tailscode_prompt_view_draws(self)) return;
    GtkTextIter at;
    gtk_text_buffer_get_iter_at_offset(gtk_text_view_get_buffer(view), &at, self->offset);
    GdkRectangle cell;
    tailscode_prompt_view_cell(self, &at, &cell);
    if (self->caret == TAILSCODE_CARET_UNDERLINE) {
        int height = MAX(2, cell.height / 6);
        gtk_snapshot_append_color(
            snapshot, &self->fill,
            &GRAPHENE_RECT_INIT(cell.x, cell.y + cell.height - height, cell.width, height));
        return;
    }
    GskRoundedRect block;
    gsk_rounded_rect_init_from_rect(
        &block, &GRAPHENE_RECT_INIT(cell.x, cell.y, cell.width, cell.height), 2);
    gtk_snapshot_push_rounded_clip(snapshot, &block);
    gtk_snapshot_append_color(snapshot, &self->fill, &block.bounds);
    gtk_snapshot_pop(snapshot);
    gunichar under = gtk_text_iter_get_char(&at);
    if (under != 0 && under != '\t' && under != '\n' && under != 0xFFFC) {
        tailscode_prompt_view_reink(self, snapshot, &at, &cell);
    }
}

static void tailscode_prompt_view_class_init(TailscodePromptViewClass *klass) {
    GTK_TEXT_VIEW_CLASS(klass)->snapshot_layer = tailscode_prompt_view_snapshot_layer;
    gtk_widget_class_set_css_name(GTK_WIDGET_CLASS(klass), "textview");
    gtk_widget_class_set_accessible_role(GTK_WIDGET_CLASS(klass), GTK_ACCESSIBLE_ROLE_TEXT_BOX);
}

static void tailscode_prompt_view_init(TailscodePromptView *self) {
    self->caret = TAILSCODE_CARET_BEAM;
    self->offset = 0;
    self->fill = (GdkRGBA){1, 1, 1, 1};
    self->ink = (GdkRGBA){0, 0, 0, 1};
}

GtkWidget *tailscode_prompt_view_new(void) {
    return g_object_new(tailscode_prompt_view_get_type(), NULL);
}

static TailscodePromptView *tailscode_prompt_view_of(GtkWidget *view) {
    return G_TYPE_CHECK_INSTANCE_TYPE(view, tailscode_prompt_view_get_type()) ? (TailscodePromptView *)view : NULL;
}

void tailscode_prompt_view_set_caret(
    GtkWidget *view, TailscodeCaret caret, int offset, const GdkRGBA *fill, const GdkRGBA *ink) {
    TailscodePromptView *self = tailscode_prompt_view_of(view);
    if (!self) return;
    self->caret = caret;
    self->offset = offset;
    self->fill = *fill;
    self->ink = *ink;
    gtk_text_view_set_cursor_visible(GTK_TEXT_VIEW(view), caret == TAILSCODE_CARET_BEAM);
    gtk_widget_queue_draw(view);
}

gboolean tailscode_prompt_view_caret_rect(GtkWidget *view, GdkRectangle *out) {
    TailscodePromptView *self = tailscode_prompt_view_of(view);
    if (!self || self->caret == TAILSCODE_CARET_BEAM) return FALSE;
    GtkTextIter at;
    gtk_text_buffer_get_iter_at_offset(gtk_text_view_get_buffer(GTK_TEXT_VIEW(view)), &at, self->offset);
    GdkRectangle cell;
    tailscode_prompt_view_cell(self, &at, &cell);
    gtk_text_view_buffer_to_window_coords(
        GTK_TEXT_VIEW(view), GTK_TEXT_WINDOW_WIDGET, cell.x, cell.y, &cell.x, &cell.y);
    *out = cell;
    return TRUE;
}

/// The place on a row nearest to `x`: the character it falls on, or the line's end when it falls
/// past the last one of a line that ends there.
static void tailscode_prompt_view_across(GtkTextView *view, GtkTextIter *at, double x, int y) {
    int trailing = 0;
    int reach = (int)CLAMP(x, 0, 1 << 20);
    gtk_text_view_get_iter_at_position(view, at, &trailing, reach, y);
    if (trailing <= 0) return;
    GdkRectangle under;
    gtk_text_view_get_iter_location(view, at, &under);
    if (reach < under.x + under.width) return;
    GtkTextIter past = *at;
    gtk_text_iter_forward_chars(&past, trailing);
    if (gtk_text_iter_ends_line(&past)) *at = past;
}

int tailscode_prompt_view_row(GtkWidget *widget, int offset, int rows, double aim, double *aimed) {
    GtkTextView *view = GTK_TEXT_VIEW(widget);
    GtkTextBuffer *buffer = gtk_text_view_get_buffer(view);
    GtkTextIter at, first, last;
    gtk_text_buffer_get_iter_at_offset(buffer, &at, offset);
    gtk_text_buffer_get_bounds(buffer, &first, &last);
    GdkRectangle top, bottom, here;
    gtk_text_view_get_iter_location(view, &first, &top);
    gtk_text_view_get_iter_location(view, &last, &bottom);
    gtk_text_view_get_iter_location(view, &at, &here);
    double x = aim < 0 ? here.x : aim;
    for (int step = 0; step < ABS(rows); step++) {
        if (rows > 0 ? here.y >= bottom.y : here.y <= top.y) return -1;
        tailscode_prompt_view_across(view, &at, x, rows > 0 ? here.y + here.height + 1 : here.y - 2);
        gtk_text_view_get_iter_location(view, &at, &here);
    }
    if (aimed) *aimed = x;
    return gtk_text_iter_get_offset(&at);
}

char *tailscode_clipboard_own_text(void) {
    GdkDisplay *display = gdk_display_get_default();
    GdkClipboard *clipboard = display ? gdk_display_get_clipboard(display) : NULL;
    GdkContentProvider *held =
        clipboard && gdk_clipboard_is_local(clipboard) ? gdk_clipboard_get_content(clipboard) : NULL;
    if (!held) return NULL;
    GValue value = G_VALUE_INIT;
    g_value_init(&value, G_TYPE_STRING);
    char *words = gdk_content_provider_get_value(held, &value, NULL) ? g_value_dup_string(&value) : NULL;
    g_value_unset(&value);
    return words;
}
