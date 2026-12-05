extends SceneTree
## Plays a real game against three bots through mouse clicks at a calm pace, for a gameplay recording with Godot's
## movie writer: connect screen, lobby browser, lobby room (three bots added by button), setup and the first turns.
## The click logic follows game_tests/ui_game.gd, but animations play at normal speed and the pace counts frame time,
## so a `--fixed-fps` recording shows each click a beat apart however fast the frames render. Quits after
## `turns` turns (default 12) or `MAX_SECONDS` of game time. Prints `RECORD t=<seconds> <what>` lines to plan cuts.
## Run it with fresh XDG dirs: a stored session would rejoin the previous game instead of opening a new lobby.
## Usage: godot --path game --write-movie <file>.avi --fixed-fps 30 --resolution 1600x900 --position 200,200
##        -s tools/record_game.gd -- http://127.0.0.1:<port> [turns]

const MAX_SECONDS := 600.0
## Game seconds between two clicks of the recording player.
const STEP_SECONDS := 0.9
## A pause on each new screen, so the viewer sees it before it changes.
const SCREEN_PAUSE_SECONDS := 1.5
const DEFAULT_TURNS := 12
const SEED := 7

enum Stage { CONNECT, BROWSER, ROOM, GAME, DONE }

var _server_http := ""
var _turns := DEFAULT_TURNS
var _seconds := 0.0
var _next_step := SCREEN_PAUSE_SECONDS
var _main: Control = null
var _stage := Stage.CONNECT
var _random := RandomNumberGenerator.new()
var _bots_requested := 0
var _start_requested := false
var _bound_state: GameState = null
var _offered_on_turn := -1


func _init() -> void:
	_random.seed = SEED
	var arguments := OS.get_cmdline_user_args()
	if arguments.is_empty():
		printerr("RECORD_FAILED missing server url")
		quit(1)
		return
	_server_http = arguments[0]
	if arguments.size() > 1:
		_turns = int(arguments[1])


func _process(delta: float) -> bool:
	if _stage == Stage.DONE:
		return true
	_seconds += delta
	if _seconds > MAX_SECONDS:
		_finish("time limit")
		return false
	if _main == null:
		_start()
		return false
	if _seconds < _next_step:
		return false
	_next_step = _seconds + STEP_SECONDS
	match _stage:
		Stage.CONNECT:
			_step_connect()
		Stage.BROWSER:
			_step_browser()
		Stage.ROOM:
			_step_room()
		Stage.GAME:
			_step_game()
	return false


func _start() -> void:
	var settings := root.get_node("Settings")
	settings.set("animation_speed", 2)
	# The movie writer's window may never get focus; skipping would cut every animation.
	settings.set("skip_when_unfocused", false)
	_main = (load("res://scenes/main.tscn") as PackedScene).instantiate() as Control
	root.add_child(_main)


func _mark(what: String) -> void:
	print("RECORD t=%.1f %s" % [_seconds, what])


func _finish(reason: String) -> void:
	if _stage == Stage.DONE:
		return
	_mark("done: " + reason)
	_stage = Stage.DONE
	root.get_node("Net").call("stop")
	_main.queue_free()
	quit(0)


func _screen() -> Node:
	var parent := _main.get_node("%Screen")
	return parent.get_child(0) if parent.get_child_count() > 0 else null


## Screens are matched by name: their scripts use the `Net` autoload, unknown while this script compiles.
func _is_screen(scene_name: String) -> bool:
	var screen := _screen()
	return screen != null and screen.name == scene_name


func _named(name: String) -> Control:
	return _screen().find_child(name, true, false) as Control


func _step_connect() -> void:
	if not _is_screen("ConnectScreen"):
		return
	_type_into(_named("ServerEdit") as LineEdit, _server_http)
	_type_into(_named("NameEdit") as LineEdit, "Mira")
	_click_button(_named("ConnectButton") as Button)
	_mark("connect")
	_stage = Stage.BROWSER
	_next_step = _seconds + SCREEN_PAUSE_SECONDS


