class_name AvatarDisc
extends Control
## A round player marker for a choice tile: a coloured disc with a dark rim, the seat's shape or an icon in it and
## an optional answer badge at the lower right.

enum Badge { NONE, WAITING, ACCEPTED, DECLINED }

const DIAMETER := 40.0
const RIM := 2.5
const BADGE_RADIUS := 9.5
const BADGE_INSET := Vector2(5.5, 3.5)

var disc_color := Palette.PLUM
var seat := -1
var icon: Texture2D = null
var badge := Badge.NONE:
	set(value):
		badge = value
		queue_redraw()


func _init() -> void:
	custom_minimum_size = Vector2.ONE * DIAMETER
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var center := size / 2.0
	draw_circle(center, DIAMETER / 2.0, Palette.INK, true, -1.0, true)
	draw_circle(center, DIAMETER / 2.0 - RIM, disc_color, true, -1.0, true)
	_draw_mark(center)
	if badge != Badge.NONE:
		_draw_badge(size - BADGE_INSET)


func _draw_mark(center: Vector2) -> void:
	if icon != null:
		draw_texture(icon, center - icon.get_size() / 2.0)
		return
	if seat < 0:
		return
	var points := HudSeatChip.outline_points(seat, center, 8.0)
	draw_colored_polygon(points, Color.WHITE)


func _draw_badge(center: Vector2) -> void:
	var fills := {Badge.WAITING: Palette.BRASS_LIGHT, Badge.ACCEPTED: Palette.BADGE_YES, Badge.DECLINED: Palette.BADGE_NO}
	draw_circle(center, BADGE_RADIUS, Palette.INK, true, -1.0, true)
	draw_circle(center, BADGE_RADIUS - 1.5, fills[badge], true, -1.0, true)
	match badge:
		Badge.WAITING:
			for step in [-4.0, 0.0, 4.0]:
				draw_circle(center + Vector2(step, 0.0), 1.6, Palette.INK, true, -1.0, true)
		Badge.ACCEPTED:
			draw_polyline(PackedVector2Array([center + Vector2(-4.0, 0.0), center + Vector2(-1.0, 3.5), center + Vector2(4.5, -3.5)]), Color.WHITE, 2.4, true)
		Badge.DECLINED:
			draw_line(center + Vector2(-3.5, -3.5), center + Vector2(3.5, 3.5), Color.WHITE, 2.4, true)
			draw_line(center + Vector2(3.5, -3.5), center + Vector2(-3.5, 3.5), Color.WHITE, 2.4, true)
