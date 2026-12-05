# Rebuilds the mining tools of props_ore.blend from parameters, removes the models the tile no longer uses and closes
# the bottom of every other prop, so no open underside shows where a prop stands at a terrace edge:
#   blender -b game/tools/blender/props_ore.blend --python game/tools/blender/build_ore_props.py
#   blender -b -P game/tools/blender/export_models.py -- props_ore
# The tools stand on the mountain's shelf in front of its quarry (OrePropsArt places them), sized to read at the game
# camera like the ore cart, not to scale. Each leans toward Blender +X with its foot flat on the ground at the origin.
import math
import os
import sys

import bmesh
import bpy
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import clay_style as clay  # noqa: E402

## Models of the old mine that the tile no longer places.
RETIRED = ["mine_entrance", "rail_segment", "lantern_a", "lantern_b", "spoil_a", "spoil_b"]
PICKAXE = "pickaxe"
SHOVEL = "shovel"
## A leaning tool's handle: length along its axis, thickness, and lean from upright (degrees, toward +X).
PICKAXE_HANDLE = (0.22, 0.024, 24.0)
SHOVEL_HANDLE = (0.22, 0.02, 20.0)
## The pick head across the top of the handle: half span, thickness at the eye, how far the points droop.
PICK_HEAD = (0.085, 0.03, 0.035)
## The shovel blade at the foot: half width, height, thickness; the grip across the top: half width, thickness.
SHOVEL_BLADE = (0.045, 0.085, 0.014)
SHOVEL_GRIP = (0.03, 0.016)
## Welding distance for the face soup of the older props.
WELD = 0.0002
## As in build_ore_mountain.py: the light the facet shading reads.
LIGHT = Vector((-0.45, -0.55, 0.7)).normalized()


def colours():
    """The tools' paint by part name."""
    return {
        "handle": clay.shade(clay.color("clay.WOOD_BROWN"), 1.25),
        "iron": clay.shade(clay.color("clay.STONE_GREY"), 0.8),
        "grip": clay.color("clay.WOOD_BROWN"),
    }


def lit(rgb, normal):
    """Facet shading like the mountain: faces turned to the light lighter, faces away darker."""
    facing = normal.dot(LIGHT)
    shades = clay.FACET_SHADES
    return clay.shade(rgb, shades[2] if facing > 0.75 else shades[1] if facing > 0.35 else shades[0])


def axis(lean):
    """The unit direction of a handle leaning `lean` degrees from upright toward +X."""
    angle = math.radians(lean)
    return Vector((math.sin(angle), 0.0, math.cos(angle)))


def across_lean(direction):
    """The direction in the lean plane at right angles to `direction`, pointing toward +X when upright."""
    return Vector((direction.z, 0.0, -direction.x))


def slanted_box(builder, foot, direction, length, half_side, half_across, flat_foot):
    """A closed box along `direction` from `foot`, `half_side` thick in the lean plane and `half_across` across it.
    With `flat_foot` the bottom lies level on the ground (the box shears instead of tilting), so it stands closed and
    flat; otherwise both ends are square to the axis."""
    side = across_lean(direction)
    across = Vector((0.0, 1.0, 0.0))
    ends = []
    for end in (0.0, length):
        centre = foot + direction * end
        ring = []
        for sign_side, sign_across in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
            if flat_foot:
                offset = Vector((sign_side * half_side / direction.z, 0.0, 0.0))
            else:
                offset = side * (sign_side * half_side)
            ring.append(builder.verts.new(centre + offset + across * (sign_across * half_across)))
        ends.append(ring)
    low, high = ends
    faces = [builder.faces.new(list(reversed(low))), builder.faces.new(high)]
    for index in range(4):
        following = (index + 1) % 4
        faces.append(builder.faces.new((low[index], low[following], high[following], high[index])))
    bmesh.ops.recalc_face_normals(builder, faces=faces)
    return set(faces)


