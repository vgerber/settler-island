extends SceneTree
## Renders every workshop style variation and state of the theme (frame with title band and note, wells, buttons with
## hover and disabled, icon buttons, switches, slider, inputs, badges, choice tiles in all states) on one 1600x900 PNG.
## Needs a window. Quits by itself.
## Usage: godot --path client/godot --resolution 1600x900 --position 200,200 -s tools/ui_style_gallery.gd -- <output.png>

const SETTLE_FRAMES := 8
const BUTTON_STATES := ["normal", "hover", "pressed", "disabled"]
const COLUMN_WIDTH := 760.0

var _output := ""
var _frames := 0


func _init() -> void:
	var arguments := OS.get_cmdline_user_args()
	if arguments.is_empty():
		push_error("usage: -s tools/ui_style_gallery.gd -- <output.png>")
		quit(1)
		return
	_output = arguments[0]
	var background := ColorRect.new()
	background.color = Palette.TABLE
	background.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(background)
	root.add_child(_column(24.0, _controls_frame()))
	var right := _column(808.0, _tiles_frame())
	root.add_child(right)
	right.add_child(_small_frame())


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames < SETTLE_FRAMES:
		return false
	var error := root.get_texture().get_image().save_png(_output)
	print("wrote %s (%d)" % [_output, error])
	quit(error)
	return true


func _column(left: float, first: Control) -> VBoxContainer:
	var column := HudUi.vbox(28)
	column.position = Vector2(left, 20.0)
	column.custom_minimum_size.x = COLUMN_WIDTH
	column.add_child(first)
	return column


func _controls_frame() -> UiFrame:
	var frame := UiFrame.create("Style gallery")
	frame.note("The [b]workshop[/b] look: frame, wells, buttons")
	frame.add_header_button(_glyph(false), "Collapse", _noop)
	frame.add_header_button(_glyph(true), "Close", _noop)
	var buttons := HudUi.well("Buttons", "primary, secondary, danger, icon")
	for variation: StringName in [&"PrimaryButton", &"SecondaryButton", &"DangerButton"]:
		buttons.content.add_child(_button_row(variation))
	buttons.content.add_child(_icon_row())
	frame.body.add_child(buttons)
	var inputs := HudUi.well("Controls", "switch, slider, input, badges")
	inputs.content.add_child(_switch_row())
	inputs.content.add_child(_input_row())
	inputs.content.add_child(_badge_row())
	frame.body.add_child(inputs)
	return frame


func _button_row(variation: StringName) -> HBoxContainer:
	var row := HudUi.hbox(10)
	for state: String in BUTTON_STATES:
		var button := HudUi.button(state.capitalize(), _noop, variation)
		_apply_state(button, state)
		row.add_child(button)
	return row


func _icon_row() -> HBoxContainer:
	var row := HudUi.hbox(10)
	for state: String in BUTTON_STATES:
		var button := HudUi.button("", _noop, &"IconButton")
		button.icon = _glyph(false)
		button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		button.custom_minimum_size = UiFrame.HEADER_BUTTON
		_apply_state(button, state)
		row.add_child(button)
	return row


## A -s script has no mouse, so hover and pressed are shown by the theme's own style for that state.
func _apply_state(button: Button, state: String) -> void:
	if state == "disabled":
		button.disabled = true
		return
	if state == "normal":
		return
	var plate := ThemeDB.get_project_theme().get_stylebox(state, button.theme_type_variation)
	button.add_theme_stylebox_override("normal", plate)


func _switch_row() -> HBoxContainer:
	var row := HudUi.hbox(24)
	for on in [true, false]:
		var toggle := CheckButton.new()
		toggle.text = "Auto-decline on" if on else "Auto-decline off"
		toggle.set_pressed_no_signal(on)
		row.add_child(toggle)
	var disabled := CheckButton.new()
	disabled.text = "Disabled"
	disabled.disabled = true
	row.add_child(disabled)
	return row


