# Rebuilds the mine of props_ore.blend from parameters and closes the bottom of every other prop, so no open underside
# shows where a prop stands at a terrace edge:
#   blender -b client/godot/tools/blender/props_ore.blend --python client/godot/tools/blender/build_ore_props.py
#   blender -b -P client/godot/tools/blender/export_models.py -- props_ore
# The mine is a timbered tunnel mouth set into a rock outcrop, small enough to stand on the mountain's mine shelf with
# its rail, cart, heaps, crate and lantern (OrePropsArt places them). Blender +X is the tunnel's heading.
import math
import os
import random
import sys

import bmesh
import bpy
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import clay_style as clay  # noqa: E402

MINE = "mine_entrance"
## The outcrop as (centre x, half length, half width, height): the tunnel mouth sits in its front face.
OUTCROP = (-0.045, 0.085, 0.11, 0.16)
## Boxes as (min corner, max corner, colour name): the dark tunnel, the timber posts, the lintel and its cap.
TIMBER = [
    ((-0.02, -0.04, 0.0), (0.045, 0.04, 0.09), "opening"),
    ((0.04, -0.062, 0.0), (0.062, -0.04, 0.105), "timber"),
    ((0.04, 0.04, 0.0), (0.062, 0.062, 0.105), "timber"),
    ((0.034, -0.076, 0.095), (0.068, 0.076, 0.117), "timber"),
    ((0.026, -0.082, 0.117), (0.074, 0.082, 0.127), "plank"),
]
## Welding distance for the face soup of the older props.
WELD = 0.0002
## As in build_ore_mountain.py: the light the facet shading reads (the outcrop is the summits' darker rock).
LIGHT = Vector((-0.45, -0.55, 0.7)).normalized()


def colours():
    """The mine's paint by part name."""
    return {
        "rock": clay.shade(clay.color("clay.STONE_DARK"), 0.68),
        "opening": clay.color("clay.DARK_CLAY"),
        "timber": clay.color("clay.WOOD_BROWN"),
        "plank": clay.shade(clay.color("clay.WOOD_BROWN"), 1.15),
    }


def lit(rgb, normal):
    """Facet shading like the mountain: faces turned to the light lighter, faces away darker."""
    facing = normal.dot(LIGHT)
    shades = clay.FACET_SHADES
    return clay.shade(rgb, shades[2] if facing > 0.75 else shades[1] if facing > 0.35 else shades[0])


def outcrop(builder):
    """A faceted rock: the convex hull of a jittered foot ring, a waist ring and a small crown."""
    centre, half_length, half_width, height = OUTCROP
    generator = random.Random(5)
    points = []
    for ring_height, scale, sides in ((0.0, 1.0, 7), (height * 0.55, 0.82, 6), (height, 0.38, 4)):
        for index in range(sides):
            angle = math.tau * (index + generator.uniform(-0.2, 0.2)) / sides
            points.append((centre + math.cos(angle) * half_length * scale, math.sin(angle) * half_width * scale * generator.uniform(0.9, 1.05), ring_height))
    part = bmesh.new()
    for point in points:
        part.verts.new(point)
    bmesh.ops.convex_hull(part, input=part.verts)
    bmesh.ops.delete(part, geom=[vertex for vertex in part.verts if not vertex.link_faces], context="VERTS")
    bmesh.ops.recalc_face_normals(part, faces=part.faces)
    faces = copy_into(builder, part)
    part.free()
    return faces


def box(builder, low, high):
    """A closed box from corner `low` to corner `high`; returns its faces."""
    created = bmesh.ops.create_cube(builder, size=1.0)
    for vertex in created["verts"]:
        vertex.co = Vector(low[index] if vertex.co[index] < 0.0 else high[index] for index in range(3))
    return {face for vertex in created["verts"] for face in vertex.link_faces}


def copy_into(builder, part):
    mapping = {vertex: builder.verts.new(vertex.co) for vertex in part.verts}
    return {builder.faces.new([mapping[vertex] for vertex in face.verts]) for face in part.faces}


def build_mine():
    found = bpy.data.objects[MINE]
    palette = colours()
    builder = bmesh.new()
    painted = {face: "rock" for face in outcrop(builder)}
    for low, high, name in TIMBER:
        painted.update({face: name for face in box(builder, low, high)})
    names = [painted[face] for face in builder.faces]
    builder.to_mesh(found.data)
    builder.free()
    clay.paint_faces(found, lambda polygon: lit(palette[names[polygon.index]], polygon.normal))


def close_bottoms(found):
    """Welds the face soup and fills every open loop with a face, painted like its darker neighbour."""
    builder = bmesh.new()
    builder.from_mesh(found.data)
    bmesh.ops.remove_doubles(builder, verts=builder.verts, dist=WELD)
    open_edges = [edge for edge in builder.edges if len(edge.link_faces) == 1]
    if not open_edges:
        builder.to_mesh(found.data)
        builder.free()
        return
    layer = builder.loops.layers.color.get(clay.COLOR_ATTRIBUTE) or builder.loops.layers.float_color.get(clay.COLOR_ATTRIBUTE)
    filled = bmesh.ops.holes_fill(builder, edges=open_edges, sides=0)["faces"]
    for face in filled:
        neighbour = next(other for edge in face.edges for other in edge.link_faces if other is not face)
        colour = neighbour.loops[0][layer]
        for corner in face.loops:
            corner[layer] = (colour[0] * 0.7, colour[1] * 0.7, colour[2] * 0.7, 1.0)
    bmesh.ops.recalc_face_normals(builder, faces=builder.faces)
    builder.to_mesh(found.data)
    builder.free()


def problems(found):
    builder = bmesh.new()
    builder.from_mesh(found.data)
    found_problems = []
    open_edges = sum(1 for edge in builder.edges if len(edge.link_faces) != 2)
    if open_edges:
        found_problems.append(f"{found.name}: {open_edges} edges are not shared by exactly two faces")
    if builder.calc_volume(signed=True) <= 0.0:
        found_problems.append(f"{found.name}: the normals point inward")
    builder.free()
    return found_problems + clay.check(found, 400)


def build():
    build_mine()
    found_problems = []
    for found in bpy.context.scene.objects:
        if found.type != "MESH" or found.parent is not None:
            continue
        if found.name != MINE:
            close_bottoms(found)
        clay.flat(found)
        found_problems.extend(problems(found))
    if found_problems:
        raise SystemExit("; ".join(found_problems))
    bpy.ops.wm.save_mainfile()


build()
