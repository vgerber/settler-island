class_name TileBackArt
extends RefCounted
## The back of a land tile as the opening deal shows it face down: the tile slab in deep sea blue with a pale hex
## emblem, flat shaded like the tiles. Built like `HexSlabArt.slab`, so it can sit on the tile's underside.

const SEA_BACK := Color("#24506E")
const RIM_BACK := Color("#16344A")
const EMBLEM_RING := Color("#E4D3A2")
const EMBLEM_CORE := Color("#C99A4A")
const RING_RADIUS := 0.5
const RING_WIDTH := 0.09
const CORE_RADIUS := 0.2
const EMBLEM_HEIGHT := 0.012

static var _mesh: ArrayMesh = null


static func back() -> ArrayMesh:
	if _mesh == null:
		_mesh = builder().to_mesh()
	return _mesh


static func builder() -> ClayBuilder:
	var result := ClayBuilder.new()
	var top := ClayPalette.mute(SEA_BACK)
	var side := ClayPalette.shade(top, 0.8)
	result.add_slab(HexSlabArt.hex_outline, HexSlabArt.HEIGHT, HexSlabArt.BEVEL, top, side, RIM_BACK, 0.78, 1, HexSlabArt.COLUMNS)
	var base := Transform3D(Basis.IDENTITY, Vector3(0.0, HexSlabArt.HEIGHT, 0.0))
	result.add_prism(base, _hexagon(RING_RADIUS), EMBLEM_HEIGHT, ClayPalette.mute(EMBLEM_RING), 1.0)
	result.add_prism(base, _hexagon(RING_RADIUS - RING_WIDTH), EMBLEM_HEIGHT * 2.0, top, 1.0)
	result.add_prism(base, _hexagon(CORE_RADIUS), EMBLEM_HEIGHT * 3.0, ClayPalette.mute(EMBLEM_CORE), 1.0)
	return result


static func _hexagon(radius: float) -> PackedVector2Array:
	var outline := PackedVector2Array()
	for corner in 6:
		var angle := TAU * corner / 6.0 + PI / 6.0
		outline.append(Vector2(cos(angle), sin(angle)) * radius)
	return outline
