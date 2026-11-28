class_name OrePropsArt
extends RefCounted
## Props of an ore tile: the mine with its ore cart and ore heaps, and boulders on the ore mountain, modelled in Blender
## (`tools/blender/props_ore.blend`, variants picked by the tile's seed). The mine mouth sits at the start of the
## shelf of `OreMountainArt`, its rail track runs on along the shelf. Placed by `TerrainPropsArt` helpers.

const LIBRARY := "props_ore"
## Mine surroundings in the mine's frame (x along the shelf, z across): the rail runs into the tunnel, the cart stands
## at its mouth, ore heaps, crate, lantern and spoil lie beside it. The ore shows here, where it is mined, not on the rock.
## The mine turns this far from the shelf's heading toward the camera, so the tunnel mouth faces the player.
const MINE_TURN := 0.2
const RAIL_AT := Vector3(-0.08, 0.0, 0.0)
const CART_AT := Vector3(0.2, 0.0, 0.0)
const HEAP_AT: Array[Vector3] = [Vector3(0.24, 0.0, -0.16), Vector3(0.2, 0.0, 0.17)]
const CRATE_AT := Vector3(0.0, 0.0, 0.19)
const LANTERN_AT := Vector3(0.14, 0.0, 0.11)
const SPOIL_AT: Array[Vector3] = [Vector3(0.05, 0.0, -0.19)]


static func add(result: ClayBuilder, generator: RandomNumberGenerator, taken: Array[Vector3]) -> void:
	var along := OreMountainArt.SHELF_END - OreMountainArt.SHELF_START
	var start := OreMountainArt.SHELF_START
	var mine := Transform3D(Basis(Vector3.UP, -along.angle() - MINE_TURN), TerrainPropsArt.ground_at(SiResource.ORE, start.x, start.y))
	_add_mine(result, generator, mine)
	taken.append(Vector3(start.x + along.x * 0.5, along.length() * 0.6, start.y + along.y * 0.5))
	for index in 4:
		var boulder := TerrainPropsArt.claim(SiResource.ORE, generator, taken, 0.06)
		if boulder.is_finite():
			_add_model(result, generator, "boulder_", TerrainPropsArt.placed(boulder, Vector3.ONE, generator.randf() * TAU))


## The tunnel mouth with its rail and loaded cart on the shelf, ore heaps, a crate and a lantern beside it, spoil and boulders.
static func _add_mine(result: ClayBuilder, generator: RandomNumberGenerator, frame: Transform3D) -> void:
	result.merge(ModelLibrary.placed(LIBRARY, "mine_entrance", _stand(frame, Vector3.ZERO)))
	result.merge(ModelLibrary.placed(LIBRARY, "rail_segment", _stand(frame, RAIL_AT)))
	_add_model(result, generator, "ore_cart_", _stand(frame, CART_AT))
	for spot in HEAP_AT:
		_add_model(result, generator, "ore_heap_", _stand(frame, spot, generator.randf() * TAU))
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
