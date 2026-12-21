#include "include/CGtkShim.h"
#include <math.h>
#include <string.h>

#define ARENA_MOST_CUTS 64
#define ARENA_BEAM_WIDE 192
#define ARENA_BEAM_LONG 384
#define ARENA_BEAM_REACH 1.6
#define ARENA_BEAM_SPREAD 0.636
#define ARENA_STANDS_TOP 0.5
#define ARENA_STANDS_BOTTOM 0.82

static GskPath *arena_path(
    const float *points, const int32_t *contours, int32_t first, int32_t count, const float *frame) {
    GskPathBuilder *builder = gsk_path_builder_new();
    if (frame) {
        graphene_rect_t rect = GRAPHENE_RECT_INIT(
            frame[0] - 2, frame[1] - 2, frame[2] - frame[0] + 4, frame[3] - frame[1] + 4);
        gsk_path_builder_add_rect(builder, &rect);
    }
    for (int32_t index = first; index < first + count; index++) {
        int32_t start = contours[index * 2], length = contours[index * 2 + 1];
        if (length < 3) continue;
        const float *at = points + start * 2;
        gsk_path_builder_move_to(builder, at[0], at[1]);
        for (int32_t step = 1; step < length; step++) gsk_path_builder_line_to(builder, at[step * 2], at[step * 2 + 1]);
        gsk_path_builder_close(builder);
    }
    return gsk_path_builder_free_to_path(builder);
}

static GskFillRule arena_rule(const int32_t *layer) {
    return layer[2] ? GSK_FILL_RULE_EVEN_ODD : GSK_FILL_RULE_WINDING;
}

/// Cuts are pushed first, the last one outermost, as fill nodes over a rectangle holding the cut's
/// outlines under even-odd, which keeps everything outside them; each is popped where it stood, so
/// a layer is cut by exactly the cuts that come after it.
void tailscode_arena_fill(
    GtkSnapshot *snapshot, const float *points, const int32_t *contours, const int32_t *layers,
    int layer_count, const float *rgba, const float *bounds) {
    if (layer_count <= 0 || rgba[3] <= 0.002f) return;
    GdkRGBA ink = {rgba[0], rgba[1], rgba[2], rgba[3]};
    if (layer_count == 1 && !layers[3]) {
        GskPath *path = arena_path(points, contours, layers[0], layers[1], NULL);
        gtk_snapshot_append_fill(snapshot, path, arena_rule(layers), &ink);
        gsk_path_unref(path);
        return;
    }
    int cuts[ARENA_MOST_CUTS];
    int cut_count = 0;
    for (int index = 0; index < layer_count && cut_count < ARENA_MOST_CUTS; index++) {
        if (layers[index * 4 + 3]) cuts[cut_count++] = index;
    }
    gboolean group = rgba[3] < 0.998f;
    if (group) {
        gtk_snapshot_push_opacity(snapshot, rgba[3]);
        ink.alpha = 1;
    }
    for (int index = cut_count - 1; index >= 0; index--) {
        const int32_t *layer = layers + cuts[index] * 4;
        GskPath *outside = arena_path(points, contours, layer[0], layer[1], bounds);
        gtk_snapshot_push_fill(snapshot, outside, GSK_FILL_RULE_EVEN_ODD);
        gsk_path_unref(outside);
    }
    int popped = 0;
    for (int index = 0; index < layer_count; index++) {
        const int32_t *layer = layers + index * 4;
        if (layer[3]) {
            if (popped < cut_count) {
                gtk_snapshot_pop(snapshot);
                popped++;
            }
            continue;
        }
        GskPath *path = arena_path(points, contours, layer[0], layer[1], NULL);
        gtk_snapshot_append_fill(snapshot, path, arena_rule(layer), &ink);
        gsk_path_unref(path);
    }
    while (popped < cut_count) {
        gtk_snapshot_pop(snapshot);
        popped++;
    }
    if (group) gtk_snapshot_pop(snapshot);
}

#define ARENA_PAGE_WIDE 512
#define ARENA_PAGE_TALL 248
#define ARENA_PAGE_MOST 24
#define ARENA_PAGE_SPARE 12
#define ARENA_ATLAS_ALONE 40000

enum { RUN_X, RUN_Y, RUN_WIDE, RUN_TALL, RUN_LEFT, RUN_TOP, RUN_FIRST, RUN_LAST, RUN_PAGE, RUN_INTS };

typedef struct {
    guchar *pixels;
    int used;
    GdkTexture *texture;
} ArenaPage;

struct _TailscodeArenaAtlas {
    int capacity;
    int count;
    int *run_of;
    int *boxes;
    int *runs;
    int *order;
    int run_count;
    double scale;
    ArenaPage pages[ARENA_PAGE_MOST];
    int page_count;
    guchar *spare[ARENA_PAGE_SPARE];
    int spare_count;
    GMutex lock;
    int loans;
    gboolean freed;
};

