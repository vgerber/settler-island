# Builds the ore tile's mountain into ore_mountain.blend as one closed mesh with outward normals, painted and bevelled:
#   blender -b game/tools/blender/ore_mountain.blend --python game/tools/blender/build_ore_mountain.py
#   blender -b -P game/tools/blender/export_models.py -- ore_mountain
# Parts (terrace prisms, the shelf, convex summits) are joined with an exact boolean union, the quarry is cut out of the
# right summit with an exact difference and its ore lumps are joined again, so the result stays closed.
# Blender +Z is up and -Y is the game's +Z (toward the camera); a game spot (x, z) is Blender (x, -z).
# The heights match OreMountainArt (STRATUM, PLATEAU, LEDGE_HEIGHT, SNOW_HEIGHT); the shelf holds the mining tools
# that OrePropsArt places from SHELF_START to SHELF_END, in front of the quarry.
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
## The shelf widens the plateau in this sector (degrees, counter-clockwise from +X) out to SHELF_APOTHEM.
SHELF_SECTOR = (-15.0, 80.0)
## The shelf top ends at this apothem; its sides fall to the terraces in steps of (top height, outward growth).
SHELF_APOTHEM = 0.58
SHELF_STEPS = [(PLATEAU, 0.0), (LEDGE_HEIGHT, 0.06), (STRATUM, 0.12)]
## The slab top ends at apothem 0.78 (HexSlabArt.APOTHEM less its bevel); the mountain keeps a clay margin inside it
## and no vertex may reach past REACH (measured on the slab's edge normals, like hex_radius).
RIM_APOTHEM = 0.72
REACH = 0.74
## Terraces as (top height, top apothem); walls lean out by WALL_LEAN at their foot and the outlines wobble a little.
TERRACES = [(STRATUM, 0.66), (LEDGE_HEIGHT, 0.55), (PLATEAU, 0.41)]
WALL_LEAN = 0.025
WOBBLE = 0.018
LEDGE_RADIUS = 0.15
## Summits as (x, y, height, base radius, sides, seed, shoulders): irregular cones behind the plateau, between the
## sight lines to the back pieces. A shoulder (direction in degrees, share of the height, distance and radius as shares
## of the base radius) is a lower cone grown into the flank, so a summit reads as a massif with a secondary facet group.
## The sight line to the back corner allows a saddle up to about 0.4 between the main and the right summit.
SUMMITS = [
    (-0.19, 0.58, 0.68, 0.24, 6, 3, [(-75.0, 0.58, 0.75, 0.8), (0.0, 0.52, 0.9, 0.9)]),
    (-0.56, 0.3, 0.54, 0.26, 7, 7, [(20.0, 0.64, 0.75, 0.8)]),
    (0.18, 0.59, 0.47, 0.22, 5, 11, [(-100.0, 0.66, 0.75, 0.8), (175.0, 0.72, 0.9, 0.9)]),
]
## The quarry: a stepped notch cut into the flank of summit QUARRY_SUMMIT, heading QUARRY_HEADING degrees from its
## axis (toward the shelf and the camera), QUARRY_HALF_WIDTH to each side. Each step is (floor height, back wall
## distance from the summit's axis); the lowest floor is the shelf top, the upper back wall stays outside the snow crown.
QUARRY_SUMMIT = 2
QUARRY_HEADING = -75.0
QUARRY_HALF_WIDTH = 0.12
QUARRY_STEPS = [(PLATEAU, 0.07), (PLATEAU + 0.055, 0.048)]
## Ore lumps on the quarry floors as (step, distance along the heading, offset across, height, base radius, sides,
## seed): faceted copper-rust crystals at the foot of each back wall.
ORE_LUMPS = [(0, 0.085, -0.05, 0.05, 0.03, 5, 21), (0, 0.08, 0.05, 0.04, 0.026, 5, 22), (1, 0.055, 0.0, 0.04, 0.016, 4, 23)]
## The lumps reach this far under their floor, so their widest ring is buried and no face of them looks down.
LUMP_ROOT = 0.012
## A shoulder's tip leans this share of the way back toward its summit's axis.
SHOULDER_LEAN = 0.6
## The snow cap starts at this share of a summit's height, never under SNOW_HEIGHT.
SNOW_SHARE = 0.64
## The rock of the summits, darker than the terraces so the summits stand apart under the game's bright light.
ROCK_SHADE = 0.68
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


