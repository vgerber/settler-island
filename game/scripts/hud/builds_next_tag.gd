class_name BuildsNextTag
extends MarginContainer
## The brass pill "builds next" on the card of the seat that builds after the current one. Drawn here from palette
## colours so it needs no theme variation and holds no resource between frames.


func _init() -> void:
	name = &"BuildsNext"
	visible = false
	mouse_filter = Control.MOUSE_FILTER_PASS
	tooltip_text = "Builds right after the current turn"
	add_theme_constant_override("margin_left", 6)
	add_theme_constant_override("margin_right", 6)
	var label := HudUi.label("builds next", &"SmallLabel")
	label.add_theme_color_override("font_color", Palette.BRASS_SHADOW)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(label)


func _draw() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Palette.BRASS_HIGHLIGHT
	style.border_color = Palette.BRASS_DARK
	style.set_border_width_all(1)
	style.set_corner_radius_all(9)
	draw_style_box(style, Rect2(Vector2.ZERO, size))
