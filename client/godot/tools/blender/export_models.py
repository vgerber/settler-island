# Exports the .blend libraries in this folder to client/godot/assets/models/<name>.glb with their facet colours.
# The .blend files are the sources (model and paint them in Blender, see README.md); the .glb files are what the game
# loads, so Godot, the tests and CI never need Blender. Run after saving a .blend:
#   blender -b -P client/godot/tools/blender/export_models.py [-- name ...]
# Names are .blend file names with or without the extension; none means every .blend. Every top-level mesh object
# becomes a node named like the object, except what lives in the collection `_scratch`. Colours come from the
# face-corner colour attribute `Col`; modifiers are applied. Blender z up is exported as y up.
import glob
import os
import sys

import bpy

HERE = os.path.dirname(os.path.abspath(__file__))
MODELS = os.path.normpath(os.path.join(HERE, "..", "..", "assets", "models"))
SCRATCH = "_scratch"
COLOR_ATTRIBUTE = "Col"


def requested_sources():
    names = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    if not names:
        return sorted(glob.glob(os.path.join(HERE, "*.blend")))
    return [os.path.join(HERE, name if name.endswith(".blend") else name + ".blend") for name in names]


def exported_objects():
    scratch = bpy.data.collections.get(SCRATCH)
    hidden = set(scratch.all_objects) if scratch else set()
    return [
        found
        for found in bpy.context.scene.objects
        if found.type == "MESH" and found.parent is None and found not in hidden
    ]


def select_only(objects):
    for found in bpy.context.scene.objects:
        found.select_set(found in objects)


def use_color_attribute(found):
    attribute = found.data.color_attributes.get(COLOR_ATTRIBUTE)
    if attribute is None:
        raise SystemExit(f"{found.name} has no colour attribute {COLOR_ATTRIBUTE}: paint it with clay_style.paint_faces")
    found.data.color_attributes.active_color = attribute


def export(source):
    bpy.ops.wm.open_mainfile(filepath=source)
    objects = exported_objects()
    if not objects:
        raise SystemExit(f"{os.path.basename(source)} has no top-level mesh object to export")
    for found in objects:
        use_color_attribute(found)
    select_only(objects)
    target = os.path.join(MODELS, os.path.splitext(os.path.basename(source))[0] + ".glb")
    bpy.ops.export_scene.gltf(
        filepath=target,
        use_selection=True,
        export_apply=True,
        export_normals=False,
        export_materials="NONE",
        export_vertex_color="ACTIVE",
        export_all_vertex_colors=False,
        export_yup=True,
    )
    print("exported", os.path.relpath(target, HERE), [found.name for found in objects])


os.makedirs(MODELS, exist_ok=True)
for blend in requested_sources():
    export(blend)
