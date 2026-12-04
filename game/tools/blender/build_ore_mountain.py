# Builds the ore tile's mountain into ore_mountain.blend as one closed mesh with outward normals, painted and bevelled:
#   blender -b client/godot/tools/blender/ore_mountain.blend --python client/godot/tools/blender/build_ore_mountain.py
#   blender -b -P client/godot/tools/blender/export_models.py -- ore_mountain
# Parts (terrace prisms, the mine shelf, convex summits) are joined with an exact boolean union, so the result is closed.
# Blender +Z is up and -Y is the game's +Z (toward the camera); a game spot (x, z) is Blender (x, -z).
# The heights match OreMountainArt (STRATUM, PLATEAU, LEDGE_HEIGHT, SHELF_START/END, SNOW_HEIGHT).
import math
import os
import random
import sys

import bmesh
import bpy
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import clay_style as clay  # noqa: E402

NAME = "ore_mountain"
PARTS = "_ore_mountain_parts"
STRATUM = 0.085
PLATEAU = STRATUM * 3.0
LEDGE_HEIGHT = STRATUM * 2.0
SNOW_HEIGHT = 0.38
ROBBER_SPOT = (-0.5, -0.05)
SHELF_START = (0.38, 0.4)
SHELF_END = (0.66, 0.1)
SHELF_HALF_WIDTH = 0.15
## The slab top ends at apothem 0.78 (HexSlabArt.APOTHEM less its bevel); the mountain keeps a clay margin inside it.
RIM_APOTHEM = 0.72
## Terraces as (top height, top apothem); walls lean out by WALL_LEAN at their foot and the outlines wobble a little.
TERRACES = [(STRATUM, 0.66), (LEDGE_HEIGHT, 0.55), (PLATEAU, 0.41)]
WALL_LEAN = 0.025
WOBBLE = 0.018
LEDGE_RADIUS = 0.15
## Summits as (x, y, height, base radius, sides, seed): behind the plateau, between the sight lines to the back pieces.
SUMMITS = [
    (-0.2, 0.54, 0.7, 0.23, 7, 3),
    (-0.56, 0.28, 0.56, 0.21, 6, 7),
    (0.17, 0.58, 0.5, 0.18, 5, 11),
]
SNOW_LINE = SNOW_HEIGHT + 0.005
BEVEL_WIDTH = 0.012
BEVEL_ANGLE = math.radians(30.0)
## Edges shorter than this (union and bevel slivers, far under the bevel width) collapse.
SLIVER = 0.002
## Faces smaller than this (square metres, under a pixel at the closest zoom) are bevel specks.
SPECK = 0.00005
## A face whose normal points further down than this (about 15 degrees under level) shows its back from above.
DOWNWARD = -0.25
## Facet shading: faces turned to this light get the lighter tone, faces away from it the darker one.
LIGHT = Vector((-0.45, -0.55, 0.7)).normalized()


def hex_radius(angle, apothem):
    offset = (angle + math.pi / 6.0) % (math.pi / 3.0) - math.pi / 6.0
    return apothem / math.cos(offset)


def outline(apothem, seed, grow=0.0):
    """Twelve points (corners and edge midpoints, counter-clockwise) of a hex that wobbles only outward."""
    generator = random.Random(seed)
    points = []
    for index in range(12):
        angle = math.radians(30.0 * index)
        radius = hex_radius(angle, apothem) + generator.uniform(0.0, WOBBLE) + grow
        points.append((math.cos(angle) * radius, math.sin(angle) * radius))
    return points


def disc(centre, radius, sides, grow=0.0):
    return [
        (centre[0] + math.cos(math.tau * index / sides) * (radius + grow), centre[1] + math.sin(math.tau * index / sides) * (radius + grow))
        for index in range(sides)
    ]


def shelf(grow=0.0):
    """The mine shelf in plan, counter-clockwise, from the plateau past SHELF_END, clipped to the rim. Its back corner
    at the mine is cut off: a full corner there rises over the road on the tile's back right edge."""
    along = Vector(SHELF_END) - Vector(SHELF_START)
    length = along.length
    along.normalize()
    across = Vector((-along.y, along.x))
    width = SHELF_HALF_WIDTH + grow
    corners = [(-0.08 - grow, -width), (length + 0.1 + grow, -width), (length + 0.1 + grow, width), (0.1, width), (-0.08 - grow, grow)]
    points = [Vector(SHELF_START) + along * u + across * v for u, v in corners]
    return clip_to_hex([(point.x, point.y) for point in points], RIM_APOTHEM - 0.03 + grow)


def clip_to_hex(polygon, apothem):
    """Sutherland-Hodgman clip of a counter-clockwise polygon against a pointy-top hex."""
    for index in range(6):
        normal = Vector((math.cos(math.radians(60.0 * index)), math.sin(math.radians(60.0 * index))))
        polygon = clip_half_plane(polygon, normal, apothem)
    return polygon


