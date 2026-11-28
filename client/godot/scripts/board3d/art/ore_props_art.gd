class_name OrePropsArt
extends RefCounted
## Props of an ore tile: the mine, rail cart, crystals and boulders on the ore mountain. Placed by `TerrainPropsArt` helpers, seeded per tile.

const ORE_GLINT := Color("#6FA6CC")
## The mine mouth sits at the start of the shelf of `OreMountainArt`; its rail track runs on along the shelf.
const MINE_SIZE := 1.3
## Where the blue ore crystal clusters show out of the rock faces (x, z) and how many crystals each has.
const CRYSTAL_SPOTS: Array[Vector3] = [Vector3(-0.2, -0.38, 4), Vector3(0.22, -0.44, 3), Vector3(-0.55, -0.3, 3), Vector3(-0.08, -0.58, 3)]


static func add(result: ClayBuilder, generator: RandomNumberGenerator, taken: Array[Vector3]) -> void:
	var along := OreMountainArt.SHELF_END - OreMountainArt.SHELF_START
	var start := OreMountainArt.SHELF_START
	var mine := Transform3D(Basis(Vector3.UP, -along.angle()).scaled(Vector3.ONE * MINE_SIZE), TerrainPropsArt.ground_at(SiResource.ORE, start.x, start.y))
	_add_mine(result, generator, mine)
	_add_rail(result, generator, mine)
	_add_mine_props(result, generator, mine)
	taken.append(Vector3(start.x + along.x * 0.5, along.length() * 0.6, start.y + along.y * 0.5))
	for spot in CRYSTAL_SPOTS:
		_add_crystals(result, generator, TerrainPropsArt.ground_at(SiResource.ORE, spot.x, spot.y), int(spot.z))
	for index in 4:
		var boulder := TerrainPropsArt.claim(SiResource.ORE, generator, taken, 0.06)
		if boulder.is_finite():
			_add_boulder(result, generator, boulder)


## A frame standing on the ground at a local point of `frame`, keeping the frame's heading turned by `yaw`.
static func _stand(frame: Transform3D, local: Vector3, yaw := 0.0) -> Transform3D:
	var world := frame * Vector3(local.x, 0.0, local.z)
	return Transform3D(frame.basis * Basis(Vector3.UP, yaw), Vector3(world.x, HexSlabArt.ground(SiResource.ORE, world.x, world.z) - HexSlabArt.RELIEF_LIFT + local.y, world.z))


## A convex outline of `corners` points around the origin with a jittered radius.
static func _rock_outline(generator: RandomNumberGenerator, radius: float, corners: int) -> PackedVector2Array:
	var outline := PackedVector2Array()
	for corner in corners:
		var around := TAU * corner / corners
		outline.append(Vector2(cos(around), sin(around)) * radius * generator.randf_range(0.88, 1.0))
	return outline


## A cluster of leaning bluish ore crystals showing out of the rock.
static func _add_crystals(result: ClayBuilder, generator: RandomNumberGenerator, spot: Vector3, count: int) -> void:
	var glint := ClayPalette.mute(ORE_GLINT)
	for index in count:
		var offset := Vector3(generator.randf_range(-0.03, 0.03), 0.0, generator.randf_range(-0.02, 0.02))
		var lean := Vector3(generator.randf_range(-0.35, 0.35), 0.0, generator.randf_range(-0.35, 0.35))
		var shape := Transform3D(Basis.from_euler(lean) * Basis(Vector3.UP, generator.randf() * TAU), spot + offset)
		var size := generator.randf_range(0.024, 0.036)
		result.add_pyramid(shape, size * 0.6, size * 0.6, size * generator.randf_range(2.4, 3.6), TerrainPropsArt.varied(glint, generator), 0.9)


