#include "colosseum.h"

#include <epoxy/egl.h>
#include <epoxy/gl.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define PROGRAMS 48
#define TEXTURES 96
#define BUFFERS 16
#define QUAD_FLOATS 20
#define QUAD_BYTES (QUAD_FLOATS * sizeof(float))
#define RING 3
#define SAMPLES 4
#define KILNS 3
#define MOLDS 4
#define CORNER_BYTES 24
#define BONE_ROWS 768

typedef struct {
    GLuint name;
    GLuint framebuffer;
    int width;
    int height;
    int format;
    int shrinks;
} Texture;

typedef struct {
    GLuint name;
    size_t bytes;
} Buffer;

typedef struct {
    GLuint program;
    GLuint shaders[2];
    GLint textures[3];
    GLint numbers[4];
} Program;

/// What is drawn at four samples a pixel before it is resolved into the texture of its size.
typedef struct {
    GLuint framebuffer;
    GLuint color;
    GLuint depth;
    int width;
    int height;
    int format;
    int slot;
    unsigned used;
} Kiln;

typedef struct {
    GLuint array;
    GLuint corners;
    GLuint triangles;
    int count;
} Mold;

struct TailscodeColosseum {
    EGLDisplay display;
    EGLContext context;
    int software;
    Program programs[PROGRAMS];
    Texture textures[TEXTURES];
    Buffer buffers[BUFFERS];
    Buffer quads[RING];
    Buffer points[RING];
    Buffer uniforms[RING];
    GLuint quad_array;
    GLuint point_array;
    Program fill;
    GLint fill_size;
    GLint fill_color;
    Kiln kilns[KILNS];
    unsigned fired;
    Mold molds[MOLDS];
    Buffer bones[RING];
    float slant;
    int turn;
    GLuint timers[RING];
    int timed[RING];
    int64_t gpu_time;
    int gpu_frames;
};

static int has_extension(const char *list, const char *name) {
    if (!list) return 0;
    size_t length = strlen(name);
    for (const char *at = strstr(list, name); at; at = strstr(at + length, name)) {
        if ((at == list || at[-1] == ' ') && (at[length] == ' ' || at[length] == 0)) return 1;
    }
    return 0;
}

/// A display with no window system under it: the first GPU EGL names, else Mesa's own surfaceless
/// one, which draws on the processor where there is no GPU. EGL hands the same display to all who ask
/// in a process and closes it for all of them at once, so nobody here ever closes it.
static EGLDisplay own_display(void) {
    const char *client = eglQueryString(EGL_NO_DISPLAY, EGL_EXTENSIONS);
    if (has_extension(client, "EGL_EXT_platform_device") && has_extension(client, "EGL_EXT_device_enumeration")) {
        EGLDeviceEXT devices[8];
        EGLint count = 0;
        if (eglQueryDevicesEXT(8, devices, &count)) {
            for (EGLint index = 0; index < count; index++) {
                EGLDisplay display = eglGetPlatformDisplayEXT(EGL_PLATFORM_DEVICE_EXT, devices[index], NULL);
                if (display != EGL_NO_DISPLAY && eglInitialize(display, NULL, NULL)) return display;
            }
        }
    }
    if (has_extension(client, "EGL_MESA_platform_surfaceless")) {
        EGLDisplay display = eglGetPlatformDisplayEXT(EGL_PLATFORM_SURFACELESS_MESA, EGL_DEFAULT_DISPLAY, NULL);
        if (display != EGL_NO_DISPLAY && eglInitialize(display, NULL, NULL)) return display;
    }
    return EGL_NO_DISPLAY;
}

static EGLContext make_context(EGLDisplay display) {
    eglBindAPI(EGL_OPENGL_API);
    const EGLint attributes[] = {
        EGL_CONTEXT_MAJOR_VERSION, 3, EGL_CONTEXT_MINOR_VERSION, 3,
        EGL_CONTEXT_OPENGL_PROFILE_MASK, EGL_CONTEXT_OPENGL_CORE_PROFILE_BIT, EGL_NONE};
    const char *extensions = eglQueryString(display, EGL_EXTENSIONS);
    EGLConfig config = EGL_NO_CONFIG_KHR;
    if (!has_extension(extensions, "EGL_KHR_no_config_context")) {
        const EGLint wanted[] = {EGL_RENDERABLE_TYPE, EGL_OPENGL_BIT, EGL_NONE};
        EGLint count = 0;
        if (!eglChooseConfig(display, wanted, &config, 1, &count) || count < 1) return EGL_NO_CONTEXT;
    }
    if (!has_extension(extensions, "EGL_KHR_surfaceless_context")) return EGL_NO_CONTEXT;
    return eglCreateContext(display, config, EGL_NO_CONTEXT, attributes);
}

