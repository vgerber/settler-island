class_name OreMountainArt
extends RefCounted
## The ground of an ore tile as a mountain, modelled in Blender (`tools/blender/ore_mountain.py`, exported to `MODEL`):
## terraces that fall to the slab rim, a flat plateau for the number chip, a ledge for the robber, a shelf for the
## mine, and faceted summits behind the plateau. Only the shape comes from the model; the facets are coloured here
## with the game palette. Heights are above the slab top. The constants below mirror the script's and are checked
## against the model by the clay kit test.

const MODEL := "res://assets/models/ore_mountain.glb"
const STRATUM := 0.085
## The chip plateau: three strata high, flat up to `PLATEAU_RADIUS`.
const PLATEAU := STRATUM * 3.0
const PLATEAU_RADIUS := 0.38
## The robber's ledge (at `TerrainPropsArt.ROBBER_SPOT`) and the mine shelf, a flat strip at plateau height.
const LEDGE_HEIGHT := STRATUM * 2.0
const SHELF_START := Vector2(0.38, -0.4)
const SHELF_END := Vector2(0.66, -0.1)
const SNOW_HEIGHT := 0.6
## The summits are steep, so a facet holds snow once it faces up a little.
const SNOW_FLATNESS := 0.15
## Share of the steep rock facets above the lower slopes that show a blue ore vein (and 0.6 of that a rust one); flat
## facets never do, since the merged ones are large.
const VEIN_SHARE := 0.03
const VEIN_FLATNESS := 0.8
const ORE_GLINT := Color("#6FA6CC")
const IRON_RUST := Color("#9A6246")
## Facets with a corner this far out toward the rim blend into the beach colour like the other tiles' rims.
const RIM_SHARE := 0.93
## Side of the lookup cells that bucket the model's triangles for height queries.
const CELL := 0.1

static var _points := PackedVector3Array()
static var _cells: Dictionary = {}
static var _loaded := false


## Height of the mountain's top surface above the slab top at (`x`, `z`) of the tile, without the relief lift.
static func height(x: float, z: float) -> float:
	_load()
	var key := Vector2i(floori(x / CELL), floori(z / CELL))
	var highest := HexSlabArt.RELIEF_LIFT
	for first: int in _cells.get(key, PackedInt32Array()):
		highest = maxf(highest, _height_on(first, Vector2(x, z)))
	return highest - HexSlabArt.RELIEF_LIFT


## The mountain top as faceted triangles, coloured by height and slope.
static func add_top(result: ClayBuilder, top: Color, sand: Color) -> void:
	_load()
	var generator := ClayRandom.for_tile(0, 0, SiResource.ORE.hash())
	var points := PackedVector3Array()
	var colors := PackedColorArray()
	var lift := Vector3(0.0, HexSlabArt.HEIGHT, 0.0)
	for first in range(0, _points.size(), 3):
		var corners := PackedVector3Array([_points[first] + lift, _points[first + 1] + lift, _points[first + 2] + lift])
		points.append_array(corners)
		var color := _facet_color(top, corners, generator)
		colors.append(color.lerp(sand, HexSlabArt.BEACH_SHARE * 0.6) if _touches_rim(corners) else color)
	result.add_facets(points, colors)


## Grey rock that lightens with height, darker on cliffs; snow on the tops; a few blue ore and rust veins in the faces.
static func _facet_color(top: Color, corners: PackedVector3Array, generator: RandomNumberGenerator) -> Color:
	var above := (corners[0].y + corners[1].y + corners[2].y) / 3.0 - HexSlabArt.HEIGHT
	var flatness := absf((corners[1] - corners[0]).cross(corners[2] - corners[0]).normalized().y)
	var shade: float = HexSlabArt.FACET_SHADES[generator.randi() % HexSlabArt.FACET_SHADES.size()]
	var roll := generator.randf()
	if above > SNOW_HEIGHT and flatness > SNOW_FLATNESS:
		return ClayPalette.shade(ClayPalette.mute(Palette.PEAK_SNOW), shade)
	var band := int(roundf(above / STRATUM))
	var rock := top.lerp(ClayPalette.mute(ClayPalette.STONE_GREY), 0.2 + 0.3 * float(band % 3) / 2.0)
	rock = ClayPalette.shade(rock, 1.06 if flatness > 0.9 else 0.74)
	var can_vein := above > PLATEAU * 0.6 and flatness < VEIN_FLATNESS
	if can_vein and roll < VEIN_SHARE:
		return ClayPalette.shade(ClayPalette.mute(ORE_GLINT), shade)
	if can_vein and roll < VEIN_SHARE * 1.6:
		return ClayPalette.shade(ClayPalette.mute(IRON_RUST), shade)
	return ClayPalette.shade(rock, shade)


