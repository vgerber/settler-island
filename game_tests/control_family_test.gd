extends SceneTree
## Runs inside a copy of the game project: every interactive control of the theme is one `UiPlate` family. Each
## button variation, the dropdown, the text field and the spin box stepper have the plate's radius, border and lip
## on the normal state and sink onto the lip when pressed; the switch knob and the slider grabber are drawn as the
## same plate; all share one focus ring, and buttons, dropdowns, fields and spin boxes are 40 high.
## Usage: godot --headless --path <copy of game> -s control_family_test.gd

const ThemeTextures := preload("res://tools/theme_textures.gd")
const BUTTONS := [&"Button", &"HeaderButton", &"PrimaryButton", &"SecondaryButton", &"DangerButton", &"BuildButton", &"DevCardButton", &"OptionButton"]
const RAISED_STATES := ["normal", "hover", "disabled"]
const PRESSED_STATES := ["pressed", "hover_pressed"]
const FOCUS_TYPES := [&"Button", &"PrimaryButton", &"SecondaryButton", &"OptionButton", &"LineEdit", &"CheckButton"]

var _theme: Theme


func _initialize() -> void:
	_theme = load("res://theme/main_theme.tres") as Theme
	var failure := _styleboxes_failure()
	if failure.is_empty():
		failure = _textures_failure()
	if failure.is_empty():
		failure = await _heights_failure()
	if failure.is_empty():
		failure = await _close_button_failure()
	SiTestSupport.finish(self, 0 if failure.is_empty() else 1, "CONTROL_FAMILY_OK" if failure.is_empty() else "CONTROL_FAMILY_FAILED " + failure)


func _styleboxes_failure() -> String:
	for type in BUTTONS:
		for state in RAISED_STATES:
			var failure := _raised_failure(_theme.get_stylebox(state, type), "%s %s" % [type, state])
			if not failure.is_empty():
				return failure
		for state in PRESSED_STATES:
			var failure := _pressed_failure(_theme.get_stylebox(state, type), "%s %s" % [type, state])
			if not failure.is_empty():
				return failure
	for variation in [&"", &"LineEditDanger", &"SpinBoxInnerLineEdit"]:
		# A control resolves the variation's base type, which `Theme.get_stylebox` does not.
		var field := LineEdit.new()
		field.theme_type_variation = variation
		root.add_child(field)
		var styles := [field.get_theme_stylebox("normal"), field.get_theme_stylebox("read_only")]
		field.free()
		for style: StyleBox in styles:
			var failure := _raised_failure(style, "LineEdit %s" % variation)
			if not failure.is_empty():
				return failure
	var failure := _stepper_failure()
	if not failure.is_empty():
		return failure
	return _focus_failure()


func _flat(style: StyleBox, label: String) -> StyleBoxFlat:
	if not style is StyleBoxFlat:
		push_error("%s is %s, not a flat plate" % [label, style])
		return null
	return style as StyleBoxFlat


func _corners_failure(plate: StyleBoxFlat, label: String, top: bool, bottom: bool) -> String:
	var radii := [plate.corner_radius_top_left, plate.corner_radius_top_right, plate.corner_radius_bottom_left, plate.corner_radius_bottom_right]
	var wanted := [UiPlate.RADIUS if top else 0, UiPlate.RADIUS if top else 0, UiPlate.RADIUS if bottom else 0, UiPlate.RADIUS if bottom else 0]
	if radii != wanted:
		return "%s has corner radii %s, want %s" % [label, radii, wanted]
	if plate.border_width_left != UiPlate.BORDER or plate.border_width_right != UiPlate.BORDER:
		return "%s has side borders %d and %d, want %d" % [label, plate.border_width_left, plate.border_width_right, UiPlate.BORDER]
	if plate.shadow_size != 0:
		return "%s casts a shadow; the lip is its only depth" % label
	return ""


## Normal, hover and disabled stand on the lip: the bottom border is the border plus the lip.
func _raised_failure(style: StyleBox, label: String) -> String:
	var plate := _flat(style, label)
	if plate == null:
		return "%s is not a StyleBoxFlat" % label
	var failure := _corners_failure(plate, label, true, true)
	if not failure.is_empty():
		return failure
	if plate.border_width_top != UiPlate.BORDER or plate.border_width_bottom != UiPlate.BORDER + UiPlate.LIP:
		return "%s has top and bottom borders %d and %d, want %d and %d" % [label, plate.border_width_top, plate.border_width_bottom, UiPlate.BORDER, UiPlate.BORDER + UiPlate.LIP]
	if plate.expand_margin_top != 0.0:
		return "%s is drawn %s lower than its rect" % [label, -plate.expand_margin_top]
	return ""