static GLuint begin_shader(GLenum kind, const char *source) {
    GLuint shader = glCreateShader(kind);
    glShaderSource(shader, 1, &source, NULL);
    glCompileShader(shader);
    return shader;
}

/// Hands a program to the driver without waiting for it, so one that builds several at a time may.
static Program begin_program(const char *vertex, const char *fragment) {
    Program made = {
        glCreateProgram(), {begin_shader(GL_VERTEX_SHADER, vertex), begin_shader(GL_FRAGMENT_SHADER, fragment)}, {-1, -1, -1}, {-1, -1, -1, -1}};
    for (int index = 0; index < 2; index++) glAttachShader(made.program, made.shaders[index]);
    glLinkProgram(made.program);
    return made;
}

static void drop_program(Program *made) {
    for (int index = 0; index < 2; index++) {
        if (made->shaders[index]) glDeleteShader(made->shaders[index]);
    }
    if (made->program) glDeleteProgram(made->program);
    memset(made, 0, sizeof *made);
}

/// Waits for a program that was begun and lets go of what it was made from; the driver's own words in
/// `log` when it would not have it.
static int finish_program(Program *made, char *log, int size) {
    GLint done = 0;
    glGetProgramiv(made->program, GL_LINK_STATUS, &done);
    if (!done) {
        if (log && size > 0) {
            glGetProgramInfoLog(made->program, size, NULL, log);
            for (int index = 0; index < 2; index++) {
                glGetShaderiv(made->shaders[index], GL_COMPILE_STATUS, &done);
                if (!done) glGetShaderInfoLog(made->shaders[index], size, NULL, log);
            }
        }
        drop_program(made);
        return 0;
    }
    for (int index = 0; index < 2; index++) {
        glDetachShader(made->program, made->shaders[index]);
        glDeleteShader(made->shaders[index]);
        made->shaders[index] = 0;
    }
    return 1;
}

static const char fill_vertex[] =
    "#version 330 core\n"
    "layout(location = 0) in vec2 at;\n"
    "uniform vec2 size;\n"
    "void main() { gl_Position = vec4(at / size * 2.0 - 1.0, 0.0, 1.0); }\n";
static const char fill_fragment[] =
    "#version 330 core\n"
    "uniform vec4 color;\n"
    "out vec4 ink;\n"
    "void main() { ink = vec4(color.rgb * color.a, color.a); }\n";

TailscodeColosseum *tailscode_colosseum_open(void *display, const char **error) {
    TailscodeColosseum *stage = calloc(1, sizeof *stage);
    stage->display = display ? (EGLDisplay)display : own_display();
    if (stage->display == EGL_NO_DISPLAY) {
        if (error) *error = "no EGL display";
        free(stage);
        return NULL;
    }
    stage->context = make_context(stage->display);
    if (stage->context == EGL_NO_CONTEXT ||
        !eglMakeCurrent(stage->display, EGL_NO_SURFACE, EGL_NO_SURFACE, stage->context)) {
        if (error) *error = "no OpenGL 3.3 context";
        if (stage->context != EGL_NO_CONTEXT) eglDestroyContext(stage->display, stage->context);
        free(stage);
        return NULL;
    }
    const char *renderer = (const char *)glGetString(GL_RENDERER);
    stage->software = renderer && (strstr(renderer, "llvmpipe") || strstr(renderer, "softpipe"));
    if (epoxy_has_gl_extension("GL_KHR_parallel_shader_compile")) glMaxShaderCompilerThreadsKHR(0xffffffffu);
    stage->fill = begin_program(fill_vertex, fill_fragment);
    glGenVertexArrays(1, &stage->quad_array);
    glGenVertexArrays(1, &stage->point_array);
    glGenQueries(RING, stage->timers);
    glDisable(GL_DEPTH_TEST);
    glDisable(GL_CULL_FACE);
    glDisable(GL_DITHER);
    glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
    glPixelStorei(GL_PACK_ALIGNMENT, 1);
    glFrontFace(GL_CW);
    glCullFace(GL_BACK);
    glDepthFunc(GL_LESS);
    if (epoxy_has_gl_extension("GL_EXT_texture_filter_anisotropic")) {
        glGetFloatv(GL_MAX_TEXTURE_MAX_ANISOTROPY_EXT, &stage->slant);
        if (stage->slant > 4) stage->slant = 4;
    }
    return stage;
}

static void drop_kiln(Kiln *kiln) {
    if (kiln->framebuffer) glDeleteFramebuffers(1, &kiln->framebuffer);
    if (kiln->color) glDeleteRenderbuffers(1, &kiln->color);
    if (kiln->depth) glDeleteRenderbuffers(1, &kiln->depth);
    memset(kiln, 0, sizeof *kiln);
}

static void drop_mold(Mold *mold) {
    if (mold->array) glDeleteVertexArrays(1, &mold->array);
    if (mold->corners) glDeleteBuffers(1, &mold->corners);
    if (mold->triangles) glDeleteBuffers(1, &mold->triangles);
    memset(mold, 0, sizeof *mold);
}

