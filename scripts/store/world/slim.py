"""Keeps small copies of the pictures the world is dressed in, for views from across the water, and points the world at them."""
import os

import bpy


def slim(folder, most=1024):
    os.makedirs(folder, exist_ok=True)
    for image in bpy.data.images:
        if image.source != "FILE" or max(image.size) <= most and not image.is_float: continue
        path = bpy.path.abspath(image.filepath)
        small = os.path.join(folder, f"{os.path.splitext(os.path.basename(path))[0]}.png")
        if not os.path.exists(small):
            space = image.colorspace_settings.name
            side = most / max(max(image.size), most)
            image.scale(max(1, round(image.size[0] * side)), max(1, round(image.size[1] * side)))
            image.filepath_raw, image.file_format = small, "PNG"
            image.save()
            image.colorspace_settings.name = space
        image["whole"] = path
        image.filepath = small
        image.reload()
        image.buffers_free()


def whole():
    """Gives every picture its full size back, for a view from close by."""
    for image in bpy.data.images:
        if image.get("whole"): image.filepath = image["whole"]