typedef struct {
    TailscodeArenaAtlas *atlas;
    const float *points;
    const int32_t *contours;
    const int32_t *layers;
    const int32_t *shapes;
    const float *inks;
    int *next;
    GMutex *lock;
    GCond *done;
    int *remaining;
} ArenaJob;

typedef struct {
    TailscodeArenaAtlas *atlas;
    guchar *pixels;
} ArenaLoan;

static const gsize arena_page_stride = ARENA_PAGE_WIDE * 4;
static const gsize arena_page_bytes = ARENA_PAGE_WIDE * 4 * ARENA_PAGE_TALL;

TailscodeArenaAtlas *tailscode_arena_atlas_new(void) {
    TailscodeArenaAtlas *atlas = g_new0(TailscodeArenaAtlas, 1);
    g_mutex_init(&atlas->lock);
    return atlas;
}

static void arena_atlas_release(TailscodeArenaAtlas *atlas) {
    g_mutex_clear(&atlas->lock);
    g_free(atlas);
}

/// A page's bytes come back when the renderer lets go of its texture and are kept for a later
/// frame, at most a dozen, so a running fight reuses a few buffers instead of asking the system
/// for fresh ones every frame. An atlas already freed frees them instead.
static void arena_atlas_return(gpointer data) {
    ArenaLoan *loan = data;
    TailscodeArenaAtlas *atlas = loan->atlas;
    guchar *pixels = loan->pixels;
    g_free(loan);
    g_mutex_lock(&atlas->lock);
    atlas->loans--;
    if (!atlas->freed && atlas->spare_count < ARENA_PAGE_SPARE) {
        atlas->spare[atlas->spare_count++] = pixels;
        pixels = NULL;
    }
    gboolean gone = atlas->freed && atlas->loans == 0;
    g_mutex_unlock(&atlas->lock);
    g_free(pixels);
    if (gone) arena_atlas_release(atlas);
}

static void arena_atlas_clear_pages(TailscodeArenaAtlas *atlas) {
    for (int index = 0; index < atlas->page_count; index++) {
        ArenaPage *page = atlas->pages + index;
        g_clear_pointer(&page->pixels, g_free);
        g_clear_object(&page->texture);
        page->used = 0;
    }
    atlas->page_count = 0;
}

/// The atlas outlives this call while the renderer still holds a page lent from it, and goes with
/// the last one.
void tailscode_arena_atlas_free(TailscodeArenaAtlas *atlas) {
    if (!atlas) return;
    GdkTexture *textures[ARENA_PAGE_MOST];
    int held = 0;
    g_mutex_lock(&atlas->lock);
    for (int index = 0; index < atlas->spare_count; index++) g_free(atlas->spare[index]);
    atlas->spare_count = 0;
    for (int index = 0; index < atlas->page_count; index++) {
        ArenaPage *page = atlas->pages + index;
        g_clear_pointer(&page->pixels, g_free);
        if (page->texture) textures[held++] = page->texture;
        page->texture = NULL;
    }
    atlas->page_count = 0;
    g_clear_pointer(&atlas->run_of, g_free);
    g_clear_pointer(&atlas->boxes, g_free);
    g_clear_pointer(&atlas->runs, g_free);
    g_clear_pointer(&atlas->order, g_free);
    atlas->count = 0;
    atlas->run_count = 0;
    atlas->freed = TRUE;
    gboolean gone = atlas->loans == 0;
    g_mutex_unlock(&atlas->lock);
    if (gone) arena_atlas_release(atlas);
    for (int index = 0; index < held; index++) g_object_unref(textures[index]);
}

gsize tailscode_arena_atlas_bytes(TailscodeArenaAtlas *atlas) {
    if (!atlas) return 0;
    g_mutex_lock(&atlas->lock);
    gsize held = (gsize)(atlas->loans + atlas->spare_count) * arena_page_bytes;
    g_mutex_unlock(&atlas->lock);
    return held;
}

static guchar *arena_atlas_take_page(TailscodeArenaAtlas *atlas) {
    guchar *pixels = NULL;
    g_mutex_lock(&atlas->lock);
    if (atlas->spare_count > 0) pixels = atlas->spare[--atlas->spare_count];
    g_mutex_unlock(&atlas->lock);
    return pixels ? pixels : g_malloc(arena_page_bytes);
}

static int arena_run_area(TailscodeArenaAtlas *atlas, int run) {
    const int *slot = atlas->runs + run * RUN_INTS;
    return slot[RUN_WIDE] > 0 ? slot[RUN_WIDE] * slot[RUN_TALL] : 0;
}

static TailscodeArenaAtlas *arena_sorting;

static int arena_larger_first(const void *one, const void *other) {
    return arena_run_area(arena_sorting, *(const int *)other) - arena_run_area(arena_sorting, *(const int *)one);
}

