class_name SeaTileArt
extends RefCounted
## The tiles of the scenario maps that are not plain land (doc/plans/ships-and-islands.md, design in wave 7): a sea
## tile in play (a shoal slab a little above the frame water with a fine sand line on the edges ships sail on), an
## uncharted tile (the deal's tile back in fog grey with fog puffs) and a lode (umber ground, a gold nugget heap and one
## pebble per resource). Meshes stand on y = 0; a few seeded variants are cached.

## Sea tiles stand above the frame water (`WaterArt.HEIGHT`) and below land (`HexSlabArt.HEIGHT`).
const HEIGHT := 0.115
const VARIANTS := 6
const FOG := Color("#9DB0B6")
const FOG_LIGHT := Color("#D4DEDE")
const FOG_DARK := Color("#6F858E")
const UMBER := Color("#6B5440")
const NUGGET := Color("#E8B93C")
const NUGGET_LIGHT := Color("#F6D77A")
const NUGGET_DARK := Color("#B58A24")
## The lode's number chip sits off centre, clear of the nugget heap and of the robber's spot.
const LODE_CHIP_OFFSET := Vector2(-0.1, 0.45)

static var _cache: Dictionary = {}


## The sea tile variant for tile `seed_value`.
static func sea(seed_value: int) -> ArrayMesh:
	return _cached("sea %d" % posmod(seed_value, VARIANTS), _sea_builder.bind(posmod(seed_value, VARIANTS)))


static func mist(seed_value: int) -> ArrayMesh:
	return _cached("mist %d" % posmod(seed_value, VARIANTS), _mist_builder.bind(posmod(seed_value, VARIANTS)))


static func lode(seed_value: int) -> ArrayMesh:
	return _cached("lode %d" % posmod(seed_value, VARIANTS), _lode_builder.bind(posmod(seed_value, VARIANTS)))


static func lode_props() -> ArrayMesh:
	return _cached("lode props", _lode_props_builder)


static func _cached(key: String, build: Callable) -> ArrayMesh:
	if not _cache.has(key):
		_cache[key] = (build.call() as ClayBuilder).to_mesh()
	return _cache[key]


static func _hexagon(radius: float) -> PackedVector2Array:
	var outline := PackedVector2Array()
	for corner in 6:
		var angle := TAU * corner / 6.0 + PI / 6.0
		outline.append(Vector2(cos(angle), sin(angle)) * radius)
	return outline


static func _sea_builder(seed_value: int) -> ClayBuilder:
	var builder := ClayBuilder.new()
	var top := ClayPalette.mute(Palette.SHOAL)
	builder.add_slab(WaterArt.outline, HEIGHT, 0.03, top, ClayPalette.shade(top, 0.8), ClayPalette.shade(top, 0.6), 0.8, 1, 12)
	var generator := RandomNumberGenerator.new()
	generator.seed = seed_value
	var base := Vector3(0.0, HEIGHT, 0.0)
	# The sand line marks the edges ships sail on.
	var rim_color := ClayPalette.shade(ClayPalette.mute(Palette.SAND), 0.8)
	for index in 6:
		var angle := deg_to_rad(60.0 * index)
		var middle := Vector3(cos(angle), 0.0, sin(angle)) * (WaterArt.APOTHEM - 0.035)
		var turn := Basis(Vector3.UP, -angle + PI / 2.0)
		builder.add_box(Transform3D(turn, base + middle + Vector3(0.0, 0.003, 0.0)), Vector3(0.5, 0.003, 0.009), rim_color, 0.95)
	for index in 4:
		var angle := generator.randf() * TAU
		var distance := generator.randf_range(0.15, 0.5)
		var centre := Vector3(cos(angle), 0.0, sin(angle)) * distance
		var wedge := PackedVector2Array([Vector2(-0.12, -0.03), Vector2(0.12, -0.03), Vector2(0.0, 0.05)])
		builder.add_prism(Transform3D(Basis(Vector3.UP, generator.randf() * TAU), base + centre + Vector3(0.0, 0.0015, 0.0)), wedge, 0.004, ClayPalette.shade(top, 1.12), 0.95)
	return builder


