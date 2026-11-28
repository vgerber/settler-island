class_name OreMountainArt
extends RefCounted
## The ground of an ore tile as a mountain, modelled and painted in Blender (`tools/blender/ore_mountain.blend`,
## exported to `MODEL` by `tools/blender/export_models.py`): terraces that fall to the slab rim, a flat plateau for
## the number chip, a ledge for the robber, a shelf for the mine, and faceted summits behind the plateau. Shape and
## facet colours both come from the model. Heights are above the slab top. The constants below are where the game
## places things on it; the clay kit test checks the model against them.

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
## Side of the lookup cells that bucket the model's triangles for height queries.
const CELL := 0.1

static var _points := PackedVector3Array()
static var _colors := PackedColorArray()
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


## The mountain top as faceted triangles in the model's colours.
static func add_top(result: ClayBuilder) -> void:
	_load()
	var lift := Vector3(0.0, HexSlabArt.HEIGHT, 0.0)
	var points := PackedVector3Array()
	var colors := PackedColorArray()
	for first in range(0, _points.size(), 3):
		points.append_array(PackedVector3Array([_points[first] + lift, _points[first + 1] + lift, _points[first + 2] + lift]))
		colors.append(_colors[first])
	result.add_facets(points, colors)


## Reads the model's triangles and colours once, in the winding `ClayBuilder` expects. The summits are closed rock meshes, so the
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
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		for index: int in arrays[Mesh.ARRAY_INDEX]:
			_points.append(placement * vertices[index])
			# glTF stores vertex colours linear; the clay kit's colours are sRGB like the palette.
			_colors.append(colors[index].linear_to_srgb() if index < colors.size() else Color.MAGENTA)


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
		var second_color := _colors[first + 1]
		_colors[first + 1] = _colors[first + 2]
		_colors[first + 2] = second_color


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
