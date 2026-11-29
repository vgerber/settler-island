class_name HudSettingsPopup
extends HudCardPopup
## The small settings panel behind the gear button: animation speed, tile style, graphics quality, skipping while unfocused, sound on or off
## and three volumes. Writes through the `Settings` autoload, which saves and applies them.

const VOLUMES := {"sfx_volume": "Effects", "ambience_volume": "Ambience", "music_volume": "Music"}


func _init() -> void:
	super("Settings")
	body.custom_minimum_size = Vector2(420.0, 0.0)
	body.add_theme_constant_override("separation", 10)
	var game := HudUi.well("Game")
	game.content.add_child(_speed_row())
	game.content.add_child(_tile_style_row())
	if not OS.has_feature("web"):
		game.content.add_child(_graphics_row())
	game.content.add_child(_toggle_row("Skip animations when unfocused", "skip_when_unfocused"))
	game.content.add_child(_toggle_row("Auto-decline trade offers", "auto_decline_trades"))
	body.add_child(game)
	var sound := HudUi.well("Sound")
	sound.content.add_child(_toggle_row("Sound", "sound_enabled"))
	for key: String in VOLUMES:
		sound.content.add_child(_volume_row(key, VOLUMES[key]))
	body.add_child(sound)


func _speed_row() -> HBoxContainer:
	var row := HudUi.hbox(12)
	var title := HudUi.label("Animation speed")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(title)
	var choice := OptionButton.new()
	for name: String in Settings.SPEED_NAMES:
		choice.add_item(name)
	choice.select(Settings.animation_speed)
	choice.custom_minimum_size = Vector2(130.0, 40.0)
	UiSounds.attach(choice)
	choice.item_selected.connect(func(index: int) -> void: Settings.update("animation_speed", index))
	row.add_child(choice)
	return row


func _tile_style_row() -> HBoxContainer:
	var row := HudUi.hbox(12)
	var title := HudUi.label("Tiles")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(title)
	var choice := OptionButton.new()
	for name: String in Settings.TILE_STYLE_NAMES:
		choice.add_item(name)
	choice.select(Settings.TILE_STYLE_NAMES.find(Settings.tile_style))
	choice.custom_minimum_size = Vector2(130.0, 40.0)
	UiSounds.attach(choice)
	choice.item_selected.connect(func(index: int) -> void: Settings.update("tile_style", Settings.TILE_STYLE_NAMES[index]))
	row.add_child(choice)
	return row


func _graphics_row() -> HBoxContainer:
	var row := HudUi.hbox(12)
	var title := HudUi.label("Graphics (applies after restart)")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(title)
	var choice := OptionButton.new()
	for name: String in Settings.GRAPHICS_NAMES:
		choice.add_item(name)
	choice.select(Settings.GRAPHICS_NAMES.find(Settings.graphics_quality))
	choice.custom_minimum_size = Vector2(130.0, 40.0)
	UiSounds.attach(choice)
	choice.item_selected.connect(func(index: int) -> void: Settings.update("graphics_quality", Settings.GRAPHICS_NAMES[index]))
	row.add_child(choice)
	return row


## A label and a switch.
func _toggle_row(text: String, key: String) -> HBoxContainer:
	var row := HudUi.hbox(12)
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
	var row := HudUi.hbox(12)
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
