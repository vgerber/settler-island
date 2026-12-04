class_name TradeIcons
extends RefCounted
## The small drawn icons of the trade panel (push down, close, bank), rasterised once: anti-aliased strokes and
## fills in an image, because the theme has no icon set for them.

const BUTTON_SIZE := 20
const BANK_SIZE := 30
const STROKE := 3.0
const BANK_OUTLINE := 2.0
const SAMPLES := 3

static var _cache: Dictionary[String, ImageTexture] = {}


static func chevron_down() -> Texture2D:
	return _cached("chevron", func() -> Image:
		var image := _blank(BUTTON_SIZE)
		_stroke(image, PackedVector2Array([Vector2(4.5, 7.5), Vector2(10.0, 13.0), Vector2(15.5, 7.5)]), STROKE, Palette.INK)
		return image)


static func cross() -> Texture2D:
	return _cached("cross", func() -> Image:
		var image := _blank(BUTTON_SIZE)
		_stroke(image, PackedVector2Array([Vector2(5.0, 5.0), Vector2(15.0, 15.0)]), STROKE, Palette.INK)
		_stroke(image, PackedVector2Array([Vector2(15.0, 5.0), Vector2(5.0, 15.0)]), STROKE, Palette.INK)
		return image)


## A bank building: roof, three columns and a base, cream with an ink outline.
static func bank() -> Texture2D:
	return _cached("bank", func() -> Image:
		var image := _blank(BANK_SIZE)
		var unit := BANK_SIZE / 40.0
		var shapes: Array[PackedVector2Array] = [PackedVector2Array([Vector2(4, 15), Vector2(20, 5), Vector2(36, 15)])]
		for left in [8.0, 17.5, 27.0]:
			shapes.append(_rectangle(left, 17.0, 5.0, 13.0))
		shapes.append(_rectangle(4.0, 31.0, 32.0, 5.0))
		for shape in shapes:
			var scaled := PackedVector2Array()
			for point in shape:
				scaled.append(point * unit)
			_fill(image, scaled, Palette.CREAM)
			scaled.append(scaled[0])
			_stroke(image, scaled, BANK_OUTLINE, Palette.INK)
		return image)


static func _cached(key: String, build: Callable) -> Texture2D:
	if not _cache.has(key):
		_cache[key] = ImageTexture.create_from_image(build.call())
	return _cache[key]


static func _blank(side: int) -> Image:
	return Image.create_empty(side, side, false, Image.FORMAT_RGBA8)


static func _rectangle(left: float, top: float, width: float, height: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(left, top), Vector2(left + width, top), Vector2(left + width, top + height), Vector2(left, top + height)])


static func _fill(image: Image, polygon: PackedVector2Array, color: Color) -> void:
	for row in image.get_height():
		for column in image.get_width():
			var covered := 0
			for step in SAMPLES * SAMPLES:
				var point := Vector2(column + (step % SAMPLES + 0.5) / SAMPLES, row + (step / SAMPLES + 0.5) / SAMPLES)
				covered += 1 if Geometry2D.is_point_in_polygon(point, polygon) else 0
			if covered > 0:
				_blend(image, column, row, color, float(covered) / (SAMPLES * SAMPLES))


static func _stroke(image: Image, points: PackedVector2Array, width: float, color: Color) -> void:
	for row in image.get_height():
		for column in image.get_width():
			var center := Vector2(column + 0.5, row + 0.5)
			var distance := INF
			for index in points.size() - 1:
				distance = minf(distance, center.distance_to(Geometry2D.get_closest_point_to_segment(center, points[index], points[index + 1])))
			var coverage := clampf(width / 2.0 - distance + 0.5, 0.0, 1.0)
			if coverage > 0.0:
				_blend(image, column, row, color, coverage)


static func _blend(image: Image, column: int, row: int, color: Color, coverage: float) -> void:
	var below := image.get_pixel(column, row)
	var alpha := coverage + below.a * (1.0 - coverage)
	var mixed := (color * coverage + below * below.a * (1.0 - coverage)) / alpha
	image.set_pixel(column, row, Color(mixed.r, mixed.g, mixed.b, alpha))
