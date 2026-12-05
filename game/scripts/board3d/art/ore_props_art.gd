class_name OrePropsArt
extends RefCounted
## Props of an ore tile: mining tools on the shelf in front of the mountain's quarry, and boulders on the ore mountain,
## modelled in Blender (`tools/blender/props_ore.blend`, variants picked by the tile's seed). The quarry is cut into
## the mountain model; the tools stand on the shelf of `OreMountainArt`. Placed by `TerrainPropsArt` helpers.

const LIBRARY := "props_ore"
## The tools read at the game camera, so they stand larger than the pieces' scale would make them.
const TOOL_SCALE := 1.15
## Tools in the shelf's frame (x along the shelf from `SHELF_START`, z across, +z toward the plateau), all on the shelf
## top and in an arc around the chip, so the quarry above the shelf start stays in view: the loaded cart, the pickaxe
## leaning back on its front end, the ore heap, and the shovel leaning back on the crate with its blade to the camera.
const CART_AT := Vector3(-0.083, 0.0, -0.012)
const PICKAXE_AT := Vector3(0.075, 0.0, -0.009)
const HEAP_AT := Vector3(0.151, 0.0, 0.077)
const CRATE_AT := Vector3(0.257, 0.0, 0.132)
const SHOVEL_AT := Vector3(0.323, 0.0, 0.219)
## The tools' models lean toward their +x: the pickaxe turns round onto the cart, the shovel away from the camera.
const PICKAXE_TURN := PI
const SHOVEL_TURN := 2.22


static func add(result: ClayBuilder, generator: RandomNumberGenerator, taken: Array[Vector3]) -> void:
	add_tools(result, generator)
	var along := OreMountainArt.SHELF_END - OreMountainArt.SHELF_START
	var start := OreMountainArt.SHELF_START
	taken.append(Vector3(start.x + along.x * 0.5, along.length() * 0.6, start.y + along.y * 0.5))
	for index in 4:
		var boulder := TerrainPropsArt.claim(SiResource.ORE, generator, taken, 0.06)
		if boulder.is_finite():
			_add_model(result, generator, "boulder_", TerrainPropsArt.placed(boulder, Vector3.ONE, generator.randf() * TAU))


## The loaded cart beside the quarry with the pickaxe, the ore heap, the crate and the shovel.
static func add_tools(result: ClayBuilder, generator: RandomNumberGenerator) -> void:
	var along := OreMountainArt.SHELF_END - OreMountainArt.SHELF_START
	var start := OreMountainArt.SHELF_START
	var frame := Transform3D(Basis(Vector3.UP, -along.angle()), TerrainPropsArt.ground_at(SiResource.ORE, start.x, start.y))
	_add_model(result, generator, "ore_cart_", _stand(frame, CART_AT))
	result.merge(ModelLibrary.placed(LIBRARY, "pickaxe", _stand(frame, PICKAXE_AT, PICKAXE_TURN)))
	_add_model(result, generator, "ore_heap_", _stand(frame, HEAP_AT, generator.randf() * TAU))
	_add_model(result, generator, "crate_", _stand(frame, CRATE_AT, 0.3))
	result.merge(ModelLibrary.placed(LIBRARY, "shovel", _stand(frame, SHOVEL_AT, SHOVEL_TURN)))


## A frame standing on the mountain at a local point of `frame`, keeping the frame's heading turned by `yaw`.
static func _stand(frame: Transform3D, local: Vector3, yaw := 0.0) -> Transform3D:
	var world := frame * Vector3(local.x, 0.0, local.z)
	var basis := (frame.basis * Basis(Vector3.UP, yaw)).scaled_local(Vector3.ONE * TOOL_SCALE)
	return Transform3D(basis, Vector3(world.x, HexSlabArt.ground(SiResource.ORE, world.x, world.z) - HexSlabArt.RELIEF_LIFT + local.y, world.z))


static func _add_model(result: ClayBuilder, generator: RandomNumberGenerator, prefix: String, placement: Transform3D) -> void:
	var variants := ModelLibrary.models(LIBRARY, prefix)
	result.merge(ModelLibrary.placed(LIBRARY, variants[generator.randi() % variants.size()], placement))
