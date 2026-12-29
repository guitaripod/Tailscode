#ifndef TAILSCODE_MODELSTAGE_H
#define TAILSCODE_MODELSTAGE_H

#include <gtk/gtk.h>

/// Draws a 3D model on the graphics card and hands each view of it to GTK as a picture. It belongs
/// to no widget, so a chat row that is built again keeps the model that was in it. Everything here
/// is called on GTK's own thread.
typedef struct TailscodeModelStage TailscodeModelStage;

/// Nine floats a corner: where it is, which way its surface faces, where it is on its picture, and
/// its own colour as four bytes in the last.
#define TAILSCODE_MODEL_CORNER 9

typedef struct {
    float colour[4];
    float glow[3];
    float metal;
    float rough;
    float normal_depth;
    float cutoff;
    int colour_picture;
    int surface_picture;
    int normal_picture;
    int glow_picture;
    int is_clear;
    int is_two_sided;
} TailscodeModelMaterial;

typedef struct {
    int mesh;
    int part;
    float place[16];
} TailscodeModelItem;

typedef struct {
    float eye[3];
    float right[3];
    float up[3];
    float target[3];
    float angle;
    float nearest;
    float farthest;
    int lit_part;
    const int *named_parts;
    int named_count;
    float accent[3];
    float backdrop[4];
} TailscodeModelLook;

/// The lamps a stage has room for.
#define TAILSCODE_MODEL_LAMPS 6

/// One lamp: where it is and how wide, its light and whether it throws the shadows, which way it
/// faces and whether that matters, and the cosines of the angles its cone ends and is whole at.
typedef struct {
    float place[4];
    float light[4];
    float facing[4];
    float cone[2];
} TailscodeModelLamp;

/// The lamps and the room that light it, and the film that turns the light into colour
/// (`Model3DFilm`): two mixes of three rows each and a curve, which a plain one has none of.
typedef struct {
    TailscodeModelLamp lamps[TAILSCODE_MODEL_LAMPS];
    int lamp_count;
    float room[3];
    float gain;
    float middle[3];
    float reach;
    float film_into[9];
    float film_back[9];
    float film_curve[7];
    int is_film_plain;
} TailscodeModelLight;

/// NULL on a machine that cannot draw with OpenGL.
TailscodeModelStage *tailscode_model_stage_new(GdkDisplay *display);
void tailscode_model_stage_free(TailscodeModelStage *stage);

/// The bytes of a PNG or a JPEG as pixels, read on any thread. Free it with g_object_unref.
GdkTexture *tailscode_model_picture(const void *bytes, size_t length);

/// Each answers the number the thing is known by from then on, or -1.
int tailscode_model_stage_add_picture(TailscodeModelStage *stage, GdkTexture *picture, int is_colour);
int tailscode_model_stage_add_material(TailscodeModelStage *stage, const TailscodeModelMaterial *material);
int tailscode_model_stage_add_mesh(
    TailscodeModelStage *stage, const float *corners, int corner_count, const uint32_t *indices, int index_count,
    int material);

/// The same corners somewhere else, for a figure whose bones have moved.
void tailscode_model_stage_move_mesh(TailscodeModelStage *stage, int mesh, const float *corners, int corner_count);

void tailscode_model_stage_set_light(TailscodeModelStage *stage, const TailscodeModelLight *light);
/// Where everything stands, copied. Again for every moment of an animation.
void tailscode_model_stage_set_items(TailscodeModelStage *stage, const TailscodeModelItem *items, int count);

/// One view of it, clear where nothing is, for the caller to unref; NULL while every buffer is still
/// on the screen.
GdkTexture *tailscode_model_stage_draw(
    TailscodeModelStage *stage, const TailscodeModelLook *look, int width, int height);

#endif
