class_name WoodPropsArt
extends RefCounted
## Props of a wood tile: pine and broadleaf forest with stumps, logs and bushes. Placed by `TerrainPropsArt` helpers, seeded per tile.

static func add(result: ClayBuilder, generator: RandomNumberGenerator, taken: Array[Vector3]) -> void:
	var count := generator.randi_range(13, 16)
	for index in count:
		var spot := TerrainPropsArt.claim(SiResource.WOOD, generator, taken, 0.1)
		if not spot.is_finite():
			continue
		match index % 4:
			0, 1:
				_add_pine(result, generator, spot)
			2:
				_add_broadleaf(result, generator, spot)
			_:
				_add_stump(result, generator, spot)
	for index in 3:
		var bush := TerrainPropsArt.claim(SiResource.WOOD, generator, taken, 0.07)
		if bush.is_finite():
			add_bush(result, generator, bush)
	var log_spot := TerrainPropsArt.claim(SiResource.WOOD, generator, taken, 0.1)
	if log_spot.is_finite():
		_add_log(result, generator, log_spot)


## Three stacked cones on a short trunk.
static func _add_pine(result: ClayBuilder, generator: RandomNumberGenerator, spot: Vector3) -> void:
	var crown := TerrainPropsArt.varied(ClayPalette.mute(Palette.resource_pattern_color(SiResource.WOOD)), generator)
	var crown_light := TerrainPropsArt.varied(ClayPalette.mute(Palette.PINE_LIGHT), generator)
	var trunk := ClayPalette.mute(ClayPalette.WOOD_BROWN)
	var size := generator.randf_range(0.85, 1.2) * TerrainPropsArt.front_scale(spot, 0.55)
	var transform := TerrainPropsArt.placed(spot, Vector3.ONE * size, generator.randf() * TAU)
	result.add_lathe(PackedVector2Array([Vector2(0.035, 0.0), Vector2(0.03, 0.1)]), transform, trunk, 0.5, 5)
	result.add_lathe(PackedVector2Array([Vector2(0.15, 0.06), Vector2(0.0, 0.28)]), transform, crown, 0.55, 6)
	result.add_lathe(PackedVector2Array([Vector2(0.115, 0.2), Vector2(0.0, 0.4)]), transform, crown_light, 0.7, 6)
	result.add_lathe(PackedVector2Array([Vector2(0.075, 0.34), Vector2(0.0, 0.52)]), transform, crown, 0.85, 6)


## A trunk with two clumps of leaves.
static func _add_broadleaf(result: ClayBuilder, generator: RandomNumberGenerator, spot: Vector3) -> void:
	var leaf := TerrainPropsArt.varied(ClayPalette.mute(ClayPalette.LEAF_BRIGHT), generator)
	var trunk := ClayPalette.mute(ClayPalette.WOOD_BROWN)
	var size := generator.randf_range(0.9, 1.15) * TerrainPropsArt.front_scale(spot, 0.5)
	var transform := TerrainPropsArt.placed(spot, Vector3.ONE * size, generator.randf() * TAU)
	result.add_lathe(PackedVector2Array([Vector2(0.04, 0.0), Vector2(0.028, 0.2)]), transform, trunk, 0.5, 5)
	result.add_sphere(transform * Transform3D(Basis.from_scale(Vector3(0.15, 0.13, 0.15)), Vector3(0.0, 0.26, 0.0)), leaf, 0.6, 6)
	result.add_sphere(transform * Transform3D(Basis.from_scale(Vector3(0.1, 0.09, 0.1)), Vector3(0.05, 0.4, 0.02)), ClayPalette.shade(leaf, 1.12), 0.8, 6)


static func _add_stump(result: ClayBuilder, generator: RandomNumberGenerator, spot: Vector3) -> void:
	var trunk := ClayPalette.mute(ClayPalette.WOOD_BROWN)
	var cut := ClayPalette.mute(Palette.LOG_CUT)
	var transform := TerrainPropsArt.placed(spot, Vector3.ONE * generator.randf_range(0.9, 1.2))
	result.add_lathe(PackedVector2Array([Vector2(0.06, 0.0), Vector2(0.05, 0.08)]), transform, trunk, 0.5, 6)
	result.add_lathe(PackedVector2Array([Vector2(0.05, 0.08), Vector2(0.0, 0.085)]), transform, cut, 1.0, 6)


static func _add_log(result: ClayBuilder, generator: RandomNumberGenerator, spot: Vector3) -> void:
	var trunk := ClayPalette.mute(ClayPalette.WOOD_BROWN)
	var heading := generator.randf() * PI
	var lying := Transform3D(Basis(Vector3.UP, heading) * Basis(Vector3.FORWARD, PI * 0.5), spot + Vector3(0.0, 0.035, 0.0))
	result.add_lathe(PackedVector2Array([Vector2(0.035, -0.09), Vector2(0.035, 0.09)]), lying, trunk, 0.6, 5)
	result.add_lathe(PackedVector2Array([Vector2(0.035, 0.09), Vector2(0.0, 0.092)]), lying, ClayPalette.mute(Palette.LOG_CUT), 1.0, 5)


static func add_bush(result: ClayBuilder, generator: RandomNumberGenerator, spot: Vector3) -> void:
	var size := generator.randf_range(0.05, 0.075)
	var color := TerrainPropsArt.varied(ClayPalette.mute(ClayPalette.BUSH_GREEN), generator)
	result.add_sphere(TerrainPropsArt.placed(spot + Vector3(0.0, size * 0.4, 0.0), Vector3(size, size * 0.75, size), generator.randf() * TAU), color, 0.6, 5)
