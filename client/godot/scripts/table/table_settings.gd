class_name TableSettings
extends Node3D
## The settings board held up over the table: three clay sliders (effects, ambience, music), two toggles (sound,
## skipping animations while unfocused) and three wood buttons that step through the animation speed, the table view
## and the graphics quality. It writes through the `Settings` autoload, handed in untyped by the game screen (scripts
## outside the game cannot name an autoload). Every control is picked like the rest of the table.

signal close_requested

const SCALE := 2.4
const VOLUMES := [["sfx_volume", "Effects"], ["ambience_volume", "Ambience"], ["music_volume", "Music"]]
const TOGGLES := [["sound_enabled", "Sound"], ["skip_when_unfocused", "Skip when away"]]
const STOPS := 5
const ROW_TEXT_HEIGHT := 0.085
const TITLE_TEXT_HEIGHT := 0.15
const STOP_PICK_RADIUS := 0.1
const CYCLE_X := 1.55
const CYCLE_SCALE := 1.4
const CYCLE_Z: Array[float] = [-0.3, 0.12, 0.54]

var controls: Array[TableControl] = []

var _registry: TableControls
var _settings: Node = null
var _knobs: Array[MeshInstance3D] = []
var _levers: Array[MeshInstance3D] = []
var _cycles: Array[TableButton] = []
var _close := TableButton.new(BankArt.ButtonKind.TEAL, 1.2)


func _init(registry: TableControls) -> void:
	_registry = registry
	name = "SettingsBoard"
	visible = false
	scale = Vector3.ONE * SCALE
	var board := MeshInstance3D.new()
	board.mesh = BankArt.settings_board()
	board.material_override = ClayMaterials.terrain()
	add_child(board)
	_add_text("Settings", Vector3(0.0, BankArt.BOARD_TOP + 0.004, BankArt.BOARD_TITLE_Z), TITLE_TEXT_HEIGHT, HORIZONTAL_ALIGNMENT_CENTER)
	for index in VOLUMES.size():
		_build_slider(index)
	for index in TOGGLES.size():
		_build_toggle(index)
	_build_cycle(0, "animation_speed")
	_build_cycle(1, "board_view")
	_build_cycle(2, "graphics_quality")
	_close.set_caption("Close", "Close settings")
	_close.sends_action = false
	_close.position = Vector3(0.0, 0.0, BankArt.BOARD_HALF_DEPTH + 0.3)
	_close.resize(1.2, SCALE)
	_close.activated.connect(close_requested.emit)
	_add_control(_close)


## Reads the values from `settings` (the `Settings` autoload) and shows them.
func bind(settings: Node) -> void:
	_settings = settings
	refresh()


func refresh() -> void:
	if _settings == null:
		return
	for index in VOLUMES.size():
		_knobs[index].position = BankArt.slider_point(index, _settings.get(VOLUMES[index][0]))
	for index in TOGGLES.size():
		_levers[index].position = BankArt.toggle_point(index, _settings.get(TOGGLES[index][0]))
	_cycles[0].set_caption("Speed: %s" % _settings.SPEED_NAMES[_settings.animation_speed], "Speed")
	_cycles[1].set_caption("Table: %s" % str(_settings.board_view).to_upper(), "Table")
	_cycles[2].set_caption("Graphics: %s" % _settings.graphics_quality, "Graphics")


func _add_control(control: TableControl) -> void:
	controls.append(control)
	_registry.add(control)
	add_child(control)


func _add_text(text: String, point: Vector3, height: float, alignment: HorizontalAlignment) -> void:
	var label := TableText.label(text, height, Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), point))
	label.horizontal_alignment = alignment
	add_child(label)


func _build_slider(index: int) -> void:
	var row_z: float = BankArt.BOARD_ROW_Z[index]
	_add_text(VOLUMES[index][1], Vector3(BankArt.BOARD_LABEL_X, BankArt.BOARD_TOP + 0.004, row_z), ROW_TEXT_HEIGHT, HORIZONTAL_ALIGNMENT_LEFT)
	_knobs.append(_add_knob(BankArt.slider_knob()))
	for stop in STOPS:
		var value := float(stop) / (STOPS - 1)
		var control := _stop(VOLUMES[index][1], BankArt.slider_point(index, value))
		control.activated.connect(_set_value.bind(VOLUMES[index][0], value))
		_add_control(control)


func _build_toggle(index: int) -> void:
	var row_z: float = BankArt.BOARD_ROW_Z[3 + index]
	_add_text(TOGGLES[index][1], Vector3(BankArt.BOARD_LABEL_X, BankArt.BOARD_TOP + 0.004, row_z), ROW_TEXT_HEIGHT, HORIZONTAL_ALIGNMENT_LEFT)
	_levers.append(_add_knob(BankArt.toggle_knob()))
	var control := _stop(TOGGLES[index][1], BankArt.toggle_point(index, true).lerp(BankArt.toggle_point(index, false), 0.5))
	control.pick_radius = 0.2 * SCALE
	control.activated.connect(_flip.bind(TOGGLES[index][0]))
	_add_control(control)


func _build_cycle(index: int, key: String) -> void:
	var button := TableButton.new(BankArt.ButtonKind.WOOD, CYCLE_SCALE)
	button.resize(CYCLE_SCALE, SCALE)
	button.position = Vector3(CYCLE_X, 0.0, CYCLE_Z[index])
	button.sends_action = false
	button.activated.connect(_step.bind(key))
	_cycles.append(button)
	_add_control(button)


func _add_knob(mesh: Mesh) -> MeshInstance3D:
	var knob := MeshInstance3D.new()
	knob.mesh = mesh
	knob.material_override = ClayMaterials.terrain()
	add_child(knob)
	return knob


func _stop(label: String, point: Vector3) -> TableControl:
	var control := TableControl.new()
	control.label = "Settings " + label
	control.sends_action = false
	control.position = point
	control.pick_radius = STOP_PICK_RADIUS * SCALE
	control.set_rim_radius(0.05)
	return control


func _set_value(key: String, value: float) -> void:
	_settings.update(key, value)
	refresh()


func _flip(key: String) -> void:
	_settings.update(key, not _settings.get(key))
	refresh()


func _step(key: String) -> void:
	var value: Variant = _settings.get(key)
	match key:
		"animation_speed":
			_settings.update(key, (int(value) + 1) % _settings.SPEED_NAMES.size())
		"board_view":
			_settings.update(key, _settings.BOARD_VIEWS[(_settings.BOARD_VIEWS.find(value) + 1) % _settings.BOARD_VIEWS.size()])
		"graphics_quality":
			_settings.update(key, _settings.GRAPHICS_NAMES[(_settings.GRAPHICS_NAMES.find(value) + 1) % _settings.GRAPHICS_NAMES.size()])
	refresh()
