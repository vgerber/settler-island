class_name HudGlyphs
extends RefCounted
## Small drawn icons for header and corner buttons, so no icon font or image files are needed.

const SIZE := 16

static var _cross: ImageTexture = null
static var _dice: ImageTexture = null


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
