class_name HudIconButton
extends Button
## A square button of the status-card style with a drawn icon, for the corner of the 3D table.

enum Icon { GEAR, BOOK }

const SIZE := 48.0

var _icon := Icon.GEAR


func _init(icon: Icon, tip: String) -> void:
	_icon = icon
	tooltip_text = tip
	theme_type_variation = &"CardButton"
	custom_minimum_size = Vector2(SIZE, SIZE)
	focus_mode = Control.FOCUS_NONE
	UiSounds.attach(self)


func _draw() -> void:
	var center := size / 2.0
	var radius := minf(size.x, size.y) * 0.3
	if _icon == Icon.GEAR:
		HudGearButton.draw_gear(self, center, radius * 0.9, Palette.INK, Palette.PARCHMENT)
		return
	_draw_book(center, radius)


## Two pages that rise toward the spine, each with two text lines.
func _draw_book(center: Vector2, radius: float) -> void:
	for side in [-1.0, 1.0]:
		var outer := center + Vector2(side * radius * 1.35, 0.0)
		var page := PackedVector2Array([
			center + Vector2(0.0, radius * 0.9), outer + Vector2(0.0, radius * 0.6),
			outer + Vector2(0.0, -radius * 0.9), center + Vector2(0.0, -radius * 0.6)])
		draw_colored_polygon(page, Palette.INK)
		for line in 2:
			var drop := Vector2(0.0, (line - 0.5) * radius * 0.6)
			draw_line(center + drop + Vector2(side * radius * 0.25, 0.0), center + drop + Vector2(side * radius * 1.05, 0.0), Palette.PARCHMENT, 2.0)
