class_name MenuColumn
extends MarginContainer
## The left column of the connect, lobby browser and lobby room screens: the frames stack in `column`, vertically
## centred, so the animated island of `WelcomeBackdrop` stays free to the right.

const WIDTH := 520.0
const MARGIN := 40
const GAP := 16

var column := VBoxContainer.new()


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "top", "right", "bottom"]:
		add_theme_constant_override("margin_" + side, MARGIN)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.custom_minimum_size.x = WIDTH
	column.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	column.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	column.add_theme_constant_override("separation", GAP)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(column)


## Where the free area to the right of the column starts, in pixels from the left edge.
static func free_left() -> float:
	return MARGIN * 2.0 + WIDTH


## A "Quit" button below the frames; a web page has nothing to quit, but a signed-in account gets "Sign out".
func add_quit_button() -> void:
	if OS.has_feature("web"):
		_add_sign_out_button()
		return
	var quit := HudUi.button("Quit", func() -> void: get_tree().quit(), &"SecondaryButton")
	quit.name = "QuitButton"
	column.add_child(quit)


func _add_sign_out_button() -> void:
	if not Net.is_signed_in_with_account():
		return
	var sign_out := HudUi.button("Sign out", Net.sign_out, &"SecondaryButton")
	sign_out.name = "SignOutButton"
	column.add_child(sign_out)
