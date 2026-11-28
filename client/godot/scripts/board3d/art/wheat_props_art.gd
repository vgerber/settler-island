class_name WheatPropsArt
extends RefCounted
## Props of a wheat tile: straight low crop rows in two fields, and a windmill, a small hay cart and bales modelled in
## Blender (`tools/blender/props_wheat.blend`, variants picked by the tile's seed). Placed by `TerrainPropsArt` helpers.

const LIBRARY := "props_wheat"
const SOIL := Color("#6E4B30")
const RIPENING_GREEN := Color("#A8A940")
const RIPE_AMBER := Color("#C98A2E")
const CROP_REACH := 0.76
const ROW_PITCH := 0.05
const TRACK_HALF := 0.035
const MIN_ROW := 0.07
const WINDMILL_HEIGHT := 0.55
const CART_HEIGHT := 0.11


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


## A hay bale, lying or standing, whichever variant the seed picks.
static func _add_bale(result: ClayBuilder, generator: RandomNumberGenerator, spot: Vector3) -> void:
	_add_model(result, generator, "bale_", spot, 1.0)


## A small cart of hay or an empty one, turned at random.
static func _add_hay_cart(result: ClayBuilder, generator: RandomNumberGenerator, taken: Array[Vector3]) -> void:
	var spot := TerrainPropsArt.claim(SiResource.WHEAT, generator, taken, 0.12)
	if spot.is_finite():
		_add_model(result, generator, "hay_cart_", spot, TerrainPropsArt.front_scale(spot, CART_HEIGHT))


## A plastered tower with a red cap and four sails facing the camera; tall ones in front of the chip shrink.
static func _add_windmill(result: ClayBuilder, generator: RandomNumberGenerator, taken: Array[Vector3]) -> void:
	var spot := TerrainPropsArt.claim(SiResource.WHEAT, generator, taken, 0.15)
	if not spot.is_finite():
		return
	var variants := ModelLibrary.models(LIBRARY, "windmill_")
	var scale := TerrainPropsArt.front_scale(spot, WINDMILL_HEIGHT)
	result.merge(ModelLibrary.placed(LIBRARY, variants[generator.randi() % variants.size()], Transform3D(Basis.from_scale(Vector3.ONE * scale), spot)))


static func _add_model(result: ClayBuilder, generator: RandomNumberGenerator, prefix: String, spot: Vector3, scale: float) -> void:
	var variants := ModelLibrary.models(LIBRARY, prefix)
	var model := variants[generator.randi() % variants.size()]
	result.merge(ModelLibrary.placed(LIBRARY, model, TerrainPropsArt.placed(spot, Vector3.ONE * scale, generator.randf() * TAU)))