void tailscode_colosseum_drop(TailscodeColosseum *stage, int slot) {
    if (slot <= 0 || slot >= TEXTURES) return;
    Texture *texture = &stage->textures[slot];
    if (texture->framebuffer) glDeleteFramebuffers(1, &texture->framebuffer);
    if (texture->name) glDeleteTextures(1, &texture->name);
    memset(texture, 0, sizeof *texture);
    for (int index = 0; index < KILNS; index++) {
        if (stage->kilns[index].framebuffer && stage->kilns[index].slot == slot) drop_kiln(&stage->kilns[index]);
    }
}

void tailscode_colosseum_close(TailscodeColosseum *stage) {
    if (!stage) return;
    for (int slot = 1; slot < TEXTURES; slot++) tailscode_colosseum_drop(stage, slot);
    for (int index = 0; index < PROGRAMS; index++) drop_program(&stage->programs[index]);
    for (int index = 0; index < BUFFERS; index++) {
        if (stage->buffers[index].name) glDeleteBuffers(1, &stage->buffers[index].name);
    }
    for (int index = 0; index < RING; index++) {
        if (stage->quads[index].name) glDeleteBuffers(1, &stage->quads[index].name);
        if (stage->points[index].name) glDeleteBuffers(1, &stage->points[index].name);
        if (stage->uniforms[index].name) glDeleteBuffers(1, &stage->uniforms[index].name);
        if (stage->bones[index].name) glDeleteBuffers(1, &stage->bones[index].name);
    }
    for (int index = 0; index < KILNS; index++) drop_kiln(&stage->kilns[index]);
    for (int index = 0; index < MOLDS; index++) drop_mold(&stage->molds[index]);
    glDeleteQueries(RING, stage->timers);
    glDeleteVertexArrays(1, &stage->quad_array);
    glDeleteVertexArrays(1, &stage->point_array);
    drop_program(&stage->fill);
    eglMakeCurrent(stage->display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
    eglDestroyContext(stage->display, stage->context);
    eglReleaseThread();
    free(stage);
}

const char *tailscode_colosseum_renderer(TailscodeColosseum *stage) {
    (void)stage;
    const char *renderer = (const char *)glGetString(GL_RENDERER);
    return renderer ? renderer : "";
}

int tailscode_colosseum_is_software(TailscodeColosseum *stage) { return stage->software; }

void tailscode_colosseum_program(TailscodeColosseum *stage, int index, const char *vertex, const char *fragment) {
    if (index < 0 || index >= PROGRAMS) return;
    drop_program(&stage->programs[index]);
    stage->programs[index] = begin_program(vertex, fragment);
}

int tailscode_colosseum_ready(TailscodeColosseum *stage, int index, char *log, int size) {
    if (index < 0 || index >= PROGRAMS || !finish_program(&stage->programs[index], log, size)) return 0;
    GLuint program = stage->programs[index].program;
    GLuint block = glGetUniformBlockIndex(program, "Uniforms");
    if (block != GL_INVALID_INDEX) glUniformBlockBinding(program, block, 0);
    block = glGetUniformBlockIndex(program, "Bones");
    if (block != GL_INVALID_INDEX) glUniformBlockBinding(program, block, 1);
    const char *numbers[4] = {"d.color", "d.m", "d.a", "d.b"};
    for (int at = 0; at < 4; at++) stage->programs[index].numbers[at] = glGetUniformLocation(program, numbers[at]);
    const char *names[3] = {"tex0", "tex1", "tex2"};
    glUseProgram(program);
    for (int unit = 0; unit < 3; unit++) {
        GLint place = glGetUniformLocation(program, names[unit]);
        stage->programs[index].textures[unit] = place;
        if (place >= 0) glUniform1i(place, unit);
    }
    return 1;
}

static int allocate(TailscodeColosseum *stage, int slot, int width, int height, int format, int shrinks) {
    if (slot <= 0 || slot >= TEXTURES || width <= 0 || height <= 0) return 0;
    Texture *texture = &stage->textures[slot];
    if (texture->name && texture->width == width && texture->height == height && texture->format == format && texture->shrinks == shrinks) return 1;
    tailscode_colosseum_drop(stage, slot);
    glGenTextures(1, &texture->name);
    texture->width = width;
    texture->height = height;
    texture->format = format;
    texture->shrinks = shrinks;
    glActiveTexture(GL_TEXTURE0);
    glBindTexture(GL_TEXTURE_2D, texture->name);
    int isPair = format == TAILSCODE_COLOSSEUM_RG8;
    GLenum inside = format == TAILSCODE_COLOSSEUM_RGBA16F ? GL_RGBA16F : isPair ? GL_RG8 : GL_RGBA8;
    GLenum type = format == TAILSCODE_COLOSSEUM_RGBA16F ? GL_HALF_FLOAT : GL_UNSIGNED_BYTE;
    glTexImage2D(GL_TEXTURE_2D, 0, (GLint)inside, width, height, 0, isPair ? GL_RG : GL_RGBA, type, NULL);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, shrinks ? GL_LINEAR_MIPMAP_LINEAR : GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    if (shrinks) {
        if (stage->slant > 1) glTexParameterf(GL_TEXTURE_2D, GL_TEXTURE_MAX_ANISOTROPY_EXT, stage->slant);
        glGenerateMipmap(GL_TEXTURE_2D);
    } else {
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAX_LEVEL, 0);
    }
    return 1;
}

