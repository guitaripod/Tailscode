#include "include/modelstage.h"

#include <epoxy/gl.h>
#include <math.h>
#include <string.h>

#define BUFFERS 4
#define SHADOW 2048
#define SAMPLES 4

typedef struct {
    GLuint array;
    GLuint corners;
    GLuint indices;
    int count;
    int material;
    float middle[3];
} Mesh;

/// One picture GTK may be showing. It outlives the stage when GTK still holds it.
typedef struct {
    gint refs;
    gint busy;
    GdkGLContext *context;
    GLuint texture;
    GLuint framebuffer;
    int width;
    int height;
} Buffer;

typedef struct {
    int item;
    float far;
} Order;

struct TailscodeModelStage {
    GdkGLContext *context;
    GLuint program;
    GLuint shadow_program;
    GLuint blank;
    GLuint shadow_texture;
    GLuint shadow_sampler;
    GLuint shadow_framebuffer;
    GLuint sample_framebuffer;
    GLuint sample_colour;
    GLuint sample_depth;
    int sample_width;
    int sample_height;
    GArray *pictures;
    GArray *materials;
    GArray *meshes;
    TailscodeModelItem *items;
    int item_count;
    TailscodeModelLight light;
    float shadow_view[16];
    /// How the key lamp's picture tells depth, its lens, and the nearest thing in it.
    float shadow_lens[4];
    int is_shadow_stale;
    Buffer *buffers[BUFFERS];
};

static const char *vertex_words =
    "layout(location = 0) in vec3 at;\n"
    "layout(location = 1) in vec3 facing;\n"
    "layout(location = 2) in vec2 spot;\n"
    "layout(location = 3) in vec4 tint;\n"
    "uniform mat4 view; uniform mat4 place; uniform mat3 turn;\n"
    "out vec3 where; out vec3 normal; out vec2 uv; out vec4 own;\n"
    "void main() {\n"
    "  vec4 world = place * vec4(at, 1.0);\n"
    "  where = world.xyz; normal = turn * facing; uv = spot; own = tint;\n"
    "  gl_Position = view * world;\n"
    "}\n";

static const char *shadow_vertex_words =
    "layout(location = 0) in vec3 at;\n"
    "uniform mat4 view; uniform mat4 place;\n"
    "void main() { gl_Position = view * place * vec4(at, 1.0); }\n";

static const char *shadow_fragment_words = "void main() {}\n";