## A timber-framed mine mouth cut into a rock shoulder at the right flank, facing along the ring (+x).
static func _add_mine(result: ClayBuilder, generator: RandomNumberGenerator, frame: Transform3D) -> void:
	var wood := ClayPalette.mute(ClayPalette.WOOD_BROWN)
	var dark := ClayPalette.mute(ClayPalette.DARK_CLAY)
	var rock := ClayPalette.mute(ClayPalette.STONE_GREY)
	var hill := PackedVector2Array([Vector2(-0.1, -0.1), Vector2(0.06, -0.1), Vector2(0.08, 0.0), Vector2(0.06, 0.1), Vector2(-0.1, 0.1), Vector2(-0.14, 0.0)])
	var base := _stand(frame, Vector3.ZERO)
	result.add_prism(base, hill, 0.13, TerrainPropsArt.varied(rock, generator), 0.5)
	result.add_prism(base * Transform3D(Basis.IDENTITY, Vector3(-0.02, 0.13, 0.0)), _rock_outline(generator, 0.075, 6), 0.05, ClayPalette.shade(rock, 0.88), 0.55)
	var mouth := base * Transform3D(Basis.IDENTITY, Vector3(0.078, 0.0, 0.0))
	result.add_box(mouth * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.045, 0.0)), Vector3(0.012, 0.045, 0.04), dark, 1.0)
	for side in [-1.0, 1.0]:
		result.add_box(mouth * Transform3D(Basis.IDENTITY, Vector3(0.012, 0.05, side * 0.052)), Vector3(0.01, 0.05, 0.012), wood, 0.7)
	result.add_box(mouth * Transform3D(Basis.IDENTITY, Vector3(0.012, 0.105, 0.0)), Vector3(0.014, 0.01, 0.07), ClayPalette.shade(wood, 1.12), 0.7)


## Two rails on sleepers leading out of the mine along +x, with a small cart of ore lumps standing on them.
static func _add_rail(result: ClayBuilder, generator: RandomNumberGenerator, frame: Transform3D) -> void:
	var wood := ClayPalette.mute(ClayPalette.WOOD_BROWN)
	var iron := ClayPalette.mute(ClayPalette.STONE_DARK)
	var start := 0.1
	var length := 0.22
	for index in 4:
		var sleeper := _stand(frame, Vector3(start + 0.03 + index * 0.06, 0.0, 0.0))
		result.add_box(Transform3D(sleeper.basis, sleeper.origin + Vector3(0.0, 0.006, 0.0)), Vector3(0.008, 0.005, 0.036), ClayPalette.shade(wood, 0.9), 0.6)
	for side in [-1.0, 1.0]:
		var rail := _stand(frame, Vector3(start + length * 0.5, 0.0, side * 0.024))
		result.add_box(Transform3D(rail.basis, rail.origin + Vector3(0.0, 0.015, 0.0)), Vector3(length * 0.5, 0.004, 0.004), iron, 0.7)
	_add_cart(result, generator, _stand(frame, Vector3(start + 0.1, 0.0, 0.0)))


## An ore cart smaller than a house: a tapering iron box on four wheels, heaped with ore lumps.
static func _add_cart(result: ClayBuilder, generator: RandomNumberGenerator, base: Transform3D) -> void:
	var body := ClayPalette.mute(ClayPalette.STONE_DARK).lerp(ClayPalette.mute(ClayPalette.WOOD_BROWN), 0.35)
	var glint := ClayPalette.mute(ORE_GLINT)
	var rock := ClayPalette.mute(ClayPalette.STONE_GREY)
	var hull := PackedVector2Array([Vector2(-0.05, -0.032), Vector2(0.05, -0.032), Vector2(0.05, 0.032), Vector2(-0.05, 0.032)])
	result.add_prism(base * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.026, 0.0)), hull, 0.028, body, 0.55)
	for wheel in [Vector2(-0.03, -0.028), Vector2(0.03, -0.028), Vector2(-0.03, 0.028), Vector2(0.03, 0.028)]:
		var spin := base * Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(wheel.x, 0.02, wheel.y * 0.95))
		result.add_lathe(PackedVector2Array([Vector2(0.0, -0.004), Vector2(0.012, -0.004), Vector2(0.012, 0.004), Vector2(0.0, 0.004)]), spin, ClayPalette.shade(body, 0.55), 0.6, 5)
	var lumps := [Vector3(-0.02, 0.058, -0.008), Vector3(0.015, 0.062, 0.01), Vector3(0.0, 0.07, -0.004), Vector3(0.03, 0.056, -0.012)]
	for index in lumps.size():
		var tone := glint if index % 2 == 0 else rock
		var size := generator.randf_range(0.014, 0.02)
		result.add_sphere(base * Transform3D(Basis.from_scale(Vector3(size, size * 0.8, size)), lumps[index]), TerrainPropsArt.varied(tone, generator), 0.7, 5)


