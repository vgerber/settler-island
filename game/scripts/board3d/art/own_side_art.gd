class_name OwnSideArt
extends RefCounted
## The fixtures at the own seat of the 3D table UI (doc/design/table-ui-style.md): the supply rack and the hand
## tray. Both are walnut and brass vertex colours for `ClayMaterials.terrain()`. Cards are `CardArt`. Origin at the base centre, resting on y = 0, front toward +z.

const WALNUT := Color("#5A3E2A")
const WALNUT_TOP := Color("#7B5634")
const WALNUT_GROOVE := Color("#3F2B1A")
const LIGHT_WOOD := Color("#B58A5A")
const BRASS := Color("#C9A46A")
const DEV_PLUM := Color("#5B4378")
const BEVEL := 0.012

## Cost cards on the rack ledges are real cards (CardArt) leaning against the tier above at this angle.
const COST_CARD_LEAN := deg_to_rad(62.0)

## Supply rack: a low drawer, 2.8 wide and 0.6 deep, with a block per piece kind side by side (roads, settlements,
## cities) and a ledge for the cost cards in front of them. Pieces stand at `SUPPLY_PIECE_SCALE`, so the rack is
## about half the size of one that holds full-size pieces. Per block: the count, the columns (the pieces fill
## column by column), the socket pitch and half size, and the block centre x. Roads lie along x.
const RACK_HALF_WIDTH := 1.4
const RACK_HALF_DEPTH := 0.3
const RACK_BASE_HEIGHT := 0.03
const RACK_LEDGE_DEPTH := 0.11
const RACK_ROWS_CENTRE_Z := -0.04
const RACK_PAD_HALF_HEIGHT := 0.0015
const SUPPLY_PIECE_SCALE := 0.5
const RACK_ROWS := {
	"road": {"count": 15, "columns": 3, "pitch": Vector2(0.34, 0.085), "pad": Vector2(0.16, 0.037), "x": -0.9},
	"settlement": {"count": 5, "columns": 3, "pitch": Vector2(0.2, 0.2), "pad": Vector2(0.08, 0.07), "x": 0.15},
	"city": {"count": 4, "columns": 2, "pitch": Vector2(0.34, 0.3), "pad": Vector2(0.16, 0.08), "x": 0.95},
}
## On a map with sea the rack grows a ship block on its left: the ship dock, a drawer of its own joined to the rack's
## left end, holding 15 stowed ships (hulls only) in four columns, its cost cards on a ledge like the others.
const SHIP_DOCK_HALF_WIDTH := 0.82
const SHIP_ROW := {"count": 15, "columns": 4, "pitch": Vector2(0.38, 0.1), "pad": Vector2(0.17, 0.045), "x": -RACK_HALF_WIDTH - SHIP_DOCK_HALF_WIDTH}

## Hand tray: a sloped board between cheeks; five resource slots, a divider, then the dev section.
const HAND_HALF_WIDTH := 1.65
const HAND_TILT := deg_to_rad(34.0)
const HAND_SLOPE_LENGTH := 0.66
const HAND_FRONT_TOP := Vector3(0.0, 0.10, 0.33)
const HAND_SLOT_PITCH := 0.42
const HAND_FIRST_SLOT := -1.26
const HAND_DEV_SLOT := 1.15
const HAND_FRONT_Z := 0.38
const HAND_BACK_Z := -0.30


static var _cache: Dictionary = {}


static func supply_rack() -> ArrayMesh:
	return _mesh("rack", _build_rack)


static func ship_dock() -> ArrayMesh:
	return _mesh("ship_dock", _build_ship_dock)


static func hand_tray() -> ArrayMesh:
	return _mesh("hand_tray", _build_hand_tray)


## Where the piece of `kind` ("road", "settlement", "city") number `index` rests, in rack-local space. The pieces
## fill column by column, so the last indices are the right-hand columns.
static func supply_slot(kind: String, index: int) -> Vector3:
	var row := row_of(kind)
	var rows := _rows(row)
	var pitch: Vector2 = row["pitch"]
	var column := index / rows
	var line := index % rows
	var x := float(row["x"]) + (column - (int(row["columns"]) - 1) * 0.5) * pitch.x
	var z := RACK_ROWS_CENTRE_Z + (line - (rows - 1) * 0.5) * pitch.y
	return Vector3(x, RACK_BASE_HEIGHT + RACK_PAD_HALF_HEIGHT * 2.0, z)


