class_name HudGlyphs
extends RefCounted
## Small drawn icons for header and corner buttons, so no icon font or image files are needed.

const SIZE := 16

static var _cross: ImageTexture = null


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

