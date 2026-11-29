class_name TableArt
extends RefCounted
## The walnut table top and the seat stands, modelled in Blender: flat facets, no texture. The table top is at y = 0 (the mesh hangs below); the water hexes
## (`WaterArt`) and the land slabs (`HexSlabArt`) stand on it.
## x/z are the board's 2D x/y in hex units, the island centred on the origin.

## The modelled top is 21 x 14.8; it is stretched in x/z (`BoardArt.table`) so the island, piers and stands stand far
## from the rim and the view's corners show wood in every window shape.
const MODEL_HALF_WIDTH := 10.5
const MODEL_HALF_DEPTH := 7.4
const TABLE_SCALE := 1.6
const TABLE_HALF_WIDTH := MODEL_HALF_WIDTH * TABLE_SCALE
const TABLE_HALF_DEPTH := MODEL_HALF_DEPTH * TABLE_SCALE
## The seat stand is a long low tray with a coloured inlay.
const STAND_HALF_WIDTH := 0.95
const STAND_HALF_DEPTH := 0.3

## The dice tray: a wooden floor in a raised rim; dice rest on the floor top.
const TRAY_HALF_WIDTH := 0.8
const TRAY_HALF_DEPTH := 0.475
const TRAY_FLOOR := 0.05
const TRAY_RIM_HEIGHT := 0.12
const TRAY_RIM_WIDTH := 0.07

## `tools/blender/table.blend`: the table, the seat stand base, inlay and rim, faceted walnut with baked-in tones.
const LIBRARY := "table"

static var _meshes: Dictionary = {}


static func table() -> ArrayMesh:
	return ModelLibrary.mesh(LIBRARY, "table")


static func seat_stand_base() -> ArrayMesh:
	return ModelLibrary.mesh(LIBRARY, "stand_base")


## White clay; tint it with `ClayMaterials.piece(seat)`.
static func seat_stand_inlay() -> ArrayMesh:
	return ModelLibrary.mesh(LIBRARY, "stand_inlay")


## Ivory frame under the inlay of the dark seat, so its dark colour reads on the walnut stand.
static func seat_stand_rim() -> ArrayMesh:
	return ModelLibrary.mesh(LIBRARY, "stand_rim")


static func dice_tray() -> ArrayMesh:
	return _mesh("dice_tray", _build_dice_tray)


static func _mesh(key: String, build: Callable) -> ArrayMesh:
	if not _meshes.has(key):
		var result := ClayBuilder.new()
		build.call(result)
		_meshes[key] = result.to_mesh()
	return _meshes[key]


static func _build_dice_tray(result: ClayBuilder) -> void:
	var wood := ClayPalette.mute(Palette.PIER).lightened(0.05)
	var floor_wood := ClayPalette.shade(wood, 0.82)
	var floor_half := Vector3(TRAY_HALF_WIDTH, TRAY_FLOOR / 2.0, TRAY_HALF_DEPTH)
	result.add_box(Transform3D(Basis.IDENTITY, Vector3(0.0, TRAY_FLOOR / 2.0, 0.0)), floor_half, floor_wood, 0.6)
	for seam in [-0.24, 0.0, 0.24]:
		var strip := Transform3D(Basis.IDENTITY, Vector3(0.0, TRAY_FLOOR + 0.001, seam))
		result.add_box(strip, Vector3(TRAY_HALF_WIDTH - TRAY_RIM_WIDTH, 0.001, 0.004), ClayPalette.shade(floor_wood, 0.6), 1.0)
	var rim_y := TRAY_RIM_HEIGHT / 2.0 + TRAY_FLOOR / 2.0
	var long_half := Vector3(TRAY_HALF_WIDTH, TRAY_RIM_HEIGHT / 2.0, TRAY_RIM_WIDTH / 2.0)
	var short_half := Vector3(TRAY_RIM_WIDTH / 2.0, TRAY_RIM_HEIGHT / 2.0, TRAY_HALF_DEPTH - TRAY_RIM_WIDTH)
	for side in [-1.0, 1.0]:
		var along := Vector3(0.0, rim_y, side * (TRAY_HALF_DEPTH - TRAY_RIM_WIDTH / 2.0))
		result.add_box(Transform3D(Basis.IDENTITY, along), long_half, wood, 0.7)
		var across := Vector3(side * (TRAY_HALF_WIDTH - TRAY_RIM_WIDTH / 2.0), rim_y, 0.0)
		result.add_box(Transform3D(Basis.IDENTITY, across), short_half, ClayPalette.shade(wood, 0.92), 0.7)
		for end in [-1.0, 1.0]:
			var corner := Vector3(side * (TRAY_HALF_WIDTH - 0.02), TRAY_RIM_HEIGHT / 2.0 + TRAY_FLOOR / 2.0 + 0.012, end * (TRAY_HALF_DEPTH - 0.02))
			result.add_box(Transform3D(Basis.IDENTITY, corner), Vector3(0.05, TRAY_RIM_HEIGHT / 2.0 + 0.012, 0.05), ClayPalette.shade(wood, 1.15), 0.7)