int tailscode_colosseum_target(TailscodeColosseum *stage, int slot, int width, int height, int format, int shrinks) {
    if (!allocate(stage, slot, width, height, format, shrinks)) return 0;
    Texture *texture = &stage->textures[slot];
    if (texture->framebuffer) return 1;
    glGenFramebuffers(1, &texture->framebuffer);
    glBindFramebuffer(GL_FRAMEBUFFER, texture->framebuffer);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, texture->name, 0);
    if (glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE) {
        glDeleteFramebuffers(1, &texture->framebuffer);
        texture->framebuffer = 0;
        return 0;
    }
    glDisable(GL_SCISSOR_TEST);
    glClearColor(0, 0, 0, 0);
    glClear(GL_COLOR_BUFFER_BIT);
    return 1;
}

unsigned tailscode_colosseum_framebuffer(TailscodeColosseum *stage, int slot) {
    return slot > 0 && slot < TEXTURES ? stage->textures[slot].framebuffer : 0;
}

int tailscode_colosseum_patch(
    TailscodeColosseum *stage, int slot, int x, int y, int width, int height, const void *pixels) {
    if (slot <= 0 || slot >= TEXTURES || !stage->textures[slot].name || !pixels) return 0;
    Texture *texture = &stage->textures[slot];
    if (x < 0 || y < 0 || width <= 0 || height <= 0 || x + width > texture->width || y + height > texture->height) return 0;
    glActiveTexture(GL_TEXTURE0);
    glBindTexture(GL_TEXTURE_2D, texture->name);
    glTexSubImage2D(GL_TEXTURE_2D, 0, x, y, width, height, texture->format == TAILSCODE_COLOSSEUM_RG8 ? GL_RG : GL_RGBA, GL_UNSIGNED_BYTE, pixels);
    return 1;
}

int tailscode_colosseum_part(
    TailscodeColosseum *stage, int slot, int width, int height, int x, int y, int columns, int rows, int depth, const void *pixels) {
    if (!allocate(stage, slot, width, height, depth == 2 ? TAILSCODE_COLOSSEUM_RG8 : TAILSCODE_COLOSSEUM_RGBA8, 0)) return 0;
    return tailscode_colosseum_patch(stage, slot, x, y, columns, rows, pixels);
}

int tailscode_colosseum_picture(
    TailscodeColosseum *stage, int slot, int width, int height, int row, int rows, const void *pixels, int ends) {
    if (!pixels || row < 0 || rows <= 0 || row + rows > height) return 0;
    if (!allocate(stage, slot, width, height, TAILSCODE_COLOSSEUM_RGBA8, 1)) return 0;
    glActiveTexture(GL_TEXTURE0);
    glBindTexture(GL_TEXTURE_2D, stage->textures[slot].name);
    glTexSubImage2D(GL_TEXTURE_2D, 0, 0, row, width, rows, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
    if (ends) glGenerateMipmap(GL_TEXTURE_2D);
    return 1;
}

void tailscode_colosseum_mold(
    TailscodeColosseum *stage, int slot, const void *corners, int corner_bytes, const void *triangles, int triangle_bytes) {
    if (slot < 0 || slot >= MOLDS || !corners || !triangles) return;
    Mold *mold = &stage->molds[slot];
    drop_mold(mold);
    glGenVertexArrays(1, &mold->array);
    glGenBuffers(1, &mold->corners);
    glGenBuffers(1, &mold->triangles);
    glBindVertexArray(mold->array);
    glBindBuffer(GL_ARRAY_BUFFER, mold->corners);
    glBufferData(GL_ARRAY_BUFFER, corner_bytes, corners, GL_STATIC_DRAW);
    glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, mold->triangles);
    glBufferData(GL_ELEMENT_ARRAY_BUFFER, triangle_bytes, triangles, GL_STATIC_DRAW);
    glVertexAttribPointer(0, 3, GL_SHORT, GL_TRUE, CORNER_BYTES, (const void *)0);
    glVertexAttribPointer(1, 3, GL_BYTE, GL_TRUE, CORNER_BYTES, (const void *)8);
    glVertexAttribPointer(2, 2, GL_UNSIGNED_SHORT, GL_TRUE, CORNER_BYTES, (const void *)12);
    glVertexAttribIPointer(3, 4, GL_UNSIGNED_BYTE, CORNER_BYTES, (const void *)16);
    glVertexAttribPointer(4, 4, GL_UNSIGNED_BYTE, GL_TRUE, CORNER_BYTES, (const void *)20);
    for (GLuint index = 0; index < 5; index++) glEnableVertexAttribArray(index);
    glBindVertexArray(0);
    mold->count = triangle_bytes / 2;
}

