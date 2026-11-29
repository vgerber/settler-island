class_name FlatTileArt
extends RefCounted
## The decoration of a flat tile: the printed terrain icon behind the number chip, on the slab top (y = 0 of the
## mesh is `HexSlabArt.HEIGHT` on the table). The desert has none. Cached per terrain.

const ICON_CENTRE := Vector2(0.0, -0.56)
const ICON_SIZE := 0.5
const LIFT := 0.002

static var _cache: Dictionary = {}


static func icon(terrain: String) -> ArrayMesh:
	if not _cache.has(terrain):
		_cache[terrain] = builder(terrain).to_mesh()
	return _cache[terrain]


static func builder(terrain: String) -> ClayBuilder:
	var result := ClayBuilder.new()
	if terrain != HexSlabArt.DESERT:
		FlatIconArt.add(result, terrain, Transform3D.IDENTITY, ICON_CENTRE, ICON_SIZE, LIFT)
	return result