/// The same surface Blender draws: GGX over a Lambert ground, lamps with a size, a room that is one
/// colour, and Blender's own film. `Model3D.metal` holds the same maths, and one changes with the other.
static const char *fragment_words =
    "in vec3 where; in vec3 normal; in vec2 uv; in vec4 own;\n"
    "out vec4 seen;\n"
    "uniform vec4 colour; uniform vec3 glow; uniform float metal; uniform float rough;\n"
    "uniform float depth; uniform float cutoff; uniform int clear;\n"
    "uniform sampler2D colour_picture; uniform sampler2D surface_picture;\n"
    "uniform sampler2D normal_picture; uniform sampler2D glow_picture; uniform sampler2D shadow; uniform sampler2DShadow shadow_edge; uniform vec4 lens;\n"
    "uniform int has_normal; uniform vec3 eye;\n"
    "uniform vec4 lamp_place[6]; uniform vec4 lamp_light[6]; uniform vec4 lamp_facing[6]; uniform vec2 lamp_cone[6];\n"
    "uniform int lamp_count; uniform float gain; uniform mat3 film_into; uniform mat3 film_back;\n"
    "uniform float film_curve[7]; uniform int is_film_plain;\n"
    "uniform vec3 room; uniform vec3 middle; uniform float reach; uniform mat4 shadow_view;\n"
    "uniform vec3 accent; uniform float marked;\n"
    "const float PI = 3.14159265;\n"
    "vec3 bumped(vec3 n) {\n"
    "  if (has_normal == 0) return n;\n"
    "  vec3 dx = dFdx(where), dy = dFdy(where); vec2 ux = dFdx(uv), uy = dFdy(uv);\n"
    "  float way = sign(ux.x * uy.y - uy.x * ux.y);\n"
    "  vec3 t = (dx * uy.y - dy * ux.y) * way, b = (dy * ux.x - dx * uy.x) * way;\n"
    "  float most = max(dot(t, t), dot(b, b));\n"
    "  if (most <= 0.0) return n;\n"
    "  float share = inversesqrt(most);\n"
    "  vec3 m = texture(normal_picture, uv).xyz * 2.0 - 1.0; m.xy *= depth;\n"
    "  return normalize(mat3(t * share, -b * share, n) * m);\n"
    "}\n"
    "vec3 spot(vec3 at) {\n"
    "  vec4 s = shadow_view * vec4(at, 1.0);\n"
    "  return s.w > 0.0 ? s.xyz / s.w * 0.5 + 0.5 : vec3(-1.0);\n"
    "}\n"
    "vec2 shared_four(vec2 own) {\n"
    "  vec2 side = 0.5 - mod(floor(gl_FragCoord.xy), 2.0);\n"
    "  own += side.x * dFdx(own);\n"
    "  return own + side.y * dFdy(own);\n"
    "}\n"
    "float shade(vec3 n) {\n"
    "  vec3 from = where + n * reach * 0.004, at = spot(from);\n"
    "  bool is_seen = all(greaterThanEqual(at.xy, vec2(0.0))) && all(lessThanEqual(at.xy, vec2(1.0)));\n"
    "  bool is_turned = dot(n, normalize(lamp_place[0].xyz - where)) > -0.35;\n"
    "  bool asks = is_seen && is_turned && lamp_light[0].w > 0.0;\n"
    "  vec3 along = normalize(abs(n.y) < 0.9 ? cross(n, vec3(0.0, 1.0, 0.0)) : cross(n, vec3(1.0, 0.0, 0.0)));\n"
    "  vec3 one = spot(from + along * reach * 0.02) - at, two = spot(from + cross(n, along) * reach * 0.02) - at;\n"
    "  float whole = one.x * two.y - one.y * two.x;\n"
    "  vec2 slope = abs(whole) > 1e-12 ? vec2(one.z * two.y - one.y * two.z, one.x * two.z - two.x * one.z) / whole : vec2(0.0);\n"
    "  float edge = at.z - 0.0004;\n"
    "  float far = lens.y / (at.z + lens.x), wide = lamp_place[0].w * lens.z / (4.0 * far);\n"
    "  vec2 cell = mod(floor(gl_FragCoord.xy), 2.0); float turn = cell.x + 2.0 * cell.y;\n"
    "  float search = min(wide * max(far - lens.w, 0.0) / lens.w, 0.1);\n"
    "  vec2 found = vec2(0.0);\n"
    "  for (int i = 0; asks && i < 16; i++) {\n"
    "    float u = (float(i) + (turn + 0.5) * 0.25) / 16.0, r = u * sqrt(u) * search, a = float(i) * 2.39996323 + turn * 0.6;\n"
    "    vec2 off = r * vec2(cos(a), sin(a)); float d = textureLod(shadow, at.xy + off, 0.0).r, there = lens.y / (d + lens.x);\n"
    "    if (d < edge + dot(off, slope) && r < max(wide * (far - there) / there, 0.0012)) found += vec2(there, 1.0);\n"
    "  }\n"
    "  found = shared_four(found);\n"
    "  float near = found.y > 0.05 ? found.x / found.y : far, soft = clamp(wide * (far - near) / near, 0.0012, 0.1);\n"
    "  float lit = is_seen ? 0.0 : 24.0;\n"
    "  for (int i = 0; asks && i < 24; i++) {\n"
    "    float r = sqrt((float(i) + (turn + 0.5) * 0.25) / 24.0) * soft, a = float(i) * 2.39996323 + turn * 0.6;\n"
    "    vec2 off = r * vec2(cos(a), sin(a));\n"
    "    lit += found.y < 0.05 ? 1.0 : textureLod(shadow_edge, vec3(at.xy + off, edge + dot(off, slope)), 0.0);\n"
    "  }\n"
    "  float held = is_turned ? clamp(found.y, 0.0, 1.0) : 1.0;\n"
    "  return mix(1.0, clamp(shared_four(vec2(lit / 24.0)).x, 0.0, 1.0), held);\n"
    "}\n"
    "vec3 film(vec3 c) {\n"
    "  if (is_film_plain == 0) {\n"
    "    c = clamp((log2(max(film_into * c, vec3(1e-10))) + 12.47393) / 16.5, 0.0, 1.0);\n"
    "    vec3 sum = vec3(0.0);\n"
    "    for (int i = 0; i < 7; i++) sum = sum * c + film_curve[i];\n"
    "    c = film_back * pow(max(sum, vec3(0.0)), vec3(2.2));\n"
    "  }\n"
    "  c = clamp(c, 0.0, 1.0);\n"
    "  return mix(1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, c * 12.92, vec3(lessThanEqual(c, vec3(0.0031308))));\n"
    "}\n"
    "void main() {\n"
    "  vec4 base = colour * own * texture(colour_picture, uv);\n"
    "  if (base.a < cutoff) discard;\n"
    "  vec4 skin = texture(surface_picture, uv);\n"
    "  float m = clamp(metal * skin.b, 0.0, 1.0), p = clamp(rough * skin.g, 0.04, 1.0);\n"
    "  vec3 v = normalize(eye - where);\n"
    "  vec3 n = normalize(normal); if (dot(n, v) < 0.0 && !gl_FrontFacing) n = -n;\n"
    "  vec3 flat_n = cross(dFdx(where), dFdy(where)); float large = dot(flat_n, flat_n);\n"
    "  flat_n = large > 0.0 ? flat_n / sqrt(large) * (dot(flat_n, n) < 0.0 ? -1.0 : 1.0) : n;\n"
    "  n = bumped(n);\n"
    "  float nv = clamp(abs(dot(n, v)), 0.001, 1.0), a = p * p;\n"
    "  vec3 dull = base.rgb * (1.0 - m), f0 = mix(vec3(0.04), base.rgb, m);\n"
    "  vec4 r = p * vec4(-1.0, -0.0275, -0.572, 0.022) + vec4(1.0, 0.0425, 1.04, -0.04);\n"
    "  float bend = min(r.x * r.x, exp2(-9.28 * nv)) * r.x + r.y;\n"
    "  vec2 fit = vec2(-1.04, 1.04) * bend + r.zw;\n"
    "  vec3 spread = dull * room;\n"
    "  vec3 shine = room * (f0 * fit.x + fit.y);\n"
    "  float key = shade(flat_n);\n"
    "  for (int i = 0; i < lamp_count; i++) {\n"
    "    vec3 way = lamp_place[i].xyz - where; float far2 = max(dot(way, way), 1e-12); vec3 l = way / sqrt(far2);\n"
    "    float nl = dot(n, l); if (nl <= 0.0) continue;\n"
    "    float ahead = dot(lamp_facing[i].xyz, -l);\n"
    "    float falls = mix(1.0, max(ahead, 0.0), lamp_facing[i].w) * smoothstep(lamp_cone[i].x, lamp_cone[i].y, ahead) / far2;\n"
    "    if (falls <= 0.0) continue;\n"
    "    if (lamp_light[i].w > 0.0) falls *= key;\n"
    "    vec3 shines = lamp_light[i].xyz * falls;\n"
    "    vec3 h = normalize(l + v); float nh = max(dot(n, h), 0.0), vh = max(dot(v, h), 0.0);\n"
    "    float wide = clamp(a + lamp_place[i].w / sqrt(far2) * 0.25, 0.0, 1.0);\n"
    "    float d = nh * nh * (wide * wide - 1.0) + 1.0;\n"
    "    float ggx = wide * wide / (PI * d * d);\n"
    "    float k = a * 0.5, vis = 0.25 / ((nl * (1.0 - k) + k) * (nv * (1.0 - k) + k));\n"
    "    vec3 f = f0 + (1.0 - f0) * pow(1.0 - vh, 5.0);\n"
    "    spread += dull / PI * (1.0 - f) * nl * shines;\n"
    "    shine += f * ggx * vis * nl * shines;\n"
    "  }\n"
    "  vec3 lit = glow * texture(glow_picture, uv).rgb;\n"
    "  float edge = pow(1.0 - nv, 2.5);\n"
    "  float cover = clear == 1 ? base.a : 1.0;\n"
    "  float solid = clamp(max(cover, max(shine.r, max(shine.g, shine.b)) * gain), 0.0, 1.0);\n"
    "  vec3 out_colour = film((spread * cover + shine + lit) * gain / max(solid, 0.001));\n"
    "  out_colour = mix(out_colour, accent, marked * (0.24 + 0.66 * edge));\n"
    "  solid = max(solid, marked * 0.5);\n"
    "  seen = vec4(out_colour * solid, solid);\n"
    "}\n";