/// Shapes that follow one another with nothing drawn between them share a run, painted in order
/// into one slot and drawn as one slice of a page, as long as the run stays compact and fits a
/// page; a shape after a light or a word (`breaks`), or one far from the rest, starts another. A
/// run is nine ints: where its slot sits on its page (x, y, width, height), the device pixel its
/// top left lands on, its first and past-last shape, and its page. A width of -1 did not fit.
/// Pages are small and all one size: the renderer uploads every row of a page and makes an image
/// for each, so half a megabyte a page, filled tight, costs least, and one size lets the bytes of
/// a page the renderer is done with serve a later frame.
void tailscode_arena_atlas_begin(
    TailscodeArenaAtlas *atlas, const float *bounds, const uint8_t *breaks, int count, double scale) {
    arena_atlas_clear_pages(atlas);
    if (count > atlas->capacity) {
        atlas->capacity = count + count / 2 + 16;
        atlas->run_of = g_renew(int, atlas->run_of, atlas->capacity);
        atlas->boxes = g_renew(int, atlas->boxes, atlas->capacity * 4);
        atlas->runs = g_renew(int, atlas->runs, atlas->capacity * RUN_INTS);
        atlas->order = g_renew(int, atlas->order, atlas->capacity);
    }
    atlas->count = count;
    atlas->run_count = 0;
    atlas->scale = scale > 0 ? scale : 1;
    int run = -1;
    gint64 painted = 0;
    for (int index = 0; index < count; index++) {
        const float *reach = bounds + index * 4;
        int *box = atlas->boxes + index * 4;
        box[0] = (int)floor(reach[0] * atlas->scale) - 1;
        box[1] = (int)floor(reach[1] * atlas->scale) - 1;
        box[2] = (int)ceil(reach[2] * atlas->scale) + 1;
        box[3] = (int)ceil(reach[3] * atlas->scale) + 1;
        if (box[2] - box[0] <= 2 || box[3] - box[1] <= 2) {
            atlas->run_of[index] = -2;
            continue;
        }
        gint64 own = (gint64)(box[2] - box[0]) * (box[3] - box[1]);
        gboolean fresh = run < 0 || breaks[index];
        if (!fresh) {
            int *open = atlas->runs + run * RUN_INTS;
            int left = MIN(open[RUN_LEFT], box[0]), top = MIN(open[RUN_TOP], box[1]);
            int right = MAX(open[RUN_LEFT] + open[RUN_WIDE], box[2]);
            int bottom = MAX(open[RUN_TOP] + open[RUN_TALL], box[3]);
            gint64 joined = (gint64)(right - left) * (bottom - top);
            if (right - left > ARENA_PAGE_WIDE || bottom - top > ARENA_PAGE_TALL || joined > 2 * (painted + own) + 16384) {
                fresh = TRUE;
            } else {
                open[RUN_LEFT] = left;
                open[RUN_TOP] = top;
                open[RUN_WIDE] = right - left;
                open[RUN_TALL] = bottom - top;
                open[RUN_LAST] = index + 1;
                painted += own;
            }
        }
        if (fresh) {
            run = atlas->run_count++;
            int *open = atlas->runs + run * RUN_INTS;
            open[RUN_LEFT] = box[0];
            open[RUN_TOP] = box[1];
            open[RUN_WIDE] = box[2] - box[0];
            open[RUN_TALL] = box[3] - box[1];
            open[RUN_FIRST] = index;
            open[RUN_LAST] = index + 1;
            painted = own;
        }
        atlas->run_of[index] = run;
    }
    int x = 0, y = 0, row = 0, page = -1;
    for (int index = 0; index < atlas->run_count; index++) {
        int *slot = atlas->runs + index * RUN_INTS;
        int wide = slot[RUN_WIDE], tall = slot[RUN_TALL];
        if (wide > ARENA_PAGE_WIDE || tall > ARENA_PAGE_TALL) {
            slot[RUN_WIDE] = -1;
            continue;
        }
        if (page >= 0 && x + wide > ARENA_PAGE_WIDE) {
            x = 0;
            y += row;
            row = 0;
        }
        if (page < 0 || y + tall > ARENA_PAGE_TALL) {
            if (page >= 0) atlas->pages[page].used = MAX(atlas->pages[page].used, y + row);
            if (page + 1 >= ARENA_PAGE_MOST) {
                slot[RUN_WIDE] = -1;
                continue;
            }
            page++;
            x = 0;
            y = 0;
            row = 0;
        }
        slot[RUN_X] = x;
        slot[RUN_Y] = y;
        slot[RUN_PAGE] = page;
        x += wide;
        if (tall > row) row = tall;
    }
    if (page >= 0) atlas->pages[page].used = MAX(atlas->pages[page].used, y + row);
    atlas->page_count = page + 1;
    for (int index = 0; index < atlas->page_count; index++) {
        ArenaPage *each = atlas->pages + index;
        each->pixels = arena_atlas_take_page(atlas);
        memset(each->pixels, 0, arena_page_stride * each->used);
    }
}

