class_name TableMenus
extends Node3D
## The menus of the 3D table: the ticker with the last events, a row of wood buttons ("Ledger", "Settings", and
## "Results" once the game is over) and the three things they open, each held up over the table in front of the
## camera: the ledger book, the settings board and the game-over sign. While one is open only its controls can be
## clicked. Replaces the 2D top bar, log column, toasts and result overlay.

signal leave_requested

const BUTTON_SCALE := 1.6
const BUTTON_PITCH := 0.5
const HOLD_HEIGHT := 2.4

var ticker := TableTicker.new()
var ledger: TableLedger
var settings: TableSettings
var game_over: TableGameOver
var ledger_button := TableButton.new(BankArt.ButtonKind.WOOD, BUTTON_SCALE)
var settings_button := TableButton.new(BankArt.ButtonKind.WOOD, BUTTON_SCALE)
var results_button := TableButton.new(BankArt.ButtonKind.TEAL, BUTTON_SCALE)

var _registry: TableControls
var _rig: CameraRig
var _player: EventPlayer = null
var _names := SeatNames.new()
var _open: Node3D = null
var _result_shown := false


func _init(registry: TableControls, rig: CameraRig) -> void:
	_registry = registry
	_rig = rig
	name = "TableMenus"
	ledger = TableLedger.new(registry)
	settings = TableSettings.new(registry)
	game_over = TableGameOver.new(registry)
	add_child(ticker)
	for held: Node3D in [ledger, settings, game_over]:
		add_child(held)
	_build_button(ledger_button, "Ledger")
	_build_button(settings_button, "Settings")
	_build_button(results_button, "Results")
	results_button.visible = false
	ledger_button.activated.connect(_toggle.bind(ledger))
	settings_button.activated.connect(_toggle.bind(settings))
	results_button.activated.connect(_toggle.bind(game_over))
	ledger.close_requested.connect(_close)
	settings.close_requested.connect(_close)
	game_over.show_board_requested.connect(_close)
	game_over.leave_requested.connect(leave_requested.emit)


## Stands the ticker and the buttons on the sea and holds the open menu up, turned to the camera.
func place(anchors: BankAnchors) -> void:
	ticker.position = anchors.ticker_point()
	var row := anchors.menu_point()
	for index in 3:
		_buttons()[index].position = row - Vector3(0.0, 0.0, BUTTON_PITCH * index * BUTTON_SCALE)
	_hold(anchors.overlay_point())


func bind(event_player: EventPlayer, seat_names: SeatNames, settings_source: Node) -> void:
	_player = event_player
	_names = seat_names
	settings.bind(settings_source)
	_player.committed.connect(_on_committed)
	_on_committed()


func show_names(seat_names: SeatNames) -> void:
	_names = seat_names


func add_line(text: String) -> void:
	ticker.add_line(text)
	ledger.add_line(text)


func is_open() -> bool:
	return _open != null


func _buttons() -> Array[TableButton]:
	return [ledger_button, settings_button, results_button]


func _build_button(button: TableButton, text: String) -> void:
	button.set_caption(text)
	button.sends_action = false
	_registry.add(button)
	add_child(button)


func _on_committed() -> void:
	var finished := _player.is_finished()
	if finished and not _result_shown:
		_result_shown = true
		game_over.show_result(_player.shown_view, _names)
		_show_menu(game_over)
	results_button.visible = finished


func _toggle(menu: Node3D) -> void:
	_show_menu(null if _open == menu else menu)


func _close() -> void:
	_show_menu(null)


func _show_menu(menu: Node3D) -> void:
	_open = menu
	var held: Array[Node3D] = [ledger, settings, game_over]
	for node in held:
		node.visible = node == menu
	var modal: Array[TableControl] = []
	if menu == ledger:
		modal.append(ledger.control)
	elif menu == settings:
		modal.assign(settings.controls)
	elif menu == game_over:
		modal.assign(game_over.controls)
	_registry.set_modal(modal)


## The flat menus face the camera; the sign stands upright.
func _hold(point: Vector3) -> void:
	var up := _rig.camera.global_basis.z
	var right := _rig.camera.global_basis.x
	var facing := Basis(right, up, right.cross(up))
	for flat: Node3D in [ledger, settings]:
		flat.transform = Transform3D(facing * Basis.from_scale(flat.scale), point + Vector3(0.0, HOLD_HEIGHT, 0.0))
	game_over.position = point + Vector3(0.0, HOLD_HEIGHT, 0.0)