def hull(builder, points):
    """A closed convex hull of `points`; returns its faces."""
    part = bmesh.new()
    for point in points:
        part.verts.new(point)
    bmesh.ops.convex_hull(part, input=part.verts)
    # Points the hull swallows stay behind as loose vertices.
    bmesh.ops.delete(part, geom=[vertex for vertex in part.verts if not vertex.link_faces], context="VERTS")
    bmesh.ops.recalc_face_normals(part, faces=part.faces)
    mapping = {vertex: builder.verts.new(vertex.co) for vertex in part.verts}
    faces = {builder.faces.new([mapping[vertex] for vertex in face.verts]) for face in part.faces}
    part.free()
    return faces


def pick_head(builder, top, direction):
    """Two tapered points out of the eye at the top of the handle, one each way in the lean plane, tips drooping."""
    half_span, thickness, droop = PICK_HEAD
    side = across_lean(direction)
    across = Vector((0.0, 1.0, 0.0))
    faces = set()
    for sign in (1.0, -1.0):
        eye = [top + direction * (height * thickness) + across * (width * thickness * 0.45) for height in (-0.5, 0.5) for width in (-1.0, 1.0)]
        eye = [point - side * (sign * thickness * 0.4) for point in eye] + [point + side * (sign * thickness * 0.3) for point in eye]
        tip = top + side * (sign * half_span) - direction * droop
        faces |= hull(builder, eye + [tip, tip + direction * (thickness * 0.25)])
    return faces


def build_pickaxe():
    length, thickness, lean = PICKAXE_HANDLE
    direction = axis(lean)
    builder = bmesh.new()
    painted = {face: "handle" for face in slanted_box(builder, Vector(), direction, length, thickness * 0.5, thickness * 0.5, True)}
    top = direction * (length - PICK_HEAD[1] * 0.6)
    painted.update({face: "iron" for face in pick_head(builder, top, direction)})
    return store(PICKAXE, builder, painted)


def build_shovel():
    length, thickness, lean = SHOVEL_HANDLE
    half_width, height, blade_thickness = SHOVEL_BLADE
    grip_half, grip_thickness = SHOVEL_GRIP
    direction = axis(lean)
    side = across_lean(direction)
    builder = bmesh.new()
    painted = {face: "iron" for face in slanted_box(builder, Vector(), direction, height, blade_thickness * 0.5, half_width, True)}
    handle_foot = direction * (height * 0.8)
    painted.update({face: "handle" for face in slanted_box(builder, handle_foot, direction, length - height * 0.8, thickness * 0.5, thickness * 0.5, False)})
    grip_centre = direction * (length - grip_thickness * 0.5)
    grip = [grip_centre + direction * (along * grip_thickness * 0.5) + side * (offset * grip_thickness * 0.5) + Vector((0.0, width * grip_half, 0.0)) for along in (-1, 1) for offset in (-1, 1) for width in (-1, 1)]
    painted.update({face: "grip" for face in hull(builder, grip)})
    return store(SHOVEL, builder, painted)


def store(name, builder, painted):
    """Writes the built mesh into the object `name` (created when missing) and paints it by part."""
    found = bpy.data.objects.get(name)
    if found is None:
        found = bpy.data.objects.new(name, bpy.data.meshes.new(name))
        bpy.context.scene.collection.objects.link(found)
    palette = colours()
    names = [painted[face] for face in builder.faces]
    builder.to_mesh(found.data)
    builder.free()
    clay.paint_faces(found, lambda polygon: lit(palette[names[polygon.index]], polygon.normal))
    return found


def retire():
    for name in RETIRED:
        found = bpy.data.objects.get(name)
        if found is not None:
            bpy.data.objects.remove(found)
    for mesh in list(bpy.data.meshes):
        if mesh.users == 0:
            bpy.data.meshes.remove(mesh)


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
    retire()
    built = {build_pickaxe().name, build_shovel().name}
    found_problems = []
    for found in bpy.context.scene.objects:
        if found.type != "MESH" or found.parent is not None:
            continue
        if found.name not in built:
            close_bottoms(found)
        clay.flat(found)
        found_problems.extend(problems(found))
    if found_problems:
        raise SystemExit("; ".join(found_problems))
    bpy.ops.wm.save_mainfile()


build()