static void arena_atlas_layer(cairo_t *cairo, const float *points, const int32_t *contours, const int32_t *layer) {
    cairo_new_path(cairo);
    for (int32_t index = layer[0]; index < layer[0] + layer[1]; index++) {
        int32_t start = contours[index * 2], length = contours[index * 2 + 1];
        if (length < 3) continue;
        const float *at = points + start * 2;
        cairo_move_to(cairo, at[0], at[1]);
        for (int32_t step = 1; step < length; step++) cairo_line_to(cairo, at[step * 2], at[step * 2 + 1]);
        cairo_close_path(cairo);
    }
    cairo_set_fill_rule(cairo, layer[2] ? CAIRO_FILL_RULE_EVEN_ODD : CAIRO_FILL_RULE_WINDING);
}

/// Layers are painted in order, an adding one over what came before and a cutting one clearing
/// its outlines, so a layer is cut by exactly the cuts after it. A shape with a cut, or a faded
/// one with more than one layer, is painted whole on its own and then laid over its run, so a cut
/// takes nothing from the shapes beneath it and a fade fades the shape as one piece. `box` is the
/// shape's reach in device pixels.
static void arena_atlas_shape(
    cairo_t *cairo, const int *box, double scale, const float *points, const int32_t *contours,
    const int32_t *layers, int layer_count, const float *rgba) {
    gboolean cuts = FALSE;
    for (int layer = 0; layer < layer_count; layer++) cuts = cuts || layers[layer * 4 + 3];
    gboolean group = cuts || (rgba[3] < 0.998f && layer_count > 1);
    cairo_save(cairo);
    if (group) {
        cairo_rectangle(cairo, box[0], box[1], box[2] - box[0], box[3] - box[1]);
        cairo_clip(cairo);
        cairo_push_group(cairo);
    }
    cairo_scale(cairo, scale, scale);
    for (int layer = 0; layer < layer_count; layer++) {
        const int32_t *each = layers + layer * 4;
        arena_atlas_layer(cairo, points, contours, each);
        if (each[3]) {
            cairo_set_operator(cairo, CAIRO_OPERATOR_CLEAR);
        } else {
            cairo_set_operator(cairo, CAIRO_OPERATOR_OVER);
            cairo_set_source_rgba(cairo, rgba[0], rgba[1], rgba[2], group ? 1.0 : rgba[3]);
        }
        cairo_fill(cairo);
    }
    if (group) {
        cairo_identity_matrix(cairo);
        cairo_pop_group_to_source(cairo);
        cairo_set_operator(cairo, CAIRO_OPERATOR_OVER);
        cairo_paint_with_alpha(cairo, rgba[3]);
    }
    cairo_restore(cairo);
}

static void arena_atlas_run(ArenaJob *job, int run) {
    TailscodeArenaAtlas *atlas = job->atlas;
    const int *slot = atlas->runs + run * RUN_INTS;
    if (slot[RUN_WIDE] <= 0) return;
    ArenaPage *page = atlas->pages + slot[RUN_PAGE];
    cairo_surface_t *surface = cairo_image_surface_create_for_data(
        page->pixels, CAIRO_FORMAT_ARGB32, ARENA_PAGE_WIDE, page->used, arena_page_stride);
    cairo_t *cairo = cairo_create(surface);
    cairo_rectangle(cairo, slot[RUN_X], slot[RUN_Y], slot[RUN_WIDE], slot[RUN_TALL]);
    cairo_clip(cairo);
    cairo_translate(cairo, slot[RUN_X] - slot[RUN_LEFT], slot[RUN_Y] - slot[RUN_TOP]);
    for (int index = slot[RUN_FIRST]; index < slot[RUN_LAST]; index++) {
        const int32_t *shape = job->shapes + index * 2;
        if (atlas->run_of[index] != run || shape[1] <= 0) continue;
        arena_atlas_shape(
            cairo, atlas->boxes + index * 4, atlas->scale, job->points, job->contours, job->layers + shape[0] * 4,
            shape[1], job->inks + index * 4);
    }
    cairo_destroy(cairo);
    cairo_surface_flush(surface);
    cairo_surface_destroy(surface);
}

/// Takes the next run nobody has taken, largest first, until none are left, so the threads finish
/// together however unevenly the fight's shapes are spread.
static void arena_atlas_take_runs(ArenaJob *job) {
    TailscodeArenaAtlas *atlas = job->atlas;
    for (;;) {
        int next = g_atomic_int_add(job->next, 1);
        if (next >= atlas->run_count) return;
        arena_atlas_run(job, atlas->order[next]);
    }
}

static void arena_atlas_work(gpointer data, gpointer unused) {
    ArenaJob *job = data;
    arena_atlas_take_runs(job);
    g_mutex_lock(job->lock);
    if (--*job->remaining == 0) g_cond_signal(job->done);
    g_mutex_unlock(job->lock);
}

/// Helpers that paint runs beside the interface's thread: at most three, and none on a machine
/// with fewer than four cores, where they would take the time from something else.
static GThreadPool *arena_atlas_pool(int *helpers) {
    static GThreadPool *pool;
    static int count = -1;
    if (count < 0) {
        int cores = (int)g_get_num_processors();
        count = cores >= 4 ? MIN(3, cores / 4 + 1) : 0;
        if (count > 0) pool = g_thread_pool_new(arena_atlas_work, NULL, count, TRUE, NULL);
        if (!pool) count = 0;
    }
    *helpers = count;
    return pool;
}

