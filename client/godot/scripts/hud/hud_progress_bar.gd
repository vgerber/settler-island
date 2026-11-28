class_name HudProgressBar
extends Control
## A thin bar in a seat's colour that fills toward a goal, e.g. points toward the win.

var seat := 0:
	set(value):
		seat = value
		queue_redraw()
var fraction := 0.0:
	set(value):
		fraction = clampf(value, 0.0, 1.0)
		queue_redraw()


func _init() -> void:
	custom_minimum_size = Vector2(0.0, 10.0)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var track := Rect2(Vector2.ZERO, size)
	draw_rect(track, Palette.RULE_FAINT)
	if fraction > 0.0:
		draw_rect(Rect2(Vector2.ZERO, Vector2(size.x * fraction, size.y)), Palette.seat_color(seat))
	draw_rect(track, Palette.RULE, false, 1.0)