static GLuint shader(GLenum kind, const char *words) {
    const char *head = epoxy_is_desktop_gl()
                           ? "#version 330 core\n"
                           : "#version 300 es\nprecision highp float;\nprecision highp int;\nprecision highp sampler2D;\nprecision highp sampler2DShadow;\n";
    const char *parts[2] = {head, words};
    GLuint shader = glCreateShader(kind);
    glShaderSource(shader, 2, parts, NULL);
    glCompileShader(shader);
    GLint done = 0;
    glGetShaderiv(shader, GL_COMPILE_STATUS, &done);
    if (done) return shader;
    char said[1024] = {0};
    glGetShaderInfoLog(shader, sizeof said, NULL, said);
    g_warning("model stage: %s", said);
    glDeleteShader(shader);
    return 0;
}

static GLuint program(const char *vertex, const char *fragment) {
    GLuint one = shader(GL_VERTEX_SHADER, vertex);
    GLuint two = shader(GL_FRAGMENT_SHADER, fragment);
    GLuint program = 0;
    if (one && two) {
        program = glCreateProgram();
        glAttachShader(program, one);
        glAttachShader(program, two);
        glLinkProgram(program);
        GLint done = 0;
        glGetProgramiv(program, GL_LINK_STATUS, &done);
        if (!done) {
            char said[1024] = {0};
            glGetProgramInfoLog(program, sizeof said, NULL, said);
            g_warning("model stage: %s", said);
            glDeleteProgram(program);
            program = 0;
        }
    }
    if (one) glDeleteShader(one);
    if (two) glDeleteShader(two);
    return program;
}

static void multiply(const float *a, const float *b, float *into) {
    float found[16];
    for (int column = 0; column < 4; column++) {
        for (int row = 0; row < 4; row++) {
            float sum = 0;
            for (int step = 0; step < 4; step++) sum += a[step * 4 + row] * b[column * 4 + step];
            found[column * 4 + row] = sum;
        }
    }
    memcpy(into, found, sizeof found);
}

static float dot(const float *a, const float *b) { return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]; }

/// The world as an eye sees it, from the three ways it looks.
static void look_from(const float *eye, const float *right, const float *up, const float *back, float *into) {
    float found[16] = {
        right[0], up[0], back[0], 0, right[1], up[1], back[1], 0, right[2], up[2], back[2], 0,
        -dot(right, eye), -dot(up, eye), -dot(back, eye), 1,
    };
    memcpy(into, found, sizeof found);
}

/// GTK reads a picture from its top row down and OpenGL writes one from its bottom row up, so a view
/// for the screen is drawn upside down, which is why front faces turn the other way in `draw_item`.
static void perspective(float tall, float shape, float nearest, float farthest, float *into) {
    float focus = 1.0f / tanf(tall / 2);
    float found[16] = {
        focus / shape, 0, 0, 0, 0, focus, 0, 0,
        0, 0, (farthest + nearest) / (nearest - farthest), -1,
        0, 0, 2 * farthest * nearest / (nearest - farthest), 0,
    };
    memcpy(into, found, sizeof found);
}

/// How a surface's facing turns with its object: the inverse of its place, on its side.
static void facing_of(const float *m, float *into) {
    float a = m[0], b = m[4], c = m[8], d = m[1], e = m[5], f = m[9], g = m[2], h = m[6], i = m[10];
    float whole = a * (e * i - f * h) - b * (d * i - f * g) + c * (d * h - e * g);
    float over = fabsf(whole) > 1e-30f ? 1.0f / whole : 0.0f;
    float found[9] = {
        (e * i - f * h) * over, (c * h - b * i) * over, (b * f - c * e) * over,
        (f * g - d * i) * over, (a * i - c * g) * over, (c * d - a * f) * over,
        (d * h - e * g) * over, (b * g - a * h) * over, (a * e - b * d) * over,
    };
    memcpy(into, found, sizeof found);
}