## The piece mesh transform at its socket: scaled to `SUPPLY_PIECE_SCALE`.
static func supply_piece(kind: String, index: int) -> Transform3D:
	return Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * SUPPLY_PIECE_SCALE), supply_slot(kind, index))


## The centre of the ledge in front of a block, on its top: the spot for the mini cost cards.
static func supply_ledge(kind: String) -> Vector3:
	var row := row_of(kind)
	return Vector3(row["x"], RACK_BASE_HEIGHT, RACK_HALF_DEPTH - 0.04 - RACK_LEDGE_DEPTH * 0.5)


## Where the card stack of slot `slot` (0 to 4 the resources, 5 the dev section) lies, in tray-local space.
static func hand_slot(slot: int) -> Transform3D:
	var slot_x := HAND_DEV_SLOT if slot > 4 else HAND_FIRST_SLOT + HAND_SLOT_PITCH * slot
	var basis := Basis(Vector3.RIGHT, HAND_TILT)
	var origin := HAND_FRONT_TOP + basis * Vector3(0.0, 0.004, -(CardArt.HALF.y + 0.04))
	return Transform3D(basis, Vector3(slot_x, origin.y, origin.z))


## The raised back shelf of the Tide and Watchfires hand: its height above the tray's slope and how far it stands
## behind the resource slots.
const SHELF_RISE := 0.16
const SHELF_SETBACK := 0.62


## Where commodity `index` (0 to 2, track order) lies on the back shelf, left above the resources, in tray space.
static func shelf_slot(index: int) -> Transform3D:
	var front := hand_slot(index)
	return Transform3D(front.basis, front.origin + front.basis * Vector3(0.0, SHELF_RISE, -SHELF_SETBACK))


## The walnut ledge the commodity cards lean on, behind the left half of the tray.
static func commodity_shelf() -> ArrayMesh:
	return _mesh("commodity_shelf", _build_commodity_shelf)


static func _build_commodity_shelf(result: ClayBuilder) -> void:
	var first := shelf_slot(0)
	var last := shelf_slot(2)
	var slope := first.basis
	var centre := (first.origin + last.origin) * 0.5 + slope * Vector3(0.0, -0.03, 0.0)
	var half_width := (last.origin.x - first.origin.x) * 0.5 + CardArt.HALF.x + 0.06
	_bar(result, centre, Vector3(half_width, 0.025, CardArt.HALF.y + 0.05), WALNUT, BEVEL, slope)
	_bar(result, centre + slope * Vector3(0.0, 0.01, CardArt.HALF.y + 0.05), Vector3(half_width, 0.035, 0.016), WALNUT_TOP, 0.007, slope)
	for side in [-1.0, 1.0]:
		var post := Vector3(centre.x + side * (half_width - 0.05), centre.y * 0.5, centre.z)
		_bar(result, post, Vector3(0.04, centre.y * 0.5, 0.04), WALNUT_GROOVE, 0.006)


## The block of `kind`: a rack row, or the ship dock's for "ship".
static func row_of(kind: String) -> Dictionary:
	return SHIP_ROW if kind == "ship" else RACK_ROWS[kind]


static func _rows(row: Dictionary) -> int:
	return ceili(float(row["count"]) / float(row["columns"]))


static func _mesh(key: String, build: Callable) -> ArrayMesh:
	if not _cache.has(key):
		var result := ClayBuilder.new()
		build.call(result)
		_cache[key] = result.to_mesh()
	return _cache[key]


## A box with a small bevel (or sharp when `bevel` is 0), turned by `basis`.
static func _bar(result: ClayBuilder, centre: Vector3, half: Vector3, color: Color, bevel := BEVEL, basis := Basis.IDENTITY) -> void:
	var transform := Transform3D(basis, centre)
	if bevel <= 0.0:
		result.add_box(transform, half, color, 0.8)
		return
	var limit := minf(half.x, minf(half.y, half.z)) * 0.9
	result.add_bevelled_box(transform, half, minf(bevel, limit), color, 0.6)


