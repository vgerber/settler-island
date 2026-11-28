class_name OrePropsArt
extends RefCounted
## Props of an ore tile: the mine, rail cart, iron ore outcrops and boulders on the ore mountain, modelled in Blender
## (`tools/blender/props_ore.blend`, variants picked by the tile's seed). The mine mouth sits at the start of the
## shelf of `OreMountainArt`, its rail track runs on along the shelf. Placed by `TerrainPropsArt` helpers.

const LIBRARY := "props_ore"
## Where the dark iron ore outcrops show out of the rock faces (x, z).
const IRON_SPOTS: Array[Vector2] = [Vector2(-0.14, -0.5), Vector2(0.06, -0.47), Vector2(-0.52, -0.3), Vector2(0.27, -0.42)]
## Mine surroundings in the mine's frame (x along the shelf, z across): rail, cart, crate, lantern and spoil heaps.
const RAIL_AT := Vector3(0.13, 0.0, 0.0)
const CART_AT := Vector3(0.26, 0.0, 0.0)
const CRATE_AT := Vector3(0.09, 0.0, 0.17)
const LANTERN_AT := Vector3(0.13, 0.0, 0.09)
const SPOIL_AT: Array[Vector3] = [Vector3(0.05, 0.0, -0.17), Vector3(0.16, 0.0, -0.13)]


static func add(result: ClayBuilder, generator: RandomNumberGenerator, taken: Array[Vector3]) -> void:
	var along := OreMountainArt.SHELF_END - OreMountainArt.SHELF_START
	var start := OreMountainArt.SHELF_START
	var mine := Transform3D(Basis(Vector3.UP, -along.angle()), TerrainPropsArt.ground_at(SiResource.ORE, start.x, start.y))
	_add_mine(result, generator, mine)
	taken.append(Vector3(start.x + along.x * 0.5, along.length() * 0.6, start.y + along.y * 0.5))
	for spot in IRON_SPOTS:
		var ground := TerrainPropsArt.ground_at(SiResource.ORE, spot.x, spot.y)
		_add_model(result, generator, "iron_outcrop_", TerrainPropsArt.placed(ground, Vector3.ONE, generator.randf() * TAU))
	for index in 4:
		var boulder := TerrainPropsArt.claim(SiResource.ORE, generator, taken, 0.06)
		if boulder.is_finite():
			_add_model(result, generator, "boulder_", TerrainPropsArt.placed(boulder, Vector3.ONE, generator.randf() * TAU))


## The mouth with its rail and cart on the shelf, a crate and a lantern beside it, spoil heaps and boulders at the foot.
static func _add_mine(result: ClayBuilder, generator: RandomNumberGenerator, frame: Transform3D) -> void:
	result.merge(ModelLibrary.placed(LIBRARY, "mine_entrance", _stand(frame, Vector3.ZERO)))
	result.merge(ModelLibrary.placed(LIBRARY, "rail_segment", _stand(frame, RAIL_AT)))
	_add_model(result, generator, "ore_cart_", _stand(frame, CART_AT))
	_add_model(result, generator, "crate_", _stand(frame, CRATE_AT, 0.3))
	_add_model(result, generator, "lantern_", _stand(frame, LANTERN_AT))
	for spot in SPOIL_AT:
		_add_model(result, generator, "spoil_", _stand(frame, spot, generator.randf() * TAU))
	for index in 3:
		var boulder := _stand(frame, Vector3(generator.randf_range(-0.4, 0.13), 0.0, generator.randf_range(0.13, 0.22)), generator.randf() * TAU)
		_add_model(result, generator, "boulder_", boulder)


## A frame standing on the mountain at a local point of `frame`, keeping the frame's heading turned by `yaw`.
static func _stand(frame: Transform3D, local: Vector3, yaw := 0.0) -> Transform3D:
	var world := frame * Vector3(local.x, 0.0, local.z)
	return Transform3D(frame.basis * Basis(Vector3.UP, yaw), Vector3(world.x, HexSlabArt.ground(SiResource.ORE, world.x, world.z) - HexSlabArt.RELIEF_LIFT + local.y, world.z))


static func _add_model(result: ClayBuilder, generator: RandomNumberGenerator, prefix: String, placement: Transform3D) -> void:
	var variants := ModelLibrary.models(LIBRARY, prefix)
	result.merge(ModelLibrary.placed(LIBRARY, variants[generator.randi() % variants.size()], placement))