void tailscode_arena_atlas_paint(
    TailscodeArenaAtlas *atlas, const float *points, const int32_t *contours, const int32_t *layers,
    const int32_t *shapes, const float *inks) {
    if (atlas->page_count <= 0 || atlas->run_count <= 0) return;
    gint64 area = 0;
    for (int run = 0; run < atlas->run_count; run++) {
        atlas->order[run] = run;
        area += arena_run_area(atlas, run);
    }
    arena_sorting = atlas;
    qsort(atlas->order, atlas->run_count, sizeof(int), arena_larger_first);
    int helpers = 0;
    GThreadPool *pool = area > ARENA_ATLAS_ALONE && atlas->run_count > 1 ? arena_atlas_pool(&helpers) : NULL;
    helpers = MIN(helpers, atlas->run_count - 1);
    int next = 0;
    GMutex lock;
    GCond done;
    g_mutex_init(&lock);
    g_cond_init(&done);
    int remaining = pool ? helpers : 0;
    ArenaJob job = {atlas, points, contours, layers, shapes, inks, &next, &lock, &done, &remaining};
    for (int helper = 0; pool && helper < helpers; helper++) g_thread_pool_push(pool, &job, NULL);
    arena_atlas_take_runs(&job);
    g_mutex_lock(&lock);
    while (remaining > 0) g_cond_wait(&done, &lock);
    g_mutex_unlock(&lock);
    g_cond_clear(&done);
    g_mutex_clear(&lock);
}

/// Hands each painted page to the renderer, its bytes lent until the renderer lets go.
void tailscode_arena_atlas_finish(TailscodeArenaAtlas *atlas) {
    for (int index = 0; index < atlas->page_count; index++) {
        ArenaPage *page = atlas->pages + index;
        if (!page->pixels || page->used <= 0) continue;
        ArenaLoan *loan = g_new0(ArenaLoan, 1);
        loan->atlas = atlas;
        loan->pixels = page->pixels;
        page->pixels = NULL;
        g_mutex_lock(&atlas->lock);
        atlas->loans++;
        g_mutex_unlock(&atlas->lock);
        GBytes *bytes = g_bytes_new_with_free_func(loan->pixels, arena_page_bytes, arena_atlas_return, loan);
        page->texture = gdk_memory_texture_new(ARENA_PAGE_WIDE, ARENA_PAGE_TALL, GDK_MEMORY_DEFAULT, bytes, arena_page_stride);
        g_bytes_unref(bytes);
    }
}

gboolean tailscode_arena_atlas_draw(TailscodeArenaAtlas *atlas, GtkSnapshot *snapshot, int index) {
    if (index < 0 || index >= atlas->count) return FALSE;
    int run = atlas->run_of[index];
    if (run == -2) return TRUE;
    const int *slot = atlas->runs + run * RUN_INTS;
    if (slot[RUN_WIDE] < 0) return FALSE;
    GdkTexture *texture = atlas->pages[slot[RUN_PAGE]].texture;
    if (!texture) return FALSE;
    if (slot[RUN_FIRST] != index) return TRUE;
    double scale = atlas->scale;
    graphene_rect_t clip = GRAPHENE_RECT_INIT(
        (float)(slot[RUN_LEFT] / scale), (float)(slot[RUN_TOP] / scale), (float)(slot[RUN_WIDE] / scale),
        (float)(slot[RUN_TALL] / scale));
    graphene_rect_t whole = GRAPHENE_RECT_INIT(
        (float)((slot[RUN_LEFT] - slot[RUN_X]) / scale), (float)((slot[RUN_TOP] - slot[RUN_Y]) / scale),
        (float)(ARENA_PAGE_WIDE / scale), (float)(ARENA_PAGE_TALL / scale));
    gtk_snapshot_push_clip(snapshot, &clip);
    gtk_snapshot_append_texture(snapshot, texture, &whole);
    gtk_snapshot_pop(snapshot);
    return TRUE;
}

static double arena_smooth(double edge0, double edge1, double x) {
    double t = (x - edge0) / (edge1 - edge0);
    t = t < 0 ? 0 : (t > 1 ? 1 : t);
    return t * t * (3 - 2 * t);
}

static double arena_hash(double x, double y) {
    x = (x * 123.34) - floor(x * 123.34);
    y = (y * 456.21) - floor(y * 456.21);
    double d = x * (x + 45.32) + y * (y + 45.32);
    x += d;
    y += d;
    double p = x * y;
    return p - floor(p);
}

