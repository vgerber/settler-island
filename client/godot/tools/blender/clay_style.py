# Helpers every Blender author of the board kit imports, so all libraries share one clay style:
#   import sys; sys.path.insert(0, "<repo>/client/godot/tools/blender"); import clay_style as clay
# Colours are sRGB triples (r, g, b) in 0..1, like the game's palette. The colour attribute `Col` is a BYTE_COLOR
# attribute on the face corners and is written through `color_srgb`; Blender hands it to glTF as linear colour and the
# game converts it back with `linear_to_srgb` (ModelLibrary), so what you paint is what the game shows.
import colorsys
import json
import os

import bmesh
import bpy

HERE = os.path.dirname(os.path.abspath(__file__))
COLOR_ATTRIBUTE = "Col"

with open(os.path.join(HERE, "palette.json"), encoding="utf-8") as palette_file:
    _PALETTE = json.load(palette_file)

SATURATION = _PALETTE["saturation"]
FACET_SHADES = _PALETTE["facet_shades"]


def color(name):
    """A palette colour by dotted name: `clay.WOOD_BROWN`, `terrain.Wood`, `game.PIER`, `seat.0`."""
    group, _, key = name.partition(".")
    if key not in _PALETTE[group]:
        raise KeyError(f"palette.json has no colour {name}")
    return _hex_to_color(_PALETTE[group][key])


def _hex_to_color(text):
    return tuple(int(text[index : index + 2], 16) / 255.0 for index in (0, 2, 4))


def mute(rgb):
    """The same hue with the clay saturation, like ClayPalette.mute."""
    hue, saturation, value = colorsys.rgb_to_hsv(*rgb[:3])
    return colorsys.hsv_to_rgb(hue, saturation * SATURATION, value)


def shade(rgb, factor):
    """Lighter (above 1) or darker (below 1): top and trim 1.1, grooves and undersides 0.7-0.85."""
    return tuple(min(1.0, channel * factor) for channel in rgb[:3])


def ao(rgb, height, reach=0.12, floor_factor=0.7):
    """Baked ambient occlusion: darkens a colour toward `floor_factor` on the ground, none above `reach`."""
    share = max(0.0, min(1.0, height / reach))
    return shade(rgb, floor_factor + (1.0 - floor_factor) * share)


def flat(target):
    """Flat shading, one normal per face, like the whole kit."""
    for polygon in target.data.polygons:
        polygon.use_smooth = False


def bevel(target, width=0.015):
    """The edge bevel every visible wooden or clay edge gets: one segment, applied when exporting."""
    modifier = target.modifiers.new("clay_bevel", "BEVEL")
    modifier.width = width
    modifier.segments = 1
    modifier.limit_method = "ANGLE"
    return modifier


def paint_faces(target, rule):
    """Paints every face with `rule(polygon)`, which returns an sRGB triple. `polygon.center` is in object space."""
    mesh = target.data
    attribute = mesh.color_attributes.get(COLOR_ATTRIBUTE)
    if attribute is None:
        attribute = mesh.color_attributes.new(COLOR_ATTRIBUTE, "BYTE_COLOR", "CORNER")
    mesh.color_attributes.active_color = attribute
    mesh.color_attributes.render_color_index = list(mesh.color_attributes).index(attribute)
    for polygon in mesh.polygons:
        red, green, blue = rule(polygon)[:3]
        for corner in polygon.loop_indices:
            attribute.data[corner].color_srgb = (red, green, blue, 1.0)


def check(target, budget):
    """Returns the problems of an object: triangles over `budget`, smooth faces, loose geometry, unpainted faces."""
    problems = []
    evaluated = target.evaluated_get(bpy.context.evaluated_depsgraph_get())
    mesh = evaluated.to_mesh()
    try:
        triangles = sum(len(polygon.vertices) - 2 for polygon in mesh.polygons)
        if triangles > budget:
            problems.append(f"{target.name}: {triangles} triangles, budget {budget}")
        smooth = sum(1 for polygon in mesh.polygons if polygon.use_smooth)
        if smooth:
            problems.append(f"{target.name}: {smooth} faces are not flat shaded")
        problems.extend(_loose_geometry(target, mesh))
        problems.extend(_unpainted(target, mesh))
    finally:
        evaluated.to_mesh_clear()
    print(f"{target.name}: {triangles} triangles", "OK" if not problems else problems)
    return problems


def _loose_geometry(target, mesh):
    builder = bmesh.new()
    builder.from_mesh(mesh)
    loose_vertices = sum(1 for vertex in builder.verts if not vertex.link_edges)
    loose_edges = sum(1 for edge in builder.edges if not edge.link_faces)
    builder.free()
    if loose_vertices or loose_edges:
        return [f"{target.name}: {loose_vertices} loose vertices, {loose_edges} loose edges"]
    return []


def _unpainted(target, mesh):
    attribute = mesh.color_attributes.get(COLOR_ATTRIBUTE)
    if attribute is None:
        return [f"{target.name}: no colour attribute {COLOR_ATTRIBUTE}"]
    unpainted = sum(1 for polygon in mesh.polygons if _is_unpainted(attribute, polygon))
    if unpainted:
        return [f"{target.name}: {unpainted} unpainted faces"]
    return []


def _is_unpainted(attribute, polygon):
    return any(attribute.data[corner].color[3] < 0.5 for corner in polygon.loop_indices)
