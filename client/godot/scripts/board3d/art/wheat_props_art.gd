class_name WheatPropsArt
extends RefCounted
## Props of a wheat tile: straight low crop rows in two fields, and a windmill, a small hay cart and bales modelled in
## Blender (`tools/blender/props_wheat.blend`, variants picked by the tile's seed). Placed by `TerrainPropsArt` helpers.

const LIBRARY := "props_wheat"
const SOIL := Color("#6E4B30")
const CROP_REACH := 0.76
const ROW_PITCH := 0.08
const ROW_HALF_WIDTH := 0.036
const CROP_HEIGHT := 0.026
## Cross sections of a ridge as (half width fraction, height fraction) from the left furrow to the right one.
const RIDGE_ROUND := [Vector2(-1.0, 0.0), Vector2(-0.6, 0.7), Vector2(-0.22, 1.0), Vector2(0.22, 1.0), Vector2(0.6, 0.7), Vector2(1.0, 0.0)]
const RIDGE_ROOF := [Vector2(-1.0, 0.0), Vector2(-0.3, 0.75), Vector2(0.0, 1.0), Vector2(0.3, 0.75), Vector2(1.0, 0.0)]
const RIDGE_STYLE := RIDGE_ROUND
## Ridge ends sink and narrow over this length so a field edge fades into the ground instead of stepping.
const TAPER_LENGTH := 0.045
const TAPER_SINK := 0.3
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
	var tone := ClayPalette.mute(ClayPalette.STRAW)
	var angles: Array[float] = [track_angle, track_angle + turn]
	for side in 2:
		var sign := 1.0 if side == 0 else -1.0
		_add_rows(result, generator, angles[side], tone, taken, track_normal * sign, track_offset * sign)
	_add_track(result, track_angle, track_offset, taken)


## Rows at `angle`, kept to the half plane `normal . p >= offset + TRACK_HALF`.
static func _add_rows(result: ClayBuilder, generator: RandomNumberGenerator, angle: float, tone: Color, taken: Array[Vector3], normal: Vector2, offset: float) -> void:
	var along := Vector2(cos(angle), sin(angle))
	var across := Vector2(-along.y, along.x)
	var count := int(CROP_REACH / ROW_PITCH)
	for row in range(-count, count + 1):
		var shift := row * ROW_PITCH
		for span in _free_spans(along, across, shift, normal, offset + TRACK_HALF, taken):
			if span.y - span.x >= MIN_ROW:
				_add_row(result, along, across * shift, span, tone, generator.randf_range(0.85, 1.1))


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


## A continuous low ridge of crop: a faceted cross section with a lighter ear line on top and a furrow-side tone on
## the lower slopes, sunk and narrowed at both ends.
static func _add_row(result: ClayBuilder, along: Vector2, origin: Vector2, span: Vector2, tone: Color, height_scale: float) -> void:
	var side := Vector2(-along.y, along.x)
	var furrow := tone.lerp(ClayPalette.mute(SOIL), 0.3)
	var ear := tone.lerp(ClayPalette.mute(ClayPalette.EAR_GOLD), 0.6)
	var stops: Array[float] = [span.x, span.x + TAPER_LENGTH, span.y - TAPER_LENGTH, span.y]
	var rings: Array[PackedVector3Array] = []
	for stop in stops:
		var taper := 1.0 if stop > span.x and stop < span.y else TAPER_SINK
		var centre := origin + along * stop
		var ring := PackedVector3Array()
		for corner: Vector2 in RIDGE_STYLE:
			var flat: Vector2 = centre + side * corner.x * ROW_HALF_WIDTH * lerpf(1.0, taper, 0.35)
			var ground := TerrainPropsArt.ground_at(SiResource.WHEAT, flat.x, flat.y)
			ring.append(ground + Vector3(0.0, corner.y * CROP_HEIGHT * height_scale * taper, 0.0))
		rings.append(ring)
	var points := PackedVector3Array()
	var colors := PackedColorArray()
	for index in rings.size() - 1:
		for slot in RIDGE_STYLE.size() - 1:
			var colour := _slope_tone(RIDGE_STYLE[slot], RIDGE_STYLE[slot + 1], ear, tone, furrow)
			var quad := [rings[index][slot], rings[index][slot + 1], rings[index + 1][slot + 1], rings[index + 1][slot]]
			points.append_array([quad[0], quad[1], quad[2], quad[0], quad[2], quad[3]])
			colors.append_array([colour, colour])
	for end in 2:
		var ring := rings[0] if end == 0 else rings[rings.size() - 1]
		for slot in range(1, ring.size() - 1):
			points.append_array([ring[0], ring[slot], ring[slot + 1]] if end == 0 else [ring[0], ring[slot + 1], ring[slot]])
			colors.append(tone)
	result.add_facets(points, colors)


## Ear gold on the facets that reach the top, furrow tone on the lowest ones, crop straw between.
static func _slope_tone(low: Vector2, high: Vector2, ear: Color, tone: Color, furrow: Color) -> Color:
	if maxf(low.y, high.y) >= 0.99 and minf(low.y, high.y) >= 0.7:
		return ear
	if maxf(low.y, high.y) <= 0.75 and minf(low.y, high.y) <= 0.0:
		return furrow
	return tone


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