/// Puts `bytes` in a buffer that only grows, on a fresh store when the GPU may still be reading the
/// one it had.
static void fill_buffer(Buffer *buffer, GLenum target, const void *data, size_t bytes) {
    if (!buffer->name) glGenBuffers(1, &buffer->name);
    glBindBuffer(target, buffer->name);
    if (bytes > buffer->bytes) {
        buffer->bytes = bytes + bytes / 2;
        glBufferData(target, (GLsizeiptr)buffer->bytes, NULL, GL_STREAM_DRAW);
    }
    if (bytes > 0) glBufferSubData(target, 0, (GLsizeiptr)bytes, data);
}

void tailscode_colosseum_buffer(TailscodeColosseum *stage, int slot, const float *quads, int count) {
    if (slot <= 0 || slot >= BUFFERS) return;
    glBindVertexArray(0);
    Buffer *buffer = &stage->buffers[slot];
    if (!buffer->name) glGenBuffers(1, &buffer->name);
    glBindBuffer(GL_ARRAY_BUFFER, buffer->name);
    buffer->bytes = (size_t)count * QUAD_BYTES;
    glBufferData(GL_ARRAY_BUFFER, (GLsizeiptr)buffer->bytes, quads, GL_STATIC_DRAW);
}

static void aim_quads(GLuint buffer, int first) {
    glBindBuffer(GL_ARRAY_BUFFER, buffer);
    for (int index = 0; index < 5; index++) {
        glEnableVertexAttribArray((GLuint)index);
        glVertexAttribPointer(
            (GLuint)index, 4, GL_FLOAT, GL_FALSE, QUAD_BYTES,
            (const void *)((size_t)first * QUAD_BYTES + (size_t)index * 4 * sizeof(float)));
        glVertexAttribDivisor((GLuint)index, 1);
    }
}

static void set_blend(int blend) {
    if (blend == 0) {
        glDisable(GL_BLEND);
        return;
    }
    glEnable(GL_BLEND);
    glBlendEquation(GL_FUNC_ADD);
    if (blend == 3) {
        glBlendFuncSeparate(GL_ONE_MINUS_DST_COLOR, GL_ONE, GL_ZERO, GL_ONE);
        return;
    }
    if (blend == 4) {
        glBlendFunc(GL_ZERO, GL_ONE_MINUS_SRC_ALPHA);
        return;
    }
    glBlendFunc(GL_ONE, blend == 2 ? GL_ONE : GL_ONE_MINUS_SRC_ALPHA);
}

/// The kiln `slot` is drawn through at a size, made when there is none; the one unused longest makes way.
static Kiln *ready_kiln(TailscodeColosseum *stage, int slot, int width, int height, int format) {
    Kiln *oldest = &stage->kilns[0];
    stage->fired++;
    for (int index = 0; index < KILNS; index++) {
        Kiln *kiln = &stage->kilns[index];
        if (kiln->framebuffer && kiln->slot == slot && kiln->width == width && kiln->height == height && kiln->format == format) {
            kiln->used = stage->fired;
            return kiln;
        }
        if (kiln->framebuffer && kiln->slot == slot) {
            oldest = kiln;
            break;
        }
        if (kiln->used < oldest->used) oldest = kiln;
    }
    drop_kiln(oldest);
    oldest->slot = slot;
    oldest->width = width;
    oldest->height = height;
    oldest->format = format;
    oldest->used = stage->fired;
    glGenRenderbuffers(1, &oldest->color);
    glBindRenderbuffer(GL_RENDERBUFFER, oldest->color);
    glRenderbufferStorageMultisample(GL_RENDERBUFFER, SAMPLES, format == TAILSCODE_COLOSSEUM_RGBA16F ? GL_RGBA16F : GL_RGBA8, width, height);
    glGenRenderbuffers(1, &oldest->depth);
    glBindRenderbuffer(GL_RENDERBUFFER, oldest->depth);
    glRenderbufferStorageMultisample(GL_RENDERBUFFER, SAMPLES, GL_DEPTH24_STENCIL8, width, height);
    glGenFramebuffers(1, &oldest->framebuffer);
    glBindFramebuffer(GL_FRAMEBUFFER, oldest->framebuffer);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, oldest->color);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_STENCIL_ATTACHMENT, GL_RENDERBUFFER, oldest->depth);
    if (glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE) return oldest;
    drop_kiln(oldest);
    return NULL;
}

