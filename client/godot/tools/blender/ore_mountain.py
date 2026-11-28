# Builds the ore tile's mountain top in Blender and exports it to client/godot/assets/models/ore_mountain.glb.
# Run with `blender -b -P client/godot/tools/blender/ore_mountain.py` (it clears the scene first). Only the shape is
# exported; Godot colours the facets (OreMountainArt), so the palette stays in one place. Heights above the slab
# top; Godot frame (x right, z toward the camera, y up) is written to Blender as (x, -z, y).
import math
import os

import bmesh
import bpy
from mathutils import Vector, noise

APOTHEM, BEVEL, CORNER_REACH = 0.8517, 0.07, 1.0
STRATUM = 0.085
PLATEAU = STRATUM * 3.0
PLATEAU_RADIUS = 0.38
RIM_FADE_END = 0.84
LIFT = 0.004
ROBBER_SPOT = (-0.5, 0.05)
LEDGE_HEIGHT, LEDGE_FLAT, LEDGE_BLEND = STRATUM * 2.0, 0.13, 0.27
SHELF_START, SHELF_END, SHELF_FLAT, SHELF_BLEND = (0.38, -0.4), (0.66, -0.1), 0.1, 0.22
# Peaks as (x, z, height, radius): a broad massif behind the plateau, tallest in the middle of the back.
PEAKS = [
    (0.0, -0.46, 0.82, 0.62),
    (-0.42, -0.34, 0.64, 0.5),
    (0.46, -0.44, 0.6, 0.46),
    (-0.66, 0.02, 0.4, 0.34),
    (0.2, -0.62, 0.52, 0.32),
]
RINGS, COLUMNS = 36, 72
## The heightfield carries only the lower part of each peak; the rock masses (ROCKS) make the summits.
FOOTHILL_SHARE = 0.45
TERRACE_WANDER = 0.0
## Rock masses as (x, z, height, radius, lean): displaced icospheres that form the summits behind the plateau.
ROCKS = [
    (0.0, -0.52, 0.92, 0.42, 0.0),
    (-0.4, -0.4, 0.7, 0.36, -0.1),
    (0.42, -0.48, 0.66, 0.34, 0.08),
    (0.2, -0.68, 0.58, 0.28, 0.05),
    (-0.7, -0.3, 0.44, 0.22, -0.12),
    (-0.2, -0.66, 0.54, 0.28, 0.0),
]
ROCK_DISPLACE = 0.07
ROCK_DECIMATE = 0.35
DISSOLVE_DEGREES = 22.0
SEED = 3.1
OUTPUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets", "models", "ore_mountain.glb")


def smoothstep(low, high, value):
    share = min(max((value - low) / (high - low), 0.0), 1.0)
    return share * share * (3.0 - 2.0 * share)


def lerp(start, end, share):
    return start + (end - start) * share


def hex_outline(angle, inset):
    offset = math.fmod(angle + math.pi / 6.0, math.pi / 3.0)
    if offset < 0.0:
        offset += math.pi / 3.0
    offset -= math.pi / 6.0
    bent = CORNER_REACH * (math.pi / 6.0) * math.sin(offset * 3.0)
    return (APOTHEM - inset) / math.cos(bent)


def distance_to_segment(point, start, end):
    along = (end[0] - start[0], end[1] - start[1])
    share = ((point[0] - start[0]) * along[0] + (point[1] - start[1]) * along[1]) / (along[0] ** 2 + along[1] ** 2)
    share = min(max(share, 0.0), 1.0)
    return math.hypot(point[0] - start[0] - along[0] * share, point[1] - start[1] - along[1] * share)


def peak_height(x, z):
    tallest = 0.0
    for peak_x, peak_z, top, radius in PEAKS:
        angle = math.atan2(z - peak_z, x - peak_x)
        # Spurs: the reach wobbles with the angle, so each peak has ridges and gullies instead of a round cone.
        reach = radius * (0.88 + 0.12 * abs(math.sin(angle * 2.5 + peak_x * 7.0)))
        share = max(0.0, 1.0 - math.hypot(x - peak_x, z - peak_z) / reach)
        roughness = 1.0 + 0.1 * noise.noise(Vector((x * 4.5, z * 4.5, SEED + peak_x)))
        # A convex profile (power below one) gives chunky shoulders and a blunt top.
        tallest = max(tallest, top * (share ** 0.85) * roughness)
    return tallest