## Pressed sinks onto the lip: the face moves down by the lip, the lip is gone and the text moves with the face.
func _pressed_failure(style: StyleBox, label: String) -> String:
	var plate := _flat(style, label)
	if plate == null:
		return "%s is not a StyleBoxFlat" % label
	var failure := _corners_failure(plate, label, true, true)
	if not failure.is_empty():
		return failure
	if plate.border_width_top != UiPlate.BORDER or plate.border_width_bottom != UiPlate.BORDER:
		return "%s keeps a lip: top and bottom borders %d and %d" % [label, plate.border_width_top, plate.border_width_bottom]
	if plate.expand_margin_top != -UiPlate.LIP:
		return "%s does not sink: its face starts %s below the rect" % [label, -plate.expand_margin_top]
	if plate.content_margin_top != UiPlate.PADDING_TOP + UiPlate.LIP:
		return "%s text does not sink with the face (top margin %s)" % [label, plate.content_margin_top]
	return ""


## The spin box arrows are one stepper plate split in two: the up half has the top corners, the down half the
## bottom corners and the lip, and pressing the down half sinks it onto the lip.
func _stepper_failure() -> String:
	if _theme.get_constant("buttons_vertical_separation", "SpinBox") != 0:
		return "the stepper halves are apart"
	for state in ["", "_hovered", "_disabled", "_pressed"]:
		var up := _flat(_theme.get_stylebox("up_background" + state, "SpinBox"), "up" + state)
		var down := _flat(_theme.get_stylebox("down_background" + state, "SpinBox"), "down" + state)
		if up == null or down == null:
			return "stepper%s is not a StyleBoxFlat" % state
		var failure := _corners_failure(up, "stepper up" + state, true, false)
		if failure.is_empty():
			failure = _corners_failure(down, "stepper down" + state, false, true)
		if not failure.is_empty():
			return failure
		if up.border_width_top != UiPlate.BORDER:
			return "stepper up%s has a top border of %d" % [state, up.border_width_top]
		var lip := UiPlate.BORDER if state == "_pressed" else UiPlate.BORDER + UiPlate.LIP
		if down.border_width_bottom != lip:
			return "stepper down%s has a bottom border of %d, want %d" % [state, down.border_width_bottom, lip]
		if state == "_pressed" and down.expand_margin_top != -UiPlate.LIP:
			return "the pressed down half does not sink"
	return ""


func _focus_failure() -> String:
	var reference := _flat(_theme.get_stylebox("focus", &"Button"), "Button focus")
	for type in FOCUS_TYPES:
		var focus := _flat(_theme.get_stylebox("focus", type), "%s focus" % type)
		if focus == null:
			return "%s has no flat focus ring" % type
		var same := focus.border_color == reference.border_color and focus.border_width_top == reference.border_width_top \
			and focus.corner_radius_top_left == reference.corner_radius_top_left and focus.expand_margin_top == reference.expand_margin_top \
			and focus.bg_color.a == 0.0
		if not same:
			return "%s has another focus ring than Button" % type
	return ""


## The knob of the switch and the grabber of the slider: a plate face with the border all round and the lip below.
func _textures_failure() -> String:
	for icon in ["grabber", "grabber_highlight", "grabber_disabled"]:
		if not _theme.get_icon(icon, "HSlider") is DPITexture:
			return "the slider %s is a pixel texture and turns soft when the window scales it" % icon
	var grabber := _theme.get_icon("grabber", "HSlider").get_image()
	var failure := _drawn_plate_failure(grabber, Rect2i(Vector2i.ZERO, grabber.get_size()), "slider grabber")
	if not failure.is_empty():
		return failure
	for icon in ["checked", "unchecked"]:
		# The window scales the 1600x900 canvas by 0.8 or 1.2; only a vector texture is drawn crisp at those scales.
		if not _theme.get_icon(icon, "CheckButton") is DPITexture:
			return "the %s switch is a pixel texture and turns jagged when the window scales it" % icon
		var track := _theme.get_icon(icon, "CheckButton").get_image()
		var knob_rect := ThemeTextures.switch_knob_rect(icon == "checked")
		failure = _drawn_plate_failure(track, knob_rect, "switch knob " + icon)
		if not failure.is_empty():
			return failure
	return _chevron_failure()


## Every chevron is a vector texture, and the down chevron's ink sits in the middle of the plate face: the control
## centres the icon on its whole height, so the texture's lip rows must put the ink 1.5 px above the middle.
func _chevron_failure() -> String:
	for icon in [["arrow", "OptionButton"], ["up", "SpinBox"], ["down", "SpinBox"]]:
		if not _theme.get_icon(icon[0], icon[1]) is DPITexture:
			return "the %s chevron of %s is a pixel texture" % icon
	var image := _theme.get_icon("arrow", "OptionButton").get_image()
	var weight := 0.0
	var moment := 0.0
	for y in image.get_height():
		for x in image.get_width():
			weight += image.get_pixel(x, y).a
			moment += image.get_pixel(x, y).a * (y + 0.5)
	var face_centre := (image.get_height() - UiPlate.LIP) / 2.0
	if absf(moment / weight - face_centre) > 1.0:
		return "the down chevron ink is centred at %s on a plate face centred at %s" % [moment / weight, face_centre]
	return ""


