class_name MenuColumn
extends MarginContainer
## The left column of the connect, lobby browser and lobby room screens: the frames stack in `column`, vertically
## centred, so the animated island of `WelcomeBackdrop` stays free to the right.

const WIDTH := 520.0
const MARGIN := UiSpacing.MENU_MARGIN
const GAP := UiSpacing.SPACE_L

const UPGRADE_LABEL := "Save as account"
const CANCEL_LABEL := "Cancel"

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


## "Save as account" for an online guest of a server with Keycloak, "Sign out" for a signed-in account or an online
## guest and "Quit" side by side below the frames, so the column grows by one row only; a web page has nothing to quit.
func add_quit_button() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", GAP)
	if Net.can_upgrade():
		var upgrade := HudUi.button(UPGRADE_LABEL, _on_upgrade, &"SecondaryButton")
		upgrade.tooltip_text = "Keep your games: create an account"
		_add_to_row(row, upgrade, "UpgradeButton")
	if Net.is_signed_in_with_account() or Net.is_online():
		_add_to_row(row, HudUi.button("Sign out", Net.sign_out, &"SecondaryButton"), "SignOutButton")
	if not OS.has_feature("web"):
		_add_to_row(row, HudUi.button("Quit", func() -> void: get_tree().quit(), &"SecondaryButton"), "QuitButton")
	if row.get_child_count() == 0:
		row.free()
		return
	column.add_child(row)


func _add_to_row(row: HBoxContainer, button: Button, button_name: String) -> void:
	button.name = button_name
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(button)


## While the system browser is open the same button cancels the wait.
func _on_upgrade() -> void:
	var button := column.find_child("UpgradeButton", true, false) as Button
	if button.text == CANCEL_LABEL:
		Net.keycloak.cancel_sign_in()
		return
	button.text = CANCEL_LABEL
	Net.upgrade_stopped.connect(_on_upgrade_stopped.bind(button), CONNECT_ONE_SHOT)
	Net.upgrade_guest()


func _on_upgrade_stopped(_reason: String, button: Button) -> void:
	button.text = UPGRADE_LABEL