void tailscode_arena_glow(
    GtkSnapshot *snapshot, double x, double y, double radius, double red, double green, double blue,
    double alpha) {
    if (radius <= 0.5 || alpha <= 0.003) return;
    static const float offsets[5] = {0.0f, 0.225f, 0.45f, 0.725f, 1.0f};
    static const float shape[5] = {1.0f, 0.784f, 0.352f, 0.104f, 0.0f};
    GskColorStop stops[5];
    for (int index = 0; index < 5; index++) {
        stops[index].offset = offsets[index];
        stops[index].color = (GdkRGBA){(float)red, (float)green, (float)blue, (float)(alpha * shape[index])};
    }
    graphene_rect_t bounds = GRAPHENE_RECT_INIT(
        (float)(x - radius), (float)(y - radius), (float)(radius * 2), (float)(radius * 2));
    graphene_point_t centre = GRAPHENE_POINT_INIT((float)x, (float)y);
    gtk_snapshot_append_radial_gradient(
        snapshot, &bounds, &centre, (float)radius, (float)radius, 0.0f, 1.0f, stops, 5);
}

GdkTexture *tailscode_arena_beam_new(const double *light, double heat) {
    double beam[3];
    for (int channel = 0; channel < 3; channel++) beam[channel] = light[channel] * 0.65 + 0.35;
    double strength = 0.1 + 0.18 * heat;
    gsize stride = ARENA_BEAM_WIDE * 4;
    guchar *pixels = g_malloc(stride * ARENA_BEAM_LONG);
    guint32 seed = 0x9e3779b9u;
    for (int row = 0; row < ARENA_BEAM_LONG; row++) {
        double along = (row + 0.5) / ARENA_BEAM_LONG * ARENA_BEAM_REACH;
        double width = 0.025 + along * 0.15;
        double reach = arena_smooth(0.0, 0.15, along) * exp(-along * 1.1);
        for (int column = 0; column < ARENA_BEAM_WIDE; column++) {
            double across = fabs(((column + 0.5) / ARENA_BEAM_WIDE * 2 - 1) * ARENA_BEAM_SPREAD);
            double core = arena_smooth(width, 0.0, across);
            double halo = arena_smooth(width * 2.4, width * 0.5, across);
            double value = (core * core * 0.7 + halo * 0.18) * reach * strength;
            value = value > 1 ? 1 : value;
            seed = seed * 1664525u + 1013904223u;
            double dither = ((seed >> 8) & 0xffff) / 65535.0 - 0.5;
            guchar *pixel = pixels + row * stride + column * 4;
            double alpha = fmin(1, fmax(0, value + dither / 255.0));
            for (int channel = 0; channel < 3; channel++) {
                double premultiplied = beam[channel] * alpha * 255 + 0.5;
                pixel[channel] = (guchar)(premultiplied > 255 ? 255 : premultiplied);
            }
            pixel[3] = (guchar)(alpha * 255 + 0.5);
        }
    }
    GBytes *bytes = g_bytes_new_take(pixels, stride * ARENA_BEAM_LONG);
    GdkTexture *texture = gdk_memory_texture_new(
        ARENA_BEAM_WIDE, ARENA_BEAM_LONG, GDK_MEMORY_R8G8B8A8_PREMULTIPLIED, bytes, stride);
    g_bytes_unref(bytes);
    return texture;
}

static void arena_beam(
    GtkSnapshot *snapshot, GdkTexture *beam, double x, double y, double angle, double height) {
    if (!beam) return;
    gtk_snapshot_save(snapshot);
    graphene_point_t origin = GRAPHENE_POINT_INIT((float)x, (float)y);
    gtk_snapshot_translate(snapshot, &origin);
    gtk_snapshot_rotate(snapshot, (float)(-angle * 180.0 / G_PI));
    double spread = ARENA_BEAM_SPREAD * height;
    graphene_rect_t bounds = GRAPHENE_RECT_INIT(
        (float)-spread, 0.0f, (float)(spread * 2), (float)(ARENA_BEAM_REACH * height));
    gtk_snapshot_append_texture(snapshot, beam, &bounds);
    gtk_snapshot_restore(snapshot);
}

/// The seats in the stands, each a hashed cell of a grid across the band, for one group of them or
/// for every group (`groups` 0) twinkling at `time`.
static void arena_seats(
    GtkSnapshot *snapshot, cairo_t *cairo, double width, double height, const double *light, double heat,
    double time, int group, int groups) {
    double aspect = width / height;
    double across = 90.0 * aspect / 1.6;
    double seat_alpha = 0.16 + 0.22 * heat;
    double seat[3];
    for (int channel = 0; channel < 3; channel++) seat[channel] = light[channel] * 0.6 + 0.4;
    double cell_w = width / across, cell_h = height / 60.0;
    double radius = 0.13 * fmin(cell_w, cell_h);
    for (int row = (int)floor(0.52 * 60); row <= (int)ceil(0.8 * 60); row++) {
        double v = (row + 0.5) / 60.0;
        double band = arena_smooth(0.52, 0.6, v) * arena_smooth(0.8, 0.7, v);
        if (band <= 0.002) continue;
        for (int column = 0; column < (int)ceil(across); column++) {
            double hash = arena_hash(column, row);
            if (hash < 0.82) continue;
            if (groups > 0 && (int)(hash * 7919) % groups != group) continue;
            double twinkle = groups > 0 ? 1 : 0.5 + 0.5 * sin(time * (1.0 + hash * 3.0) + hash * 40.0);
            double alpha = fmin(1, seat_alpha * band * twinkle);
            if (alpha <= 0.01) continue;
            double x = (column + 0.5) * cell_w, y = (row + 0.5) * cell_h;
            if (cairo) {
                cairo_set_source_rgba(cairo, seat[0], seat[1], seat[2], alpha);
                cairo_arc(cairo, x, y, radius + 0.6, 0, 2 * G_PI);
                cairo_fill(cairo);
            } else {
                tailscode_snap_disc(snapshot, x, y, radius + 0.6, seat[0], seat[1], seat[2], alpha);
            }
        }
    }
}