def clip_half_plane(polygon, normal, limit):
    result = []
    for index, point in enumerate(polygon):
        following = polygon[(index + 1) % len(polygon)]
        inside = normal.dot(Vector(point)) <= limit
        following_inside = normal.dot(Vector(following)) <= limit
        if inside:
            result.append(point)
        if inside != following_inside:
            share = (limit - normal.dot(Vector(point))) / normal.dot(Vector(following) - Vector(point))
            result.append((point[0] + (following[0] - point[0]) * share, point[1] + (following[1] - point[1]) * share))
    return result


def prism(builder, top, foot, height):
    """A closed prism from the slab top (foot outline) to `height` (top outline), both counter-clockwise."""
    feet = [builder.verts.new((x, y, 0.0)) for x, y in foot]
    tops = [builder.verts.new((x, y, height)) for x, y in top]
    builder.faces.new(list(reversed(feet)))
    builder.faces.new(tops)
    count = len(top)
    for index in range(count):
        following = (index + 1) % count
        builder.faces.new((feet[index], feet[following], tops[following], tops[index]))


def summit(builder, x, y, height, radius, sides, seed):
    """A faceted summit: the convex hull of a jittered foot ring, a shoulder ring twisted half a side, a crown ring
    (jagged around the snow line on a snowy summit) and the tip."""
    generator = random.Random(seed)
    snowy = height > SNOW_LINE + 0.06
    crown = max(SNOW_LINE, height * 0.68) if snowy else height * 0.72
    # The rings bulge a little out of the cone from the foot to the tip, so the hull keeps them as creases (the crown
    # one is the snow line) and the summit keeps a pointed top.
    rings = [(0.0, 1.0, 0.0, 0.0), (height * 0.35, 0.72, 0.5, 0.0), (crown, 1.2 * (1.0 - crown / height), 0.0, 0.04 if snowy else 0.0)]
    points = []
    for ring_height, scale, twist, jag in rings:
        for index in range(sides):
            angle = math.tau * (index + twist + generator.uniform(-0.15, 0.15)) / sides
            ring_radius = radius * scale * generator.uniform(0.85, 1.1)
            lift = jag if index % 2 else 0.0
            points.append((*inside_rim(x + math.cos(angle) * ring_radius, y + math.sin(angle) * ring_radius), ring_height + lift))
    points.append((x + generator.uniform(-0.02, 0.02), y + generator.uniform(-0.02, 0.02), height))
    part = bmesh.new()
    for point in points:
        part.verts.new(point)
    bmesh.ops.convex_hull(part, input=part.verts)
    bmesh.ops.recalc_face_normals(part, faces=part.faces)
    copy_into(builder, part)
    part.free()


def inside_rim(x, y):
    """Pulls a summit's foot point in to the rim, so no rock hangs over the slab's bevel."""
    limit = hex_radius(math.atan2(y, x), RIM_APOTHEM)
    distance = math.hypot(x, y)
    if distance <= limit:
        return x, y
    return x * limit / distance, y * limit / distance


def copy_into(builder, part):
    mapping = {vertex: builder.verts.new(vertex.co) for vertex in part.verts}
    for face in part.faces:
        builder.faces.new([mapping[vertex] for vertex in face.verts])


def lit(rgb, normal):
    facing = normal.dot(LIGHT)
    shades = clay.FACET_SHADES
    return clay.shade(rgb, shades[2] if facing > 0.75 else shades[1] if facing > 0.35 else shades[0])


def terrace_colour(face):
    """Terrace tops in the ore colour (lighter from the ledge up), walls in darker stone grey with baked occlusion."""
    if face.normal.z > 0.99:
        return clay.shade(clay.color("terrain.Ore"), 1.0 if face.center.z > LEDGE_HEIGHT - 0.01 else 0.86)
    wall = clay.shade(clay.color("clay.STONE_GREY"), 0.72 if face.normal.dot(LIGHT) < 0.0 else 0.86)
    return clay.ao(wall, face.center.z)


def summit_colour_rule(target):
    vertices = target.data.vertices

    def rule(face):
        lowest = min(vertices[index].co.z for index in face.vertices)
        if lowest >= SNOW_HEIGHT:
            return lit(clay.color("game.PEAK_SNOW"), face.normal)
        return lit(clay.color("clay.STONE_DARK"), face.normal)

    return rule


def part_object(collection, name, fill, colour=None):
    """A painted part: `colour(face)` or, without one, `summit_colour_rule`. The union carries the colours over."""
    builder = bmesh.new()
    fill(builder)
    mesh = bpy.data.meshes.new(name)
    builder.to_mesh(mesh)
    builder.free()
    found = bpy.data.objects.new(name, mesh)
    collection.objects.link(found)
    clay.paint_faces(found, colour or summit_colour_rule(found))
    return found


def build_parts(collection):
    parts = []
    for level, (height, apothem) in enumerate(TERRACES):
        parts.append(part_object(collection, f"terrace_{level}", lambda builder, h=height, a=apothem, s=level: prism(builder, outline(a, s), outline(a, s, WALL_LEAN), h), terrace_colour))
    parts.append(part_object(collection, "ledge", lambda builder: prism(builder, disc(ROBBER_SPOT, LEDGE_RADIUS, 8), disc(ROBBER_SPOT, LEDGE_RADIUS, 8, WALL_LEAN), LEDGE_HEIGHT), terrace_colour))
    parts.append(part_object(collection, "shelf", lambda builder: prism(builder, shelf(), shelf(WALL_LEAN), PLATEAU), terrace_colour))
    for index, (x, y, height, radius, sides, seed) in enumerate(SUMMITS):
        parts.append(part_object(collection, f"summit_{index}", lambda builder, a=(x, y, height, radius, sides, seed): summit(builder, *a)))
    return parts


