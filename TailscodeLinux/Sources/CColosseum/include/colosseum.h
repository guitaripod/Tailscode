#ifndef TAILSCODE_COLOSSEUM_H
#define TAILSCODE_COLOSSEUM_H

#include <stdint.h>

/// The Colosseum's OpenGL side: it runs the passes `ColosseumFrame` lists and knows nothing of what
/// they show. Every call belongs to the thread that opened the context.
typedef struct TailscodeColosseum TailscodeColosseum;

/// What a texture holds: eight bits a channel, half floats for light, or one channel.
enum {
    TAILSCODE_COLOSSEUM_RGBA8 = 0,
    TAILSCODE_COLOSSEUM_RGBA16F = 1,
    TAILSCODE_COLOSSEUM_RG8 = 2,
};

/// One pass: the texture it draws into (`0` the frame itself), whether it starts from `color`, and
/// its batches. A pass of `kind` 1 fills outlines instead, its `first` and `count` naming fills, at
/// four samples a pixel, and resolves them into its target; 2 draws figures the same way, the near ones
/// hiding the far ones, its `first` and `count` naming draws; 3 lays them flat; and 4 makes its target's
/// smaller copies anew.
typedef struct {
    int32_t target;
    int32_t kind;
    int32_t clears;
    int32_t first;
    int32_t count;
    float color[4];
    int32_t scissor[4];
} TailscodeColosseumPass;

/// One instanced draw: the program, how it blends (0 replaces, 1 over, 2 adds), the buffer its
/// quads come from (`0` this frame's own), which of them, how many vertices each takes, and the
/// textures it reads.
typedef struct {
    int32_t program;
    int32_t blend;
    int32_t buffer;
    int32_t first;
    int32_t count;
    int32_t vertices;
    int32_t textures[3];
} TailscodeColosseumBatch;

/// One step of filling an outline: a fan counted into the stencil, a mark folded into its top bit,
/// or the colour laid down.
typedef struct {
    int32_t step;
    int32_t start;
    int32_t count;
    float color[4];
} TailscodeColosseumFill;

/// One figure drawn once: its program, which mold, which of the mold's indices, where its bones begin
/// among the frame's, the textures it reads, and sixteen numbers of its own.
typedef struct {
    int32_t program;
    int32_t mold;
    int32_t first;
    int32_t count;
    int32_t bones;
    int32_t textures[3];
    float color[4];
    float m[4];
    float a[4];
    float b[4];
} TailscodeColosseumDraw;

/// Everything one frame draws. Quads are twenty floats each, and a bone is three rows of four.
typedef struct {
    const float *uniforms;
    int32_t uniform_count;
    const float *quads;
    int32_t quad_count;
    const TailscodeColosseumPass *passes;
    int32_t pass_count;
    const TailscodeColosseumBatch *batches;
    int32_t batch_count;
    const float *points;
    int32_t point_count;
    const TailscodeColosseumFill *fills;
    int32_t fill_count;
    const float *bones;
    int32_t bone_rows;
    const TailscodeColosseumDraw *draws;
    int32_t draw_count;
} TailscodeColosseumFrame;

/// Opens a context of its own on `display` (an `EGLDisplay`), or with none on the first GPU the
/// machine offers, and makes it current on the calling thread. `NULL` when the machine has no
/// OpenGL 3.3, with the reason in `error`.
TailscodeColosseum *tailscode_colosseum_open(void *display, const char **error);
void tailscode_colosseum_close(TailscodeColosseum *stage);
/// The name of what draws, and whether it is the processor pretending to be a GPU.
const char *tailscode_colosseum_renderer(TailscodeColosseum *stage);
int tailscode_colosseum_is_software(TailscodeColosseum *stage);

/// Hands the whole sources of program `index` to the driver, which may build several at once.
void tailscode_colosseum_program(TailscodeColosseum *stage, int index, const char *vertex, const char *fragment);
/// Waits for program `index` to be built; `0` with the reason in `log` when its sources were refused.
int tailscode_colosseum_ready(TailscodeColosseum *stage, int index, char *log, int size);