GdkTexture *tailscode_arena_stands_new(
    double width, double height, const double *light, double heat, int group, int groups, double scale) {
    if (width < 1 || height < 1 || scale <= 0) return NULL;
    double top = floor(ARENA_STANDS_TOP * height), bottom = ceil(ARENA_STANDS_BOTTOM * height);
    int wide = (int)ceil(width * scale), tall = (int)ceil((bottom - top) * scale);
    if (wide <= 0 || tall <= 0) return NULL;
    int stride = cairo_format_stride_for_width(CAIRO_FORMAT_ARGB32, wide);
    guchar *pixels = g_malloc0((gsize)stride * tall);
    cairo_surface_t *surface = cairo_image_surface_create_for_data(pixels, CAIRO_FORMAT_ARGB32, wide, tall, stride);
    cairo_t *cairo = cairo_create(surface);
    cairo_scale(cairo, scale, scale);
    cairo_translate(cairo, 0, -top);
    arena_seats(NULL, cairo, width, height, light, heat, 0, group, groups);
    cairo_destroy(cairo);
    cairo_surface_flush(surface);
    cairo_surface_destroy(surface);
    GBytes *bytes = g_bytes_new_take(pixels, (gsize)stride * tall);
    GdkTexture *texture = gdk_memory_texture_new(wide, tall, GDK_MEMORY_DEFAULT, bytes, stride);
    g_bytes_unref(bytes);
    return texture;
}

void tailscode_arena_backdrop(
    GtkSnapshot *snapshot, double width, double height, const double *top, const double *bottom,
    const double *light, double heat, double time, GdkTexture *beam, GdkTexture *const *stands, int groups) {
    if (width <= 0 || height <= 0) return;
    graphene_rect_t whole = GRAPHENE_RECT_INIT(0, 0, (float)width, (float)height);
    GskColorStop sky[5];
    for (int index = 0; index < 5; index++) {
        double at = index / 4.0, mix = arena_smooth(0, 1, at);
        sky[index].offset = (float)at;
        sky[index].color = (GdkRGBA){
            (float)(top[0] + (bottom[0] - top[0]) * mix), (float)(top[1] + (bottom[1] - top[1]) * mix),
            (float)(top[2] + (bottom[2] - top[2]) * mix), 1.0f};
    }
    graphene_point_t start = GRAPHENE_POINT_INIT(0, 0), end = GRAPHENE_POINT_INIT(0, (float)height);
    gtk_snapshot_append_linear_gradient(snapshot, &whole, &start, &end, sky, 5);

    for (int index = 0; index < 2; index++) {
        double side = index == 0 ? 1 : -1;
        double angle = side * 0.38 + sin(time * 0.27 + index * 2.3) * 0.24;
        arena_beam(snapshot, beam, width * (index == 0 ? 0.16 : 0.84), -0.1 * height, angle, height);
    }

    if (stands && groups > 0) {
        double band_top = floor(ARENA_STANDS_TOP * height), band_bottom = ceil(ARENA_STANDS_BOTTOM * height);
        graphene_rect_t band = GRAPHENE_RECT_INIT(0, (float)band_top, (float)width, (float)(band_bottom - band_top));
        for (int group = 0; group < groups; group++) {
            if (!stands[group]) continue;
            double pulse = 0.5 + 0.5 * sin(time * (0.9 + 0.53 * group) + group * 2.1);
            if (pulse <= 0.01) continue;
            gtk_snapshot_push_opacity(snapshot, pulse);
            gtk_snapshot_append_texture(snapshot, stands[group], &band);
            gtk_snapshot_pop(snapshot);
        }
    } else {
        arena_seats(snapshot, NULL, width, height, light, heat, time, 0, 0);
    }

    double floor_alpha = 0.05 + 0.06 * heat;
    static const float floor_at[7] = {0.0f, 0.25f, 0.375f, 0.5f, 0.625f, 0.75f, 1.0f};
    static const float floor_shape[7] = {0.0f, 0.0033f, 0.24f, 1.0f, 0.24f, 0.0033f, 0.0f};
    GskColorStop floor_stops[7];
    for (int index = 0; index < 7; index++) {
        floor_stops[index].offset = floor_at[index];
        floor_stops[index].color =
            (GdkRGBA){(float)light[0], (float)light[1], (float)light[2], (float)(floor_alpha * floor_shape[index])};
    }
    double reach = 0.3 * height;
    graphene_rect_t floor_band = GRAPHENE_RECT_INIT(
        0, (float)(0.86 * height - reach), (float)width, (float)(reach * 2));
    graphene_point_t floor_start = GRAPHENE_POINT_INIT(0, floor_band.origin.y);
    graphene_point_t floor_end = GRAPHENE_POINT_INIT(0, floor_band.origin.y + floor_band.size.height);
    gtk_snapshot_append_linear_gradient(snapshot, &floor_band, &floor_start, &floor_end, floor_stops, 7);

    static const float shade_at[5] = {0.0f, 0.25f, 0.5f, 0.75f, 1.0f};
    GskColorStop shade[5];
    for (int index = 0; index < 5; index++) {
        double t = shade_at[index];
        shade[index].offset = shade_at[index];
        shade[index].color = (GdkRGBA){0, 0, 0, (float)(t * t * 0.6)};
    }
    graphene_point_t middle = GRAPHENE_POINT_INIT((float)(width / 2), (float)(height / 2));
    gtk_snapshot_append_radial_gradient(
        snapshot, &whole, &middle, (float)(width / 1.1), (float)(height / 1.35), 0.0f, 1.0f, shade, 5);
}