def shelf(grow):
    """The tool shelf in plan, counter-clockwise: the plateau's sector SHELF_SECTOR out to the hex SHELF_APOTHEM, its
    sides moved out by `grow` and the hex grown with it, so each lower step stands out like a terrace."""
    first, last = (math.radians(angle) for angle in SHELF_SECTOR)
    count = 6
    fan = [(0.0, 0.0)] + [(math.cos(first + (last - first) * index / count) * 1.2, math.sin(first + (last - first) * index / count) * 1.2) for index in range(count + 1)]
    return clip_to_hex(lean_out(fan, grow) if grow > 0.0 else fan, SHELF_APOTHEM + grow)


def lean_out(polygon, distance):
    """A convex counter-clockwise polygon with every edge moved `distance` outward, point for point."""
    result = []
    for index, point in enumerate(polygon):
        before = Vector(point) - Vector(polygon[index - 1])
        after = Vector(polygon[(index + 1) % len(polygon)]) - Vector(point)
        normals = [Vector((edge.y, -edge.x)).normalized() for edge in (before, after)]
        bisector = (normals[0] + normals[1]).normalized()
        offset = bisector * (distance / bisector.dot(normals[0]))
        result.append((point[0] + offset.x, point[1] + offset.y))
    return result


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


def snow_line(height):
    """Where a summit's snow cap starts, or None for a summit too low for one."""
    line = max(SNOW_HEIGHT, height * SNOW_SHARE)
    return line if height > line + 0.06 else None


def cone(builder, x, y, height, radius, sides, seed, lean=(0.0, 0.0)):
    """A faceted cone: the convex hull of a jittered foot ring, a lower ring twisted half a side, a crown ring (jagged
    at the snow line on a snowy cone) and the tip. The rings bulge a little out of the straight cone, so the hull keeps
    them as creases and the cone keeps a pointed top. The upper rings and the tip shift by `lean` times their height
    share, so a shoulder leans into its summit's flank instead of standing as a spike of its own."""
    generator = random.Random(seed)
    line = snow_line(height)
    crown = line if line is not None else height * 0.72
    rings = [(0.0, 1.0, 0.0, 0.0), (height * 0.3, 0.76, 0.5, 0.0), (crown, 1.05 * (1.0 - crown / height), 0.0, 0.035 if line is not None else 0.0)]
    points = []
    for ring_height, scale, twist, jag in rings:
        for index in range(sides):
            angle = math.tau * (index + twist + generator.uniform(-0.15, 0.15)) / sides
            ring_radius = radius * scale * generator.uniform(0.85, 1.1)
            lift = jag if index % 2 else 0.0
            share = ring_height / height
            points.append((*inside_rim(x + lean[0] * share + math.cos(angle) * ring_radius, y + lean[1] * share + math.sin(angle) * ring_radius), ring_height + lift))
    points.append((x + lean[0] + generator.uniform(-0.015, 0.015), y + lean[1] + generator.uniform(-0.015, 0.015), height))
    part = bmesh.new()
    for point in points:
        part.verts.new(point)
    bmesh.ops.convex_hull(part, input=part.verts)
    # Points the hull swallows stay behind as loose vertices.
    bmesh.ops.delete(part, geom=[vertex for vertex in part.verts if not vertex.link_faces], context="VERTS")
    bmesh.ops.recalc_face_normals(part, faces=part.faces)
    copy_into(builder, part)
    part.free()


def shoulder(x, y, height, radius, sides, seed, direction, share, distance, size):
    """A lower cone grown into a summit's flank, as cone arguments."""
    angle = math.radians(direction)
    offset = (math.cos(angle) * radius * distance, math.sin(angle) * radius * distance)
    lean = (-offset[0] * SHOULDER_LEAN, -offset[1] * SHOULDER_LEAN)
    return (x + offset[0], y + offset[1], height * share, radius * size, max(5, sides - 1), seed + int(direction), lean)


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


def quarry_frame():
    """The quarry's origin (the summit's axis), its heading and the direction across it, in plan."""
    x, y = SUMMITS[QUARRY_SUMMIT][:2]
    angle = math.radians(QUARRY_HEADING)
    return Vector((x, y)), Vector((math.cos(angle), math.sin(angle))), Vector((-math.sin(angle), math.cos(angle)))


