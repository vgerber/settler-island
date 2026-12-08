class_name BrassEdgeTab
extends Control
## The brass tab on the left edge of the partner's status card: it sticks out of the card and marks the seat that
## builds after the current one, next to the "builds next" tag.

const WIDTH := 8.0
const HEIGHT := 30.0
const OVERHANG := 5.0


func _init() -> void:
	name = &"EdgeTab"
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(WIDTH, HEIGHT)
	size = custom_minimum_size


func _draw() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Palette.BRASS_HIGHLIGHT
	style.border_color = Palette.BRASS_DARK
	style.set_border_width_all(1)
	style.corner_radius_top_left = 4
	style.corner_radius_bottom_left = 4
	draw_style_box(style, Rect2(Vector2.ZERO, size))