## Down the middle column: the border on top, the face, then border plus lip in the edge colour at the bottom.
func _drawn_plate_failure(image: Image, plate: Rect2i, label: String) -> String:
	var column := plate.position.x + plate.size.x / 2
	var edge := image.get_pixel(column, plate.position.y)
	var bottom := plate.end.y - 1
	for row in UiPlate.BORDER:
		if not image.get_pixel(column, plate.position.y + row).is_equal_approx(edge):
			return "%s top border is not %d px" % [label, UiPlate.BORDER]
	for row in UiPlate.BORDER + UiPlate.LIP:
		if not image.get_pixel(column, bottom - row).is_equal_approx(edge):
			return "%s lip is not %d px under a %d px border" % [label, UiPlate.LIP, UiPlate.BORDER]
	var face := image.get_pixel(column, plate.position.y + UiPlate.BORDER + 1)
	if face.is_equal_approx(edge) or not image.get_pixel(column, bottom - UiPlate.BORDER - UiPlate.LIP).is_equal_approx(face):
		return "%s has no plain face between its borders" % label
	if image.get_pixel(plate.position.x, plate.position.y).is_equal_approx(edge):
		return "%s has square corners" % label
	return ""


## A button centres its icon between the content margins of its style; the cross must then sit in the middle of the
## plate face, which is the button without the lip.
func _cross_centring_failure(close: Button) -> String:
	var style := close.get_theme_stylebox("normal")
	var content_height := close.size.y - style.get_minimum_size().y
	var image := close.icon.get_image()
	var weight := 0.0
	var moment := 0.0
	for y in image.get_height():
		for x in image.get_width():
			weight += image.get_pixel(x, y).a
			moment += image.get_pixel(x, y).a * (y + 0.5)
	var icon_top := style.content_margin_top + (content_height - image.get_height()) / 2.0
	var ink_centre := icon_top + moment / weight
	var face_centre := (close.size.y - UiPlate.LIP) / 2.0
	if absf(ink_centre - face_centre) > 1.0:
		return "the cross is centred at %s on a plate face centred at %s" % [ink_centre, face_centre]
	return ""


func _heights_failure() -> String:
	var box := VBoxContainer.new()
	var controls: Array[Control] = []
	for variation in [&"", &"PrimaryButton", &"SecondaryButton", &"DangerButton"]:
		var button := Button.new()
		button.text = "Create"
		button.theme_type_variation = variation
		controls.append(button)
	var dropdown := OptionButton.new()
	dropdown.add_item("Classic")
	controls.append(dropdown)
	controls.append(LineEdit.new())
	controls.append(SpinBox.new())
	for control in controls:
		box.add_child(control)
	root.add_child(box)
	await process_frame
	var failure := ""
	for control in controls:
		var height := control.get_combined_minimum_size().y
		if height != UiSpacing.MIN_CONTROL_HEIGHT and failure.is_empty():
			failure = "%s %s is %s high, want %d" % [control.get_class(), control.theme_type_variation, height, UiSpacing.MIN_CONTROL_HEIGHT]
	box.free()
	return failure


## The close button of a frame is a header-button plate with the ink cross, centred in the 48 px band and as far
## from the band's right edge as the title is from its left edge.
func _close_button_failure() -> String:
	var frame := UiFrame.create("New lobby")
	var close := frame.add_close_button("Close", func() -> void: pass)
	root.add_child(frame)
	await process_frame
	await process_frame
	var band := frame.find_children("*", "PanelContainer", true, false)[0] as PanelContainer
	var title := frame.find_children("*", "Label", true, false)[0] as Label
	var band_rect := band.get_global_rect()
	var button_rect := close.get_global_rect()
	var failure := ""
	if close.theme_type_variation != &"HeaderButton":
		failure = "the close button is %s, not a HeaderButton" % close.theme_type_variation
	elif absf(button_rect.get_center().y - band_rect.get_center().y) > 1.0:
		failure = "the close button is centred at %s in a band centred at %s" % [button_rect.get_center().y, band_rect.get_center().y]
	elif not is_equal_approx(band_rect.end.x - button_rect.end.x, title.global_position.x - band_rect.position.x):
		failure = "the close button is %s from the band's right edge, the title %s from its left" % [band_rect.end.x - button_rect.end.x, title.global_position.x - band_rect.position.x]
	elif not close.icon is DPITexture:
		failure = "the close cross is a pixel texture"
	elif close.icon == null or close.icon.get_image().get_pixel(close.icon.get_width() / 2, close.icon.get_height() / 2).a < 0.5:
		failure = "the close button has no ink cross"
	else:
		failure = _cross_centring_failure(close)
	frame.free()
	return failure