/// Lays what a kiln holds in the texture it was drawn for.
static void empty_kiln(const Kiln *kiln, const Texture *target, int width, int height) {
    glBindFramebuffer(GL_READ_FRAMEBUFFER, kiln->framebuffer);
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, target->framebuffer);
    glBlitFramebuffer(0, 0, width, height, 0, 0, width, height, GL_COLOR_BUFFER_BIT, GL_NEAREST);
}

/// Whether the program that fills outlines is there, waiting for it the first time.
static int ready_fill(TailscodeColosseum *stage) {
    if (!stage->fill.shaders[0]) return stage->fill.program != 0;
    if (!finish_program(&stage->fill, NULL, 0)) return 0;
    stage->fill_size = glGetUniformLocation(stage->fill.program, "size");
    stage->fill_color = glGetUniformLocation(stage->fill.program, "color");
    return 1;
}

/// Fills every outline by stencil-then-cover: a fan counts windings into the low seven bits or
/// flips the lowest, a mark folds the count into the top bit, and a cover paints and clears; a fan
/// that never lies on itself is painted as it is.
static void draw_fills(
    TailscodeColosseum *stage, const TailscodeColosseumFrame *frame, const TailscodeColosseumPass *pass, Texture *target) {
    Kiln *kiln = ready_fill(stage) ? ready_kiln(stage, pass->target, target->width, target->height, TAILSCODE_COLOSSEUM_RGBA8) : NULL;
    if (!kiln) return;
    int last = pass->first + pass->count;
    if (last > frame->fill_count) last = frame->fill_count;
    glBindFramebuffer(GL_FRAMEBUFFER, kiln->framebuffer);
    glViewport(0, 0, target->width, target->height);
    glDisable(GL_SCISSOR_TEST);
    glEnable(GL_MULTISAMPLE);
    glStencilMask(0xFF);
    glClearColor(0, 0, 0, 0);
    glClearStencil(0);
    glClear(GL_COLOR_BUFFER_BIT | GL_STENCIL_BUFFER_BIT);
    if (last > pass->first) {
        glBindVertexArray(stage->point_array);
        glBindBuffer(GL_ARRAY_BUFFER, stage->points[stage->turn].name);
        glEnableVertexAttribArray(0);
        glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 8, NULL);
        glUseProgram(stage->fill.program);
        glUniform2f(stage->fill_size, (float)target->width, (float)target->height);
        glEnable(GL_STENCIL_TEST);
        set_blend(1);
        int painting = -1;
        for (int index = pass->first; index < last; index++) {
            const TailscodeColosseumFill *fill = &frame->fills[index];
            int paints = fill->step >= 4;
            if (paints != painting) {
                painting = paints;
                GLboolean writes = paints ? GL_TRUE : GL_FALSE;
                glColorMask(writes, writes, writes, writes);
            }
            switch (fill->step) {
                case 0:
                    glStencilMask(0x7F);
                    glStencilFunc(GL_ALWAYS, 0, 0x7F);
                    glStencilOpSeparate(GL_FRONT, GL_KEEP, GL_KEEP, GL_INCR_WRAP);
                    glStencilOpSeparate(GL_BACK, GL_KEEP, GL_KEEP, GL_DECR_WRAP);
                    break;
                case 1:
                    glStencilMask(0x01);
                    glStencilFunc(GL_ALWAYS, 0, 0x7F);
                    glStencilOp(GL_KEEP, GL_KEEP, GL_INVERT);
                    break;
                case 2:
                case 3:
                    glStencilMask(0xFF);
                    glStencilFunc(GL_NOTEQUAL, fill->step == 2 ? 0x80 : 0x00, 0x7F);
                    glStencilOp(GL_KEEP, GL_KEEP, GL_REPLACE);
                    break;
                case 4:
                    glStencilMask(0xFF);
                    glStencilFunc(GL_EQUAL, 0x80, 0x80);
                    glStencilOp(GL_KEEP, GL_KEEP, GL_ZERO);
                    break;
                case 5:
                    glStencilMask(0xFF);
                    glStencilFunc(GL_NOTEQUAL, 0x00, 0x7F);
                    glStencilOp(GL_KEEP, GL_KEEP, GL_ZERO);
                    break;
                default:
                    glStencilMask(0x00);
                    glStencilFunc(GL_ALWAYS, 0, 0);
                    glStencilOp(GL_KEEP, GL_KEEP, GL_KEEP);
                    break;
            }
            if (paints) glUniform4fv(stage->fill_color, 1, fill->color);
            glDrawArrays(GL_TRIANGLES, fill->start, fill->count);
        }
        glColorMask(GL_TRUE, GL_TRUE, GL_TRUE, GL_TRUE);
        glDisable(GL_STENCIL_TEST);
    }
    empty_kiln(kiln, target, target->width, target->height);
}

