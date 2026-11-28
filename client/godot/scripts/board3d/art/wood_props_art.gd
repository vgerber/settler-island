class_name WoodPropsArt
extends RefCounted
## Props of a wood tile: pine and broadleaf forest with stumps, logs, mushrooms and bushes, modelled in Blender
## (`tools/blender/props_wood.blend`, `ModelLibrary` library `props_wood`). Placed by `TerrainPropsArt` helpers, seeded per tile.

const LIBRARY := "props_wood"
const TREE_ROOM := 0.11
const PINE_HEIGHT := 0.6
const BROADLEAF_HEIGHT := 0.58


static func add(result: ClayBuilder, generator: RandomNumberGenerator, taken: Array[Vector3]) -> void:
	var count := generator.randi_range(13, 16)
	for index in count:
		var spot := TerrainPropsArt.claim(SiResource.WOOD, generator, taken, TREE_ROOM)
		if not spot.is_finite():
			continue
		match index % 4:
			0, 1:
				_add_tree(result, generator, spot, "pine_", PINE_HEIGHT)
			2:
				_add_tree(result, generator, spot, "broadleaf_", BROADLEAF_HEIGHT)
			_:
				TerrainPropsArt.add_variant(result, LIBRARY, "stump_", generator, spot, generator.randf_range(0.9, 1.2))
	_add_scatter(result, generator, taken, "bush_", 3, 0.08)
	_add_scatter(result, generator, taken, "mushroom_", 2, 0.05)
	_add_scatter(result, generator, taken, "log_", 1, 0.12)


static func _add_tree(result: ClayBuilder, generator: RandomNumberGenerator, spot: Vector3, prefix: String, height: float) -> void:
	var size := generator.randf_range(0.8, 1.1) * TerrainPropsArt.front_scale(spot, height)
	TerrainPropsArt.add_variant(result, LIBRARY, prefix, generator, spot, size)


static func _add_scatter(result: ClayBuilder, generator: RandomNumberGenerator, taken: Array[Vector3], prefix: String, count: int, room: float) -> void:
	for index in count:
		var spot := TerrainPropsArt.claim(SiResource.WOOD, generator, taken, room)
		if spot.is_finite():
			TerrainPropsArt.add_variant(result, LIBRARY, prefix, generator, spot, generator.randf_range(0.85, 1.15))
