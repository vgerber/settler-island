class_name TableGameOver
extends Node3D
## The sign at the end of the game: who won and with how many points, and two wood buttons, "Show board" to look at
## the final position and "Back to lobbies". It stands over the table like the other menus.

signal show_board_requested
signal leave_requested

const SCALE := 2.6
const TITLE_HEIGHT := 0.17
const SUBTITLE_HEIGHT := 0.1
const BUTTON_X := 0.5
const BUTTON_Z := 0.62

var controls: Array[TableControl] = []

var _title: Label3D = null
var _subtitle: Label3D = null


func _init(registry: TableControls) -> void:
	name = "GameOverSign"
	visible = false
	scale = Vector3.ONE * SCALE
	var board := MeshInstance3D.new()
	board.mesh = BankArt.title_sign()
	board.material_override = ClayMaterials.terrain()
	add_child(board)
	var face := BankArt.sign_face()
	_title = TableText.label("", TITLE_HEIGHT, face * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.07, 0.0)))
	_subtitle = TableText.label("", SUBTITLE_HEIGHT, face * Transform3D(Basis.IDENTITY, Vector3(0.0, -0.11, 0.0)), Palette.CREAM, false)
	add_child(_title)
	add_child(_subtitle)
	_add_button(registry, "Show board", BankArt.ButtonKind.WOOD, -BUTTON_X, show_board_requested)
	_add_button(registry, "Back to lobbies", BankArt.ButtonKind.TEAL, BUTTON_X, leave_requested)


func show_result(view: SiPlayerView, names: SeatNames) -> void:
	var winner := (view.phase as SiPhaseFinished).winner
	_title.text = "You win!" if winner == names.own_seat else "%s wins" % names.name_of(winner)
	_subtitle.text = "with %d points" % view.players[winner].points


func _add_button(registry: TableControls, text: String, kind: BankArt.ButtonKind, x: float, signal_to_emit: Signal) -> void:
	var button := TableButton.new(kind, 1.0)
	button.resize(1.0, SCALE)
	button.position = Vector3(x, 0.0, BUTTON_Z)
	button.sends_action = false
	button.set_caption(text)
	button.activated.connect(signal_to_emit.emit)
	controls.append(button)
	registry.add(button)
	add_child(button)
