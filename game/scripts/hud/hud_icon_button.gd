class_name HudIconButton
extends Button
## A square brass icon button with a drawn icon, for the corner of the 3D table.

enum Icon { GEAR, BOOK, CHART }

const SIZE := UiSpacing.ICON_BUTTON
## Rows of the plate texture below the face (`ThemeTextures.PLATE_DROP`).
const PLATE_DROP := 3.0

var _icon := Icon.GEAR


func _init(icon: Icon, tip: String) -> void:
	_icon = icon
	tooltip_text = tip
	theme_type_variation = &"IconButton"
	custom_minimum_size = Vector2(SIZE, SIZE)
	focus_mode = Control.FOCUS_NONE
	UiSounds.attach(self)


## The middle of the plate's face: the raised plate keeps its drop edge below the face, the pushed one above it, so
## the face is not the middle of the control.
static func face_center(button: Button) -> Vector2:
	var pushed := button.get_draw_mode() in [BaseButton.DRAW_PRESSED, BaseButton.DRAW_HOVER_PRESSED]
	return Vector2(button.size.x / 2.0, (button.size.y - PLATE_DROP) / 2.0 + (PLATE_DROP if pushed else 0.0))


func _draw() -> void:
	var center := face_center(self)
	var radius := minf(size.x, size.y) * 0.3
	if _icon == Icon.GEAR:
		HudGearButton.draw_gear(self, center, radius * 0.9, Palette.INK, Palette.BRASS_LIGHT)
		return
	if _icon == Icon.CHART:
		_draw_chart(center, radius)
		return
	_draw_book(center, radius)


## Three bars of rising height on a baseline, each with a light cap.
func _draw_chart(center: Vector2, radius: float) -> void:
	var base := center.y + radius * 0.95
	var bar_width := radius * 0.55
	for index in 3:
		var left := center.x + (index - 1.5) * radius * 0.8 + radius * 0.12
		var height := radius * (0.8 + index * 0.5)
		draw_rect(Rect2(left, base - height, bar_width, height), Palette.INK)
		draw_rect(Rect2(left, base - height, bar_width, 2.0), Palette.BRASS_LIGHT)
	draw_line(Vector2(center.x - radius * 1.3, base), Vector2(center.x + radius * 1.3, base), Palette.INK, 2.0)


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
			draw_line(center + drop + Vector2(side * radius * 0.25, 0.0), center + drop + Vector2(side * radius * 1.05, 0.0), Palette.BRASS_LIGHT, 2.0)
