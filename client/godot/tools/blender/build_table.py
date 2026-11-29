# Rebuilds the `table` object of table.blend: a walnut top of 2 * HALF_WIDTH x 2 * HALF_DEPTH with a low lip, a dark
# floor and planks of the original width and seam depth. The seat stands in the same file are left alone.
#   blender -b client/godot/tools/blender/table.blend -P client/godot/tools/blender/build_table.py
# then export: blender -b -P client/godot/tools/blender/export_models.py -- table
# HALF_WIDTH and HALF_DEPTH must match TableArt.TABLE_HALF_WIDTH and TABLE_HALF_DEPTH.
import math
import os
import sys

import bmesh
import bpy

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import clay_style as clay

HALF_WIDTH = 16.8
HALF_DEPTH = 11.84
ROWS = 12
SEAM = 0.07
PLANK_EDGE_MARGIN = (0.55, 0.535)
PLANK_TOP = 0.0
PLANK_BEVEL = 0.025
FLOOR = -0.04
LIP = 0.04
BOTTOM = -0.6
# Where the butt joint of each row sits, as a share of the half width; staggered so no two neighbours line up.
JOINTS = (-0.32, 0.28, -0.08, 0.41, -0.44, 0.12, 0.36, -0.22, 0.05, -0.38, 0.3, -0.14)
TONES = ((0.247, 0.216, 0.2), (0.278, 0.243, 0.224))
SEAM_COLOR = (0.125, 0.11, 0.102)
SIDE_COLOR = (0.149, 0.129, 0.122)

PITCH = (2 * (HALF_DEPTH - PLANK_EDGE_MARGIN[1]) + SEAM) / ROWS
PLANK_WIDTH = PITCH - SEAM
PLANK_HALF_LENGTH = HALF_WIDTH - PLANK_EDGE_MARGIN[0]


def octagon(half_x, half_z, corner, height):
    return [
        (-half_x, half_z - corner, height), (-half_x + corner, half_z, height),
        (half_x - corner, half_z, height), (half_x, half_z - corner, height),
        (half_x, -half_z + corner, height), (half_x - corner, -half_z, height),
        (-half_x + corner, -half_z, height), (-half_x, -half_z + corner, height),
    ]


def ring_faces(builder, inner, outer):
    count = len(inner)
    for index in range(count):
        following = (index + 1) % count
        builder.faces.new((inner[index], outer[index], outer[following], inner[following]))


def add_ring(builder, points):
    return [builder.verts.new(point) for point in points]


def add_base(builder):
    outer_bottom = add_ring(builder, octagon(HALF_WIDTH, HALF_DEPTH, 0.4, BOTTOM))
    outer_top = add_ring(builder, octagon(HALF_WIDTH, HALF_DEPTH, 0.4, LIP))
    lip_inner = add_ring(builder, octagon(HALF_WIDTH - 0.04, HALF_DEPTH - 0.04, 0.377, FLOOR))
    floor_edge = add_ring(builder, octagon(HALF_WIDTH - 0.502, HALF_DEPTH - 0.502, 0.106, FLOOR))
    builder.faces.new(outer_bottom)
    builder.faces.new(floor_edge)
    ring_faces(builder, outer_bottom, outer_top)
    ring_faces(builder, outer_top, lip_inner)
    ring_faces(builder, lip_inner, floor_edge)


def add_plank(builder, x_start, x_end, z_start, z_end):
    """A closed box with a chamfered top; returns its bottom face so the caller can drop it."""
    footprint = [(x_start, z_start), (x_end, z_start), (x_end, z_end), (x_start, z_end)]
    inset = [
        (x_start + PLANK_BEVEL, z_start + PLANK_BEVEL), (x_end - PLANK_BEVEL, z_start + PLANK_BEVEL),
        (x_end - PLANK_BEVEL, z_end - PLANK_BEVEL), (x_start + PLANK_BEVEL, z_end - PLANK_BEVEL),
    ]
    foot = [builder.verts.new((px, pz, FLOOR)) for px, pz in footprint]
    shoulder = [builder.verts.new((px, pz, -PLANK_BEVEL)) for px, pz in footprint]
    top = [builder.verts.new((px, pz, PLANK_TOP)) for px, pz in inset]
    ring_faces(builder, foot, shoulder)
    ring_faces(builder, shoulder, top)
    builder.faces.new(top)
    return builder.faces.new(foot)


def add_planks(builder):
    bottoms = []
    for row in range(ROWS):
        z_start = -HALF_DEPTH + PLANK_EDGE_MARGIN[1] + row * PITCH
        joint = JOINTS[row] * HALF_WIDTH
        spans = ((-PLANK_HALF_LENGTH, joint - SEAM / 2), (joint + SEAM / 2, PLANK_HALF_LENGTH))
        for x_start, x_end in spans:
            bottoms.append(add_plank(builder, x_start, x_end, z_start, z_start + PLANK_WIDTH))
    return bottoms


def plank_tone(polygon):
    row = int((polygon.center.y + HALF_DEPTH - PLANK_EDGE_MARGIN[1]) // PITCH)
    joint = JOINTS[row] * HALF_WIDTH
    tone = TONES[row % 2]
    return clay.shade(tone, 1.0 if polygon.center.x < joint else 0.95)


def paint_rule(polygon):
    if polygon.center.z < -0.2:
        return SIDE_COLOR
    if polygon.normal.z > 0.9 and polygon.center.z > -0.01:
        return plank_tone(polygon)
    return SEAM_COLOR


def rebuild():
    table = bpy.data.objects["table"]
    builder = bmesh.new()
    add_base(builder)
    bottoms = add_planks(builder)
    bmesh.ops.recalc_face_normals(builder, faces=builder.faces)
    bmesh.ops.delete(builder, geom=bottoms, context="FACES_ONLY")
    mesh = bpy.data.meshes.new("table")
    builder.to_mesh(mesh)
    builder.free()
    old = table.data
    table.data = mesh
    bpy.data.meshes.remove(old)
    clay.flat(table)
    clay.paint_faces(table, paint_rule)
    problems = clay.check(table, 100000)
    if problems:
        raise SystemExit(problems)
    print("table", len(mesh.polygons), "faces", table.dimensions[:], "plank width", round(PLANK_WIDTH, 3))
    bpy.ops.wm.save_mainfile()


rebuild()
