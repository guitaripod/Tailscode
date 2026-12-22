#include "glass.h"

#include <epoxy/egl.h>
#include <epoxy/gl.h>
#include <fcntl.h>
#include <math.h>
#include <string.h>
#include <unistd.h>
#if defined(TAILSCODE_HAS_GBM) && GTK_CHECK_VERSION(4, 14, 0)
#define SHARES 1
#include <gbm.h>
#ifdef GDK_WINDOWING_WAYLAND
#include <gdk/wayland/gdkwayland.h>
#endif
#ifdef GDK_WINDOWING_X11
#include <gdk/x11/gdkx.h>
#endif
#endif

#define FRAMES 4
#define MODIFIERS 64
#define FORMAT 0x34324241u
#define SOLID 0x34324258u
#define LINEAR 0ULL
#define UNKNOWN ((1ULL << 56) - 1)
#ifndef EGL_DRM_RENDER_NODE_FILE_EXT
#define EGL_DRM_RENDER_NODE_FILE_EXT 0x3377
#endif

/// The lock the two threads and the textures handed to GTK share. A texture can outlive the glass
/// it came from, since GTK lets go of it only after the frame that follows it, so this is counted.
typedef struct {
    gint refs;
    GMutex lock;
    GCond cond;
} Sync;

/// One frame's worth of pixels. As a dmabuf it is drawn into and shown as it is; without one it is
/// a texture that is read back into bytes. It is busy from when it is taken to be drawn into until
/// GTK has let go of the picture made of it.
typedef struct {
    gint refs;
    gint busy;
    int solid;
    Sync *sync;
    int width;
    int height;
    int fd;
    int stride;
    int offset;
    guint64 modifier;
    GLuint texture;
    GLuint framebuffer;
    EGLImage image;
    struct gbm_bo *bo;
    guint8 *pixels;
} Frame;

struct TailscodeGlass {
    GtkWidget *root;
    GtkWidget *probe;
    GtkWidget *picture;
    GtkWidget *offload;
    EGLDisplay egl;
    int copies;
    Sync *sync;
    Frame *frames[FRAMES];
    Frame *ready;
    int width;
    int height;
    struct gbm_device *gbm;
    int device;
    guint64 modifiers[MODIFIERS];
    int modifier_count;
    char node[128];
};

static Sync *sync_new(void) {
    Sync *sync = g_new0(Sync, 1);
    sync->refs = 1;
    g_mutex_init(&sync->lock);
    g_cond_init(&sync->cond);
    return sync;
}

static void sync_unref(Sync *sync) {
    if (!g_atomic_int_dec_and_test(&sync->refs)) return;
    g_mutex_clear(&sync->lock);
    g_cond_clear(&sync->cond);
    g_free(sync);
}

static void frame_unref(Frame *frame) {
    if (!g_atomic_int_dec_and_test(&frame->refs)) return;
    if (frame->fd >= 0) close(frame->fd);
    g_free(frame->pixels);
    sync_unref(frame->sync);
    g_free(frame);
}

static void frame_release(Frame *frame) {
    g_mutex_lock(&frame->sync->lock);
    g_atomic_int_set(&frame->busy, 0);
    g_cond_broadcast(&frame->sync->cond);
    g_mutex_unlock(&frame->sync->lock);
}

/// GTK is done with a picture: its frame may be drawn into again.
static void frame_done(gpointer raw) {
    Frame *frame = raw;
    frame_release(frame);
    frame_unref(frame);
}

#ifdef SHARES
static gboolean has_extension(const char *list, const char *name) {
    if (!list) return FALSE;
    size_t length = strlen(name);
    for (const char *at = strstr(list, name); at; at = strstr(at + length, name)) {
        if ((at == list || at[-1] == ' ') && (at[length] == ' ' || at[length] == 0)) return TRUE;
    }
    return FALSE;
}