static void buffer_unref(Buffer *buffer) {
    if (!g_atomic_int_dec_and_test(&buffer->refs)) return;
    if (buffer->texture || buffer->framebuffer) {
        gdk_gl_context_make_current(buffer->context);
        if (buffer->framebuffer) glDeleteFramebuffers(1, &buffer->framebuffer);
        if (buffer->texture) glDeleteTextures(1, &buffer->texture);
    }
    g_object_unref(buffer->context);
    g_free(buffer);
}

static gboolean buffer_done_here(gpointer raw) {
    Buffer *buffer = raw;
    g_atomic_int_set(&buffer->busy, 0);
    buffer_unref(buffer);
    return G_SOURCE_REMOVE;
}

/// GTK may let go of a picture on any thread; a context is only ever used on GTK's own.
static void buffer_done(gpointer raw) { g_main_context_invoke(NULL, buffer_done_here, raw); }

TailscodeModelStage *tailscode_model_stage_new(GdkDisplay *display) {
    GError *error = NULL;
    GdkGLContext *context = gdk_display_create_gl_context(display, &error);
    if (context) {
        gdk_gl_context_realize(context, &error);
    }
    if (error) {
        g_warning("model stage: %s", error->message);
        g_clear_error(&error);
        g_clear_object(&context);
        return NULL;
    }
    if (!context) return NULL;
    gdk_gl_context_make_current(context);
    TailscodeModelStage *stage = g_new0(TailscodeModelStage, 1);
    stage->context = context;
    stage->pictures = g_array_new(FALSE, FALSE, sizeof(GLuint));
    stage->materials = g_array_new(FALSE, FALSE, sizeof(TailscodeModelMaterial));
    stage->meshes = g_array_new(FALSE, FALSE, sizeof(Mesh));
    stage->program = program(vertex_words, fragment_words);
    stage->shadow_program = program(shadow_vertex_words, shadow_fragment_words);
    if (!stage->program || !stage->shadow_program) {
        tailscode_model_stage_free(stage);
        return NULL;
    }
    const guint8 white[4] = {255, 255, 255, 255};
    glGenTextures(1, &stage->blank);
    glBindTexture(GL_TEXTURE_2D, stage->blank);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, 1, 1, 0, GL_RGBA, GL_UNSIGNED_BYTE, white);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);

    glGenTextures(1, &stage->shadow_texture);
    glBindTexture(GL_TEXTURE_2D, stage->shadow_texture);
    glTexImage2D(
        GL_TEXTURE_2D, 0, GL_DEPTH_COMPONENT24, SHADOW, SHADOW, 0, GL_DEPTH_COMPONENT, GL_UNSIGNED_INT, NULL);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    glGenSamplers(1, &stage->shadow_sampler);
    glSamplerParameteri(stage->shadow_sampler, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glSamplerParameteri(stage->shadow_sampler, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glSamplerParameteri(stage->shadow_sampler, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glSamplerParameteri(stage->shadow_sampler, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    glSamplerParameteri(stage->shadow_sampler, GL_TEXTURE_COMPARE_MODE, GL_COMPARE_REF_TO_TEXTURE);
    glSamplerParameteri(stage->shadow_sampler, GL_TEXTURE_COMPARE_FUNC, GL_LEQUAL);
    glGenFramebuffers(1, &stage->shadow_framebuffer);
    glBindFramebuffer(GL_FRAMEBUFFER, stage->shadow_framebuffer);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_TEXTURE_2D, stage->shadow_texture, 0);
    const GLenum none = GL_NONE;
    glDrawBuffers(1, &none);
    glReadBuffer(GL_NONE);
    glBindFramebuffer(GL_FRAMEBUFFER, 0);
    glGenFramebuffers(1, &stage->sample_framebuffer);
    stage->is_shadow_stale = 1;
    gdk_gl_context_clear_current();
    return stage;
}

void tailscode_model_stage_free(TailscodeModelStage *stage) {
    if (!stage) return;
    gdk_gl_context_make_current(stage->context);
    for (guint index = 0; index < stage->meshes->len; index++) {
        Mesh *mesh = &g_array_index(stage->meshes, Mesh, index);
        glDeleteVertexArrays(1, &mesh->array);
        glDeleteBuffers(1, &mesh->corners);
        glDeleteBuffers(1, &mesh->indices);
    }
    if (stage->pictures->len) glDeleteTextures((GLsizei)stage->pictures->len, (GLuint *)stage->pictures->data);
    if (stage->blank) glDeleteTextures(1, &stage->blank);
    if (stage->shadow_texture) glDeleteTextures(1, &stage->shadow_texture);
    if (stage->shadow_sampler) glDeleteSamplers(1, &stage->shadow_sampler);
    if (stage->shadow_framebuffer) glDeleteFramebuffers(1, &stage->shadow_framebuffer);
    if (stage->sample_framebuffer) glDeleteFramebuffers(1, &stage->sample_framebuffer);
    if (stage->sample_colour) glDeleteRenderbuffers(1, &stage->sample_colour);
    if (stage->sample_depth) glDeleteRenderbuffers(1, &stage->sample_depth);
    if (stage->program) glDeleteProgram(stage->program);
    if (stage->shadow_program) glDeleteProgram(stage->shadow_program);
    for (int index = 0; index < BUFFERS; index++) {
        if (stage->buffers[index]) buffer_unref(stage->buffers[index]);
    }
    gdk_gl_context_clear_current();
    g_array_free(stage->pictures, TRUE);
    g_array_free(stage->materials, TRUE);
    g_array_free(stage->meshes, TRUE);
    g_free(stage->items);
    g_object_unref(stage->context);
    g_free(stage);
}

GdkTexture *tailscode_model_picture(const void *bytes, size_t length) {
    if (!bytes || !length) return NULL;
    GBytes *held = g_bytes_new(bytes, length);
    GdkTexture *texture = gdk_texture_new_from_bytes(held, NULL);
    g_bytes_unref(held);
    return texture;
}

int tailscode_model_stage_add_picture(TailscodeModelStage *stage, GdkTexture *picture, int is_colour) {
    GLuint texture = 0;
    if (picture) {
        int width = gdk_texture_get_width(picture), height = gdk_texture_get_height(picture);
        gsize stride = (gsize)width * 4;
        guint8 *pixels = g_try_malloc(stride * (gsize)height);
        if (!pixels) return -1;
        GdkTextureDownloader *downloader = gdk_texture_downloader_new(picture);
        gdk_texture_downloader_set_format(downloader, GDK_MEMORY_R8G8B8A8);
        gdk_texture_downloader_download_into(downloader, pixels, stride);
        gdk_texture_downloader_free(downloader);
        gdk_gl_context_make_current(stage->context);
        GLint most = 4096;
        glGetIntegerv(GL_MAX_TEXTURE_SIZE, &most);
        if (width <= most && height <= most) {
            glGenTextures(1, &texture);
            glBindTexture(GL_TEXTURE_2D, texture);
            glPixelStorei(GL_UNPACK_ALIGNMENT, 4);
            glTexImage2D(
                GL_TEXTURE_2D, 0, is_colour ? GL_SRGB8_ALPHA8 : GL_RGBA8, width, height, 0, GL_RGBA, GL_UNSIGNED_BYTE,
                pixels);
            glGenerateMipmap(GL_TEXTURE_2D);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR_MIPMAP_LINEAR);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
            if (epoxy_has_gl_extension("GL_EXT_texture_filter_anisotropic")) {
                glTexParameterf(GL_TEXTURE_2D, GL_TEXTURE_MAX_ANISOTROPY_EXT, 8);
            }
        }
        g_free(pixels);
    }
    if (!texture) return -1;
    g_array_append_val(stage->pictures, texture);
    return (int)stage->pictures->len - 1;
}

int tailscode_model_stage_add_material(TailscodeModelStage *stage, const TailscodeModelMaterial *material) {
    g_array_append_vals(stage->materials, material, 1);
    return (int)stage->materials->len - 1;
}

int tailscode_model_stage_add_mesh(
    TailscodeModelStage *stage, const float *corners, int corner_count, const uint32_t *indices, int index_count,
    int material) {
    if (corner_count <= 0 || index_count <= 0) return -1;
    gdk_gl_context_make_current(stage->context);
    Mesh mesh = {.count = index_count, .material = material};
    float low[3] = {INFINITY, INFINITY, INFINITY}, high[3] = {-INFINITY, -INFINITY, -INFINITY};
    for (int corner = 0; corner < corner_count; corner++) {
        for (int axis = 0; axis < 3; axis++) {
            float value = corners[corner * TAILSCODE_MODEL_CORNER + axis];
            low[axis] = fminf(low[axis], value);
            high[axis] = fmaxf(high[axis], value);
        }
    }
    for (int axis = 0; axis < 3; axis++) mesh.middle[axis] = (low[axis] + high[axis]) / 2;
    const GLsizei stride = TAILSCODE_MODEL_CORNER * sizeof(float);
    glGenVertexArrays(1, &mesh.array);
    glBindVertexArray(mesh.array);
    glGenBuffers(1, &mesh.corners);
    glBindBuffer(GL_ARRAY_BUFFER, mesh.corners);
    glBufferData(GL_ARRAY_BUFFER, (GLsizeiptr)corner_count * stride, corners, GL_STATIC_DRAW);
    glGenBuffers(1, &mesh.indices);
    glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, mesh.indices);
    glBufferData(GL_ELEMENT_ARRAY_BUFFER, (GLsizeiptr)index_count * (GLsizeiptr)sizeof(uint32_t), indices, GL_STATIC_DRAW);
    glEnableVertexAttribArray(0);
    glVertexAttribPointer(0, 3, GL_FLOAT, GL_FALSE, stride, (void *)0);
    glEnableVertexAttribArray(1);
    glVertexAttribPointer(1, 3, GL_FLOAT, GL_FALSE, stride, (void *)(3 * sizeof(float)));
    glEnableVertexAttribArray(2);
    glVertexAttribPointer(2, 2, GL_FLOAT, GL_FALSE, stride, (void *)(6 * sizeof(float)));
    glEnableVertexAttribArray(3);
    glVertexAttribPointer(3, 4, GL_UNSIGNED_BYTE, GL_TRUE, stride, (void *)(8 * sizeof(float)));
    glBindVertexArray(0);
    g_array_append_val(stage->meshes, mesh);
    return (int)stage->meshes->len - 1;
}

