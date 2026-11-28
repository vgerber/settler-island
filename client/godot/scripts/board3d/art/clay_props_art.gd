class_name ClayPropsArt
extends RefCounted
## Props of a clay tile: a terraced clay pit, brick stacks and a kiln. Placed by `TerrainPropsArt` helpers, seeded per tile.

static func add(result: ClayBuilder, generator: RandomNumberGenerator, taken: Array[Vector3]) -> void:
	_add_kiln(result, generator, taken)
	for index in 2:
		var spot := TerrainPropsArt.claim(SiResource.CLAY, generator, taken, 0.17)
		if spot.is_finite():
			_add_terraced_mound(result, generator, spot)
	for index in 4:
		var spot := TerrainPropsArt.claim(SiResource.CLAY, generator, taken, 0.1)
		if spot.is_finite():
			_add_brick_stack(result, spot, generator)
	for index in 6:
		var spot := TerrainPropsArt.claim(SiResource.CLAY, generator, taken, 0.05)
		if spot.is_finite():
			_add_clump(result, generator, spot)


## Three steps, like the wall of a clay pit.
static func _add_terraced_mound(result: ClayBuilder, generator: RandomNumberGenerator, spot: Vector3) -> void:
	var clay := TerrainPropsArt.varied(ClayPalette.mute(Palette.resource_pattern_color(SiResource.CLAY)), generator)
	var profile := PackedVector2Array([
		Vector2(0.17, 0.0), Vector2(0.17, 0.045), Vector2(0.125, 0.05), Vector2(0.125, 0.1), Vector2(0.08, 0.105), Vector2(0.08, 0.15), Vector2(0.0, 0.155)
	])
	result.add_lathe(profile, TerrainPropsArt.placed(spot, Vector3.ONE, generator.randf() * TAU), clay, 0.55, 7)


## Three bricks, two on the bottom and one across the top.
static func _add_brick_stack(result: ClayBuilder, spot: Vector3, generator: RandomNumberGenerator) -> void:
	var brick := ClayPalette.shade(ClayPalette.mute(ClayPalette.BRICK_LIGHT), generator.randf_range(0.9, 1.1))
	var yaw := generator.randf() * TAU
	var half := Vector3(0.095, 0.045, 0.05)
	var turn := Basis(Vector3.UP, yaw)
	for side in [-1.0, 1.0]:
		result.add_box(Transform3D(turn, spot + turn * Vector3(0.0, half.y, side * 0.055)), half, brick, 0.6)
	var top := Basis(Vector3.UP, yaw + PI * 0.5)
	result.add_box(Transform3D(top, spot + Vector3(0.0, half.y * 3.0, 0.0)), half, ClayPalette.shade(brick, 1.08), 0.8)


## A domed kiln with a dark door and a chimney.
static func _add_kiln(result: ClayBuilder, generator: RandomNumberGenerator, taken: Array[Vector3]) -> void:
	var spot := TerrainPropsArt.claim(SiResource.CLAY, generator, taken, 0.15)
	if not spot.is_finite():
		return
	var shell := ClayPalette.mute(ClayPalette.KILN_RED)
	var dark := ClayPalette.mute(ClayPalette.DARK_CLAY)
	var dome := PackedVector2Array([Vector2(0.13, 0.0), Vector2(0.13, 0.06), Vector2(0.105, 0.12), Vector2(0.06, 0.17), Vector2(0.0, 0.185)])
	var base := Transform3D(Basis.from_scale(Vector3.ONE * TerrainPropsArt.front_scale(spot, 0.32) * 1.2), spot)
	result.add_lathe(dome, base, shell, 0.55, 7)
	result.add_box(base * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.04, 0.115)), Vector3(0.04, 0.04, 0.02), dark, 1.0)
	result.add_lathe(PackedVector2Array([Vector2(0.032, 0.14), Vector2(0.028, 0.3)]), base * Transform3D(Basis.IDENTITY, Vector3(-0.04, 0.0, -0.05)), ClayPalette.shade(shell, 0.85), 0.7, 5)


static func _add_clump(result: ClayBuilder, generator: RandomNumberGenerator, spot: Vector3) -> void:
	var clay := TerrainPropsArt.varied(ClayPalette.mute(Palette.resource_pattern_color(SiResource.CLAY)), generator)
	var size := generator.randf_range(0.035, 0.06)
	result.add_sphere(TerrainPropsArt.placed(spot + Vector3(0.0, size * 0.3, 0.0), Vector3(size, size * 0.6, size), generator.randf() * TAU), clay, 0.6, 5)