static func _mist_builder(seed_value: int) -> ClayBuilder:
	var builder := ClayBuilder.new()
	var top := ClayPalette.mute(FOG)
	var height := HexSlabArt.HEIGHT
	builder.add_slab(HexSlabArt.hex_outline, height, HexSlabArt.BEVEL, top, ClayPalette.shade(top, 0.8), FOG_DARK, 0.78, 1, HexSlabArt.COLUMNS)
	var base := Transform3D(Basis.IDENTITY, Vector3(0.0, height, 0.0))
	builder.add_prism(base, _hexagon(0.5), 0.012, ClayPalette.mute(TileBackArt.EMBLEM_RING), 1.0)
	builder.add_prism(base, _hexagon(0.41), 0.02, top, 1.0)
	builder.add_prism(base, _hexagon(0.2), 0.03, ClayPalette.mute(TileBackArt.EMBLEM_CORE), 1.0)
	var generator := RandomNumberGenerator.new()
	generator.seed = seed_value
	for index in 5:
		var angle := TAU * index / 5.0 + generator.randf() * 0.6
		var distance := 0.52 + generator.randf() * 0.1
		var radius := generator.randf_range(0.17, 0.25)
		var centre := Vector3(cos(angle) * distance, height + 0.04, sin(angle) * distance)
		var squash := Basis.IDENTITY.scaled(Vector3(radius, radius * 0.55, radius))
		builder.add_sphere(Transform3D(squash, centre), FOG_LIGHT if index % 2 == 0 else ClayPalette.shade(FOG_LIGHT, 0.92), 0.85, 7)
	return builder


static func _lode_builder(seed_value: int) -> ClayBuilder:
	var builder := ClayBuilder.new()
	var top := ClayPalette.mute(UMBER)
	var sand := ClayPalette.mute(Palette.SAND)
	var side := ClayPalette.shade(top.lerp(sand, 0.55), 0.88)
	builder.add_slab(HexSlabArt.hex_outline, HexSlabArt.HEIGHT, HexSlabArt.BEVEL, top, side, ClayPalette.shade(sand, 0.62), 0.78, 1, HexSlabArt.COLUMNS)
	var generator := RandomNumberGenerator.new()
	generator.seed = seed_value
	var base := Vector3(0.0, HexSlabArt.HEIGHT, 0.0)
	var wedge := PackedVector2Array([Vector2(-0.12, -0.05), Vector2(0.12, -0.05), Vector2(0.0, 0.09)])
	for index in 9:
		var angle := generator.randf() * TAU
		var distance := generator.randf_range(0.2, 0.75)
		var shade: float = HexSlabArt.FACET_SHADES[index % 3]
		var spot := base + Vector3(cos(angle) * distance, 0.002, sin(angle) * distance)
		builder.add_prism(Transform3D(Basis(Vector3.UP, generator.randf() * TAU), spot), wedge, 0.004, ClayPalette.shade(top, shade), 0.95)
	return builder


## A heap of gold nuggets off centre (the chip stays clear) and five resource pebbles in an arc: any resource, no glyph.
static func _lode_props_builder() -> ClayBuilder:
	var builder := ClayBuilder.new()
	var heap := Vector3(0.2, 0.0, 0.08)
	var nuggets := [
		[Vector3(0.0, 0.0, 0.0), 0.26, 0.3, 0.3, NUGGET],
		[Vector3(-0.22, 0.0, 0.1), 0.17, 0.2, 0.9, NUGGET_DARK],
		[Vector3(0.22, 0.0, 0.06), 0.18, 0.22, 2.0, NUGGET_LIGHT],
		[Vector3(0.02, 0.0, -0.2), 0.15, 0.18, 1.2, NUGGET],
		[Vector3(-0.02, 0.2, 0.02), 0.15, 0.22, 0.6, NUGGET_LIGHT],
		[Vector3(0.1, 0.0, 0.2), 0.12, 0.13, 0.4, NUGGET_DARK],
	]
	for nugget in nuggets:
		var origin: Vector3 = heap + nugget[0]
		builder.add_pyramid(Transform3D(Basis(Vector3.UP, float(nugget[3])), origin), float(nugget[1]), float(nugget[1]) * 0.85, float(nugget[2]), nugget[4], 0.85)
	var resources := [SiResource.CLAY, SiResource.WOOD, SiResource.SHEEP, SiResource.WHEAT, SiResource.ORE]
	for index in resources.size():
		var angle := deg_to_rad(-215.0 + index * 38.0)
		var position := Vector3(cos(angle), 0.0, sin(angle)) * 0.6
		var color := ClayPalette.mute(Palette.resource_color(resources[index]))
		builder.add_pyramid(Transform3D(Basis(Vector3.UP, index * 0.8), position), 0.1, 0.09, 0.13, color, 0.85)
		builder.add_pyramid(Transform3D(Basis(Vector3.UP, index * 0.8 + 0.7), position + Vector3(0.07, 0.0, 0.05)), 0.06, 0.06, 0.08, ClayPalette.shade(color, 1.14), 0.85)
	return builder