void tailscode_model_stage_move_mesh(TailscodeModelStage *stage, int number, const float *corners, int corner_count) {
    if (number < 0 || number >= (int)stage->meshes->len) return;
    gdk_gl_context_make_current(stage->context);
    glBindVertexArray(0);
    glBindBuffer(GL_ARRAY_BUFFER, g_array_index(stage->meshes, Mesh, number).corners);
    glBufferSubData(
        GL_ARRAY_BUFFER, 0, (GLsizeiptr)corner_count * TAILSCODE_MODEL_CORNER * (GLsizeiptr)sizeof(float), corners);
    stage->is_shadow_stale = 1;
}

void tailscode_model_stage_set_light(TailscodeModelStage *stage, const TailscodeModelLight *light) {
    stage->light = *light;
    stage->is_shadow_stale = 1;
}

void tailscode_model_stage_set_items(TailscodeModelStage *stage, const TailscodeModelItem *items, int count) {
    g_free(stage->items);
    stage->items = g_memdup2(items, sizeof(TailscodeModelItem) * (gsize)count);
    stage->item_count = count;
    stage->is_shadow_stale = 1;
}

static const Mesh *mesh_of(TailscodeModelStage *stage, const TailscodeModelItem *item) {
    if (item->mesh < 0 || item->mesh >= (int)stage->meshes->len) return NULL;
    return &g_array_index(stage->meshes, Mesh, item->mesh);
}