def height(x, z):
    distance = math.hypot(x, z)
    body = PLATEAU * (1.0 - smoothstep(PLATEAU_RADIUS, RIM_FADE_END, distance))
    peaks = peak_height(x, z) * FOOTHILL_SHARE
    peaks *= smoothstep(PLATEAU_RADIUS - 0.02, PLATEAU_RADIUS + 0.14, distance)
    peaks *= 1.0 - smoothstep(0.62, 0.88, distance)
    value = max(body, peaks)
    # Strata whose edges wander, so the terraces read as rock layers rather than contour rings.
    level = value / STRATUM + noise.noise(Vector((x * 6.0, z * 6.0, SEED))) * TERRACE_WANDER
    floor = math.floor(level)
    terraced = (floor + smoothstep(0.72, 0.96, level - floor)) * STRATUM
    terraced = min(max(terraced, value - STRATUM * 0.6), value + STRATUM * 0.3)
    terraced = lerp(PLATEAU, terraced, smoothstep(SHELF_FLAT, SHELF_BLEND, distance_to_segment((x, z), SHELF_START, SHELF_END)))
    terraced = lerp(PLATEAU, terraced, smoothstep(PLATEAU_RADIUS - 0.04, PLATEAU_RADIUS + 0.02, distance))
    ledge = math.hypot(x - ROBBER_SPOT[0], z - ROBBER_SPOT[1])
    terraced = lerp(LEDGE_HEIGHT, terraced, smoothstep(LEDGE_FLAT, LEDGE_BLEND, ledge))
    rim = 1.0 - smoothstep(0.8, 1.0, distance / hex_outline(math.atan2(z, x), BEVEL))
    return LIFT + max(terraced, 0.0) * rim


def build():
    for existing in list(bpy.data.objects):
        bpy.data.objects.remove(existing, do_unlink=True)
    mesh_builder = bmesh.new()

    def vertex(x, z):
        return mesh_builder.verts.new((x, -z, height(x, z)))

    centre = vertex(0.0, 0.0)
    rings = []
    for ring in range(1, RINGS + 1):
        row = []
        for column in range(COLUMNS):
            angle = math.tau * column / COLUMNS
            radius = hex_outline(angle, BEVEL) * ring / RINGS
            row.append(vertex(math.cos(angle) * radius, math.sin(angle) * radius))
        rings.append(row)
    for vertex_on_rim in rings[-1]:
        vertex_on_rim.co.z = LIFT
    for column in range(COLUMNS):
        following = (column + 1) % COLUMNS
        mesh_builder.faces.new((centre, rings[0][following], rings[0][column]))
    for ring in range(RINGS - 1):
        for column in range(COLUMNS):
            following = (column + 1) % COLUMNS
            mesh_builder.faces.new((rings[ring][column], rings[ring][following], rings[ring + 1][following], rings[ring + 1][column]))
    mesh = bpy.data.meshes.new("OreMountain")
    mesh_builder.to_mesh(mesh)
    mesh_builder.free()
    mountain = bpy.data.objects.new("OreMountain", mesh)
    bpy.context.collection.objects.link(mountain)
    # The rim must stay on the hex outline so it meets the slab bevel: keep it out of the decimation.
    keep = mountain.vertex_groups.new(name="Rim")
    rim_start = 1 + (RINGS - 1) * COLUMNS
    keep.add(list(range(rim_start, rim_start + COLUMNS)), 1.0, "REPLACE")
    # Planar decimation merges near-flat neighbours into large facets: crisp terrace treads, few slivers.
    decimate = mountain.modifiers.new("Decimate", "DECIMATE")
    decimate.decimate_type = "DISSOLVE"
    decimate.angle_limit = math.radians(DISSOLVE_DEGREES)
    decimate.use_dissolve_boundaries = False
    triangulate = mountain.modifiers.new("Triangulate", "TRIANGULATE")
    triangulate.quad_method = "BEAUTY"
    triangulate.ngon_method = "BEAUTY"
    return mountain


def add_rocks():
    texture = bpy.data.textures.get("OreRock") or bpy.data.textures.new("OreRock", "VORONOI")
    texture.noise_scale = 0.14
    rocks = []
    for index, (x, z, top, radius, lean) in enumerate(ROCKS):
        bpy.ops.mesh.primitive_cone_add(vertices=7, radius1=radius, radius2=radius * 0.12, depth=top * 1.15,
                                        location=(x, -z, top * 0.5 - top * 0.075))
        rock = bpy.context.active_object
        rock.name = "OreRock%d" % index
        # A leaning, faceted summit whose foot sinks into the terraces.
        rock.rotation_euler = (lean, lean * 0.6, index * 1.3)
        subdivide = rock.modifiers.new("Subdivide", "SUBSURF")
        subdivide.subdivision_type = "SIMPLE"
        subdivide.levels = 2
        displace = rock.modifiers.new("Displace", "DISPLACE")
        displace.texture = texture
        displace.strength = ROCK_DISPLACE / max(radius, 0.01)
        displace.texture_coords = "GLOBAL"
        decimate = rock.modifiers.new("Decimate", "DECIMATE")
        decimate.ratio = ROCK_DECIMATE
        rocks.append(rock)
    return rocks


def export(mountain):
    os.makedirs(os.path.dirname(OUTPUT), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for part in [mountain] + [rock for rock in bpy.data.objects if rock.name.startswith("OreRock")]:
        part.select_set(True)
    bpy.context.view_layer.objects.active = mountain
    bpy.ops.export_scene.gltf(filepath=os.path.normpath(OUTPUT), use_selection=True, export_apply=True,
                              export_normals=False, export_materials="NONE", export_yup=True)


if __name__ == "__main__":
    MOUNTAIN = build()
    add_rocks()
    if os.environ.get("ORE_MOUNTAIN_EXPORT") == "1" or bpy.app.background:
        export(MOUNTAIN)