static void bind_textures(TailscodeColosseum *stage, const Program *program, const int32_t *slots) {
    for (int unit = 0; unit < 3; unit++) {
        int slot = slots[unit];
        if (slot <= 0 || slot >= TEXTURES || program->textures[unit] < 0) continue;
        glActiveTexture((GLenum)(GL_TEXTURE0 + unit));
        glBindTexture(GL_TEXTURE_2D, stage->textures[slot].name);
    }
}

/// Draws figures by their bones: solid ones at four samples a pixel, the near ones hiding the far ones,
/// or ones laid flat as they come. A pass that is for a part of its texture leaves the rest alone.
static void draw_figures(
    TailscodeColosseum *stage, const TailscodeColosseumFrame *frame, const TailscodeColosseumPass *pass, Texture *target) {
    int solid = pass->kind == 2;
    Kiln *kiln = solid ? ready_kiln(stage, pass->target, target->width, target->height, target->format) : NULL;
    if (solid && !kiln) return;
    glBindFramebuffer(GL_FRAMEBUFFER, solid ? kiln->framebuffer : target->framebuffer);
    glViewport(0, 0, target->width, target->height);
    int part = pass->scissor[2] > 0;
    int width = part && pass->scissor[2] < target->width ? pass->scissor[2] : target->width;
    int height = part && pass->scissor[3] < target->height ? pass->scissor[3] : target->height;
    glEnable(GL_SCISSOR_TEST);
    glScissor(0, 0, width, height);
    set_blend(0);
    glClearColor(pass->color[0], pass->color[1], pass->color[2], pass->color[3]);
    if (solid) {
        glEnable(GL_MULTISAMPLE);
        glEnable(GL_DEPTH_TEST);
        glEnable(GL_CULL_FACE);
        glDepthMask(GL_TRUE);
        glClearDepth(1);
    }
    glClear(solid ? GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT : GL_COLOR_BUFFER_BIT);
    for (int at = pass->first; at < pass->first + pass->count && at < frame->draw_count; at++) {
        const TailscodeColosseumDraw *draw = &frame->draws[at];
        if (draw->program < 0 || draw->program >= PROGRAMS || draw->mold < 0 || draw->mold >= MOLDS || draw->count <= 0) continue;
        const Program *program = &stage->programs[draw->program];
        const Mold *mold = &stage->molds[draw->mold];
        if (!program->program || !mold->array || draw->first + draw->count > mold->count) continue;
        glUseProgram(program->program);
        const float *numbers[4] = {draw->color, draw->m, draw->a, draw->b};
        for (int index = 0; index < 4; index++) {
            if (program->numbers[index] >= 0) glUniform4fv(program->numbers[index], 1, numbers[index]);
        }
        bind_textures(stage, program, draw->textures);
        glBindVertexArray(mold->array);
        glDrawElements(GL_TRIANGLES, draw->count, GL_UNSIGNED_SHORT, (const void *)((size_t)draw->first * 2));
    }
    glDisable(GL_DEPTH_TEST);
    glDisable(GL_CULL_FACE);
    glDisable(GL_SCISSOR_TEST);
    if (solid) empty_kiln(kiln, target, width, height);
}

static void read_timer(TailscodeColosseum *stage, int turn) {
    if (!stage->timed[turn]) return;
    GLint ready = 0;
    glGetQueryObjectiv(stage->timers[turn], GL_QUERY_RESULT_AVAILABLE, &ready);
    if (!ready) return;
    GLint64 spent = 0;
    glGetQueryObjecti64v(stage->timers[turn], GL_QUERY_RESULT, &spent);
    stage->gpu_time += spent;
    stage->gpu_frames++;
    stage->timed[turn] = 0;
}