static const TailscodeModelMaterial *material_of(TailscodeModelStage *stage, const Mesh *mesh) {
    static const TailscodeModelMaterial plain = {
        .colour = {0.8f, 0.8f, 0.8f, 1}, .rough = 0.5f, .normal_depth = 1, .colour_picture = -1,
        .surface_picture = -1, .normal_picture = -1, .glow_picture = -1, .is_two_sided = 1,
    };
    if (mesh->material < 0 || mesh->material >= (int)stage->materials->len) return &plain;
    return &g_array_index(stage->materials, TailscodeModelMaterial, mesh->material);
}

/// What the key lamp sees, for the shadows it throws.
static void draw_shadow(TailscodeModelStage *stage) {
    const TailscodeModelLight *light = &stage->light;
    float back[3], right[3], up[3];
    for (int axis = 0; axis < 3; axis++) back[axis] = light->lamps[0].place[axis] - light->middle[axis];
    float far = sqrtf(dot(back, back));
    if (far <= 0 || light->reach <= 0 || light->lamps[0].light[3] <= 0) return;
    for (int axis = 0; axis < 3; axis++) back[axis] /= far;
    float level = sqrtf(back[0] * back[0] + back[2] * back[2]);
    right[0] = level > 1e-4f ? back[2] / level : 1;
    right[1] = 0;
    right[2] = level > 1e-4f ? -back[0] / level : 0;
    up[0] = back[1] * right[2];
    up[1] = back[2] * right[0] - back[0] * right[2];
    up[2] = -back[1] * right[0];
    float seen[16], lens[16];
    look_from(light->lamps[0].place, right, up, back, seen);
    float share = fminf(light->reach * 1.08f / far, 0.98f);
    perspective(2 * asinf(share), 1, fmaxf(far - light->reach * 1.1f, far * 0.02f), far + light->reach * 1.1f, lens);
    multiply(lens, seen, stage->shadow_view);
    stage->shadow_lens[0] = (lens[10] - 1) / 2;
    stage->shadow_lens[1] = lens[14] / 2;
    stage->shadow_lens[2] = lens[0];
    stage->shadow_lens[3] = fmaxf(far - light->reach, far * 0.02f);
    glBindFramebuffer(GL_FRAMEBUFFER, stage->shadow_framebuffer);
    glViewport(0, 0, SHADOW, SHADOW);
    glEnable(GL_DEPTH_TEST);
    glDepthMask(GL_TRUE);
    glDisable(GL_BLEND);
    glDisable(GL_CULL_FACE);
    glClear(GL_DEPTH_BUFFER_BIT);
    glUseProgram(stage->shadow_program);
    glUniformMatrix4fv(glGetUniformLocation(stage->shadow_program, "view"), 1, GL_FALSE, stage->shadow_view);
    GLint place = glGetUniformLocation(stage->shadow_program, "place");
    for (int index = 0; index < stage->item_count; index++) {
        const Mesh *mesh = mesh_of(stage, &stage->items[index]);
        if (!mesh || material_of(stage, mesh)->is_clear) continue;
        glUniformMatrix4fv(place, 1, GL_FALSE, stage->items[index].place);
        glBindVertexArray(mesh->array);
        glDrawElements(GL_TRIANGLES, mesh->count, GL_UNSIGNED_INT, NULL);
    }
    stage->is_shadow_stale = 0;
}

static void wear(TailscodeModelStage *stage, int unit, int picture, const char *name) {
    glActiveTexture(GL_TEXTURE0 + (GLenum)unit);
    gboolean has = picture >= 0 && picture < (int)stage->pictures->len;
    glBindTexture(GL_TEXTURE_2D, has ? g_array_index(stage->pictures, GLuint, picture) : stage->blank);
    glUniform1i(glGetUniformLocation(stage->program, name), unit);
}