static func _touches_rim(corners: PackedVector3Array) -> bool:
	for corner in corners:
		var reach := HexSlabArt.hex_outline(atan2(corner.z, corner.x), HexSlabArt.BEVEL)
		if Vector2(corner.x, corner.z).length() > reach * RIM_SHARE:
			return true
	return false


## Reads the model's triangles once, in the winding `ClayBuilder` expects. The summits are closed rock meshes, so the
## winding is decided for the whole model (most area faces up), not per facet.
static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	var scene := load(MODEL) as PackedScene
	if scene == null:
		push_error("ore mountain model %s is missing" % MODEL)
		return
	var root := scene.instantiate()
	for found in root.find_children("*", "MeshInstance3D", true, false):
		_append_mesh(found as MeshInstance3D)
	root.free()
	if _upward_area() < 0.0:
		_flip_winding()
	_bucket()


static func _append_mesh(mesh_instance: MeshInstance3D) -> void:
	var placement := _placement(mesh_instance)
	for surface in mesh_instance.mesh.get_surface_count():
		var arrays := mesh_instance.mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for index: int in arrays[Mesh.ARRAY_INDEX]:
			_points.append(placement * vertices[index])


## The node's transform within the scene, which is not in a tree when this runs.
static func _placement(node: Node3D) -> Transform3D:
	var placement := node.transform
	var parent := node.get_parent()
	while parent is Node3D:
		placement = (parent as Node3D).transform * placement
		parent = parent.get_parent()
	return placement


static func _upward_area() -> float:
	var total := 0.0
	for first in range(0, _points.size(), 3):
		total += (_points[first + 1] - _points[first]).cross(_points[first + 2] - _points[first]).y
	return total


static func _flip_winding() -> void:
	for first in range(0, _points.size(), 3):
		var second := _points[first + 1]
		_points[first + 1] = _points[first + 2]
		_points[first + 2] = second


static func _bucket() -> void:
	for first in range(0, _points.size(), 3):
		var low := Vector2(minf(minf(_points[first].x, _points[first + 1].x), _points[first + 2].x), minf(minf(_points[first].z, _points[first + 1].z), _points[first + 2].z))
		var high := Vector2(maxf(maxf(_points[first].x, _points[first + 1].x), _points[first + 2].x), maxf(maxf(_points[first].z, _points[first + 1].z), _points[first + 2].z))
		for column in range(floori(low.x / CELL), floori(high.x / CELL) + 1):
			for row in range(floori(low.y / CELL), floori(high.y / CELL) + 1):
				var bucket: PackedInt32Array = _cells.get(Vector2i(column, row), PackedInt32Array())
				bucket.append(first)
				_cells[Vector2i(column, row)] = bucket


## Height of the triangle starting at `first` over `spot`, or -INF when the spot is outside it.
static func _height_on(first: int, spot: Vector2) -> float:
	var a := _points[first]
	var b := _points[first + 1]
	var c := _points[first + 2]
	var area := Vector2(b.x - a.x, b.z - a.z).cross(Vector2(c.x - a.x, c.z - a.z))
	if absf(area) < 0.0000001:
		return -INF
	var offset := spot - Vector2(a.x, a.z)
	var second := offset.cross(Vector2(c.x - a.x, c.z - a.z)) / area
	var third := Vector2(b.x - a.x, b.z - a.z).cross(offset) / area
	if second < -0.0001 or third < -0.0001 or second + third > 1.0001:
		return -INF
	return a.y + (b.y - a.y) * second + (c.y - a.y) * third