static EGLDisplay display_of(GdkDisplay *display) {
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

/// The layouts GTK can read a frame in, linear always among them. NVIDIA's compressed ones are left
/// out: GTK's Vulkan renderer cannot sample them and would copy every frame back.
static void learn_modifiers(TailscodeGlass *glass, GdkDisplay *display) {
    glass->modifiers[glass->modifier_count++] = LINEAR;
    GdkDmabufFormats *formats = gdk_display_get_dmabuf_formats(display);
    gsize count = formats ? gdk_dmabuf_formats_get_n_formats(formats) : 0;
    for (gsize index = 0; index < count && glass->modifier_count < MODIFIERS; index++) {
        guint32 format = 0;
        guint64 modifier = 0;
        gdk_dmabuf_formats_get_format(formats, index, &format, &modifier);
        if (format != FORMAT || modifier == LINEAR || modifier == UNKNOWN) continue;
        if ((modifier >> 56) == 0x03 && ((modifier >> 23) & 0x7) != 0) continue;
        glass->modifiers[glass->modifier_count++] = modifier;
    }
}

/// Whether frames can be drawn where the compositor reads them: GTK's display has to speak EGL, take
/// dmabufs, and name the GPU it draws with.
static gboolean shares(TailscodeGlass *glass) {
    GdkDisplay *display = gdk_display_get_default();
    if (!display || !gdk_display_prepare_gl(display, NULL)) return FALSE;
    EGLDisplay egl = display_of(display);
    if (egl == EGL_NO_DISPLAY) return FALSE;
    const char *extensions = eglQueryString(egl, EGL_EXTENSIONS);
    if (!has_extension(extensions, "EGL_EXT_image_dma_buf_import_modifiers") ||
        !has_extension(extensions, "EGL_KHR_surfaceless_context") ||
        !has_extension(eglQueryString(EGL_NO_DISPLAY, EGL_EXTENSIONS), "EGL_EXT_device_query")) {
        return FALSE;
    }
    EGLAttrib device = 0;
    if (!eglQueryDisplayAttribEXT(egl, EGL_DEVICE_EXT, &device) || !device) return FALSE;
    const char *node = eglQueryDeviceStringEXT((EGLDeviceEXT)device, EGL_DRM_RENDER_NODE_FILE_EXT);
    if (!node || !*node) return FALSE;
    g_strlcpy(glass->node, node, sizeof glass->node);
    learn_modifiers(glass, display);
    glass->egl = egl;
    return TRUE;
}

/// Opens the GPU the frames are drawn with, and leaves out the layouts that keep a frame in several
/// pieces, as AMD's and Intel's compressed ones do: a frame is handed over as one.
static gboolean open_device(TailscodeGlass *glass) {
    if (glass->gbm) return TRUE;
    glass->device = open(glass->node, O_RDWR | O_CLOEXEC);
    glass->gbm = glass->device >= 0 ? gbm_create_device(glass->device) : NULL;
    if (!glass->gbm) return FALSE;
    int kept = 0;
    for (int index = 0; index < glass->modifier_count; index++) {
        if (gbm_device_get_format_modifier_plane_count(glass->gbm, FORMAT, glass->modifiers[index]) > 1) continue;
        glass->modifiers[kept++] = glass->modifiers[index];
    }
    glass->modifier_count = kept;
    return TRUE;
}

static gboolean frame_share(TailscodeGlass *glass, Frame *frame) {
    if (!open_device(glass)) return FALSE;
    frame->bo = gbm_bo_create_with_modifiers2(
        glass->gbm, (uint32_t)frame->width, (uint32_t)frame->height, FORMAT, glass->modifiers,
        (unsigned)glass->modifier_count, GBM_BO_USE_RENDERING);
    if (!frame->bo) {
        frame->bo = gbm_bo_create(
            glass->gbm, (uint32_t)frame->width, (uint32_t)frame->height, FORMAT, GBM_BO_USE_RENDERING | GBM_BO_USE_LINEAR);
    }
    if (!frame->bo || gbm_bo_get_plane_count(frame->bo) != 1) return FALSE;
    frame->fd = gbm_bo_get_fd_for_plane(frame->bo, 0);
    if (frame->fd < 0) return FALSE;
    frame->stride = (int)gbm_bo_get_stride_for_plane(frame->bo, 0);
    frame->offset = (int)gbm_bo_get_offset(frame->bo, 0);
    frame->modifier = gbm_bo_get_modifier(frame->bo);
    const EGLAttrib attributes[] = {
        EGL_WIDTH, frame->width, EGL_HEIGHT, frame->height, EGL_LINUX_DRM_FOURCC_EXT, FORMAT,
        EGL_DMA_BUF_PLANE0_FD_EXT, frame->fd, EGL_DMA_BUF_PLANE0_OFFSET_EXT, frame->offset,
        EGL_DMA_BUF_PLANE0_PITCH_EXT, frame->stride,
        EGL_DMA_BUF_PLANE0_MODIFIER_LO_EXT, (EGLAttrib)(frame->modifier & 0xffffffffu),
        EGL_DMA_BUF_PLANE0_MODIFIER_HI_EXT, (EGLAttrib)(frame->modifier >> 32), EGL_NONE};
    frame->image = eglCreateImage(glass->egl, EGL_NO_CONTEXT, EGL_LINUX_DMA_BUF_EXT, NULL, attributes);
    if (frame->image == EGL_NO_IMAGE) return FALSE;
    glEGLImageTargetTexture2DOES(GL_TEXTURE_2D, frame->image);
    return TRUE;
}
#endif

/// Lets go of what the GPU holds for a frame, on the thread that draws.
static void frame_drop(TailscodeGlass *glass, Frame *frame) {
    if (frame->framebuffer) glDeleteFramebuffers(1, &frame->framebuffer);
    if (frame->texture) glDeleteTextures(1, &frame->texture);
    if (frame->image != EGL_NO_IMAGE) eglDestroyImage(glass->egl, frame->image);
#ifdef SHARES
    if (frame->bo) gbm_bo_destroy(frame->bo);
#endif
    frame_unref(frame);
}

static Frame *frame_new(TailscodeGlass *glass, int width, int height) {
    Frame *frame = g_new0(Frame, 1);
    frame->refs = 1;
    frame->fd = -1;
    frame->image = EGL_NO_IMAGE;
    frame->width = width;
    frame->height = height;
    frame->sync = glass->sync;
    g_atomic_int_inc(&glass->sync->refs);
    glGenTextures(1, &frame->texture);
    glBindTexture(GL_TEXTURE_2D, frame->texture);
    gboolean made = TRUE;
    if (glass->copies) {
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, width, height, 0, GL_RGBA, GL_UNSIGNED_BYTE, NULL);
        frame->stride = width * 4;
    } else {
#ifdef SHARES
        made = frame_share(glass, frame);
#else
        made = FALSE;
#endif
    }
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glGenFramebuffers(1, &frame->framebuffer);
    glBindFramebuffer(GL_FRAMEBUFFER, frame->framebuffer);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, frame->texture, 0);
    made = made && glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE;
    glBindTexture(GL_TEXTURE_2D, 0);
    glBindFramebuffer(GL_FRAMEBUFFER, 0);
    if (made) return frame;
    frame_drop(glass, frame);
    return NULL;
}

