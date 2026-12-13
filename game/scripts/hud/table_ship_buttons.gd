class_name TableShipButtons
extends HBoxContainer
## "Build ship" and "Move ship" beside the turn button on scenario maps, each only while its action is legal. Both only
## arm their kind (`arm_requested`); the `Hud` owns the armed kind and the board picks the edges, as for the rack rows.

signal arm_requested(kind: Script)

const GAP := float(UiSpacing.GAP)
const BUTTON_SIZE := UiSpacing.BUTTON_SIZE
const COST_TIP := "Costs 1 wood and 1 sheep (key 4)"
const MOVE_TIP := "Once a turn, move a ship from the open end of a route to another edge; not one built this turn"

var _player: EventPlayer = null
var _legal: HudLegal = null
var _armed: Script = null
var _build := _make_button("BuildShipButton", "Build ship", SiActionBuildShip, COST_TIP)
var _move := _make_button("MoveShipButton", "Move ship", SiActionMoveShip, MOVE_TIP)


func _init() -> void:
	name = &"ShipButtons"
	add_theme_constant_override("separation", int(GAP))
	visible = false
	add_child(_build)
	add_child(_move)


func bind(event_player: EventPlayer) -> void:
	_player = event_player
	_legal = HudLegal.new(_player)
	_player.committed.connect(refresh)
	refresh()


## The kind the `Hud` armed (an action variant), null when none: its button shows pressed.
func set_armed(script: Script) -> void:
	_armed = script
	refresh()


func refresh() -> void:
	var main := _player.shown_view.phase is SiPhaseMain
	_show(_build, main and _legal.has(SiActionBuildShip))
	_show(_move, main and _legal.has(SiActionMoveShip))
	visible = _build.visible or _move.visible
	reset_size()


## Stands the row left of `turn_button`, level with its middle.
func dock(turn_button: Control) -> void:
	if not visible or not turn_button.visible:
		return
	var middle := turn_button.position.y + turn_button.size.y / 2.0
	position = (Vector2(turn_button.position.x - GAP - size.x, middle - size.y / 2.0)).round()


func build_button() -> Button:
	return _build


func move_button() -> Button:
	return _move


func _show(button: Button, shown: bool) -> void:
	button.visible = shown
	button.set_pressed_no_signal(shown and button.get_meta(&"kind") == _armed)


func _make_button(node_name: String, text: String, kind: Script, tip: String) -> Button:
	var button := HudUi.button(text, func() -> void:
		arm_requested.emit(kind)
		refresh.call_deferred(), &"SecondaryButton")
	button.name = node_name
	button.toggle_mode = true
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = BUTTON_SIZE
	button.tooltip_text = tip
	button.set_meta(&"kind", kind)
	button.visible = false
	return button
