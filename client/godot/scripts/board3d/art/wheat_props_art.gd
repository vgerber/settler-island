class_name WheatPropsArt
extends RefCounted
## Props of a wheat tile: straight crop rows in two fields, a windmill, a hay cart and bales. Placed by `TerrainPropsArt` helpers, seeded per tile.

const WINDMILL_SIZE := 1.2

const SOIL := Color("#6E4B30")
const RIPENING_GREEN := Color("#A8A940")
const RIPE_AMBER := Color("#C98A2E")
const CROP_REACH := 0.76
const ROW_PITCH := 0.046
const TRACK_HALF := 0.035
const MIN_ROW := 0.07
## The hay cart is modelled at house size and shrunk so it reads as a small cart beside the windmill.
const CART_SIZE := 0.55


static func add(result: ClayBuilder, generator: RandomNumberGenerator, taken: Array[Vector3]) -> void:
	_add_windmill(result, generator, taken)
	_add_hay_cart(result, generator, taken)
	for index in 2:
		var bale := TerrainPropsArt.claim(SiResource.WHEAT, generator, taken, 0.05)
		if bale.is_finite():
			_add_bale(result, generator, bale)
	_add_field(result, generator, taken)


## Two fields of long straight rows split by a track; the track runs at a seeded angle and the second field's
## rows cross the first one's.
static func _add_field(result: ClayBuilder, generator: RandomNumberGenerator, taken: Array[Vector3]) -> void:
	var track_angle := generator.randf_range(0.0, PI)
	var track_normal := Vector2(-sin(track_angle), cos(track_angle))
	var track_offset := generator.randf_range(-0.12, 0.12)
	var turn := generator.randf_range(0.5, 1.0) * (1.0 if generator.randf() < 0.5 else -1.0)
	var tones: Array[Color] = [ClayPalette.STRAW, RIPENING_GREEN]
	var angles: Array[float] = [track_angle, track_angle + turn]
	for side in 2:
		var sign := 1.0 if side == 0 else -1.0
		var tone := ClayPalette.mute(tones[side])
		_add_rows(result, angles[side], tone, taken, track_normal * sign, track_offset * sign)
	_add_track(result, track_angle, track_offset, taken)


## Rows at `angle`, kept to the half plane `normal . p >= offset + TRACK_HALF`.
static func _add_rows(result: ClayBuilder, angle: float, tone: Color, taken: Array[Vector3], normal: Vector2, offset: float) -> void:
	var along := Vector2(cos(angle), sin(angle))
	var across := Vector2(-along.y, along.x)
	var count := int(CROP_REACH / ROW_PITCH)
	for row in range(-count, count + 1):
		var shift := row * ROW_PITCH
		var shade := 0.95 + 0.1 * float(posmod(row, 2))
		for span in _free_spans(along, across, shift, normal, offset + TRACK_HALF, taken):
			_add_row(result, along, across * shift, span, ClayPalette.shade(tone, shade))


## The stretches of a line (`across * shift + along * t`) that lie inside the crop disc and the half plane and
## outside the chip and every claimed prop.
static func _free_spans(along: Vector2, across: Vector2, shift: float, normal: Vector2, limit: float, taken: Array[Vector3]) -> Array[Vector2]:
	var reach := sqrt(maxf(CROP_REACH * CROP_REACH - shift * shift, 0.0))
	var low := -reach
	var high := reach
	var origin := across * shift
	var slope := normal.dot(along)
	var base := normal.dot(origin) - limit
	if absf(slope) < 0.0001:
		if base < 0.0:
			return []
	elif slope > 0.0:
		low = maxf(low, -base / slope)
	else:
		high = minf(high, -base / slope)
	var spans: Array[Vector2] = [Vector2(low, high)]
	spans = _cut_circle(spans, along, origin, Vector2.ZERO, TerrainPropsArt.RING_MIN + 0.01)
	for other in taken:
		spans = _cut_circle(spans, along, origin, Vector2(other.x, other.z), other.y + 0.03)
	return spans


