class_name OreMountainArt
extends RefCounted
## The ground of an ore tile as a mountain: a terraced heightfield that falls to the slab rim, a flat plateau for the
## number chip in the middle, a ledge for the robber, a shelf for the mine, and peaks rising behind and beside the
## plateau. The camera looks from +z, so the front slope stays lower than the plateau. Heights are above the slab top.

const STRATUM := 0.085
## The chip plateau: three strata high, flat up to `PLATEAU_RADIUS`.
const PLATEAU := STRATUM * 3.0
const PLATEAU_RADIUS := 0.38
const RIM_FADE_END := 0.84
## Peaks as (x, z, height, radius): cones that rise out of the body, tallest in the middle of the back.
const PEAKS: Array[Vector4] = [
	Vector4(0.0, -0.64, 1.0, 0.62),
	Vector4(-0.45, -0.45, 0.78, 0.52),
	Vector4(0.55, -0.62, 0.7, 0.47),
	Vector4(-0.68, -0.1, 0.5, 0.38),
]
const PEAK_FADE_START := 0.6
const PEAK_FADE_END := 0.86
## The robber's ledge and the mine shelf (a flat strip from `SHELF_START` to `SHELF_END`).
const LEDGE_HEIGHT := STRATUM * 2.0
const LEDGE_FLAT := 0.13
const LEDGE_BLEND := 0.27
const SHELF_START := Vector2(0.38, -0.4)
const SHELF_END := Vector2(0.66, -0.1)
const SHELF_FLAT := 0.1
const SHELF_BLEND := 0.22
const SNOW_HEIGHT := 0.6
## Where inside a stratum the riser to the next one runs.
const RISER := Vector2(0.72, 0.96)
## Rings of the top as shares of the outline; the first one is closed by a fan, the last is the rim.
const RINGS: Array[float] = [0.14, 0.28, 0.4, 0.5, 0.6, 0.7, 0.78, 0.88, 1.0]
const COLUMNS := 36
const VEIN_SHARE := 0.035
const ORE_GLINT := Color("#6FA6CC")
const IRON_RUST := Color("#9A6246")


static func height(x: float, z: float) -> float:
	var spot := Vector2(x, z)
	var distance := spot.length()
	var body := PLATEAU * (1.0 - smoothstep(PLATEAU_RADIUS, RIM_FADE_END, distance))
	var peaks := 0.0
	for peak in PEAKS:
		var cone := peak.z * clampf(1.0 - spot.distance_to(Vector2(peak.x, peak.y)) / peak.w, 0.0, 1.0)
		peaks = maxf(peaks, cone)
	# The rock stays off the chip plateau, so the chip's back rim is never cut by a wall.
	peaks *= smoothstep(PLATEAU_RADIUS - 0.02, PLATEAU_RADIUS + 0.14, distance) * (1.0 - smoothstep(PEAK_FADE_START, PEAK_FADE_END, distance))
	var terraced := _terrace(maxf(body, peaks))
	terraced = lerpf(PLATEAU, terraced, smoothstep(SHELF_FLAT, SHELF_BLEND, _distance_to_shelf(spot)))
	var ledge := spot.distance_to(TerrainPropsArt.ROBBER_SPOT)
	return lerpf(LEDGE_HEIGHT, terraced, smoothstep(LEDGE_FLAT, LEDGE_BLEND, ledge))


## Rounds a height to ledges: flat for most of each stratum, a quick riser to the next.
static func _terrace(value: float) -> float:
	var level := value / STRATUM
	return (floorf(level) + smoothstep(RISER.x, RISER.y, level - floorf(level))) * STRATUM


static func _distance_to_shelf(spot: Vector2) -> float:
	var along := SHELF_END - SHELF_START
	var share := clampf((spot - SHELF_START).dot(along) / along.length_squared(), 0.0, 1.0)
	return spot.distance_to(SHELF_START + along * share)


