class_name SheepPropsArt
extends RefCounted
## Props of a sheep tile: grazing sheep, a fence and flowers. Placed by `TerrainPropsArt` helpers, seeded per tile.

static func add(result: ClayBuilder, generator: RandomNumberGenerator, taken: Array[Vector3]) -> void:
	_add_fence(result, generator, taken)
	for index in generator.randi_range(4, 5):
		var spot := TerrainPropsArt.claim(SiResource.SHEEP, generator, taken, 0.17)
		if spot.is_finite():
			_add_sheep_at(result, spot, generator.randf() * TAU, generator.randf_range(0.9, 1.1))
	for index in 4:
		var spot := TerrainPropsArt.claim(SiResource.SHEEP, generator, taken, 0.06)
		if spot.is_finite():
			WoodPropsArt.add_bush(result, generator, spot)
	for index in 7:
		var spot := TerrainPropsArt.claim(SiResource.SHEEP, generator, taken, 0.04)
		if spot.is_finite():
			_add_flower(result, generator, spot)


## A fence run of posts and two rails along a chord at the back of the tile.
static func _add_fence(result: ClayBuilder, generator: RandomNumberGenerator, taken: Array[Vector3]) -> void:
	var wood := ClayPalette.mute(Palette.LOG_CUT)
	var centre_angle := generator.randf_range(PI * 1.1, PI * 1.9)
	var heading := centre_angle + PI * 0.5
	var along := Vector2(cos(heading), sin(heading))
	var middle := Vector2(cos(centre_angle), sin(centre_angle)) * 0.62
	for index in 4:
		var spot := middle + along * (index - 2.0) * 0.14
		taken.append(Vector3(spot.x, 0.07, spot.y))
		var base := TerrainPropsArt.ground_at(SiResource.SHEEP, spot.x, spot.y)
		result.add_box(Transform3D(Basis(Vector3.UP, -heading), base + Vector3(0.0, 0.05, 0.0)), Vector3(0.016, 0.055, 0.016), wood, 0.6)
	for height in [0.04, 0.075]:
		var rail := TerrainPropsArt.ground_at(SiResource.SHEEP, middle.x, middle.y) + Vector3(0.0, height, 0.0)
		result.add_box(Transform3D(Basis(Vector3.UP, -heading), rail), Vector3(0.3, 0.011, 0.011), ClayPalette.shade(wood, 0.9), 0.8)


## A fleece body, a dark head with ears, four dark legs and a tail tuft.
static func _add_sheep_at(result: ClayBuilder, position: Vector3, yaw: float, size: float) -> void:
	var fleece := ClayPalette.mute(Palette.FLEECE)
	var face := ClayPalette.mute(ClayPalette.SHEEP_FACE)
	var heading := Transform3D(Basis(Vector3.UP, yaw) * Basis.from_scale(Vector3.ONE * size), position)
	result.add_sphere(heading * Transform3D(Basis.from_scale(Vector3(0.14, 0.1, 0.1)), Vector3(0.0, 0.1, 0.0)), fleece, 0.6, 6)
	result.add_sphere(heading * Transform3D(Basis.from_scale(Vector3(0.08, 0.07, 0.08)), Vector3(-0.04, 0.16, 0.0)), ClayPalette.shade(fleece, 1.03), 0.9, 5)
	result.add_sphere(heading * Transform3D(Basis.from_scale(Vector3(0.05, 0.045, 0.04)), Vector3(0.15, 0.13, 0.0)), face, 0.8, 5)
	result.add_box(heading * Transform3D(Basis(Vector3.UP, 0.0), Vector3(0.14, 0.17, 0.035)), Vector3(0.012, 0.025, 0.012), face, 0.9)
	result.add_box(heading * Transform3D(Basis(Vector3.UP, 0.0), Vector3(0.14, 0.17, -0.035)), Vector3(0.012, 0.025, 0.012), face, 0.9)
	for leg in [Vector2(0.07, 0.035), Vector2(0.07, -0.035), Vector2(-0.07, 0.035), Vector2(-0.07, -0.035)]:
		result.add_box(heading * Transform3D(Basis.IDENTITY, Vector3(leg.x, 0.03, leg.y)), Vector3(0.014, 0.03, 0.014), face, 0.5)


static func _add_flower(result: ClayBuilder, generator: RandomNumberGenerator, spot: Vector3) -> void:
	var colors: Array[Color] = [ClayPalette.FLOWER_WHITE, ClayPalette.FLOWER_PINK, ClayPalette.FLOWER_YELLOW]
	var color := ClayPalette.mute(colors[generator.randi() % colors.size()])
	result.add_sphere(TerrainPropsArt.placed(spot + Vector3(0.0, 0.03, 0.0), Vector3(0.022, 0.018, 0.022)), color, 0.9, 5)
