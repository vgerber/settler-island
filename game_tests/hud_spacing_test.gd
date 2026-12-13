extends SceneTree
## Runs inside a copy of the game project: the shared HUD spacing foundation. Cards pad 8/6/8/8, a title band is 48 high
## with a one-line note, inputs and dropdowns are 40 high, and the toast and card text variations exist in the theme.
## Usage: godot --headless --path <copy of game> -s hud_spacing_test.gd


func _initialize() -> void:
	var failure := await _failure()
	SiTestSupport.finish(self, 0 if failure.is_empty() else 1, "HUD_SPACING_OK" if failure.is_empty() else "HUD_SPACING_FAILED " + failure)


func _failure() -> String:
	if UiCard.CARD_PADDING != Vector4(8.0, 6.0, 8.0, 8.0):
		return "card padding is %s" % UiCard.CARD_PADDING
	if UiSpacing.SCALE != [4, 8, 12, 16, 24, 40]:
		return "spacing scale is %s" % [UiSpacing.SCALE]
	var theme := load("res://theme/main_theme.tres") as Theme
	for variation in [&"ToastText", &"CardName", &"CardNameCompact", &"CardPoints"]:
		if not theme.is_type_variation(variation, &"Label"):
			return "theme lacks the label variation %s" % variation
	var failure := _button_size_failure()
	if failure.is_empty():
		failure = await _baseline_failure()
	if not failure.is_empty():
		return failure
	var controls := VBoxContainer.new()
	var edit := LineEdit.new()
	var dropdown := OptionButton.new()
	dropdown.add_item("Choice")
	controls.add_child(edit)
	controls.add_child(dropdown)
	var frame := UiFrame.create("Short")
	frame.note("A long note that would wrap onto a second line in a narrow band when it is laid out at this width")
	frame.custom_minimum_size.x = 300.0
	var card := UiCard.new()
	var label := Label.new()
	label.text = "x"
	card.add_content(label)
	for node in [controls, frame, card]:
		root.add_child(node)
	await process_frame
	await process_frame
	failure = _measure(edit, dropdown, frame, card, label)
	for node in [controls, frame, card]:
		node.free()
	return failure


func _measure(edit: LineEdit, dropdown: OptionButton, frame: UiFrame, card: UiCard, label: Label) -> String:
	if edit.get_combined_minimum_size().y < UiSpacing.MIN_CONTROL_HEIGHT:
		return "line edit is %s high" % edit.get_combined_minimum_size().y
	if dropdown.get_combined_minimum_size().y < UiSpacing.MIN_CONTROL_HEIGHT:
		return "dropdown is %s high" % dropdown.get_combined_minimum_size().y
	var band := frame.find_children("*", "PanelContainer", true, false)[0] as PanelContainer
	if not is_equal_approx(band.size.y, UiSpacing.BAND_MIN_HEIGHT):
		return "title band is %s high, a long note must not grow it" % band.size.y
	# Frame border 3 plus the card padding.
	var inset := label.global_position.x - card.global_position.x
	if not is_equal_approx(inset, 3.0 + UiCard.CARD_PADDING.x):
		return "card content starts %s from the left edge" % inset
	return ""


## Every hand-sized button of the HUD takes one of the named sizes.
func _button_size_failure() -> String:
	var allowed := [UiSpacing.BUTTON_SIZE, UiSpacing.BUTTON_WIDE_SIZE, UiSpacing.BUTTON_ROLL_SIZE]
	var groups := [TideButtons.new(), TableShipButtons.new()]
	var sizes := {"roll": TableTurnButton.ROLL_SIZE, "end": TableTurnButton.END_SIZE, "build end": TableTurnButton.BUILD_END_SIZE}
	for group: Node in groups:
		for button in group.find_children("*", "Button", true, false):
			sizes[button.name] = (button as Button).custom_minimum_size
		group.free()
	for label: String in sizes:
		if not sizes[label] in allowed:
			return "button %s is %s, not one of the named sizes" % [label, sizes[label]]
	if HudIconButton.SIZE != UiSpacing.ICON_BUTTON or UiFrame.HEADER_BUTTON != Vector2(UiSpacing.ICON_BUTTON_SMALL, UiSpacing.ICON_BUTTON_SMALL):
		return "an icon button is not a named size"
	return ""


## The status text and the clock of a status card, in the calm and the urgent state, sit on one baseline (under half a pixel).
func _baseline_failure() -> String:
	var card := PlayerStatusCard.new(0)
	root.add_child(card)
	var status := card.find_child("Status", true, false) as Label
	var clock := card.find_child("Clock", true, false) as Label
	status.text = "rolling"
	var seat_clock := SiSeatClock.new()
	seat_clock.seat = 0
	seat_clock.remaining_ms = 60000
	seat_clock.kind = SiClockKind.TURN
	var clocks := TurnClocks.new()
	clocks.take([seat_clock] as Array[SiSeatClock], 0)
	card.bind_clocks(clocks)
	var failure := ""
	for remaining in [60000, 1000]:
		seat_clock.remaining_ms = remaining
		clocks.take([seat_clock] as Array[SiSeatClock], 0)
		card.bind_clocks(clocks)
		await process_frame
		await process_frame
		var drift := absf(_baseline(status) - _baseline(clock))
		if drift > 0.5:
			failure = "status and clock baselines differ by %.1f px with %d ms left" % [drift, remaining]
			break
	card.free()
	return failure


func _baseline(label: Label) -> float:
	var font := label.get_theme_font("font")
	var font_size := label.get_theme_font_size("font_size")
	return label.global_position.y + (label.size.y - font.get_height(font_size)) / 2.0 + font.get_ascent(font_size)
