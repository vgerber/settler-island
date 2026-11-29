class_name WoodBackdrop
extends TextureRect
## The plank floor behind the menu screens, the same walnut and oak the 3D table stands on. The texture is
## generated once per run and tiled.

const SIZE := 512
const PLANK_HEIGHT := 64
const SEAM := Color("#2A1B10")
const TONES: Array[Color] = [Color("#7A5636"), Color("#6B4A2E"), Color("#85603C"), Color("#5F4129"), Color("#74512F")]

static var _texture: ImageTexture = null


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	stretch_mode = TextureRect.STRETCH_TILE
	texture = _plank_texture()


static func _plank_texture() -> ImageTexture:
	if _texture != null:
		return _texture
	var grain := FastNoiseLite.new()
	grain.frequency = 1.0
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGB8)
	for y in SIZE:
		var plank := y / PLANK_HEIGHT
		var tone := TONES[plank % TONES.size()]
		var offset := float(plank) * 97.0
		for x in SIZE:
			image.set_pixel(x, y, _pixel(grain, tone, x + offset, y, y % PLANK_HEIGHT))
	_texture = ImageTexture.create_from_image(image)
	return _texture


## Grain runs along the plank: noise sampled slowly in x and quickly in y. The seam darkens the first rows.
static func _pixel(grain: FastNoiseLite, tone: Color, x: float, y: int, row: int) -> Color:
	var streak := grain.get_noise_2d(x * 0.04, y * 1.7) * 0.10 + grain.get_noise_2d(x * 0.3, y * 4.0) * 0.03
	var color := tone.lightened(streak) if streak > 0.0 else tone.darkened(-streak)
	if row < 2:
		return color.lerp(SEAM, 0.7 if row == 0 else 0.35)
	return color
