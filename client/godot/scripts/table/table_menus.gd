class_name TableMenus
extends Node3D
## The menu of the 3D table: the game-over sign, held up over the table in front of the camera, and the wood "Results"
## button that brings it back once the game is over. While it is open only its controls can be clicked. The settings
## and the history are 2D popups under the corner buttons of the game screen.

signal leave_requested

const BUTTON_SCALE := 1.6
const HOLD_HEIGHT := 2.4

var game_over: TableGameOver
var results_button := TableButton.new(BankArt.ButtonKind.TEAL, BUTTON_SCALE)

var _registry: TableControls
var _player: EventPlayer = null
var _names := SeatNames.new()
var _open: Node3D = null
var _result_shown := false


func _init(registry: TableControls) -> void:
	_registry = registry
	name = "TableMenus"
	game_over = TableGameOver.new(registry)
	add_child(game_over)
	_build_button(results_button, "Results")
	results_button.visible = false
	results_button.activated.connect(_toggle.bind(game_over))
	game_over.show_board_requested.connect(_close)
	game_over.leave_requested.connect(leave_requested.emit)


## Stands the button on the sea and holds the sign up.
func place(anchors: BankAnchors) -> void:
	results_button.position = anchors.menu_point()
	game_over.position = anchors.overlay_point() + Vector3(0.0, HOLD_HEIGHT, 0.0)


func bind(event_player: EventPlayer, seat_names: SeatNames) -> void:
	_player = event_player
	_names = seat_names
	_player.committed.connect(_on_committed)
	_on_committed()


func show_names(seat_names: SeatNames) -> void:
	_names = seat_names


func is_open() -> bool:
	return _open != null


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
	game_over.visible = menu == game_over
	var modal: Array[TableControl] = []
	if menu == game_over:
		modal.assign(game_over.controls)
	_registry.set_modal(modal)
