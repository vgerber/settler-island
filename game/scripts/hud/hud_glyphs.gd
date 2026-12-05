class_name HudGlyphs
extends RefCounted
## Small drawn icons for header and corner buttons, so no icon font or image files are needed.

const SIZE := 16

static var _cross: ImageTexture = null
static var _dice: ImageTexture = null
static var _chevrons := {}


## An X in ink, for the close button of a `UiFrame`.
static func cross() -> ImageTexture:
	if _cross != null:
		return _cross
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	for step in SIZE:
		for spread in 2:
			image.set_pixelv(Vector2i(step, clampi(step + spread - 1, 0, SIZE - 1)), Palette.INK)
			image.set_pixelv(Vector2i(SIZE - 1 - step, clampi(step + spread - 1, 0, SIZE - 1)), Palette.INK)
	_cross = ImageTexture.create_from_image(image)
	return _cross


## A walnut chevron, pointing right when closed and down when open, for rows that unfold; the fonts lack the triangles.
static func chevron(open: bool) -> ImageTexture:
	if _chevrons.has(open):
		return _chevrons[open]
	var bend := [Vector2(6.0, 3.5), Vector2(10.5, 8.0), Vector2(6.0, 12.5)]
	if open:
		bend = [Vector2(3.5, 6.0), Vector2(8.0, 10.5), Vector2(12.5, 6.0)]
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	for row in SIZE:
		for column in SIZE:
			var center := Vector2(column + 0.5, row + 0.5)
			var distance := minf(_segment_distance(center, bend[0], bend[1]), _segment_distance(center, bend[1], bend[2]))
			# A stroke 2.4 px wide with a one pixel soft edge.
			var coverage := clampf(1.7 - distance, 0.0, 1.0)
			if coverage > 0.0:
				image.set_pixel(column, row, Color(Palette.WALNUT, coverage))
	_chevrons[open] = ImageTexture.create_from_image(image)
	return _chevrons[open]


static func _segment_distance(point: Vector2, from: Vector2, to: Vector2) -> float:
	return point.distance_to(Geometry2D.get_closest_point_to_segment(point, from, to))


## A die face with five pips in cream, for the Roll dice button.
static func dice() -> ImageTexture:
	if _dice != null:
		return _dice
	var side := 24
	var image := Image.create(side, side, false, Image.FORMAT_RGBA8)
	for row in side:
		for column in side:
			var edge := mini(mini(row, side - 1 - row), mini(column, side - 1 - column))
			var corner := Vector2(minf(column, side - 1 - column), minf(row, side - 1 - row)).distance_to(Vector2(4.0, 4.0))
			var inside_corner := (column > 3 and column < side - 4) or (row > 3 and row < side - 4) or corner <= 4.0
			if edge >= 1 and inside_corner:
				image.set_pixel(column, row, Palette.CREAM)
	for pip in [Vector2i(7, 7), Vector2i(16, 7), Vector2i(12, 12), Vector2i(7, 16), Vector2i(16, 16)]:
		for offset in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
			image.set_pixelv(pip + offset, Palette.INK)
	_dice = ImageTexture.create_from_image(image)
	return _dice