static func _cut_circle(spans: Array[Vector2], along: Vector2, origin: Vector2, centre: Vector2, radius: float) -> Array[Vector2]:
	var offset := centre - origin
	var middle := offset.dot(along)
	var gap := radius * radius - (offset.length_squared() - middle * middle)
	if gap <= 0.0:
		return spans
	var half := sqrt(gap)
	var result: Array[Vector2] = []
	for span in spans:
		if span.x < middle - half:
			result.append(Vector2(span.x, minf(span.y, middle - half)))
		if span.y > middle + half:
			result.append(Vector2(maxf(span.x, middle + half), span.y))
	return result


## A soil strip with a low ridge of crop on it and a lighter line of ears along the top.
static func _add_row(result: ClayBuilder, along: Vector2, origin: Vector2, span: Vector2, tone: Color) -> void:
	if span.y - span.x < MIN_ROW:
		return
	var middle := origin + along * (span.x + span.y) * 0.5
	var half_length := (span.y - span.x) * 0.5
	var ground := TerrainPropsArt.ground_at(SiResource.WHEAT, middle.x, middle.y)
	var heading := Basis(Vector3.UP, -atan2(along.y, along.x))
	var ears := ClayPalette.shade(ClayPalette.mute(ClayPalette.EAR_GOLD), tone.v + 0.1)
	result.add_box(Transform3D(heading, ground + Vector3(0.0, 0.004, 0.0)), Vector3(half_length, 0.004, ROW_PITCH * 0.5), ClayPalette.mute(SOIL), 0.5)
	result.add_box(Transform3D(heading, ground + Vector3(0.0, 0.017, 0.0)), Vector3(half_length, 0.013, 0.011), tone, 0.5)
	result.add_box(Transform3D(heading, ground + Vector3(0.0, 0.034, 0.0)), Vector3(half_length, 0.004, 0.007), ears, 0.8)


## A pale packed-earth track between the fields.
static func _add_track(result: ClayBuilder, angle: float, offset: float, taken: Array[Vector3]) -> void:
	var along := Vector2(cos(angle), sin(angle))
	var across := Vector2(-along.y, along.x)
	var track := ClayPalette.mute(ClayPalette.STRAW).lerp(ClayPalette.mute(SOIL), 0.5)
	for span in _free_spans(along, across, offset, Vector2.ZERO, -1.0, taken):
		if span.y - span.x < MIN_ROW:
			continue
		var middle := across * offset + along * (span.x + span.y) * 0.5
		var ground := TerrainPropsArt.ground_at(SiResource.WHEAT, middle.x, middle.y)
		var heading := Basis(Vector3.UP, -atan2(along.y, along.x))
		result.add_box(Transform3D(heading, ground + Vector3(0.0, 0.004, 0.0)), Vector3((span.y - span.x) * 0.5, 0.004, TRACK_HALF), track, 0.6)


## A round hay bale lying on its side: a low straw drum with darker end faces, no taller than the crop rows' ears.
static func _add_bale(result: ClayBuilder, generator: RandomNumberGenerator, spot: Vector3) -> void:
	var straw := ClayPalette.mute(ClayPalette.STRAW)
	var lying := TerrainPropsArt.placed(spot + Vector3(0.0, 0.035, 0.0), Vector3.ONE, generator.randf() * TAU) * Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3.ZERO)
	result.add_lathe(PackedVector2Array([Vector2(0.0, -0.03), Vector2(0.035, -0.03), Vector2(0.038, -0.02), Vector2(0.038, 0.02), Vector2(0.035, 0.03), Vector2(0.0, 0.03)]), lying, ClayPalette.shade(straw, 0.95), 0.6, 7)