## Tailings heap beside the mine, a crate with a pick, a lantern post and a few boulders at the foot.
static func _add_mine_props(result: ClayBuilder, generator: RandomNumberGenerator, frame: Transform3D) -> void:
	var wood := ClayPalette.mute(ClayPalette.WOOD_BROWN)
	var spoil := ClayPalette.mute(ClayPalette.STONE_GREY).lerp(ClayPalette.mute(ClayPalette.WOOD_BROWN), 0.3)
	var heap := _stand(frame, Vector3(0.04, 0.0, -0.13), generator.randf() * TAU)
	result.add_lathe(PackedVector2Array([Vector2(0.09, 0.0), Vector2(0.06, 0.035), Vector2(0.025, 0.065), Vector2(0.0, 0.07)]), heap, spoil, 0.55, 6)
	var side := _stand(frame, Vector3(0.12, 0.0, -0.1), generator.randf() * TAU)
	result.add_lathe(PackedVector2Array([Vector2(0.055, 0.0), Vector2(0.035, 0.03), Vector2(0.0, 0.045)]), side, ClayPalette.shade(spoil, 0.85), 0.55, 5)
	var crate := _stand(frame, Vector3(0.07, 0.0, 0.13), 0.3)
	result.add_box(Transform3D(crate.basis, crate.origin + Vector3(0.0, 0.016, 0.0)), Vector3(0.02, 0.016, 0.02), ClayPalette.shade(wood, 1.1), 0.6)
	var pick_lean := crate * Transform3D(Basis.from_euler(Vector3(0.0, 0.0, -0.5)), Vector3(0.028, 0.036, 0.0))
	result.add_box(pick_lean, Vector3(0.004, 0.032, 0.004), wood, 0.8)
	result.add_box(pick_lean * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.032, 0.0)), Vector3(0.016, 0.005, 0.004), ClayPalette.mute(ClayPalette.STONE_DARK), 0.8)
	var post := _stand(frame, Vector3(0.1, 0.0, 0.07))
	result.add_box(Transform3D(post.basis, post.origin + Vector3(0.0, 0.035, 0.0)), Vector3(0.004, 0.035, 0.004), wood, 0.7)
	result.add_box(Transform3D(post.basis, post.origin + Vector3(0.0, 0.08, 0.0)), Vector3(0.011, 0.013, 0.011), ClayPalette.mute(ClayPalette.EAR_GOLD), 1.0)
	result.add_box(Transform3D(post.basis, post.origin + Vector3(0.0, 0.097, 0.0)), Vector3(0.014, 0.004, 0.014), ClayPalette.mute(ClayPalette.DARK_CLAY), 0.9)
	for index in 3:
		var boulder := _stand(frame, Vector3(generator.randf_range(-0.3, 0.1), 0.0, generator.randf_range(0.1, 0.17)))
		_add_boulder(result, generator, boulder.origin)


static func _add_boulder(result: ClayBuilder, generator: RandomNumberGenerator, spot: Vector3) -> void:
	var colors: Array[Color] = [ClayPalette.STONE_GREY, ClayPalette.STONE_DARK, Palette.resource_pattern_color(SiResource.ORE)]
	var color := TerrainPropsArt.varied(ClayPalette.mute(colors[generator.randi() % colors.size()]), generator)
	var size := generator.randf_range(0.035, 0.06)
	var tilt := Vector3(generator.randf_range(-0.4, 0.4), 0.0, generator.randf_range(-0.4, 0.4))
	result.add_sphere(TerrainPropsArt.placed(spot + Vector3(0.0, size * 0.35, 0.0), Vector3(size, size * 0.7, size * 0.9), generator.randf() * TAU, tilt), color, 0.6, 5)
