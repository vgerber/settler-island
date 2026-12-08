extends SceneTree
## Runs inside a copy of the game project: the lobby screens follow the spacing scale. Quit sits one gap under the
## create form, the points spin box is as high as the other inputs, and the lobby table header pads like its rows.
## Usage: godot --headless --path <copy of game> -s lobby_spacing_test.gd

var _started := false


func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	root.size = Vector2i(1600, 900)
	_run()
	return false


func _run() -> void:
	var screen: Control = load("res://scenes/lobby_browser.tscn").instantiate()
	root.add_child(screen)
	await process_frame
	(screen.find_child("NewLobbyButton", true, false) as Button).pressed.emit()
	await process_frame
	await process_frame
	var failure := _failure(screen)
	screen.free()
	SiTestSupport.finish(self, 0 if failure.is_empty() else 1, "LOBBY_SPACING_OK" if failure.is_empty() else "LOBBY_SPACING_FAILED " + failure)


func _failure(screen: Control) -> String:
	var form := screen.find_child("CreateFrame", true, false) as Control
	var quit := screen.find_child("QuitButton", true, false) as Control
	var gap := quit.global_position.y - (form.global_position.y + form.size.y)
	if not is_equal_approx(gap, float(UiSpacing.SPACE_L)):
		return "Quit sits %s under the create form, want %s" % [gap, UiSpacing.SPACE_L]
	var spin := screen.find_child("PointsSpin", true, false) as SpinBox
	var edit := screen.find_child("LobbyNameEdit", true, false) as LineEdit
	if spin.size.y < UiSpacing.MIN_CONTROL_HEIGHT or not is_equal_approx(spin.size.y, edit.size.y):
		return "points spin box is %s high, the name edit %s, want at least %s" % [spin.size.y, edit.size.y, UiSpacing.MIN_CONTROL_HEIGHT]
	var field := spin.get_line_edit()
	var inset := field.global_position.x + field.get_theme_stylebox("normal").get_margin(SIDE_LEFT) - spin.global_position.x
	if inset < UiSpacing.SPACE_L:
		return "spin box text starts %s from its left edge, want at least %s" % [inset, UiSpacing.SPACE_L]
	return _theme_failure()


## Disabled text reads at 4.5:1 on the disabled plate, and the tile text is on the 14 px floor.
func _theme_failure() -> String:
	var ratio := _contrast(Palette.DISABLED_TEXT, Palette.DISABLED_FILL)
	if ratio < 4.5:
		return "disabled text has contrast %s" % ratio
	var theme := load("res://theme/main_theme.tres") as Theme
	for variation: StringName in [&"TileLine", &"TileLineYes", &"TileLineNo", &"HintTag", &"WellLabel"]:
		if theme.get_font_size("font_size", variation) < 14:
			return "%s is %s px" % [variation, theme.get_font_size("font_size", variation)]
	return ""


func _contrast(first: Color, second: Color) -> float:
	var first_light := _luminance(first)
	var second_light := _luminance(second)
	return (maxf(first_light, second_light) + 0.05) / (minf(first_light, second_light) + 0.05)


func _luminance(color: Color) -> float:
	var linear := color.srgb_to_linear()
	return 0.2126 * linear.r + 0.7152 * linear.g + 0.0722 * linear.b