TailscodeGlass *tailscode_glass_new(int copies) {
    TailscodeGlass *glass = g_new0(TailscodeGlass, 1);
    glass->sync = sync_new();
    glass->device = -1;
    glass->egl = EGL_NO_DISPLAY;
    glass->copies = 1;
#ifdef SHARES
    glass->copies = copies || !shares(glass);
#else
    (void)copies;
#endif
    glass->root = g_object_ref_sink(gtk_overlay_new());
    glass->probe = gtk_drawing_area_new();
    gtk_widget_set_hexpand(glass->probe, TRUE);
    gtk_widget_set_vexpand(glass->probe, TRUE);
    gtk_overlay_set_child(GTK_OVERLAY(glass->root), glass->probe);
    glass->picture = gtk_picture_new();
    gtk_picture_set_content_fit(GTK_PICTURE(glass->picture), GTK_CONTENT_FIT_FILL);
    gtk_picture_set_can_shrink(GTK_PICTURE(glass->picture), TRUE);
    GtkWidget *shown = glass->picture;
#ifdef SHARES
    shown = glass->offload = gtk_graphics_offload_new(glass->picture);
    gtk_graphics_offload_set_enabled(GTK_GRAPHICS_OFFLOAD(glass->offload), GTK_GRAPHICS_OFFLOAD_DISABLED);
#endif
    gtk_widget_set_can_target(shown, FALSE);
    gtk_overlay_add_overlay(GTK_OVERLAY(glass->root), shown);
    return glass;
}