## The terraced top from the plateau to the rim as faceted triangles, coloured by height and slope.
static func add_top(result: ClayBuilder, top: Color, sand: Color) -> void:
	var generator := ClayRandom.for_tile(0, 0, SiResource.ORE.hash())
	var rings: Array[PackedVector3Array] = []
	for ring in RINGS.size():
		var ring_points := PackedVector3Array()
		for column in COLUMNS:
			var angle := TAU * column / COLUMNS
			var inset := HexSlabArt.BEVEL if ring == RINGS.size() - 1 else 0.0
			var position := Vector2(cos(angle), sin(angle)) * RINGS[ring] * HexSlabArt.hex_outline(angle, inset)
			ring_points.append(Vector3(position.x, HexSlabArt.HEIGHT + HexSlabArt.ground(SiResource.ORE, position.x, position.y), position.y))
		rings.append(ring_points)
	var points := PackedVector3Array()
	var colors := PackedColorArray()
	var middle := Vector3(0.0, HexSlabArt.HEIGHT + HexSlabArt.ground(SiResource.ORE, 0.0, 0.0), 0.0)
	for column in COLUMNS:
		var next := (column + 1) % COLUMNS
		_add_triangle(points, colors, [middle, rings[0][column], rings[0][next]], top, sand, generator, false)
	for ring in rings.size() - 1:
		for column in COLUMNS:
			var next := (column + 1) % COLUMNS
			var inner_first: Vector3 = rings[ring][column]
			var inner_second: Vector3 = rings[ring][next]
			var outer_first: Vector3 = rings[ring + 1][column]
			var outer_second: Vector3 = rings[ring + 1][next]
			var is_rim := ring == rings.size() - 2
			_add_triangle(points, colors, [inner_first, outer_first, outer_second], top, sand, generator, is_rim)
			_add_triangle(points, colors, [inner_first, outer_second, inner_second], top, sand, generator, is_rim)
	result.add_facets(points, colors)


static func _add_triangle(points: PackedVector3Array, colors: PackedColorArray, corners: Array, top: Color, sand: Color, generator: RandomNumberGenerator, is_rim: bool) -> void:
	points.append_array(PackedVector3Array(corners))
	var centre: Vector3 = (corners[0] + corners[1] + corners[2]) / 3.0
	var normal: Vector3 = (corners[1] - corners[0]).cross(corners[2] - corners[0]).normalized().abs()
	var color := _facet_color(top, centre.y - HexSlabArt.HEIGHT, normal.y, generator)
	colors.append(color.lerp(sand, HexSlabArt.BEACH_SHARE * 0.6) if is_rim else color)


## Grey rock that lightens with height, darker on cliffs; snow on the tops; a few blue ore and rust veins in the faces.
static func _facet_color(top: Color, above: float, flatness: float, generator: RandomNumberGenerator) -> Color:
	var shade: float = HexSlabArt.FACET_SHADES[generator.randi() % HexSlabArt.FACET_SHADES.size()]
	var roll := generator.randf()
	if above > SNOW_HEIGHT and flatness > 0.45:
		return ClayPalette.shade(ClayPalette.mute(Palette.PEAK_SNOW), shade)
	var band := int(roundf(above / STRATUM))
	var rock := top.lerp(ClayPalette.mute(ClayPalette.STONE_GREY), 0.2 + 0.3 * float(band % 3) / 2.0)
	rock = ClayPalette.shade(rock, 1.06 if flatness > 0.9 else 0.74)
	if above > PLATEAU * 0.6 and roll < VEIN_SHARE:
		return ClayPalette.shade(ClayPalette.mute(ORE_GLINT), shade)
	if above > PLATEAU * 0.6 and roll < VEIN_SHARE * 1.6:
		return ClayPalette.shade(ClayPalette.mute(IRON_RUST), shade)
	return ClayPalette.shade(rock, shade)
