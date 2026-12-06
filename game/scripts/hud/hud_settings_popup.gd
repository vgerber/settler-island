class_name HudSettingsPopup
extends HudCardPopup
## The small settings panel behind the gear button: animation speed, tile style, graphics quality, skipping while unfocused, sound on or off
## a master volume and three volumes below it. Writes through the `Settings` autoload, which saves and applies them.

## `quit_afterwards` is true for "Quit game", which leaves the game and then closes the program.
signal leave_requested(quit_afterwards: bool)

const VOLUMES := {"master_volume": "Volume", "sfx_volume": "Effects", "ambience_volume": "Ambience", "music_volume": "Music"}


var _leave_box := HudUi.vbox(UiSpacing.GAP)


func _init() -> void:
	super("Settings")
	body.custom_minimum_size = Vector2(UiSpacing.POPUP_WIDTH, 0.0)
	body.add_theme_constant_override("separation", UiSpacing.GAP)
	var game := HudUi.well("Game")
	game.content.add_child(_speed_row())
	game.content.add_child(_tile_style_row())
	if not OS.has_feature("web"):
		game.content.add_child(_graphics_row())
	game.content.add_child(_toggle_row("Skip animations when unfocused", "skip_when_unfocused"))
	body.add_child(game)
	var sound := HudUi.well("Sound")
	sound.content.add_child(_toggle_row("Sound", "sound_enabled"))
	for key: String in VOLUMES:
		sound.content.add_child(_volume_row(key, VOLUMES[key]))
	body.add_child(sound)
	body.add_child(_leave_box)
	# Closing the popup drops a half-answered confirmation.
	visibility_changed.connect(_show_leave_buttons)
	_show_leave_buttons()


func _speed_row() -> HBoxContainer:
	var row := HudUi.hbox(UiSpacing.SPACE_M)
	var title := HudUi.label("Animation speed")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(title)
	var choice := OptionButton.new()
	for name: String in Settings.SPEED_NAMES:
		choice.add_item(name)
	choice.select(Settings.animation_speed)
	choice.custom_minimum_size = Vector2(130.0, UiSpacing.MIN_CONTROL_HEIGHT)
	UiSounds.attach(choice)
	choice.item_selected.connect(func(index: int) -> void: Settings.update("animation_speed", index))
	row.add_child(choice)
	return row


func _tile_style_row() -> HBoxContainer:
	var row := HudUi.hbox(UiSpacing.SPACE_M)
	var title := HudUi.label("Tiles")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(title)
	var choice := OptionButton.new()
	for name: String in Settings.TILE_STYLE_NAMES:
		choice.add_item(name)
	choice.select(Settings.TILE_STYLE_NAMES.find(Settings.tile_style))
	choice.custom_minimum_size = Vector2(130.0, UiSpacing.MIN_CONTROL_HEIGHT)
	UiSounds.attach(choice)
	choice.item_selected.connect(func(index: int) -> void: Settings.update("tile_style", Settings.TILE_STYLE_NAMES[index]))
	row.add_child(choice)
	return row


func _graphics_row() -> HBoxContainer:
	var row := HudUi.hbox(UiSpacing.SPACE_M)
	var title := HudUi.label("Graphics (applies after restart)")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(title)
	var choice := OptionButton.new()
	for name: String in Settings.GRAPHICS_NAMES:
		choice.add_item(name)
	choice.select(Settings.GRAPHICS_NAMES.find(Settings.graphics_quality))
	choice.custom_minimum_size = Vector2(130.0, UiSpacing.MIN_CONTROL_HEIGHT)
	UiSounds.attach(choice)
	choice.item_selected.connect(func(index: int) -> void: Settings.update("graphics_quality", Settings.GRAPHICS_NAMES[index]))
	row.add_child(choice)
	return row


## A label and a switch.
func _toggle_row(text: String, key: String) -> HBoxContainer:
	var row := HudUi.hbox(UiSpacing.SPACE_M)
	var title := HudUi.label(text)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(title)
	var toggle := CheckButton.new()
	toggle.set_pressed_no_signal(Settings.get(key))
	toggle.focus_mode = Control.FOCUS_NONE
	UiSounds.attach(toggle)
	toggle.toggled.connect(func(pressed: bool) -> void: Settings.update(key, pressed))
	row.add_child(toggle)
	return row


func _volume_row(key: String, text: String) -> HBoxContainer:
	var row := HudUi.hbox(UiSpacing.SPACE_M)
	var title := HudUi.label(text)
	title.custom_minimum_size = Vector2(100.0, 0.0)
	row.add_child(title)
	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.05
	slider.value = Settings.get(key)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.custom_minimum_size = Vector2(120.0, 32.0)
	row.add_child(slider)
	var percent := HudUi.label(_percent(slider.value), &"CountLabel")
	percent.custom_minimum_size = Vector2(56.0, 0.0)
	percent.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(percent)
	slider.value_changed.connect(func(value: float) -> void:
		UiSounds.play(&"sfx_ui_hover")
		percent.text = _percent(value)
		Settings.update(key, value))
	return row


static func _percent(value: float) -> String:
	return "%d%%" % roundi(value * 100.0)


func _show_leave_buttons() -> void:
	_clear_leave_box()
	_leave_box.add_child(HudUi.button("Leave game", _ask_to_leave.bind(false), &"DangerButton"))
	if not OS.has_feature("web"):
		_leave_box.add_child(HudUi.button("Quit game", _ask_to_leave.bind(true), &"SecondaryButton"))


## Asks inside the popup, with what the lobby does to the seat of a player who leaves.
func _ask_to_leave(quit_afterwards: bool) -> void:
	_clear_leave_box()
	var own_id := Net.user.id if Net.user != null else ""
	var label := HudUi.label(leave_question(Net.lobby, own_id))
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_leave_box.add_child(label)
	var row := HudUi.hbox(UiSpacing.SPACE_M)
	var confirm := HudUi.button("Quit game" if quit_afterwards else "Leave game", leave_requested.emit.bind(quit_afterwards), &"DangerButton")
	var stay := HudUi.button("Stay", _show_leave_buttons, &"SecondaryButton")
	for button in [confirm, stay]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(button)
	_leave_box.add_child(row)
	confirm.name = "ConfirmLeaveButton"
	stay.name = "StayButton"


## The confirmation for leaving `lobby`: the server ends the game when the last human leaves on purpose.
static func leave_question(lobby: SiLobbyDetails, own_id: String) -> String:
	if lobby != null and not _other_human_seated(lobby, own_id):
		return "Leave this game? Only bots are left, so leaving ends the game for everyone."
	var waits := lobby != null and lobby.info != null and lobby.info.away_policy == SiAwayPolicy.WAIT_FOR_PLAYER
	return "Leave this game? The game waits for you to come back." if waits else "Leave this game? A bot plays for you."


## Another player holds a seat, at the table or away; the lobby state cannot tell an away player who left for good.
static func _other_human_seated(lobby: SiLobbyDetails, own_id: String) -> bool:
	for seat in lobby.seats:
		var user: SiUser = null
		if seat is SiSeatOccupantHuman:
			user = (seat as SiSeatOccupantHuman).user
		elif seat is SiSeatOccupantAway:
			user = (seat as SiSeatOccupantAway).user
		elif seat is SiSeatOccupantBot:
			user = (seat as SiSeatOccupantBot).reserved_for
		if user != null and user.id != own_id:
			return true
	return false


func _clear_leave_box() -> void:
	for child in _leave_box.get_children():
		_leave_box.remove_child(child)
		child.queue_free()