def remove_previous():
    found = bpy.data.objects.get(NAME)
    if found is not None:
        bpy.data.objects.remove(found)
    for mesh in list(bpy.data.meshes):
        if mesh.users == 0:
            bpy.data.meshes.remove(mesh)


def union(parts, collection):
    """The exact boolean union of every part as a new mesh."""
    base = parts[0]
    rest = bpy.data.collections.new(PARTS + "_rest")
    collection.children.link(rest)
    for found in parts[1:]:
        collection.objects.unlink(found)
        rest.objects.link(found)
    modifier = base.modifiers.new("union", "BOOLEAN")
    modifier.operation = "UNION"
    modifier.operand_type = "COLLECTION"
    modifier.collection = rest
    modifier.solver = "EXACT"
    evaluated = base.evaluated_get(bpy.context.evaluated_depsgraph_get())
    mesh = bpy.data.meshes.new_from_object(evaluated)
    for found in parts:
        bpy.data.objects.remove(found)
    bpy.data.collections.remove(rest)
    return mesh


def tidy(mesh, merge_coplanar):
    """Welds, drops slivers, merges coplanar facets into single faces when asked, and checks the shell: every edge
    shared by two faces, the normals out, no face turned down above the slab top."""
    builder = bmesh.new()
    builder.from_mesh(mesh)
    bmesh.ops.remove_doubles(builder, verts=builder.verts, dist=0.0001)
    if merge_coplanar:
        bmesh.ops.dissolve_limit(builder, angle_limit=math.radians(0.5), verts=builder.verts, edges=builder.edges)
    bmesh.ops.dissolve_degenerate(builder, dist=SLIVER, edges=builder.edges)
    bmesh.ops.recalc_face_normals(builder, faces=builder.faces)
    problems = shell_problems(builder)
    if problems:
        raise SystemExit(f"{NAME}: " + "; ".join(problems))
    builder.to_mesh(mesh)
    builder.free()


def shell_problems(builder):
    problems = []
    open_edges = sum(1 for edge in builder.edges if len(edge.link_faces) != 2)
    if open_edges:
        problems.append(f"{open_edges} edges are not shared by exactly two faces")
    if builder.calc_volume(signed=True) <= 0.0:
        problems.append("the normals point inward")
    # Checked on triangles, as the game gets them: a bevelled face may be a little out of plane.
    triangles = builder.copy()
    bmesh.ops.triangulate(triangles, faces=triangles.faces)
    triangles.normal_update()
    downward = [face for face in triangles.faces if is_turned_down(face)]
    triangles.free()
    if downward:
        where = ", ".join(str(tuple(round(value, 3) for value in face.calc_center_median())) + f" area {face.calc_area():.2e}" for face in downward)
        problems.append(f"{len(downward)} faces turned down above the slab top at {where}")
    return problems


def is_turned_down(face):
    """A face above the slab top that looks down. Bevel corners leave a few specks under a pixel; they do not count."""
    above = min(vertex.co.z for vertex in face.verts) > 0.001
    return above and face.normal.z < DOWNWARD and face.calc_area() > SPECK


def bevel(mesh):
    """The clay bevel (one segment) on the convex edges sharper than the clay limit. Concave edges stay sharp: a bevel
    in a crease where a summit meets a terrace wall folds into a face turned down."""
    builder = bmesh.new()
    builder.from_mesh(mesh)
    builder.normal_update()
    # Blender signs convex edges negative. The foot edges stand on the slab: bevelled they would tilt a strip down.
    edges = [edge for edge in builder.edges if -edge.calc_face_angle_signed(0.0) > BEVEL_ANGLE and max(vertex.co.z for vertex in edge.verts) > 0.001]
    corners = {vertex for edge in edges for vertex in edge.verts}
    bmesh.ops.bevel(builder, geom=edges + list(corners), offset=BEVEL_WIDTH, offset_type="OFFSET", segments=1, profile=0.5, affect="EDGES", clamp_overlap=True)
    builder.to_mesh(mesh)
    builder.free()
    tidy(mesh, merge_coplanar=False)


def build():
    remove_previous()
    collection = bpy.data.collections.new(PARTS)
    bpy.context.scene.collection.children.link(collection)
    mesh = union(build_parts(collection), collection)
    bpy.data.collections.remove(collection)
    tidy(mesh, merge_coplanar=True)
    bevel(mesh)
    mesh.name = NAME
    target = bpy.data.objects.new(NAME, mesh)
    bpy.context.scene.collection.objects.link(target)
    clay.flat(target)
    problems = clay.check(target, 1600)
    if problems:
        raise SystemExit("; ".join(problems))
    bpy.ops.wm.save_mainfile()


build()
