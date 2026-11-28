class_name ClayPropsArt
extends RefCounted
## Props of a clay tile: terraced clay pits, brick stacks, a kiln and clumps, modelled in Blender
## (`tools/blender/props_clay.blend`, variants picked by the tile's seed). Placed by `TerrainPropsArt` helpers.

const LIBRARY := "props_clay"
const KILN_TRIES := 30


static func add(result: ClayBuilder, generator: RandomNumberGenerator, taken: Array[Vector3]) -> void:
	_add_kiln(result, generator, taken)
	_scatter(result, generator, taken, "mound_", 2, 0.2)
	_scatter(result, generator, taken, "brick_stack_", 4, 0.16)
	_scatter(result, generator, taken, "clump_", 6, 0.09)


static func _scatter(result: ClayBuilder, generator: RandomNumberGenerator, taken: Array[Vector3], prefix: String, count: int, room: float) -> void:
	for index in count:
		var spot := TerrainPropsArt.claim(SiResource.CLAY, generator, taken, room)
		if spot.is_finite():
			_add_model(result, generator, prefix, spot, 1.0)


## A domed kiln with a dark door and a chimney, always behind the chip so `front_scale` never shrinks it.
static func _add_kiln(result: ClayBuilder, generator: RandomNumberGenerator, taken: Array[Vector3]) -> void:
	var spot := Vector3.INF
	for attempt in KILN_TRIES:
		spot = TerrainPropsArt.claim(SiResource.CLAY, generator, taken, 0.23)
		if not spot.is_finite() or spot.z <= TerrainPropsArt.TALL_FRONT_LIMIT:
			break
		taken.pop_back()
		spot = Vector3.INF
	if not spot.is_finite():
		return
	var variants := ModelLibrary.models(LIBRARY, "kiln_")
	result.merge(ModelLibrary.placed(LIBRARY, variants[generator.randi() % variants.size()], Transform3D(Basis.IDENTITY, spot)))


static func _add_model(result: ClayBuilder, generator: RandomNumberGenerator, prefix: String, spot: Vector3, scale: float) -> void:
	var variants := ModelLibrary.models(LIBRARY, prefix)
	var model := variants[generator.randi() % variants.size()]
	result.merge(ModelLibrary.placed(LIBRARY, model, TerrainPropsArt.placed(spot, Vector3.ONE * scale, generator.randf() * TAU)))