static func _build_rack(result: ClayBuilder) -> void:
	_bar(result, Vector3(0.0, RACK_BASE_HEIGHT * 0.5, 0.0), Vector3(RACK_HALF_WIDTH, RACK_BASE_HEIGHT * 0.5, RACK_HALF_DEPTH), WALNUT)
	_bar(result, Vector3(0.0, RACK_BASE_HEIGHT + 0.001, 0.0), Vector3(RACK_HALF_WIDTH - 0.03, 0.001, RACK_HALF_DEPTH - 0.03), WALNUT_TOP, 0.0)
	var back := Vector3(0.0, RACK_BASE_HEIGHT + 0.03, -RACK_HALF_DEPTH + 0.02)
	_bar(result, back, Vector3(RACK_HALF_WIDTH, 0.03, 0.02), WALNUT)
	_bar(result, back + Vector3(0.0, 0.035, 0.0), Vector3(RACK_HALF_WIDTH - 0.02, 0.006, 0.012), BRASS, 0.004)
	for kind: String in RACK_ROWS:
		_add_block(result, kind, RACK_ROWS[kind])
	for side in [-1.0, 1.0]:
		_bar(result, Vector3(side * (RACK_HALF_WIDTH - 0.02), RACK_BASE_HEIGHT + 0.03, 0.0), Vector3(0.02, 0.03, RACK_HALF_DEPTH), WALNUT)


## The ship dock: the rack's drawer, back rail and outer wall at the dock's width, with the ship block in it.
static func _build_ship_dock(result: ClayBuilder) -> void:
	var centre := float(SHIP_ROW["x"])
	var half := SHIP_DOCK_HALF_WIDTH
	_bar(result, Vector3(centre, RACK_BASE_HEIGHT * 0.5, 0.0), Vector3(half, RACK_BASE_HEIGHT * 0.5, RACK_HALF_DEPTH), WALNUT)
	_bar(result, Vector3(centre, RACK_BASE_HEIGHT + 0.001, 0.0), Vector3(half - 0.03, 0.001, RACK_HALF_DEPTH - 0.03), WALNUT_TOP, 0.0)
	var back := Vector3(centre, RACK_BASE_HEIGHT + 0.03, -RACK_HALF_DEPTH + 0.02)
	_bar(result, back, Vector3(half, 0.03, 0.02), WALNUT)
	_bar(result, back + Vector3(0.0, 0.035, 0.0), Vector3(half - 0.02, 0.006, 0.012), BRASS, 0.004)
	_bar(result, Vector3(centre - half + 0.02, RACK_BASE_HEIGHT + 0.03, 0.0), Vector3(0.02, 0.03, RACK_HALF_DEPTH), WALNUT)
	_add_block(result, "ship", SHIP_ROW)


## A dark socket under every piece of a block and a light ledge strip in front of it for the cost cards.
static func _add_block(result: ClayBuilder, kind: String, row: Dictionary) -> void:
	var pad: Vector2 = row["pad"]
	for index in int(row["count"]):
		var slot := supply_slot(kind, index)
		_bar(result, Vector3(slot.x, RACK_BASE_HEIGHT + RACK_PAD_HALF_HEIGHT, slot.z), Vector3(pad.x, RACK_PAD_HALF_HEIGHT, pad.y), WALNUT_GROOVE, 0.0)
	var ledge := supply_ledge(kind)
	var half_width := float(row["columns"]) * 0.5 * (row["pitch"] as Vector2).x + 0.05
	_bar(result, Vector3(ledge.x, RACK_BASE_HEIGHT + 0.002, ledge.z), Vector3(half_width, 0.002, RACK_LEDGE_DEPTH * 0.5), LIGHT_WOOD, 0.0)


## A point on the slope `across` from the front edge (up the slope), lifted by `lift` along the slope normal.
static func _on_slope(across: float, lift: float) -> Vector3:
	return HAND_FRONT_TOP + Basis(Vector3.RIGHT, HAND_TILT) * Vector3(0.0, lift, -across)