/// Makes texture `slot` ready to draw into at a size, keeping it when it already is; with `shrinks` it has
/// smaller copies of itself.
int tailscode_colosseum_target(TailscodeColosseum *stage, int slot, int width, int height, int format, int shrinks);
/// Lays a picture `columns` by `rows` at a place of the sheet in texture `slot`, `width` by `height`, which is made with
/// the first of them and has no smaller copies. A pixel is `depth` bytes, four or two.
int tailscode_colosseum_part(
    TailscodeColosseum *stage, int slot, int width, int height, int x, int y, int columns, int rows, int depth, const void *pixels);

/// Lays `rows` rows of a picture `width` by `height` in texture `slot` from `row` down, making it with the
/// first of them, and its smaller copies when it `ends` with these.
int tailscode_colosseum_picture(
    TailscodeColosseum *stage, int slot, int width, int height, int row, int rows, const void *pixels, int ends);
/// Keeps a figure's skin: corners of 24 bytes each, and indices of two.
void tailscode_colosseum_mold(
    TailscodeColosseum *stage, int slot, const void *corners, int corner_bytes, const void *triangles, int triangle_bytes);
/// The framebuffer that draws into texture `slot`; 0 when it was never readied for it.
unsigned tailscode_colosseum_framebuffer(TailscodeColosseum *stage, int slot);
/// Replaces a part of texture `slot`, which has to be there already, with tightly packed pixels.
int tailscode_colosseum_patch(
    TailscodeColosseum *stage, int slot, int x, int y, int width, int height, const void *pixels);
void tailscode_colosseum_drop(TailscodeColosseum *stage, int slot);
/// Fills buffer `slot` with quads that outlive a frame.
void tailscode_colosseum_buffer(TailscodeColosseum *stage, int slot, const float *quads, int count);

/// Draws `frame` into `framebuffer`, a GL name, `width` by `height` pixels.
void tailscode_colosseum_draw(
    TailscodeColosseum *stage, const TailscodeColosseumFrame *frame, unsigned framebuffer, int width, int height);
/// Waits for everything drawn so far without spinning the processor.
void tailscode_colosseum_finish(TailscodeColosseum *stage);
/// Reads texture `slot` back as RGBA, top row first.
int tailscode_colosseum_read(TailscodeColosseum *stage, int slot, uint8_t *pixels);
/// The GPU's own nanoseconds for the frames measured since the last ask, and how many.
int64_t tailscode_colosseum_gpu_time(TailscodeColosseum *stage, int *frames);
/// Writes an RGBA picture as a PNG; `0` when it could not be written.
int tailscode_colosseum_png(const char *path, const uint8_t *pixels, int width, int height);

/// Whoever sets the Colosseum's type: Pango with a font map of its own, so it may live on any one
/// thread.
typedef struct TailscodeScribe TailscodeScribe;

/// Words in one ink (`0xRRGGBBAA`) and one cut: `weight` as CSS counts it, `mono` for code.
typedef struct {
    const char *text;
    uint32_t ink;
    int32_t weight;
    int32_t mono;
} TailscodeScribeRun;

/// One inscription: its runs set at `size` in a column `width` wide and cut past `lines` lines.
/// `alignment` is 0 leading, 1 centred, 2 trailing.
typedef struct {
    const TailscodeScribeRun *runs;
    int32_t run_count;
    int32_t lines;
    int32_t alignment;
    int32_t edged;
    double size;
    double width;
    double tracking;
} TailscodeScribeLine;

typedef struct {
    double width;
    double height;
    int32_t lines;
    int32_t cut;
} TailscodeScribeMeasure;

TailscodeScribe *tailscode_scribe_new(const char *family, const char *mono);
void tailscode_scribe_free(TailscodeScribe *scribe);
TailscodeScribeMeasure tailscode_scribe_measure(TailscodeScribe *scribe, const TailscodeScribeLine *line);
/// Draws a line as premultiplied RGBA, tightly packed, its corner `pad` pixels in.
int tailscode_scribe_draw(
    TailscodeScribe *scribe, const TailscodeScribeLine *line, int width, int height, double scale, int pad,
    uint8_t *pixels);

#endif