func _input_row() -> HBoxContainer:
	var row := HudUi.hbox(16)
	var slider := HSlider.new()
	slider.custom_minimum_size = Vector2(220.0, 28.0)
	slider.value = 60.0
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(slider)
	var input := LineEdit.new()
	input.placeholder_text = "Player name"
	input.custom_minimum_size.x = 200.0
	row.add_child(input)
	var focused := LineEdit.new()
	focused.text = "Focused input"
	focused.custom_minimum_size.x = 200.0
	row.add_child(focused)
	focused.call_deferred("grab_focus")
	return row


func _badge_row() -> HBoxContainer:
	var row := HudUi.hbox(10)
	for badge: Array in [["4:1", &"RateBadge"], ["3:1", &"PortBadge"], ["2:1", &"PortBadge"], ["4:1", &"RateBadge"]]:
		row.add_child(HudUi.label(badge[0], badge[1]))
	return row


func _tiles_frame() -> UiFrame:
	var frame := UiFrame.create("Choice tiles")
	frame.note("States of a [b]partner[/b] tile")
	var states := HudUi.well("Trade with", "normal, ready, waiting, declined, unavailable")
	var row := HudUi.hbox(14)
	row.add_theme_constant_override("separation", 14)
	var specs := [
		["Bot 1", "not asked", Palette.seat_color(0), ChoiceTile.State.NORMAL, 0],
		["Bot 2", "accepts", Palette.seat_color(1), ChoiceTile.State.READY, 1],
		["Bot 3", "thinking...", Palette.seat_color(2), ChoiceTile.State.WAITING, 2],
		["Bot 4", "declines", Palette.seat_color(3), ChoiceTile.State.DECLINED, 3],
	]
	for spec: Array in specs:
		var tile := HudUi.choice_tile(spec[0], spec[1], spec[2], spec[3], _noop, "Click to trade")
		tile.avatar.seat = spec[4]
		row.add_child(tile)
	var wrap := MarginContainer.new()
	wrap.add_theme_constant_override("margin_top", 34)
	wrap.add_child(row)
	states.content.add_child(wrap)
	var second := HudUi.hbox(14)
	second.add_child(HudUi.choice_tile("Bank", "needs 2 more clay", Palette.PORT_TEAL, ChoiceTile.State.UNAVAILABLE, _noop))
	second.add_child(HudUi.choice_tile("Bank", "accepts 4:1", Palette.PORT_TEAL, ChoiceTile.State.NORMAL, _noop))
	states.content.add_child(second)
	frame.body.add_child(states)
	var wells := HudUi.well("You give", "2 clay")
	wells.content.add_child(HudUi.label("A second well in the same frame", &"MutedLabel"))
	frame.body.add_child(wells)
	return frame


func _small_frame() -> PanelContainer:
	var card := HudUi.panel(&"FramePanel")
	var margin := MarginContainer.new()
	for side in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 12)
	card.add_child(margin)
	var rows := HudUi.vbox(4)
	margin.add_child(rows)
	rows.add_child(HudUi.label("Small frame, no band", &"SubheadingLabel"))
	rows.add_child(HudUi.label("Status cards, toasts and the turn card", &"SmallLabel"))
	return card


## A cross (close) or a chevron (collapse), 16x16, dark.
func _glyph(cross: bool) -> ImageTexture:
	var image := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	for step in 16:
		for spread in 2:
			var points: Array[Vector2i] = [Vector2i(step, step + spread - 1), Vector2i(15 - step, step + spread - 1)]
			if not cross:
				points = [Vector2i(step, 4 + (step if step < 8 else 15 - step) + spread - 1)]
			for point in points:
				if Rect2i(0, 0, 16, 16).has_point(point):
					image.set_pixelv(point, Palette.INK)
	return ImageTexture.create_from_image(image)


func _noop() -> void:
	pass
