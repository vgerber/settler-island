class_name DesertPropsArt
extends RefCounted
## Props of a desert tile: dunes with a cactus, a dead tree and bleached rocks. Placed by `TerrainPropsArt` helpers, seeded per tile.

static func add(result: ClayBuilder, generator: RandomNumberGenerator, taken: Array[Vector3]) -> void:
	var cactus := TerrainPropsArt.claim(HexSlabArt.DESERT, generator, taken, 0.1)
	if cactus.is_finite():
		_add_cactus(result, generator, cactus)
	var dead := TerrainPropsArt.claim(HexSlabArt.DESERT, generator, taken, 0.12)
	if dead.is_finite():
		_add_dead_tree(result, generator, dead)
	var ripple := ClayPalette.mute(Palette.DESERT_PATTERN)
	for index in 4:
		var spot := TerrainPropsArt.claim(HexSlabArt.DESERT, generator, taken, 0.14)
		if spot.is_finite():
			var yaw := generator.randf() * PI
			var length := generator.randf_range(0.14, 0.2)
			result.add_sphere(TerrainPropsArt.placed(spot + Vector3(0.0, 0.01, 0.0), Vector3(length, 0.028, length * 0.6), yaw), TerrainPropsArt.varied(ripple, generator), 0.75, 6)
	for index in 6:
		var spot := TerrainPropsArt.claim(HexSlabArt.DESERT, generator, taken, 0.05)
		if spot.is_finite():
			_add_bleached_rock(result, generator, spot)


## A trunk with two upturned arms.
static func _add_cactus(result: ClayBuilder, generator: RandomNumberGenerator, spot: Vector3) -> void:
	var green := ClayPalette.mute(ClayPalette.CACTUS_GREEN)
	var transform := TerrainPropsArt.placed(spot, Vector3.ONE * generator.randf_range(0.9, 1.15), generator.randf() * TAU)
	result.add_lathe(PackedVector2Array([Vector2(0.045, 0.0), Vector2(0.045, 0.2), Vector2(0.0, 0.25)]), transform, green, 0.55, 6)
	for side in [-1.0, 1.0]:
		var arm := transform * Transform3D(Basis.IDENTITY, Vector3(side * 0.07, 0.1 + 0.03 * side, 0.0))
		result.add_lathe(PackedVector2Array([Vector2(0.026, 0.0), Vector2(0.026, 0.1), Vector2(0.0, 0.125)]), arm, ClayPalette.shade(green, 1.08), 0.7, 5)
		result.add_box(transform * Transform3D(Basis.IDENTITY, Vector3(side * 0.035, 0.1 + 0.03 * side, 0.0)), Vector3(0.035, 0.016, 0.016), green, 0.8)


## A bare trunk with a few stiff branches.
static func _add_dead_tree(result: ClayBuilder, generator: RandomNumberGenerator, spot: Vector3) -> void:
	var wood := ClayPalette.mute(Palette.DESERT_ROCK).darkened(0.35)
	var transform := TerrainPropsArt.placed(spot, Vector3.ONE, generator.randf() * TAU)
	result.add_lathe(PackedVector2Array([Vector2(0.034, 0.0), Vector2(0.018, 0.24)]), transform, wood, 0.55, 5)
	for branch in 3:
		var turn := Basis(Vector3.UP, branch * 2.1) * Basis(Vector3.FORWARD, 0.9)
		var origin := Vector3(0.0, 0.14 + branch * 0.045, 0.0)
		result.add_box(transform * Transform3D(turn, origin + turn * Vector3(0.0, 0.07, 0.0)), Vector3(0.011, 0.07, 0.011), wood, 0.8)


static func _add_bleached_rock(result: ClayBuilder, generator: RandomNumberGenerator, spot: Vector3) -> void:
	var rock := TerrainPropsArt.varied(ClayPalette.mute(ClayPalette.BONE), generator)
	var size := generator.randf_range(0.035, 0.065)
	result.add_sphere(TerrainPropsArt.placed(spot + Vector3(0.0, size * 0.35, 0.0), Vector3(size, size * 0.7, size * 0.85), generator.randf() * TAU), rock, 0.6, 5)