## A cart of hay: a plank bed on two wheels, a mound of straw and a pair of shafts.
static func _add_hay_cart(result: ClayBuilder, generator: RandomNumberGenerator, taken: Array[Vector3]) -> void:
	var spot := TerrainPropsArt.claim(SiResource.WHEAT, generator, taken, 0.14 * CART_SIZE)
	if not spot.is_finite():
		return
	var wood := ClayPalette.mute(ClayPalette.WOOD_BROWN)
	var straw := ClayPalette.mute(ClayPalette.STRAW)
	var scale := CART_SIZE * TerrainPropsArt.front_scale(spot, 0.2 * CART_SIZE)
	var base := TerrainPropsArt.placed(spot, Vector3.ONE * scale, generator.randf() * TAU)
	result.add_box(base * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.07, 0.0)), Vector3(0.12, 0.012, 0.07), wood, 0.6)
	for side in [-1.0, 1.0]:
		result.add_box(base * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.1, side * 0.068)), Vector3(0.12, 0.02, 0.008), ClayPalette.shade(wood, 1.12), 0.7)
		var wheel := base * Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0.0, 0.055, side * 0.08))
		result.add_lathe(PackedVector2Array([Vector2(0.0, -0.008), Vector2(0.055, -0.008), Vector2(0.055, 0.008), Vector2(0.0, 0.008)]), wheel, ClayPalette.shade(wood, 0.8), 0.6, 6)
		result.add_box(base * Transform3D(Basis(Vector3.BACK, 0.12 * side), Vector3(-0.2, 0.07, side * 0.03)), Vector3(0.09, 0.008, 0.008), wood, 0.8)
	result.add_sphere(base * Transform3D(Basis.from_scale(Vector3(0.115, 0.07, 0.065)), Vector3(0.0, 0.13, 0.0)), straw, 0.55, 7)
	result.add_sphere(base * Transform3D(Basis.from_scale(Vector3(0.07, 0.05, 0.05)), Vector3(0.03, 0.17, 0.0)), ClayPalette.shade(straw, 1.1), 0.8, 6)


## A plastered tower on a stone foot with a red cap, a door and four lattice sails turned toward the camera.
static func _add_windmill(result: ClayBuilder, generator: RandomNumberGenerator, taken: Array[Vector3]) -> void:
	var spot := TerrainPropsArt.claim(SiResource.WHEAT, generator, taken, 0.15)
	if not spot.is_finite():
		return
	var wall := ClayPalette.mute(ClayPalette.PLASTER)
	var cap := ClayPalette.mute(ClayPalette.BARN_RED)
	var wood := ClayPalette.mute(ClayPalette.WOOD_BROWN)
	var stone := ClayPalette.mute(ClayPalette.STONE_GREY)
	var base := Transform3D(Basis.from_scale(Vector3.ONE * WINDMILL_SIZE * TerrainPropsArt.front_scale(spot, 0.6)), spot)
	result.add_lathe(PackedVector2Array([Vector2(0.125, 0.0), Vector2(0.115, 0.07)]), base, stone, 0.5, 7)
	result.add_lathe(PackedVector2Array([Vector2(0.105, 0.07), Vector2(0.07, 0.32)]), base, wall, 0.55, 7)
	result.add_lathe(PackedVector2Array([Vector2(0.085, 0.32), Vector2(0.088, 0.335), Vector2(0.0, 0.46)]), base, cap, 0.8, 7)
	result.add_box(base * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.07, 0.1)), Vector3(0.025, 0.04, 0.012), wood, 0.7)
	result.add_box(base * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.22, 0.082)), Vector3(0.016, 0.02, 0.01), wood, 0.7)
	var hub := Vector3(0.0, 0.32, 0.09)
	result.add_box(base * Transform3D(Basis.IDENTITY, hub), Vector3(0.018, 0.018, 0.022), wood, 1.0)
	var sail_turn := generator.randf() * PI * 0.5
	for arm in 4:
		var turn := Basis(Vector3.BACK, sail_turn + arm * PI * 0.5)
		var frame := base * Transform3D(turn, hub + turn * Vector3(0.0, 0.12, 0.03))
		result.add_box(frame, Vector3(0.006, 0.12, 0.004), wood, 0.9)
		var cloth := base * Transform3D(turn, hub + turn * Vector3(0.016, 0.145, 0.034))
		result.add_box(cloth, Vector3(0.016, 0.08, 0.003), ClayPalette.mute(ClayPalette.PLASTER), 0.9)