GtkWidget *tailscode_glass_widget(TailscodeGlass *glass) { return glass->root; }
GtkWidget *tailscode_glass_probe(TailscodeGlass *glass) { return glass->probe; }
void *tailscode_glass_display(TailscodeGlass *glass) { return glass->copies ? NULL : glass->egl; }

void tailscode_glass_fills(TailscodeGlass *glass, int fills) {
#ifdef SHARES
    GtkGraphicsOffload *offload = GTK_GRAPHICS_OFFLOAD(glass->offload);
#if GTK_CHECK_VERSION(4, 16, 0)
    gtk_graphics_offload_set_black_background(offload, fills != 0);
#endif
    gtk_graphics_offload_set_enabled(
        offload, fills && !glass->copies ? GTK_GRAPHICS_OFFLOAD_ENABLED : GTK_GRAPHICS_OFFLOAD_DISABLED);
#else
    (void)glass;
    (void)fills;
#endif
}

double tailscode_glass_scale(TailscodeGlass *glass) {
    GtkNative *native = gtk_widget_get_native(glass->probe);
    GdkSurface *surface = native ? gtk_native_get_surface(native) : NULL;
    return surface ? gdk_surface_get_scale(surface) : gtk_widget_get_scale_factor(glass->probe);
}

int tailscode_glass_fit(TailscodeGlass *glass, int width, int height) {
    if (glass->width == width && glass->height == height && glass->frames[0]) return 1;
    tailscode_glass_empty(glass);
    for (int index = 0; index < FRAMES; index++) {
        glass->frames[index] = frame_new(glass, width, height);
        if (!glass->frames[index]) {
            tailscode_glass_empty(glass);
            return 0;
        }
    }
    glass->width = width;
    glass->height = height;
    return 1;
}

void tailscode_glass_empty(TailscodeGlass *glass) {
    for (int index = 0; index < FRAMES; index++) {
        if (glass->frames[index]) frame_drop(glass, glass->frames[index]);
        glass->frames[index] = NULL;
    }
    glass->width = glass->height = 0;
}

int tailscode_glass_take(TailscodeGlass *glass, int milliseconds, unsigned *framebuffer) {
    gint64 until = g_get_monotonic_time() + (gint64)milliseconds * 1000;
    int found = -1;
    g_mutex_lock(&glass->sync->lock);
    while (found < 0) {
        for (int index = 0; index < FRAMES && found < 0; index++) {
            if (glass->frames[index] && !g_atomic_int_get(&glass->frames[index]->busy)) found = index;
        }
        if (found < 0 && !g_cond_wait_until(&glass->sync->cond, &glass->sync->lock, until)) break;
    }
    if (found >= 0) g_atomic_int_set(&glass->frames[found]->busy, 1);
    g_mutex_unlock(&glass->sync->lock);
    if (found >= 0) *framebuffer = glass->frames[found]->framebuffer;
    return found;
}