static void draw_item(TailscodeModelStage *stage, const TailscodeModelItem *item, const TailscodeModelLook *look) {
    const Mesh *mesh = mesh_of(stage, item);
    if (!mesh) return;
    const TailscodeModelMaterial *material = material_of(stage, mesh);
    GLuint program = stage->program;
    float turn[9];
    facing_of(item->place, turn);
    glUniformMatrix4fv(glGetUniformLocation(program, "place"), 1, GL_FALSE, item->place);
    glUniformMatrix3fv(glGetUniformLocation(program, "turn"), 1, GL_FALSE, turn);
    glUniform4fv(glGetUniformLocation(program, "colour"), 1, material->colour);
    glUniform3fv(glGetUniformLocation(program, "glow"), 1, material->glow);
    glUniform1f(glGetUniformLocation(program, "metal"), material->metal);
    glUniform1f(glGetUniformLocation(program, "rough"), material->rough);
    glUniform1f(glGetUniformLocation(program, "depth"), material->normal_depth);
    glUniform1f(glGetUniformLocation(program, "cutoff"), material->cutoff);
    glUniform1i(glGetUniformLocation(program, "clear"), material->is_clear);
    glUniform1i(glGetUniformLocation(program, "has_normal"), material->normal_picture >= 0);
    wear(stage, 0, material->colour_picture, "colour_picture");
    wear(stage, 1, material->surface_picture, "surface_picture");
    wear(stage, 2, material->normal_picture, "normal_picture");
    wear(stage, 3, material->glow_picture, "glow_picture");
    float marked = item->part == look->lit_part && item->part >= 0 ? 1.0f : 0.0f;
    for (int index = 0; index < look->named_count; index++) {
        if (look->named_parts[index] == item->part) marked = fmaxf(marked, 0.72f);
    }
    glUniform1f(glGetUniformLocation(program, "marked"), marked);
    const float *m = item->place;
    float whole = m[0] * (m[5] * m[10] - m[9] * m[6]) - m[4] * (m[1] * m[10] - m[9] * m[2]) +
                  m[8] * (m[1] * m[6] - m[5] * m[2]);
    glFrontFace(whole < 0 ? GL_CCW : GL_CW);
    if (material->is_two_sided) {
        glDisable(GL_CULL_FACE);
    } else {
        glEnable(GL_CULL_FACE);
    }
    glBindVertexArray(mesh->array);
    glDrawElements(GL_TRIANGLES, mesh->count, GL_UNSIGNED_INT, NULL);
    glFrontFace(GL_CCW);
}

static int farther_first(const void *one, const void *two) {
    float a = ((const Order *)one)->far, b = ((const Order *)two)->far;
    return a < b ? 1 : a > b ? -1 : 0;
}

static Buffer *free_buffer(TailscodeModelStage *stage, int width, int height) {
    for (int index = 0; index < BUFFERS; index++) {
        Buffer *buffer = stage->buffers[index];
        if (buffer && g_atomic_int_get(&buffer->busy)) continue;
        if (buffer && buffer->width == width && buffer->height == height) return buffer;
        if (buffer) buffer_unref(buffer);
        gdk_gl_context_make_current(stage->context);
        buffer = g_new0(Buffer, 1);
        buffer->refs = 1;
        buffer->context = g_object_ref(stage->context);
        buffer->width = width;
        buffer->height = height;
        glGenTextures(1, &buffer->texture);
        glBindTexture(GL_TEXTURE_2D, buffer->texture);
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, width, height, 0, GL_RGBA, GL_UNSIGNED_BYTE, NULL);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
        glGenFramebuffers(1, &buffer->framebuffer);
        glBindFramebuffer(GL_FRAMEBUFFER, buffer->framebuffer);
        glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, buffer->texture, 0);
        stage->buffers[index] = buffer;
        return buffer;
    }
    return NULL;
}

static void size_samples(TailscodeModelStage *stage, int width, int height) {
    glBindFramebuffer(GL_FRAMEBUFFER, stage->sample_framebuffer);
    if (stage->sample_width == width && stage->sample_height == height) return;
    if (!stage->sample_colour) glGenRenderbuffers(1, &stage->sample_colour);
    if (!stage->sample_depth) glGenRenderbuffers(1, &stage->sample_depth);
    glBindRenderbuffer(GL_RENDERBUFFER, stage->sample_colour);
    glRenderbufferStorageMultisample(GL_RENDERBUFFER, SAMPLES, GL_RGBA8, width, height);
    glBindRenderbuffer(GL_RENDERBUFFER, stage->sample_depth);
    glRenderbufferStorageMultisample(GL_RENDERBUFFER, SAMPLES, GL_DEPTH_COMPONENT24, width, height);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, stage->sample_colour);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_RENDERBUFFER, stage->sample_depth);
    stage->sample_width = width;
    stage->sample_height = height;
}

/// Tells the shader of the lamps and the film.
static void light_with(GLuint program, const TailscodeModelLight *light) {
    float place[TAILSCODE_MODEL_LAMPS][4], shines[TAILSCODE_MODEL_LAMPS][4], facing[TAILSCODE_MODEL_LAMPS][4];
    float cone[TAILSCODE_MODEL_LAMPS][2];
    for (int index = 0; index < TAILSCODE_MODEL_LAMPS; index++) {
        memcpy(place[index], light->lamps[index].place, sizeof place[index]);
        memcpy(shines[index], light->lamps[index].light, sizeof shines[index]);
        memcpy(facing[index], light->lamps[index].facing, sizeof facing[index]);
        memcpy(cone[index], light->lamps[index].cone, sizeof cone[index]);
    }
    glUniform4fv(glGetUniformLocation(program, "lamp_place"), TAILSCODE_MODEL_LAMPS, &place[0][0]);
    glUniform4fv(glGetUniformLocation(program, "lamp_light"), TAILSCODE_MODEL_LAMPS, &shines[0][0]);
    glUniform4fv(glGetUniformLocation(program, "lamp_facing"), TAILSCODE_MODEL_LAMPS, &facing[0][0]);
    glUniform2fv(glGetUniformLocation(program, "lamp_cone"), TAILSCODE_MODEL_LAMPS, &cone[0][0]);
    glUniform1i(glGetUniformLocation(program, "lamp_count"), light->lamp_count);
    glUniform1f(glGetUniformLocation(program, "gain"), light->gain);
    glUniformMatrix3fv(glGetUniformLocation(program, "film_into"), 1, GL_TRUE, light->film_into);
    glUniformMatrix3fv(glGetUniformLocation(program, "film_back"), 1, GL_TRUE, light->film_back);
    glUniform1fv(glGetUniformLocation(program, "film_curve"), 7, light->film_curve);
    glUniform1i(glGetUniformLocation(program, "is_film_plain"), light->is_film_plain);
}