void tailscode_colosseum_draw(
    TailscodeColosseum *stage, const TailscodeColosseumFrame *frame, unsigned framebuffer, int width, int height) {
    stage->turn = (stage->turn + 1) % RING;
    int turn = stage->turn;
    read_timer(stage, turn);
    int timing = !stage->timed[turn];
    if (timing) glBeginQuery(GL_TIME_ELAPSED, stage->timers[turn]);
    glBindVertexArray(0);
    fill_buffer(&stage->uniforms[turn], GL_UNIFORM_BUFFER, frame->uniforms, (size_t)frame->uniform_count * sizeof(float));
    glBindBufferBase(GL_UNIFORM_BUFFER, 0, stage->uniforms[turn].name);
    fill_buffer(&stage->quads[turn], GL_ARRAY_BUFFER, frame->quads, (size_t)frame->quad_count * QUAD_BYTES);
    if (frame->point_count > 0) {
        fill_buffer(&stage->points[turn], GL_ARRAY_BUFFER, frame->points, (size_t)frame->point_count * 8);
    }
    if (frame->bone_rows > 0) {
        Buffer *bones = &stage->bones[turn];
        if (!bones->name) glGenBuffers(1, &bones->name);
        glBindBuffer(GL_UNIFORM_BUFFER, bones->name);
        glBufferData(GL_UNIFORM_BUFFER, BONE_ROWS * 16, NULL, GL_STREAM_DRAW);
        int rows = frame->bone_rows < BONE_ROWS ? frame->bone_rows : BONE_ROWS;
        glBufferSubData(GL_UNIFORM_BUFFER, 0, (GLsizeiptr)rows * 16, frame->bones);
        glBindBufferBase(GL_UNIFORM_BUFFER, 1, bones->name);
    }
    for (int index = 0; index < frame->pass_count; index++) {
        const TailscodeColosseumPass *pass = &frame->passes[index];
        if (pass->target < 0 || pass->target >= TEXTURES) continue;
        Texture *target = pass->target ? &stage->textures[pass->target] : NULL;
        if (target && !target->framebuffer) continue;
        if (pass->kind != 0) {
            if (!target) continue;
            if (pass->kind == 1) draw_fills(stage, frame, pass, target);
            if (pass->kind == 2 || pass->kind == 3) draw_figures(stage, frame, pass, target);
            if (pass->kind == 4 && target->shrinks) {
                glActiveTexture(GL_TEXTURE0);
                glBindTexture(GL_TEXTURE_2D, target->name);
                glGenerateMipmap(GL_TEXTURE_2D);
            }
            continue;
        }
        glBindFramebuffer(GL_FRAMEBUFFER, target ? target->framebuffer : framebuffer);
        int wide = target ? target->width : width, tall = target ? target->height : height;
        glViewport(0, 0, wide, tall);
        if (pass->scissor[2] > 0) {
            glEnable(GL_SCISSOR_TEST);
            glScissor(pass->scissor[0], pass->scissor[1], pass->scissor[2], pass->scissor[3]);
        } else {
            glDisable(GL_SCISSOR_TEST);
        }
        if (pass->clears) {
            glClearColor(pass->color[0], pass->color[1], pass->color[2], pass->color[3]);
            glClear(GL_COLOR_BUFFER_BIT);
        }
        glBindVertexArray(stage->quad_array);
        for (int at = pass->first; at < pass->first + pass->count && at < frame->batch_count; at++) {
            const TailscodeColosseumBatch *batch = &frame->batches[at];
            if (batch->count <= 0 || batch->program < 0 || batch->program >= PROGRAMS) continue;
            Program *program = &stage->programs[batch->program];
            if (!program->program) continue;
            GLuint buffer = batch->buffer ? stage->buffers[batch->buffer].name : stage->quads[turn].name;
            if (!buffer) continue;
            glUseProgram(program->program);
            bind_textures(stage, program, batch->textures);
            set_blend(batch->blend);
            aim_quads(buffer, batch->first);
            glDrawArraysInstanced(GL_TRIANGLE_STRIP, 0, batch->vertices, batch->count);
        }
    }
    glDisable(GL_SCISSOR_TEST);
    if (timing) {
        glEndQuery(GL_TIME_ELAPSED);
        stage->timed[turn] = 1;
    }
}

void tailscode_colosseum_finish(TailscodeColosseum *stage) {
    if (has_extension(eglQueryString(stage->display, EGL_EXTENSIONS), "EGL_ANDROID_native_fence_sync")) {
        const EGLint attributes[] = {EGL_NONE};
        EGLSyncKHR sync = eglCreateSyncKHR(stage->display, EGL_SYNC_NATIVE_FENCE_ANDROID, attributes);
        if (sync != EGL_NO_SYNC_KHR) {
            glFlush();
            int fence = eglDupNativeFenceFDANDROID(stage->display, sync);
            eglDestroySyncKHR(stage->display, sync);
            if (fence >= 0) {
                struct pollfd wait = {.fd = fence, .events = POLLIN};
                poll(&wait, 1, 500);
                close(fence);
                return;
            }
        }
    }
    glFinish();
}

int tailscode_colosseum_read(TailscodeColosseum *stage, int slot, uint8_t *pixels) {
    if (slot <= 0 || slot >= TEXTURES || !stage->textures[slot].framebuffer) return 0;
    Texture *texture = &stage->textures[slot];
    glBindFramebuffer(GL_FRAMEBUFFER, texture->framebuffer);
    glReadPixels(0, 0, texture->width, texture->height, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
    return 1;
}

int64_t tailscode_colosseum_gpu_time(TailscodeColosseum *stage, int *frames) {
    int64_t spent = stage->gpu_time;
    if (frames) *frames = stage->gpu_frames;
    stage->gpu_time = 0;
    stage->gpu_frames = 0;
    return spent;
}
