extends RefCounted
## Small textures of the workshop theme (tools/build_theme.gd saves them beside the theme): the walnut title band, the
## brass icon plate, the switch with its plate knob, the slider grabber plate, the ink chevrons and the dashed tile
## border. A StyleBoxFlat cannot draw stripes, gradients, dashes or glyphs, and a theme icon must be a texture.

const Palette := preload("res://scripts/palette.gd")
const UiPlate := preload("res://scripts/hud/ui_plate.gd")

const BAND_SIZE := Vector2i(48, 50)
const BAND_CORNER := 11.0
## The stripes repeat every 20 px, the width of the tiled middle of the band.
const BAND_PERIOD := 20
const BAND_SIDE := 14
const PLATE_SIZE := Vector2i(24, 27)
const PLATE_DROP := UiPlate.LIP
const PLATE_RADIUS := float(UiPlate.RADIUS)
const SWITCH_SIZE := Vector2i(48, 26)
## The knob of the switch: a small plate inside the track, square so it reads as a key, not a ball.
const SWITCH_KNOB := Vector2i(22, 22)
const SWITCH_INSET := 2
const GRABBER_SIZE := Vector2i(20, 28)
const CHEVRON_SIZE := Vector2i(12, 8)
const CHEVRON_STROKE := 2.0
const CROSS_SIZE := 12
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


## A switch: a sunk walnut track (plum when on) with a paper plate knob left (off) or right (on). It is a vector
## texture: the game scales its 1600x900 canvas to the window, and a pixel-drawn switch resampled by 0.8 or 1.2 turned
## soft and jagged, while a `DPITexture` is rasterised again at the real scale.
static func switch_track(on: bool, disabled: bool) -> DPITexture:
	var knob := switch_knob_rect(on)
	var border := UiPlate.BORDER
	var radius := SWITCH_SIZE.y / 2.0
	var track := Palette.SWITCH_ON if on else Palette.WALNUT_GROOVE
	var shapes := [
		_svg_box(Rect2(Vector2.ZERO, SWITCH_SIZE), radius, Palette.WALNUT_DARK),
		_svg_box(Rect2(Vector2.ONE * 2, SWITCH_SIZE - Vector2i.ONE * 4), radius - 2.0, track),
		_svg_box(Rect2(knob), UiPlate.RADIUS, Palette.WALNUT),
		_svg_box(Rect2(knob.position + Vector2i.ONE * border, knob.size - Vector2i(2 * border, 2 * border + UiPlate.LIP)),
			UiPlate.RADIUS - border, Palette.PAPER_LIGHT),
	]
	var opacity := 0.5 if disabled else 1.0
	var source := '<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d"><g opacity="%s">%s</g></svg>' % [
		SWITCH_SIZE.x, SWITCH_SIZE.y, opacity, "".join(shapes)]
	return DPITexture.create_from_string(source)


static func _svg_box(rect: Rect2, radius: float, color: Color) -> String:
	return '<rect x="%s" y="%s" width="%s" height="%s" rx="%s" fill="#%s"/>' % [
		rect.position.x, rect.position.y, rect.size.x, rect.size.y, radius, color.to_html(false)]


static func switch_knob_rect(on: bool) -> Rect2i:
	var left := SWITCH_SIZE.x - SWITCH_INSET - SWITCH_KNOB.x if on else SWITCH_INSET
	return Rect2i(Vector2i(left, SWITCH_INSET), SWITCH_KNOB)


## The slider grabber: an upright plate in the face colour with the walnut edge and lip.
static func grabber(face: Color) -> ImageTexture:
	var image := Image.create(GRABBER_SIZE.x, GRABBER_SIZE.y, false, Image.FORMAT_RGBA8)
	var plate := Rect2i(Vector2i.ZERO, GRABBER_SIZE)
	for y in GRABBER_SIZE.y:
		for x in GRABBER_SIZE.x:
			image.set_pixel(x, y, _plate_pixel(Palette.CLEAR, x, y, plate, face, Palette.WALNUT))
	return ImageTexture.create_from_image(image)


## One pixel of a `UiPlate` drawn over `below`: the edge colour all round, the bottom edge thickened by the lip.
static func _plate_pixel(below: Color, x: int, y: int, plate: Rect2i, face: Color, edge: Color) -> Color:
	var border := UiPlate.BORDER
	var outer := _box_coverage(x, y, plate.position.x, plate.position.y, plate.size.x, plate.size.y, UiPlate.RADIUS)
	var inner := _box_coverage(x, y, plate.position.x + border, plate.position.y + border, plate.size.x - 2 * border,
		plate.size.y - 2 * border - UiPlate.LIP, UiPlate.RADIUS - border)
	return _over(_over(below, edge, outer), face, inner)


## An ink chevron pointing down (dropdowns, the lower stepper half) or up, stroked with round ends. A control centres
## its icon on its whole height, lip included, so the down chevron carries the lip as empty rows below it to sit in
## the middle of the plate face.
static func chevron(down: bool) -> ImageTexture:
	var image := Image.create(CHEVRON_SIZE.x, CHEVRON_SIZE.y + (UiPlate.LIP if down else 0), false, Image.FORMAT_RGBA8)
	var half := CHEVRON_STROKE / 2.0
	var top := half if down else CHEVRON_SIZE.y - half
	var tip := Vector2(CHEVRON_SIZE.x / 2.0, CHEVRON_SIZE.y - half if down else half)
	var left := Vector2(half, top)
	var right := Vector2(CHEVRON_SIZE.x - half, top)
	for y in image.get_height():
		for x in CHEVRON_SIZE.x:
			var point := Vector2(x + 0.5, y + 0.5)
			var distance := minf(_segment_distance(point, left, tip), _segment_distance(point, tip, right))
			image.set_pixel(x, y, _over(Palette.CLEAR, Palette.INK, clampf(half + 0.5 - distance, 0.0, 1.0)))
	return ImageTexture.create_from_image(image)


## The ink cross of the close button, stroked like the chevrons with round ends. A button centres its icon inside the
## style's content margins, whose bottom margin already holds the lip, so unlike the dropdown chevron the cross carries
## no lip rows of its own: with them it sat 1.5 px too high.
static func cross() -> ImageTexture:
	var image := Image.create(CROSS_SIZE, CROSS_SIZE, false, Image.FORMAT_RGBA8)
	var half := CHEVRON_STROKE / 2.0
	var far := CROSS_SIZE - half
	for y in image.get_height():
		for x in CROSS_SIZE:
			var point := Vector2(x + 0.5, y + 0.5)
			var distance := minf(_segment_distance(point, Vector2(half, half), Vector2(far, far)), _segment_distance(point, Vector2(far, half), Vector2(half, far)))
			image.set_pixel(x, y, _over(Palette.CLEAR, Palette.INK, clampf(half + 0.5 - distance, 0.0, 1.0)))
	return ImageTexture.create_from_image(image)


static func _segment_distance(point: Vector2, from: Vector2, to: Vector2) -> float:
	return point.distance_to(Geometry2D.get_closest_point_to_segment(point, from, to))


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

