class_name HudGearButton
extends Button
## A button with a drawn gear, so it needs no icon font.

const TEETH := 8


func _init() -> void:
	custom_minimum_size = Vector2(40.0, 40.0)
	tooltip_text = "Settings"
	theme_type_variation = &"IconButton"
	UiSounds.attach(self)


func _draw() -> void:
	draw_gear(self, HudIconButton.face_center(self), minf(size.x, size.y) * 0.3, Palette.INK, Palette.BRASS_LIGHT)


## A gear of `radius` (its teeth reach 30 % further) with a hole in `hole_color`.
static func draw_gear(canvas: CanvasItem, center: Vector2, radius: float, color: Color, hole_color: Color) -> void:
	var points := PackedVector2Array()
	for step in TEETH * 2:
		var reach := radius * (1.3 if step % 2 == 0 else 1.0)
		points.append(center + Vector2.from_angle(TAU * (step - 0.5) / (TEETH * 2.0)) * reach)
	canvas.draw_colored_polygon(points, color)
	canvas.draw_circle(center, radius * 0.45, hole_color)
