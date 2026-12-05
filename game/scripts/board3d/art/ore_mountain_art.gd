class_name OreMountainArt
extends RefCounted
## The ground of an ore tile as a mountain, modelled and painted in Blender (`tools/blender/ore_mountain.blend`,
## exported to `assets/models/ore_mountain.glb` and read through `ModelLibrary`): terraces that fall to the slab rim,
## a flat plateau for the number chip, a ledge for the robber, a shelf for the mining tools, and faceted summits behind
## the plateau, the right one with a quarry cut into its flank toward the shelf. Shape and facet colours both come from
## the model. Heights are above the slab top. The constants below are where the game places things on it; the clay kit
## test checks the model against them.

const LIBRARY := "ore_mountain"
const MODEL := "ore_mountain"
const STRATUM := 0.085
## The chip plateau: three strata high, flat up to `PLATEAU_RADIUS`.
const PLATEAU := STRATUM * 3.0
const PLATEAU_RADIUS := 0.38
## The robber's ledge (at `TerrainPropsArt.ROBBER_SPOT`) and the tool shelf, a flat strip at plateau height.
const LEDGE_HEIGHT := STRATUM * 2.0
const SHELF_START := Vector2(0.33, -0.3)
const SHELF_END := Vector2(0.62, -0.08)
const SNOW_HEIGHT := 0.38
## Side of the lookup cells that bucket the model's triangles for height queries.
const CELL := 0.1

static var _points := PackedVector3Array()
static var _cells: Dictionary = {}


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
	result.merge(ModelLibrary.builder(LIBRARY, MODEL, Vector3(0.0, HexSlabArt.HEIGHT, 0.0)))


## Buckets the model's triangles into cells once, for the height queries.
static func _load() -> void:
	if not _points.is_empty():
		return
	_points = ModelLibrary.triangles(LIBRARY, MODEL)
	_bucket()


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