static func _build_hand_tray(result: ClayBuilder) -> void:
	var slope := Basis(Vector3.RIGHT, HAND_TILT)
	var length := HAND_SLOPE_LENGTH
	var inner := HAND_HALF_WIDTH - 0.08
	_bar(result, Vector3(0.0, 0.015, 0.04), Vector3(HAND_HALF_WIDTH + 0.04, 0.015, 0.38), WALNUT_GROOVE, 0.0)
	_bar(result, _on_slope(length * 0.5, -0.025), Vector3(inner, 0.025, length * 0.5), WALNUT, BEVEL, slope)
	_bar(result, Vector3(0.0, 0.05, HAND_FRONT_Z - 0.05), Vector3(inner, 0.05, 0.05), WALNUT)
	_bar(result, _on_slope(0.02, 0.016), Vector3(inner, 0.016, 0.014), WALNUT_TOP, 0.007, slope)
	_add_cheeks(result)
	_add_hand_floors(result, slope)
	_add_dividers(result, slope)


## Two side walls whose top edge follows the slope.
static func _add_cheeks(result: ClayBuilder) -> void:
	var rise := tan(HAND_TILT)
	var top_front := HAND_FRONT_TOP.y - (HAND_FRONT_Z - HAND_FRONT_TOP.z) * rise + 0.03
	var top_back := HAND_FRONT_TOP.y + (HAND_FRONT_TOP.z - HAND_BACK_Z) * rise + 0.03
	var outline := PackedVector2Array([Vector2(HAND_FRONT_Z, 0.0), Vector2(HAND_BACK_Z, 0.0), Vector2(HAND_BACK_Z, top_back), Vector2(HAND_FRONT_Z, top_front)])
	var thickness := 0.08
	var turn := Basis(Vector3(0.0, 0.0, 1.0), Vector3(1.0, 0.0, 0.0), Vector3(0.0, 1.0, 0.0))
	for side in [-1.0, 1.0]:
		var inner_x := HAND_HALF_WIDTH - thickness if side > 0.0 else -HAND_HALF_WIDTH
		result.add_prism(Transform3D(turn, Vector3(inner_x, 0.0, 0.0)), outline, thickness, WALNUT_TOP, 0.6)


static func _add_hand_floors(result: ClayBuilder, slope: Basis) -> void:
	var card_middle := CardArt.HALF.y + 0.04
	for slot in 5:
		var slot_x := HAND_FIRST_SLOT + HAND_SLOT_PITCH * slot
		var centre := _on_slope(card_middle, 0.0015)
		_bar(result, Vector3(slot_x, centre.y, centre.z), Vector3(0.19, 0.0015, CardArt.HALF.y + 0.02), LIGHT_WOOD, 0.0, slope)
	var dev := _on_slope(card_middle, 0.0015)
	_bar(result, Vector3(HAND_DEV_SLOT, dev.y, dev.z), Vector3(0.46, 0.0015, CardArt.HALF.y + 0.02), ClayPalette.shade(LIGHT_WOOD, 0.85), 0.0, slope)
	var rail := _on_slope(CardArt.HALF.y + 0.04, 0.0035)
	_bar(result, Vector3(HAND_DEV_SLOT, rail.y, rail.z), Vector3(0.46, 0.0015, 0.012), DEV_PLUM, 0.0, slope)


## Thin posts between the resource slots and a plum-topped one before the dev section.
static func _add_dividers(result: ClayBuilder, slope: Basis) -> void:
	var half_length := HAND_SLOPE_LENGTH * 0.5 - 0.06
	for gap in 5:
		var slot_x := HAND_FIRST_SLOT + HAND_SLOT_PITCH * (gap + 0.5)
		var centre := _on_slope(HAND_SLOPE_LENGTH * 0.5, 0.02)
		var last: bool = gap == 4
		var half := Vector3(0.016 if last else 0.011, 0.022, half_length)
		_bar(result, Vector3(slot_x, centre.y, centre.z), half, DEV_PLUM if last else WALNUT_TOP, 0.008, slope)