func _step_browser() -> void:
	if not _is_screen("LobbyBrowserScreen"):
		return
	_click_button(_named("CreateButton") as Button)
	_mark("create lobby")
	_stage = Stage.ROOM
	_next_step = _seconds + SCREEN_PAUSE_SECONDS


func _step_room() -> void:
	if _is_screen("GameScreen"):
		_mark("game screen")
		_stage = Stage.GAME
		_next_step = _seconds + SCREEN_PAUSE_SECONDS
		return
	if not _is_screen("LobbyRoomScreen"):
		return
	var bots := 0
	for row in _named("SeatRows").get_children():
		bots += 1 if row.find_children("*", "Button", true, false).any(func(button: Node) -> bool: return (button as Button).text == "Remove bot") else 0
	var add_bot := _named("AddBotButton") as Button
	if bots == _bots_requested and not add_bot.disabled:
		_bots_requested += 1
		_click_button(add_bot)
		return
	var start := _named("StartButton") as Button
	if bots == 3 and not start.disabled and not _start_requested:
		_start_requested = true
		_mark("start")
		_click_button(start)


func _step_game() -> void:
	if not _is_screen("GameScreen"):
		_finish("left the game screen")
		return
	var screen := _screen() as Control
	var state := screen.get("state") as GameState
	if state == null:
		return
	if state != _bound_state:
		_bound_state = state
		state.changed.connect(_on_changed)
	if state.is_finished() or state.view.turn_number > _turns:
		_finish("turn %d" % state.view.turn_number)
		return
	var candidates := _candidates(screen, screen.get_node("%Hud") as Hud)
	if candidates.is_empty():
		return
	_click_candidate(_pick(candidates))


func _on_changed(events: Array[SiEvent]) -> void:
	for event in events:
		_mark("event %s" % event.to_dict().get("type", "?"))


## `{button: Button}` or `{clickable: Dictionary}` entries the player could click right now.
func _candidates(screen: Control, hud: Hud) -> Array[Dictionary]:
	var candidates: Array[Dictionary] = []
	var dialog := _open_dialog(hud)
	var scope: Node = dialog if dialog != null else hud
	for button in _buttons_in(scope):
		if dialog == null and _inside_dialog(button):
			continue
		candidates.append({"button": button})
	if dialog != null:
		return candidates
	var board := screen.get_node("%Board") as Board3D
	var turn := screen.find_child("TurnButton", true, false) as Button
	if turn != null and turn.is_visible_in_tree() and _window().has_point(_centre(turn)):
		candidates.append({"button": turn})
	for button in _buttons_in(board.trade_panel):
		candidates.append({"button": button})
	for button in _buttons_in(board.discard_panel):
		candidates.append({"button": button})
	for clickable in board.clickables():
		if str(clickable["label"]) == "Results":
			continue
		candidates.append({"clickable": clickable, "board": board})
	return candidates


func _open_dialog(hud: Hud) -> HudDialog:
	for node in hud.find_children("*", "", true, false):
		if node is HudDialog and (node as HudDialog).is_visible_in_tree():
			return node as HudDialog
	return null


func _inside_dialog(node: Node) -> bool:
	var parent := node.get_parent()
	while parent != null:
		if parent is HudDialog:
			return true
		parent = parent.get_parent()
	return false


func _under_popup(button: Button) -> bool:
	for node in root.find_children("*", "Popup", true, false):
		var popup := node as Popup
		if popup.visible and not popup.is_ancestor_of(button) and Rect2(popup.position, popup.size).has_point(_centre(button)):
			return true
	return false


func _buttons_in(scope: Node) -> Array[Button]:
	var found: Array[Button] = []
	var window := _window()
	for node in scope.find_children("*", "Button", true, false):
		var button := node as Button
		if not button.is_visible_in_tree() or button.disabled or _under_popup(button):
			continue
		if window.has_point(_centre(button)):
			found.append(button)
	return found


func _window() -> Rect2:
	return root.get_visible_rect()