GdkTexture *tailscode_model_stage_draw(
    TailscodeModelStage *stage, const TailscodeModelLook *look, int width, int height) {
    if (width <= 0 || height <= 0) return NULL;
    gdk_gl_context_make_current(stage->context);
    Buffer *buffer = free_buffer(stage, width, height);
    if (!buffer) return NULL;
    if (stage->is_shadow_stale) draw_shadow(stage);
    size_samples(stage, width, height);
    glViewport(0, 0, width, height);
    glDepthMask(GL_TRUE);
    glClearColor(look->backdrop[0], look->backdrop[1], look->backdrop[2], look->backdrop[3]);
    glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);
    glEnable(GL_DEPTH_TEST);
    glDepthFunc(GL_LEQUAL);
    glDisable(GL_BLEND);

    float back[3], seen[16], lens[16], view[16];
    for (int axis = 0; axis < 3; axis++) back[axis] = look->eye[axis] - look->target[axis];
    float far = sqrtf(dot(back, back));
    for (int axis = 0; axis < 3; axis++) back[axis] /= far;
    look_from(look->eye, look->right, look->up, back, seen);
    perspective(look->angle, (float)width / (float)height, look->nearest, look->farthest, lens);
    lens[5] = -lens[5];
    multiply(lens, seen, view);

    GLuint program = stage->program;
    const TailscodeModelLight *light = &stage->light;
    glUseProgram(program);
    glUniformMatrix4fv(glGetUniformLocation(program, "view"), 1, GL_FALSE, view);
    glUniform3fv(glGetUniformLocation(program, "eye"), 1, look->eye);
    light_with(program, light);
    glUniform4fv(glGetUniformLocation(program, "lens"), 1, stage->shadow_lens);
    glUniform3fv(glGetUniformLocation(program, "room"), 1, light->room);
    glUniform3fv(glGetUniformLocation(program, "middle"), 1, light->middle);
    glUniform1f(glGetUniformLocation(program, "reach"), light->reach);
    glUniformMatrix4fv(glGetUniformLocation(program, "shadow_view"), 1, GL_FALSE, stage->shadow_view);
    glUniform3fv(glGetUniformLocation(program, "accent"), 1, look->accent);
    glActiveTexture(GL_TEXTURE4);
    glBindTexture(GL_TEXTURE_2D, stage->shadow_texture);
    glUniform1i(glGetUniformLocation(program, "shadow"), 4);
    glActiveTexture(GL_TEXTURE5);
    glBindTexture(GL_TEXTURE_2D, stage->shadow_texture);
    glBindSampler(5, stage->shadow_sampler);
    glUniform1i(glGetUniformLocation(program, "shadow_edge"), 5);

    Order *clear = g_new(Order, stage->item_count > 0 ? stage->item_count : 1);
    int clear_count = 0;
    for (int index = 0; index < stage->item_count; index++) {
        const TailscodeModelItem *item = &stage->items[index];
        const Mesh *mesh = mesh_of(stage, item);
        if (!mesh) continue;
        if (!material_of(stage, mesh)->is_clear) {
            draw_item(stage, item, look);
            continue;
        }
        float away[3];
        for (int axis = 0; axis < 3; axis++) {
            away[axis] = item->place[axis] * mesh->middle[0] + item->place[4 + axis] * mesh->middle[1] +
                         item->place[8 + axis] * mesh->middle[2] + item->place[12 + axis] - look->eye[axis];
        }
        clear[clear_count++] = (Order){.item = index, .far = dot(away, away)};
    }
    if (clear_count) {
        qsort(clear, (size_t)clear_count, sizeof(Order), farther_first);
        glEnable(GL_BLEND);
        glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
        glDepthMask(GL_FALSE);
        for (int index = 0; index < clear_count; index++) draw_item(stage, &stage->items[clear[index].item], look);
        glDepthMask(GL_TRUE);
        glDisable(GL_BLEND);
    }
    g_free(clear);
    glBindVertexArray(0);

    glBindFramebuffer(GL_READ_FRAMEBUFFER, stage->sample_framebuffer);
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, buffer->framebuffer);
    glBlitFramebuffer(0, 0, width, height, 0, 0, width, height, GL_COLOR_BUFFER_BIT, GL_NEAREST);
    glBindFramebuffer(GL_FRAMEBUFFER, 0);

    GdkGLTextureBuilder *builder = gdk_gl_texture_builder_new();
    gdk_gl_texture_builder_set_context(builder, stage->context);
    gdk_gl_texture_builder_set_id(builder, buffer->texture);
    gdk_gl_texture_builder_set_width(builder, width);
    gdk_gl_texture_builder_set_height(builder, height);
    gdk_gl_texture_builder_set_format(builder, GDK_MEMORY_R8G8B8A8_PREMULTIPLIED);
    GLsync fence = glFenceSync(GL_SYNC_GPU_COMMANDS_COMPLETE, 0);
    gdk_gl_texture_builder_set_sync(builder, fence);
    glFlush();
    g_atomic_int_set(&buffer->busy, 1);
    g_atomic_int_inc(&buffer->refs);
    GdkTexture *texture = gdk_gl_texture_builder_build(builder, buffer_done, buffer);
    g_object_unref(builder);
    gdk_gl_context_clear_current();
    return texture;
}