def quarry_cut(builder, floor, back):
    """The cutter of one quarry step: a box from its back wall out past the summit's foot, from the floor up past the
    summit, so every wall it leaves stands vertical and no ceiling hangs over a floor."""
    origin, heading, across = quarry_frame()
    corners = [origin + heading * along + across * side for along, side in ((back, -QUARRY_HALF_WIDTH), (0.5, -QUARRY_HALF_WIDTH), (0.5, QUARRY_HALF_WIDTH), (back, QUARRY_HALF_WIDTH))]
    feet = [builder.verts.new((corner.x, corner.y, floor)) for corner in corners]
    tops = [builder.verts.new((corner.x, corner.y, 1.0)) for corner in corners]
    builder.faces.new(list(reversed(feet)))
    builder.faces.new(tops)
    for index in range(4):
        following = (index + 1) % 4
        builder.faces.new((feet[index], feet[following], tops[following], tops[index]))


def ore_lumps(builder):
    """Copper-rust crystals standing on the quarry floors: convex hulls whose widest ring sits under the floor, so no
    face looks down."""
    origin, heading, across = quarry_frame()
    for step, along, side, height, radius, sides, seed in ORE_LUMPS:
        centre = origin + heading * along + across * side
        floor = QUARRY_STEPS[step][0]
        generator = random.Random(seed)
        points = []
        for ring_height, scale in ((-LUMP_ROOT, 1.0), (height * 0.55, 0.62)):
            for index in range(sides):
                angle = math.tau * (index + generator.uniform(-0.2, 0.2) + (0.5 if ring_height > 0.0 else 0.0)) / sides
                points.append((centre.x + math.cos(angle) * radius * scale, centre.y + math.sin(angle) * radius * scale, floor + ring_height))
        points.append((centre.x + generator.uniform(-0.008, 0.008), centre.y + generator.uniform(-0.008, 0.008), floor + height))
        part = bmesh.new()
        for point in points:
            part.verts.new(point)
        bmesh.ops.convex_hull(part, input=part.verts)
        bmesh.ops.delete(part, geom=[vertex for vertex in part.verts if not vertex.link_faces], context="VERTS")
        bmesh.ops.recalc_face_normals(part, faces=part.faces)
        copy_into(builder, part)
        part.free()


def quarry_colour(_found):
    """The cut faces: fresh rust-streaked rock on the walls, ore-coloured floors like the shelf. The cutter's faces
    turn round in the difference, so the light reads their reversed normals."""

    def rule(face):
        if face.normal.z < -0.99:
            return clay.color("terrain.Ore")
        return lit(clay.color("clay.IRON_RUST"), -face.normal)

    return rule


def ore_colour(_found):
    return lambda face: lit(clay.color("clay.IRON_RUST_LIGHT"), face.normal)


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


def rock_colour_rule(target, line):
    """Dark rock with facet shading, snow on the faces above the snow line `line` (None: no snow)."""
    vertices = target.data.vertices
    rock = clay.shade(clay.color("clay.STONE_DARK"), ROCK_SHADE)

    def rule(face):
        lowest = min(vertices[index].co.z for index in face.vertices)
        if line is not None and lowest >= line - 0.001:
            return lit(clay.color("game.PEAK_SNOW"), face.normal)
        return lit(rock, face.normal)

    return rule


def part_object(collection, name, fill, colour):
    """A part filled by `fill(builder)` and painted by `colour(found)(face)`. The union carries the colours over."""
    builder = bmesh.new()
    fill(builder)
    mesh = bpy.data.meshes.new(name)
    builder.to_mesh(mesh)
    builder.free()
    found = bpy.data.objects.new(name, mesh)
    collection.objects.link(found)
    clay.paint_faces(found, colour(found))
    return found


def terraces(_found):
    """Terraces, ledge and shelf share one rule: tops in the ore colour, walls in stone grey."""
    return terrace_colour


