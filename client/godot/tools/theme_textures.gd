extends RefCounted
## Small nine-patch textures of the workshop theme (tools/build_theme.gd saves them beside the theme): the walnut title
## band, the brass icon plate, the switch and the dashed tile border. A StyleBoxFlat cannot draw stripes, gradients or dashes.

const Palette := preload("res://scripts/palette.gd")

const BAND_SIZE := Vector2i(48, 50)
const BAND_CORNER := 11.0
## The stripes repeat every 20 px, the width of the tiled middle of the band.
const BAND_PERIOD := 20
const BAND_SIDE := 14
const PLATE_SIZE := Vector2i(24, 27)
const PLATE_DROP := 3
const PLATE_RADIUS := 8.0
const SWITCH_SIZE := Vector2i(40, 22)
const DASH_SIZE := Vector2i(32, 32)
const DASH_MARGIN := 8


static func band() -> ImageTexture:
	var image := Image.create(BAND_SIZE.x, BAND_SIZE.y, false, Image.FORMAT_RGBA8)
	for y in BAND_SIZE.y:
		for x in BAND_SIZE.x:
			var color := _band_color(x, y)
			color.a = _top_corner_coverage(x, BAND_SIZE.x, y)
			image.set_pixel(x, y, color)
	return ImageTexture.create_from_image(image)


static func _band_color(x: int, y: int) -> Color:
	if y < 2:
		return Palette.BAND_HIGHLIGHT
	if y >= BAND_SIZE.y - 3:
		return Palette.WALNUT_GROOVE
	var phase := posmod(x - BAND_SIDE, BAND_PERIOD)
	if phase < 6:
		return Palette.BAND_STRIPE_A
	return Palette.BAND_STRIPE_B if phase < 11 else Palette.BAND_STRIPE_C


static func _top_corner_coverage(x: int, width: int, y: int) -> float:
	if y >= BAND_CORNER:
		return 1.0
	var center_x := BAND_CORNER if x < width / 2.0 else width - BAND_CORNER
	if x >= BAND_CORNER and x < width - BAND_CORNER:
		return 1.0
	var distance := Vector2(x + 0.5, y + 0.5).distance_to(Vector2(center_x, BAND_CORNER))
	return clampf(BAND_CORNER - distance + 0.5, 0.0, 1.0)


## The brass icon button: gradient face, dark border, a 3 px drop below; pressed sinks onto the drop.
static func icon_plate(pressed: bool) -> ImageTexture:
	var image := Image.create(PLATE_SIZE.x, PLATE_SIZE.y, false, Image.FORMAT_RGBA8)
	var face_height := PLATE_SIZE.y - PLATE_DROP
	var face_top := PLATE_DROP if pressed else 0
	for y in PLATE_SIZE.y:
		for x in PLATE_SIZE.x:
			var color := Palette.CLEAR
			if not pressed:
				color = _over(color, Palette.BRASS_SHADOW, _box_coverage(x, y, 0, PLATE_DROP, PLATE_SIZE.x, face_height, PLATE_RADIUS))
			var outer := _box_coverage(x, y, 0, face_top, PLATE_SIZE.x, face_height, PLATE_RADIUS)
			var inner := _box_coverage(x, y, 2, face_top + 2, PLATE_SIZE.x - 4, face_height - 4, PLATE_RADIUS - 2.0)
			color = _over(color, Palette.BRASS_DARK, outer)
			color = _over(color, _plate_face(y - face_top, face_height), inner)
			image.set_pixel(x, y, color)
	return ImageTexture.create_from_image(image)


static func _plate_face(row: int, height: int) -> Color:
	if row < 4:
		return Palette.BRASS_HIGHLIGHT
	var ratio := float(row) / float(height)
	if ratio < 0.55:
		return Palette.BRASS_LIGHT.lerp(Palette.BRASS, ratio / 0.55)
	return Palette.BRASS.lerp(Palette.BRASS_LOW, (ratio - 0.55) / 0.45)


## A switch track with the knob left (off) or right and plum (on).
static func switch_track(on: bool, disabled: bool) -> ImageTexture:
	var image := Image.create(SWITCH_SIZE.x, SWITCH_SIZE.y, false, Image.FORMAT_RGBA8)
	var radius := SWITCH_SIZE.y / 2.0
	var knob_center := Vector2(SWITCH_SIZE.x - radius if on else radius, radius)
	for y in SWITCH_SIZE.y:
		for x in SWITCH_SIZE.x:
			var color := _over(Palette.CLEAR, Palette.BRASS, _box_coverage(x, y, 0, 0, SWITCH_SIZE.x, SWITCH_SIZE.y, radius))
			var track := Palette.PLUM if on else Palette.WALNUT_GROOVE
			color = _over(color, track, _box_coverage(x, y, 2, 2, SWITCH_SIZE.x - 4, SWITCH_SIZE.y - 4, radius - 2.0))
			var knob := clampf(7.5 - Vector2(x + 0.5, y + 0.5).distance_to(knob_center), 0.0, 1.0)
			color = _over(color, Palette.BRASS, knob)
			color.a *= 0.5 if disabled else 1.0
			image.set_pixel(x, y, color)
	return ImageTexture.create_from_image(image)


## A rounded border whose straight edges are dashed (the middle 16 px of each side repeat every 8 px).
static func dashed_tile() -> ImageTexture:
	var image := Image.create(DASH_SIZE.x, DASH_SIZE.y, false, Image.FORMAT_RGBA8)
	for y in DASH_SIZE.y:
		for x in DASH_SIZE.x:
			var outer := _box_coverage(x, y, 0, 0, DASH_SIZE.x, DASH_SIZE.y, 10.0)
			var inner := _box_coverage(x, y, 2, 2, DASH_SIZE.x - 4, DASH_SIZE.y - 4, 8.0)
			var color := _over(Palette.CLEAR, Palette.WELL_BORDER if _dash_on(x, y) else Palette.CLEAR, outer)
			color = _over(color, Palette.WELL_FAINT, inner)
			image.set_pixel(x, y, color)
	return ImageTexture.create_from_image(image)


static func _dash_on(x: int, y: int) -> bool:
	var in_horizontal := x >= DASH_MARGIN and x < DASH_SIZE.x - DASH_MARGIN
	var in_vertical := y >= DASH_MARGIN and y < DASH_SIZE.y - DASH_MARGIN
	if in_horizontal and not in_vertical:
		return posmod(x, 8) < 5
	if in_vertical and not in_horizontal:
		return posmod(y, 8) < 5
	return true


## Coverage of one pixel by a rounded box, 0 to 1 with an anti-aliased edge.
static func _box_coverage(x: int, y: int, left: int, top: int, width: int, height: int, radius: float) -> float:
	var half := Vector2(width, height) / 2.0
	var offset := (Vector2(x + 0.5, y + 0.5) - Vector2(left, top) - half).abs() - (half - Vector2(radius, radius))
	var distance := offset.max(Vector2.ZERO).length() + minf(maxf(offset.x, offset.y), 0.0) - radius
	return clampf(0.5 - distance, 0.0, 1.0)


static func _over(below: Color, above: Color, coverage: float) -> Color:
	var alpha := above.a * coverage
	var out_alpha := alpha + below.a * (1.0 - alpha)
	if out_alpha <= 0.0:
		return Palette.CLEAR
	var rgb := (above.srgb_to_linear() * alpha + below.srgb_to_linear() * below.a * (1.0 - alpha)) / out_alpha
	var result := Color(rgb.r, rgb.g, rgb.b).linear_to_srgb()
	result.a = out_alpha
	return result

