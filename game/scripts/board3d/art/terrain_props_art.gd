class_name TerrainPropsArt
extends RefCounted
## Clay props of one tile, placed by a hash of its cube coordinates (`q`, `r`); each terrain lives in its own
## `<Terrain>PropsArt`, this file dispatches and holds the shared placement helpers. Dense enough to read at the default
## zoom: pine and broadleaf forests, sheep with a fence, ploughed wheat rows with a windmill, hay cart and bales, snowy peaks
## with a quarry and mining tools, a terraced clay pit with a kiln, dunes with a cactus. The mesh origin is the tile centre on the
## slab top (y = `HexSlabArt.HEIGHT` on the table); every prop stands on `HexSlabArt.ground`. Props stay between
## radius `RING_MIN` and `RING_MAX` (the number chip owns the middle, the settlements the corners), tall ones
## stay behind the chip (`TALL_FRONT_LIMIT`), and the spots of the robber beside the chip and of the Pedlar are kept free.

const RING_MIN := 0.44
const RING_MAX := 0.7
## Tall props nearer the camera than this shrink (`_front_scale`) so they never hide the chip.
const TALL_FRONT_LIMIT := 0.15
## A prop's centre plus its `room` never reaches past this (the slab edge is at 0.85).
const EDGE_REACH := 0.79
const PLACEMENT_TRIES := 40
## Tall props nearer the camera shrink so their tops stay clear of the chip (about the camera's tilt).
const FRONT_SLOPE := 1.6
const FRONT_MIN_SCALE := 0.5
## How much room the robber (`RobberArt.spot_on`) needs.
const ROBBER_ROOM := 0.34
## The Pedlar's spot (`TidePieces.pedlar_spot`) is kept free too, whether or not the tile ever holds it.
const PEDLAR_ROOM := 0.26

static var _cache: Dictionary = {}


static func props(terrain: String, q: int, r: int) -> ArrayMesh:
	var key := "%s:%d:%d" % [terrain, q, r]
	if not _cache.has(key):
		_cache[key] = builder(terrain, q, r).to_mesh()
	return _cache[key]


static func builder(terrain: String, q: int, r: int) -> ClayBuilder:
	var result := ClayBuilder.new()
	var generator := ClayRandom.for_tile(q, r, terrain.hash())
	var spot := RobberArt.spot_on(terrain)
	var pedlar := TidePieces.pedlar_spot(terrain)
	var taken: Array[Vector3] = [Vector3(spot.x, ROBBER_ROOM, spot.y), Vector3(pedlar.x, PEDLAR_ROOM, pedlar.y)]
	match terrain:
		SiResource.CLAY:
			ClayPropsArt.add(result, generator, taken)
		SiResource.WOOD:
			WoodPropsArt.add(result, generator, taken)
		SiResource.SHEEP:
			SheepPropsArt.add(result, generator, taken)
		SiResource.WHEAT:
			WheatPropsArt.add(result, generator, taken)
		SiResource.ORE:
			OrePropsArt.add(result, generator, taken)
		_:
			DesertPropsArt.add(result, generator, taken)
	return result


## A free spot for a prop of `room` radius on the ring, standing on the ground, or `Vector3.INF` when the tile is
## full. `taken` holds (x, room, z) of every claimed spot.
static func claim(terrain: String, generator: RandomNumberGenerator, taken: Array[Vector3], room: float) -> Vector3:
	for attempt in PLACEMENT_TRIES:
		var angle := generator.randf() * TAU
		var radius := generator.randf_range(RING_MIN, minf(RING_MAX, EDGE_REACH - room))
		var spot := Vector2(cos(angle), sin(angle)) * radius
		if is_free(spot, room, taken):
			taken.append(Vector3(spot.x, room, spot.y))
			return Vector3(spot.x, HexSlabArt.ground(terrain, spot.x, spot.y) - HexSlabArt.RELIEF_LIFT, spot.y)
	return Vector3.INF


## Scale that keeps a prop of `height` from standing over the chip when it is nearer the camera than the chip.
static func front_scale(spot: Vector3, height: float) -> float:
	if spot.z <= TALL_FRONT_LIMIT:
		return 1.0
	return clampf((spot.z - 0.3) * FRONT_SLOPE / height, FRONT_MIN_SCALE, 1.0)


static func is_free(spot: Vector2, room: float, taken: Array[Vector3]) -> bool:
	for other in taken:
		if Vector2(other.x, other.z).distance_to(spot) < other.y + room:
			return false
	return true


static func ground_at(terrain: String, x: float, z: float) -> Vector3:
	return Vector3(x, HexSlabArt.ground(terrain, x, z) - HexSlabArt.RELIEF_LIFT, z)


## A part placed at `position` with a yaw and a scale of its own.
static func placed(position: Vector3, scale: Vector3, yaw := 0.0, tilt := Vector3.ZERO) -> Transform3D:
	var basis := Basis.from_euler(Vector3(tilt.x, yaw, tilt.z)) * Basis.from_scale(scale)
	return Transform3D(basis, position)


static func varied(color: Color, generator: RandomNumberGenerator) -> Color:
	return ClayPalette.shade(color, generator.randf_range(0.88, 1.12))


## A seeded variant of the library's `prefix` models (`pine_` picks one of `pine_a`, `pine_b`, ...) merged at `spot`
## with a random yaw and `size`; `yaw` replaces the random one.
static func add_variant(result: ClayBuilder, library: String, prefix: String, generator: RandomNumberGenerator, spot: Vector3, size: float, yaw := NAN) -> void:
	var variants := ModelLibrary.models(library, prefix)
	if variants.is_empty():
		push_error("model library %s has no %s models" % [library, prefix])
		return
	var variant := variants[generator.randi() % variants.size()]
	var heading := generator.randf() * TAU if is_nan(yaw) else yaw
	result.merge(ModelLibrary.placed(library, variant, placed(spot, Vector3.ONE * size, heading)))