def build_parts(collection):
    parts = []
    for level, (height, apothem) in enumerate(TERRACES):
        parts.append(part_object(collection, f"terrace_{level}", lambda builder, top=height, reach=apothem, seed=level: prism(builder, outline(reach, seed), outline(reach, seed, WALL_LEAN), top), terraces))
    parts.append(part_object(collection, "ledge", lambda builder: prism(builder, disc(ROBBER_SPOT, LEDGE_RADIUS, 8), disc(ROBBER_SPOT, LEDGE_RADIUS, 8, WALL_LEAN), LEDGE_HEIGHT), terraces))
    for step, (height, grow) in enumerate(SHELF_STEPS):
        parts.append(part_object(collection, f"shelf_{step}", lambda builder, top=height, outward=grow: prism(builder, shelf(outward), lean_out(shelf(outward), WALL_LEAN), top), terraces))
    for index, (x, y, height, radius, sides, seed, shoulders) in enumerate(SUMMITS):
        cones = [(x, y, height, radius, sides, seed)] + [shoulder(x, y, height, radius, sides, seed, *spec) for spec in shoulders]
        for part, arguments in enumerate(cones):
            line = snow_line(arguments[2])
            parts.append(part_object(collection, f"summit_{index}_{part}", lambda builder, shape=arguments: cone(builder, *shape), lambda found, snow=line: rock_colour_rule(found, snow)))
    return parts


def remove_previous():
    found = bpy.data.objects.get(NAME)
    if found is not None:
        bpy.data.objects.remove(found)
    for mesh in list(bpy.data.meshes):
        if mesh.users == 0:
            bpy.data.meshes.remove(mesh)


def combine(base, operands, collection, operation):
    """The exact boolean `operation` (UNION or DIFFERENCE) of `base` with every operand as a new mesh."""
    parts = [base] + operands
    rest = bpy.data.collections.new(PARTS + "_rest")
    collection.children.link(rest)
    for found in operands:
        collection.objects.unlink(found)
        rest.objects.link(found)
    modifier = base.modifiers.new(operation.lower(), "BOOLEAN")
    modifier.operation = operation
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
    # Slivers are welded away: dissolving them can tear a large face with a hole-like outline open.
    bmesh.ops.remove_doubles(builder, verts=builder.verts, dist=SLIVER)
    bmesh.ops.dissolve_degenerate(builder, dist=0.00001, edges=builder.edges)
    # Dissolving can strand a vertex that only joined two collinear edges.
    bmesh.ops.delete(builder, geom=[vertex for vertex in builder.verts if not vertex.link_edges], context="VERTS")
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
        where = sorted({tuple(round(value, 2) for value in edge.verts[0].co) for edge in builder.edges if len(edge.link_faces) != 2})[:6]
        problems.append(f"{open_edges} edges are not shared by exactly two faces, near {where}")
    if builder.calc_volume(signed=True) <= 0.0:
        problems.append("the normals point inward")
    reach = max(reach_of(vertex.co) for vertex in builder.verts)
    if reach > REACH:
        problems.append(f"the mountain reaches {reach:.3f} from the centre, past {REACH}")
    # Checked on triangles, as the game gets them: a bevelled face may be a little out of plane.
    triangles = builder.copy()
    bmesh.ops.triangulate(triangles, faces=triangles.faces)
    triangles.normal_update()
    downward = [face for face in triangles.faces if is_turned_down(face)]
    where = ", ".join(str(tuple(round(value, 3) for value in face.calc_center_median())) + f" area {face.calc_area():.2e}" for face in downward)
    triangles.free()
    if downward:
        problems.append(f"{len(downward)} faces turned down above the slab top at {where}")
    return problems


def reach_of(point):
    """How far a point lies out along the nearest of the slab's six edge normals."""
    return max(point.x * math.cos(math.radians(60.0 * index)) + point.y * math.sin(math.radians(60.0 * index)) for index in range(6))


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
    parts = build_parts(collection)
    mesh = combine(parts[0], parts[1:], collection, "UNION")
    mountain = bpy.data.objects.new(PARTS + "_mountain", mesh)
    collection.objects.link(mountain)
    # One cutter per step: overlapping boxes in one operand would intersect themselves.
    cutters = [part_object(collection, f"quarry_{step}", lambda builder, floor=floor, back=back: quarry_cut(builder, floor, back), quarry_colour) for step, (floor, back) in enumerate(QUARRY_STEPS)]
    mesh = combine(mountain, cutters, collection, "DIFFERENCE")
    mountain = bpy.data.objects.new(PARTS + "_quarried", mesh)
    collection.objects.link(mountain)
    mesh = combine(mountain, [part_object(collection, "ore", ore_lumps, ore_colour)], collection, "UNION")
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
