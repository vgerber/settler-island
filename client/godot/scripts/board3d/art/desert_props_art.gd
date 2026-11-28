class_name DesertPropsArt
extends RefCounted
## Props of a desert tile: dunes, cacti, agaves, a dead tree and bleached rocks, modelled in Blender
## (`tools/blender/props_desert.blend`, `ModelLibrary` library `props_desert`). No green trees here: the only tree is
## a bare grey one. Placed by `TerrainPropsArt` helpers, seeded per tile.

const LIBRARY := "props_desert"
const CACTUS_HEIGHT := 0.3


static func add(result: ClayBuilder, generator: RandomNumberGenerator, taken: Array[Vector3]) -> void:
	for index in generator.randi_range(2, 2):
		var cactus := TerrainPropsArt.claim(HexSlabArt.DESERT, generator, taken, 0.1)
		if cactus.is_finite():
			TerrainPropsArt.add_variant(result, LIBRARY, "cactus_", generator, cactus, generator.randf_range(0.9, 1.1) * TerrainPropsArt.front_scale(cactus, CACTUS_HEIGHT))
	var dead := TerrainPropsArt.claim(HexSlabArt.DESERT, generator, taken, 0.12)
	if dead.is_finite():
		TerrainPropsArt.add_variant(result, LIBRARY, "dead_tree_", generator, dead, generator.randf_range(0.9, 1.1) * TerrainPropsArt.front_scale(dead, CACTUS_HEIGHT))
	_add_scatter(result, generator, taken, "agave_", 2, 0.08, 0.9, 1.15)
	_add_scatter(result, generator, taken, "dune_", 4, 0.14, 0.85, 1.25)
	_add_scatter(result, generator, taken, "rock_", 5, 0.06, 0.8, 1.2)


static func _add_scatter(result: ClayBuilder, generator: RandomNumberGenerator, taken: Array[Vector3], prefix: String, count: int, room: float, smallest: float, largest: float) -> void:
	for index in count:
		var spot := TerrainPropsArt.claim(HexSlabArt.DESERT, generator, taken, room)
		if spot.is_finite():
			TerrainPropsArt.add_variant(result, LIBRARY, prefix, generator, spot, generator.randf_range(smallest, largest))
