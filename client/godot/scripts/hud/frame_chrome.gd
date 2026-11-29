class_name FrameChrome
extends Control
## What surrounds a `UiFrame` and its theme panel cannot draw: the soft shadow, the walnut drop edge below and the
## brass hairline around. It sits behind the frame and paints outside its own rect.

const DROP := 10.0
const HAIRLINE := 2.0
const RADIUS := 14

var _shadow := _plate(Palette.CLEAR, RADIUS)
var _edge := _plate(Palette.WALNUT_DARK, RADIUS)
var _hairline := _plate(Palette.BRASS, RADIUS + int(HAIRLINE))


func _init() -> void:
	show_behind_parent = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_shadow.shadow_size = 24
	_shadow.shadow_offset = Vector2(0.0, 16.0)
	_shadow.shadow_color = Color(Color.BLACK, 0.5)


func _draw() -> void:
	var frame := get_parent_control()
	var rect := Rect2(-position, frame.size)
	draw_style_box(_shadow, rect)
	draw_style_box(_edge, Rect2(rect.position + Vector2(0.0, DROP), rect.size))
	draw_style_box(_hairline, rect.grow(HAIRLINE))


static func _plate(fill: Color, radius: int) -> StyleBoxFlat:
	var plate := StyleBoxFlat.new()
	plate.bg_color = fill
	plate.set_corner_radius_all(radius)
	plate.anti_aliasing = true
	return plate
