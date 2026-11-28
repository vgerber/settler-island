# Exports every .blend in this folder to client/godot/assets/models/<name>.glb with its facet colours.
# The .blend files are the sources (model and paint them in Blender); the .glb files are what the game loads, so
# Godot, the tests and CI never need Blender. Run after saving a .blend:
#   blender -b -P client/godot/tools/blender/export_models.py
# Each .blend holds one visible mesh object with a face-corner colour attribute ("Col"); its origin is the tile centre
# on the slab top, Blender z up (exported y up), Blender -y is the game's +z (toward the camera).
import glob
import os

import bpy

HERE = os.path.dirname(os.path.abspath(__file__))
MODELS = os.path.normpath(os.path.join(HERE, "..", "..", "assets", "models"))


def export(source):
    bpy.ops.wm.open_mainfile(filepath=source)
    target = os.path.join(MODELS, os.path.splitext(os.path.basename(source))[0] + ".glb")
    bpy.ops.export_scene.gltf(
        filepath=target,
        use_visible=True,
        export_apply=True,
        export_normals=False,
        export_materials="NONE",
        export_vertex_color="ACTIVE",
        export_all_vertex_colors=False,
        export_yup=True,
    )
    print("exported", os.path.relpath(target, HERE))


os.makedirs(MODELS, exist_ok=True)
for blend in sorted(glob.glob(os.path.join(HERE, "*.blend"))):
    export(blend)