func _pick(candidates: Array[Dictionary]) -> Dictionary:
	var weights: Array[float] = []
	var total := 0.0
	for candidate in candidates:
		var weight := _weight(candidate)
		weights.append(weight)
		total += weight
	var roll := _random.randf() * total
	for index in candidates.size():
		roll -= weights[index]
		if roll <= 0.0:
			return candidates[index]
	return candidates[candidates.size() - 1]


## Building on the board first, a trade now and then, ending the turn last; settings and menus never.
func _weight(candidate: Dictionary) -> float:
	if candidate.has("clickable"):
		return _table_weight(str(candidate["clickable"]["label"]), candidate["board"])
	var button := candidate["button"] as Button
	if _is_in_trade_panel(button):
		return _trade_panel_weight(button)
	if _inside_dialog(button):
		return 3.0
	match button.text:
		"End turn":
			return 1.0
		"Roll":
			return 10.0
		"Card":
			return 2.0
	# Icon buttons of the HUD (settings, ledger, dice statistics) open popups that hide the table.
	return 0.0


func _table_weight(label: String, board: Board3D) -> float:
	if label == "End turn":
		return 1.0
	if label == "Cancel":
		return 0.1
	if label == "Trade":
		# The same control closes an open panel; one offer a turn is enough for the viewer.
		return 0.0 if _offered_on_turn == _turn() or board.trade_panel.is_visible_in_tree() else 1.5
	if label.begins_with("Bank "):
		return 0.5
	return 6.0


func _is_in_trade_panel(button: Button) -> bool:
	var parent := button.get_parent()
	while parent != null:
		if parent is TradePanel:
			return true
		parent = parent.get_parent()
	return false


func _trade_panel_weight(button: Button) -> float:
	if button is CheckButton:
		return 0.0
	if button is ChoiceTile:
		return 1000.0 if button.theme_type_variation == &"ChoiceTileReady" else 0.3
	# A gift (nothing asked back) would look like a misclick in the recording.
	if button.text.begins_with("Gift "):
		return 0.0
	if button.text.begins_with("Ask "):
		return 0.0 if _offered_on_turn == _turn() else 1000.0
	# Withdrawing at once would hide the bots' answers.
	if button.text == "Withdraw":
		return 0.02
	if button.text in ["Accept", "Decline"]:
		return 1000.0
	if button.text == "Show trade":
		return 2.0
	return 0.1


func _click_candidate(candidate: Dictionary) -> void:
	if candidate.has("clickable"):
		var clickable: Dictionary = candidate["clickable"]
		_mark("click table " + str(clickable["label"]))
		_click_at(clickable["screen_point"])
		return
	var button := candidate["button"] as Button
	if button.text.begins_with("Ask ") and _is_in_trade_panel(button):
		_offered_on_turn = _turn()
	_mark("click '%s'" % button.text)
	_click_button(button)


func _turn() -> int:
	return (_screen().get("state") as GameState).view.turn_number


func _click_button(button: Button) -> void:
	_click_at(_centre(button))


func _centre(control: Control) -> Vector2:
	return control.get_global_transform_with_canvas() * (control.size / 2.0)


## Moves the mouse there, then presses and releases the left button; `canvas_point` is in canvas pixels.
func _click_at(canvas_point: Vector2) -> void:
	var point := root.get_final_transform() * canvas_point
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	root.push_input(motion)
	for is_pressed in [true, false]:
		var button := InputEventMouseButton.new()
		button.button_index = MOUSE_BUTTON_LEFT
		button.pressed = is_pressed
		button.position = point
		button.global_position = point
		root.push_input(button)


## Clicks into the field, selects what is there and types over it.
func _type_into(edit: LineEdit, text: String) -> void:
	_click_at(_centre(edit))
	for is_pressed in [true, false]:
		var select_all := InputEventKey.new()
		select_all.keycode = KEY_A
		select_all.ctrl_pressed = true
		select_all.pressed = is_pressed
		root.push_input(select_all)
	for character in text:
		var key := InputEventKey.new()
		key.unicode = character.unicode_at(0)
		key.pressed = true
		root.push_input(key)
		key = key.duplicate() as InputEventKey
		key.pressed = false
		root.push_input(key)