void tailscode_glass_hand(TailscodeGlass *glass, int index, int solid) {
    Frame *frame = glass->frames[index];
    frame->solid = solid;
    if (glass->copies) {
        size_t bytes = (size_t)frame->stride * (size_t)frame->height;
        if (!frame->pixels) frame->pixels = g_malloc(bytes);
        glBindFramebuffer(GL_FRAMEBUFFER, frame->framebuffer);
        glReadPixels(0, 0, frame->width, frame->height, GL_RGBA, GL_UNSIGNED_BYTE, frame->pixels);
    }
    g_atomic_int_inc(&frame->refs);
    g_mutex_lock(&glass->sync->lock);
    Frame *overtaken = glass->ready;
    glass->ready = frame;
    g_mutex_unlock(&glass->sync->lock);
    if (overtaken) frame_done(overtaken);
}

void tailscode_glass_return(TailscodeGlass *glass, int index) { frame_release(glass->frames[index]); }

static GdkTexture *texture_of(TailscodeGlass *glass, Frame *frame) {
    if (glass->copies) {
        GBytes *bytes = g_bytes_new_with_free_func(
            frame->pixels, (gsize)frame->stride * (gsize)frame->height, frame_done, frame);
        GdkTexture *texture = gdk_memory_texture_new(
            frame->width, frame->height, GDK_MEMORY_R8G8B8A8_PREMULTIPLIED, bytes, (gsize)frame->stride);
        g_bytes_unref(bytes);
        return texture;
    }
#ifdef SHARES
    GdkDmabufTextureBuilder *builder = gdk_dmabuf_texture_builder_new();
    gdk_dmabuf_texture_builder_set_display(builder, gtk_widget_get_display(glass->picture));
    gdk_dmabuf_texture_builder_set_width(builder, (unsigned)frame->width);
    gdk_dmabuf_texture_builder_set_height(builder, (unsigned)frame->height);
    gdk_dmabuf_texture_builder_set_fourcc(builder, frame->solid ? SOLID : FORMAT);
    gdk_dmabuf_texture_builder_set_modifier(builder, frame->modifier);
    gdk_dmabuf_texture_builder_set_premultiplied(builder, TRUE);
    gdk_dmabuf_texture_builder_set_n_planes(builder, 1);
    gdk_dmabuf_texture_builder_set_fd(builder, 0, frame->fd);
    gdk_dmabuf_texture_builder_set_stride(builder, 0, (unsigned)frame->stride);
    gdk_dmabuf_texture_builder_set_offset(builder, 0, (unsigned)frame->offset);
    GdkTexture *texture = gdk_dmabuf_texture_builder_build(builder, frame_done, frame, NULL);
    g_object_unref(builder);
    if (texture) return texture;
#endif
    frame_done(frame);
    return NULL;
}

int tailscode_glass_show(TailscodeGlass *glass) {
    g_mutex_lock(&glass->sync->lock);
    Frame *frame = glass->ready;
    glass->ready = NULL;
    g_mutex_unlock(&glass->sync->lock);
    if (!frame) return 0;
    GdkTexture *texture = texture_of(glass, frame);
    if (!texture) return -1;
    gtk_picture_set_paintable(GTK_PICTURE(glass->picture), GDK_PAINTABLE(texture));
    g_object_unref(texture);
    return 1;
}

void tailscode_glass_free(TailscodeGlass *glass) {
    if (glass->ready) frame_done(glass->ready);
#ifdef SHARES
    if (glass->gbm) gbm_device_destroy(glass->gbm);
#endif
    if (glass->device >= 0) close(glass->device);
    g_object_unref(glass->root);
    sync_unref(glass->sync);
    g_free(glass);
}

char *tailscode_glass_family(void) {
    GtkSettings *settings = gtk_settings_get_default();
    char *font = NULL;
    if (settings) g_object_get(settings, "gtk-font-name", &font, NULL);
    PangoFontDescription *read = pango_font_description_from_string(font ? font : "Sans");
    const char *family = pango_font_description_get_family(read);
    char *kept = g_strdup(family && *family ? family : "Sans");
    pango_font_description_free(read);
    g_free(font);
    return kept;
}