GdkTexture *tailscode_arena_backdrop_bake(
    GtkWidget *widget, double width, double height, const double *top, const double *bottom,
    const double *light, double heat, GdkTexture *beam) {
    if (width < 1 || height < 1) return NULL;
    GtkNative *native = widget ? gtk_widget_get_native(widget) : NULL;
    GskRenderer *renderer = native ? gtk_native_get_renderer(native) : NULL;
    if (!renderer) return NULL;
    GtkSnapshot *snapshot = gtk_snapshot_new();
    tailscode_arena_backdrop(snapshot, width, height, top, bottom, light, heat, 1.7, beam, NULL, 0);
    GskRenderNode *node = gtk_snapshot_free_to_node(snapshot);
    if (!node) return NULL;
    graphene_rect_t viewport = GRAPHENE_RECT_INIT(0, 0, (float)width, (float)height);
    GdkTexture *texture = gsk_renderer_render_texture(renderer, node, &viewport);
    gsk_render_node_unref(node);
    return texture;
}

void tailscode_arena_backdrop_still(GtkSnapshot *snapshot, GdkTexture *texture, double width, double height) {
    if (!texture) return;
    graphene_rect_t bounds = GRAPHENE_RECT_INIT(0, 0, (float)width, (float)height);
    gtk_snapshot_append_texture(snapshot, texture, &bounds);
}

PangoLayout *tailscode_arena_words_new(GtkWidget *widget, const char *text, double size, gboolean heavy) {
    PangoLayout *layout = gtk_widget_create_pango_layout(widget, text);
    PangoFontDescription *font = pango_font_description_new();
    pango_font_description_set_family(font, "Sans");
    pango_font_description_set_weight(font, heavy ? PANGO_WEIGHT_HEAVY : PANGO_WEIGHT_BOLD);
    pango_font_description_set_absolute_size(font, size * PANGO_SCALE);
    pango_layout_set_font_description(layout, font);
    pango_font_description_free(font);
    return layout;
}

void tailscode_arena_words(
    GtkSnapshot *snapshot, PangoLayout *layout, double x, double y, double tilt, double size,
    double stretch, const double *rgba) {
    if (!layout || rgba[3] <= 0.004 || stretch <= 0) return;
    PangoRectangle logical;
    pango_layout_get_pixel_extents(layout, NULL, &logical);
    gtk_snapshot_save(snapshot);
    graphene_point_t at = GRAPHENE_POINT_INIT((float)x, (float)y);
    gtk_snapshot_translate(snapshot, &at);
    if (fabs(tilt) > 0.0005) gtk_snapshot_rotate(snapshot, (float)(tilt * 180.0 / G_PI));
    if (fabs(stretch - 1) > 0.001) gtk_snapshot_scale(snapshot, (float)stretch, (float)stretch);
    double lift = fmax(1.5, size * 0.06) / stretch;
    graphene_point_t shadow = GRAPHENE_POINT_INIT(
        (float)(-logical.width / 2.0 - logical.x), (float)(-logical.height / 2.0 - logical.y + lift));
    gtk_snapshot_translate(snapshot, &shadow);
    GdkRGBA dark = {0, 0, 0, (float)(rgba[3] * 0.6)};
    gtk_snapshot_append_layout(snapshot, layout, &dark);
    graphene_point_t up = GRAPHENE_POINT_INIT(0, (float)-lift);
    gtk_snapshot_translate(snapshot, &up);
    GdkRGBA ink = {(float)rgba[0], (float)rgba[1], (float)rgba[2], (float)rgba[3]};
    gtk_snapshot_append_layout(snapshot, layout, &ink);
    gtk_snapshot_restore(snapshot);
}
