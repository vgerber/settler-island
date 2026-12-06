extends SceneTree
## Runs the real main scene of a copy of the game project (game) and plays a whole game against
## three bots through mouse clicks only (plus typing the server and name): connect screen, lobby
## browser (4 seats, 6 points), lobby room (three bots added by button), then every step clicks an
## enabled visible button, dialog control, table control or highlighted board target of the 3D table, chosen with a seeded RNG.
## It never calls `GameState.act` or `Net`; it only reads them to know when it is stuck.
## Fails on a dead end (legal actions for the own seat but nothing to click), a click that does not
## reach its control, a button off screen, or a game that does not finish in time.
## Usage: godot --headless --path <copy of game> -s ui_game.gd -- http://127.0.0.1:<port> [resize] [seats=N]
## `restart=<dir>` makes the harness restart the server while the human is on its own build turn: the script writes
## `<dir>/build_turn`, waits for `<dir>/restarted`, clicks Connect again and expects the same build turn with a fresh clock.
## `seats=N` (3 to 6) plays one human against N-1 bots; the seat count is chosen on the form's option by script, the rest by mouse.
## `map=<scenario id>` (outer_reefs, misty_reach, scattered_isles) plays that map (its own points to win; the server needs
## `scenarios_enabled`) and requires the human to build and move a ship, and to take the corsair when it is offered;
## `turns=N` ends such a game with success at turn N once that holds (a full game on a map takes too long for a gate).
## With `restart=` on a map the restart happens on the human's own main phase after its first ship.
## The optional second argument `resize` changes the window size every RESIZE_EVERY_STEPS steps (maximized and several sizes),
## so the canvas_items stretch maps window pixels to canvas pixels differently while the game is played.

const TIMEOUT_MILLISECONDS := 100000
## Below the server's 20 messages per second, as a quick player would click.
const STEP_MILLISECONDS := 80
const RESIZE_EVERY_STEPS := 25
## [mode, size]: a size of zero keeps the window manager's size (maximized).
const RESIZES: Array[Array] = [[Window.MODE_MAXIMIZED, Vector2i.ZERO], [Window.MODE_WINDOWED, Vector2i(1280, 720)], [Window.MODE_WINDOWED, Vector2i(2560, 1440)], [Window.MODE_WINDOWED, Vector2i(1600, 900)]]
const DEAD_END_MILLISECONDS := 3000
const MAX_CLICKS_WITHOUT_EVENTS := 150
const POINTS_TO_WIN := 6
## With the server seed of godot.rs this game reaches a discard, a knight, the steal picker and trades.
const SEED := 1

enum Stage { CONNECT, BROWSER, ROOM, GAME, RESTARTING, RECONNECTING, LEAVING, DONE }

var _server_http := ""
var _resize := false
var _seats := 4
var _restart_dir := ""
var _restart_pending := true
var _map := ""
var _turn_limit := 0
var _ship_built := false
var _ship_moved := false
var _corsair_offered := false
var _corsair_moved := false
var _last_turn := 0
var _ship_build_offered := false
var _ships_left_before := -1
var _turn_before := -1
## Set by `Net.failed` once the restart dropped the connection; the connect screen may be gone again by the next step.
var _connection_lost := false
var _rejoin_steps := 0
var _clock_before_restart := 0
var _steps := 0
var _deadline := 0
var _next_step := 0
var _main: Control = null
var _stage := Stage.CONNECT
var _random := RandomNumberGenerator.new()
var _bots_requested := 0
var _start_requested := false
var _bound_state: GameState = null
var _nothing_to_click_since := -1
var _clicks_without_events := 0
var _offered_on_turn := -1
var _used := {}
## The last clicks, printed when the test fails.
var _recent: PackedStringArray = []


func _init() -> void:
	_random.seed = SEED
	_server_http = SiTestSupport.argument(0)
	for index in [1, 2, 3, 4]:
		var argument := SiTestSupport.argument(index)
		if argument.begins_with("restart="):
			_restart_dir = argument.get_slice("=", 1)
		_resize = _resize or argument == "resize"
		if argument.begins_with("seats="):
			_seats = int(argument.get_slice("=", 1))
		if argument.begins_with("map="):
			_map = argument.get_slice("=", 1)
		if argument.begins_with("turns="):
			_turn_limit = int(argument.get_slice("=", 1))
	if _server_http.is_empty():
		_finish(1, "UI_GAME_FAILED missing server url")
		return
	_deadline = SiTestSupport.deadline_in(TIMEOUT_MILLISECONDS)


func _process(_delta: float) -> bool:
	if _stage == Stage.DONE:
		return true
	if SiTestSupport.expired(_deadline):
		_finish(1, "UI_GAME_FAILED timed out in stage %s %s" % [Stage.keys()[_stage], _describe_state()])
		return false
	if _main == null:
		# A headless window is 64x64 px; clicks outside it never reach a control.
		root.size = Vector2i(1600, 900)
		_main = (load("res://scenes/main.tscn") as PackedScene).instantiate() as Control
		root.add_child(_main)
		root.get_node("Net").get("client").error_received.connect(_on_server_error)
		root.get_node("Net").failed.connect(_on_net_failed)
		# Every beat commits at once, so the mouse-only player never clicks into a state that is still playing.
		root.get_node("Settings").set("animation_speed", 0)
		return false
	if Time.get_ticks_msec() < _next_step:
		return false
	_next_step = Time.get_ticks_msec() + STEP_MILLISECONDS
	_steps += 1
	if _resize and _steps % RESIZE_EVERY_STEPS == 0:
		_resize_window(_steps / RESIZE_EVERY_STEPS - 1)
		return false
	match _stage:
		Stage.CONNECT:
			_step_connect()
		Stage.BROWSER:
			_step_browser()
		Stage.ROOM:
			_step_room()
		Stage.GAME:
			_step_game()
		Stage.RESTARTING:
			_step_restarting()
		Stage.RECONNECTING:
			_step_reconnecting()
		Stage.LEAVING:
			_step_leaving()
	return false


## Changes the window like a user would; the next step is a beat later, so the layout has settled by then.
func _resize_window(round_index: int) -> void:
	var change: Array = RESIZES[round_index % RESIZES.size()]
	root.mode = change[0]
	if change[1] != Vector2i.ZERO:
		root.size = change[1]
	_recent.append("window %s %s" % [change[0], root.size])


func _finish(code: int, line: String) -> void:
	if _stage == Stage.DONE:
		return
	_stage = Stage.DONE
	if code != 0:
		print("last clicks: %s" % " | ".join(_recent))
		for node in root.find_children("*", "Button", true, false):
			var button := node as Button
			if button.is_visible_in_tree():
				print("  shown: '%s' at %s%s" % [button.text, _centre(button), " disabled" if button.disabled else ""])
	if _main != null:
		root.get_node("Net").call("stop")
		_main.queue_free()
	SiTestSupport.finish(self, code, line)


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
	_type_into(_named("NameEdit") as LineEdit, "Mouse")
	_click_button(_named("ConnectButton") as Button)
	_stage = Stage.BROWSER


func _step_browser() -> void:
	if not _is_screen("LobbyBrowserScreen"):
		return
	# The form opens over the table; the next step finds it laid out.
	if not _named("CreateFrame").visible:
		_click_button(_named("NewLobbyButton") as Button)
		return
	if not _map.is_empty() and not _choose_map():
		return
	var seats := _named("SeatsOption") as OptionButton
	var seat_index := seats.get_item_index(0)
	for item in seats.item_count:
		if seats.get_item_text(item) == "%d players" % _seats:
			seat_index = item
	seats.select(seat_index)
	var points := _named("PointsSpin") as SpinBox
	if not _map.is_empty():
		_click_button(_named("CreateButton") as Button)
		_stage = Stage.ROOM
		return
	# The lower half of the arrow column at the right edge steps the value down.
	var down_arrow := points.get_global_transform_with_canvas() * Vector2(points.size.x - 6.0, points.size.y * 0.75)
	for click in 10:
		if points.value <= POINTS_TO_WIN:
			break
		_click_at(down_arrow)
	if int(points.value) != POINTS_TO_WIN:
		_finish(1, "UI_GAME_FAILED points to win stayed at %d" % int(points.value))
		return
	_click_button(_named("CreateButton") as Button)
	_stage = Stage.ROOM


## Picks the map in the form's option by script (like the seat count); false when the item is missing.
func _choose_map() -> bool:
	var option := _named("ScenarioOption") as OptionButton
	var wanted: String = ScenarioText.name_of(_map)
	for item in option.item_count:
		if option.get_item_text(item) == wanted:
			option.select(item)
			option.item_selected.emit(item)
			return true
	_finish(1, "UI_GAME_FAILED the form offers no map '%s'" % wanted)
	return false


func _step_room() -> void:
	if _is_screen("GameScreen"):
		_stage = Stage.GAME
		return
	if not _is_screen("LobbyRoomScreen"):
		return
	var bots := 0
	for row in _named("SeatRows").get_children():
		# Only a bot seat has the "Remove bot" button of the owner inside its tile.
		bots += 1 if row.find_children("*", "Button", true, false).any(func(button: Node) -> bool: return (button as Button).text == "Remove bot") else 0
	# One click per bot the server has confirmed, so a slow reply never adds a fourth.
	var add_bot := _named("AddBotButton") as Button
	if bots == _bots_requested and not add_bot.disabled:
		_bots_requested += 1
		_click_button(add_bot)
		return
	var start := _named("StartButton") as Button
	if bots == _seats - 1 and not start.disabled and not _start_requested:
		_start_requested = true
		_click_button(start)


func _step_game() -> void:
	if not _is_screen("GameScreen"):
		_finish(1, "UI_GAME_FAILED left the game screen for %s" % _screen())
		return
	var screen := _screen() as Control
	var state := screen.get("state") as GameState
	if state == null:
		return
	if state != _bound_state:
		_bound_state = state
		state.changed.connect(_on_changed)
	var hud := screen.get_node("%Hud") as Hud
	if not _restart_dir.is_empty() and _restart_pending and _on_own_build_turn(state):
		_begin_restart(state)
		return
	if _map_done(state):
		return
	if state.is_finished():
		_leave(screen.get_node("%Board") as Board3D)
		return
	var candidates := _candidates(screen, hud)
	if candidates.is_empty():
		_check_dead_end(state)
		return
	_nothing_to_click_since = -1
	_last_turn = state.view.turn_number
	_ship_build_offered = _ship_build_offered or state.legal_actions.any(func(action: Variant) -> bool: return action is SiActionBuildShip)
	_corsair_offered = _corsair_offered or state.legal_actions.any(func(action: Variant) -> bool: return action is SiActionMoveCorsair)
	if not state.legal_actions.is_empty():
		_clicks_without_events += 1
	if _clicks_without_events > MAX_CLICKS_WITHOUT_EVENTS:
		_finish(1, "UI_GAME_FAILED %d clicks without any game event %s" % [_clicks_without_events, _describe_state()])
		return
	_click_candidate(_pick(candidates, state))


## A map game ends early at the turn limit once the human built and moved a ship and took the corsair when offered.
func _map_done(state: GameState) -> bool:
	if _map.is_empty() or _turn_limit <= 0 or state.view.turn_number < _turn_limit or state.is_finished():
		return false
	if _ship_built and _ship_moved and (_corsair_moved or not _corsair_offered) and (_restart_dir.is_empty() or not _restart_pending):
		_finish(0, "UI_GAME_OK stopped at turn %d, used %s" % [state.view.turn_number, ", ".join(_used_sorted())])
		return true
	return false


func _used_sorted() -> Array:
	var used := _used.keys()
	used.sort()
	return used


func _on_own_build_turn(state: GameState) -> bool:
	if not _map.is_empty():
		return _ship_built and state.view.current == state.seat and state.view.phase is SiPhaseMain
	return state.view.partner_turn and state.view.current == state.seat and state.clocks.has_clock(state.seat)


## Tells the Rust harness the human is on its build turn; it stops the server and starts it again after a pause.
## Saves the window as a PNG into `SETTLER_SHOTS` when a windowed run sets it; headless runs draw nothing.
func _shot(name: String) -> void:
	var directory := OS.get_environment("SETTLER_SHOTS")
	if directory.is_empty() or DisplayServer.get_name() == "headless":
		return
	root.get_texture().get_image().save_png(directory.path_join(name + ".png"))


func _begin_restart(state: GameState) -> void:
	_restart_pending = false
	_shot("own-build-turn")
	_clock_before_restart = state.clocks.remaining_ms(state.seat) if state.clocks.has_clock(state.seat) else 0
	_ships_left_before = state.view.players[state.seat].ships_left
	_turn_before = state.view.turn_number
	FileAccess.open(_restart_dir.path_join("build_turn"), FileAccess.WRITE).close()
	_stage = Stage.RESTARTING


func _step_restarting() -> void:
	# The last reading before the server stops: the clock has run for the harness's pause by then.
	if _is_screen("GameScreen"):
		var state := _screen().get("state") as GameState
		if state != null and state.clocks.has_clock(state.seat):
			_clock_before_restart = state.clocks.remaining_ms(state.seat)
	# The restarted server accepts again once the old one is gone; the client must have noticed that before it
	# connects again, or it would still show the old table and lose it a moment into the rejoined game. The connect
	# screen resumes a stored session by itself, so it can come and go between two steps: the signal tells, not the screen.
	if _connection_lost and FileAccess.file_exists(_restart_dir.path_join("restarted")):
		_stage = Stage.RECONNECTING


func _on_net_failed(_reason: String) -> void:
	if _stage == Stage.RESTARTING:
		_connection_lost = true


## The connection is lost: the connect screen comes back; Connect rejoins the running game.
func _step_reconnecting() -> void:
	if _is_screen("ConnectScreen"):
		var connect_button := _named("ConnectButton") as Button
		if not connect_button.disabled:
			_click_button(connect_button)
		return
	if not _is_screen("GameScreen"):
		return
	var state := _screen().get("state") as GameState
	if state == null or state.view == null:
		return
	if not _on_own_build_turn(state):
		_finish(1, "UI_GAME_FAILED the rejoined game is not on the own build turn %s" % _describe_state())
		return
	if not _map.is_empty():
		if state.view.turn_number != _turn_before or state.view.players[state.seat].ships_left != _ships_left_before:
			_finish(1, "UI_GAME_FAILED the rejoined map game lost its state: turn %d -> %d, ships left %d -> %d" % [_turn_before, state.view.turn_number, _ships_left_before, state.view.players[state.seat].ships_left])
			return
		_used["rejoined the map game after a restart"] = true
		_rejoin_steps += 1
		if _rejoin_steps >= 30:
			_shot("rejoined-map-game")
			_stage = Stage.GAME
		return
	var remaining := state.clocks.remaining_ms(state.seat)
	if _rejoin_steps == 0 and remaining <= _clock_before_restart + 1000:
		_finish(1, "UI_GAME_FAILED the build turn clock was %d ms before the restart and %d ms after it" % [_clock_before_restart, remaining])
		return
	_used["rejoined the build turn after a restart"] = true
	# The screenshot waits until the table has been built and the beats have settled.
	_rejoin_steps += 1
	if _rejoin_steps < 30:
		return
	_shot("rejoined-build-turn")
	_stage = Stage.GAME


func _on_changed(events: Array[SiEvent]) -> void:
	if not events.is_empty():
		_clicks_without_events = 0
	var seat := (_screen().get("state") as GameState).seat if _is_screen("GameScreen") else -1
	for event in events:
		_ship_built = _ship_built or (event is SiEventShipBuilt and event.seat == seat)
		_ship_moved = _ship_moved or (event is SiEventShipMoved and event.seat == seat)
		_corsair_moved = _corsair_moved or (event is SiEventCorsairMoved and event.seat == seat)


func _check_dead_end(state: GameState) -> void:
	if state.legal_actions.is_empty():
		_nothing_to_click_since = -1
		return
	var now := Time.get_ticks_msec()
	if _nothing_to_click_since < 0:
		_nothing_to_click_since = now
		return
	if now - _nothing_to_click_since > DEAD_END_MILLISECONDS:
		_finish(1, "UI_GAME_FAILED dead end: nothing to click %s" % _describe_state())


func _describe_state() -> String:
	if _main == null or not _is_screen("GameScreen") or _screen().get("state") == null:
		return ""
	var state := _screen().get("state") as GameState
	var types: PackedStringArray = []
	for action in state.legal_actions:
		var type := str(action.to_dict().get("type", "?"))
		if not types.has(type):
			types.append(type)
	return "(phase %s, legal %s)" % [JSON.stringify(state.view.phase.to_dict()), ", ".join(types)]


## The turn card of the table gets a "Back to lobbies" button when the game is over; the sign has none.
func _leave(board: Board3D) -> void:
	var back := _buttons_in(_screen()).filter(func(button: Button) -> bool: return button.text == "Back to lobbies")
	if back.size() != 1 or not board.clickables().filter(func(clickable: Dictionary) -> bool: return str(clickable["label"]).contains("lobb")).is_empty():
		_finish(1, "UI_GAME_FAILED the game is over but the table shows %d ways back" % back.size())
		return
	_click_button(back[0])
	_stage = Stage.LEAVING


func _step_leaving() -> void:
	if not _is_screen("LobbyBrowserScreen"):
		return
	var used := _used_sorted()
	if not _map.is_empty() and not (_ship_built and _ship_moved and (_corsair_moved or not _corsair_offered)):
		_finish(1, "UI_GAME_FAILED the map game ended with ship built %s, moved %s, corsair offered %s taken %s, turn %d, build offered %s" % [_ship_built, _ship_moved, _corsair_offered, _corsair_moved, _last_turn, _ship_build_offered])
		return
	if not _restart_dir.is_empty() and _restart_pending:
		_finish(1, "UI_GAME_FAILED the game ended without an own build turn to restart in")
		return
	if _seats >= 5 and not _used.has("End build turn"):
		_finish(1, "UI_GAME_FAILED no own build turn was ended through the UI, used %s" % ", ".join(used))
		return
	_finish(0, "UI_GAME_OK used %s" % ", ".join(used))


## `{button: Button}` or `{target: Dictionary}` entries the player could click right now.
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
	# Roll and End turn are the button by the dice tray; the table's controls and the board targets follow.
	var turn := screen.find_child("TurnButton", true, false) as Button
	if turn != null and turn.is_visible_in_tree() and _window().has_point(_centre(turn)):
		candidates.append({"button": turn})
	for button in _buttons_in(board.trade_panel):
		candidates.append({"button": button})
	for button in _buttons_in(board.discard_panel):
		candidates.append({"button": button})
	for clickable in board.clickables():
		if _is_menu(str(clickable["label"])):
			continue
		candidates.append({"clickable": clickable, "board": board})
	return candidates


## The result sign of the table is not part of the game.
func _is_menu(label: String) -> bool:
	return label == "Results"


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


## Whether an open popup other than the button's own covers the button's centre: a click there closes the popup.
func _under_popup(button: Button) -> bool:
	for node in root.find_children("*", "Popup", true, false):
		var popup := node as Popup
		if popup.visible and not popup.is_ancestor_of(button) and Rect2(popup.position, popup.size).has_point(_centre(button)):
			return true
	return false


## Enabled buttons shown on screen; one shown outside the window fails the test, a player could not reach it.
func _buttons_in(scope: Node) -> Array[Button]:
	var found: Array[Button] = []
	var window := _window()
	for node in scope.find_children("*", "Button", true, false):
		var button := node as Button
		if not button.is_visible_in_tree() or button.disabled or _under_popup(button):
			continue
		if not window.has_point(_centre(button)):
			_finish(1, "UI_GAME_FAILED button '%s' is outside the window at %s" % [button.text, _centre(button)])
			return []
		found.append(button)
	return found


## The drawing area in canvas pixels, which the stretch maps from the window's pixels.
func _window() -> Rect2:
	return root.get_visible_rect()


## Weighted choice: board targets and dialog progress first, ending the turn last, one offer per turn.
func _pick(candidates: Array[Dictionary], state: GameState) -> Dictionary:
	var weights: Array[float] = []
	for candidate in candidates:
		weights.append(_weight(candidate, state))
	var total := 0.0
	for weight in weights:
		total += weight
	var roll := _random.randf() * total
	for index in candidates.size():
		roll -= weights[index]
		if roll <= 0.0:
			return candidates[index]
	return candidates[candidates.size() - 1]


func _weight(candidate: Dictionary, state: GameState) -> float:
	if candidate.has("target"):
		return 6.0
	if candidate.has("clickable"):
		return _table_weight(str(candidate["clickable"]["label"]))
	var button := candidate["button"] as Button
	if _is_in_trade_panel(button):
		return _trade_panel_weight(button)
	if _inside_dialog(button):
		return _dialog_weight(button)
	match button.text:
		"End turn":
			return 1.0
		"Results", "Back to lobbies":
			return 0.0
	if button.text == "Card":
		return 8.0
	if not _map.is_empty() and button.text in ["Build ship", "Move ship"]:
		return 30.0
	return 3.0


## The table's controls: sent trades make progress at once, the building clicks on the hand tray and the bank piles
## come second to everything else, so a trade is only now and then built; ending the turn is last.
func _table_weight(label: String) -> float:
	if label == "End turn":
		return 1.0
	if label == "Cancel":
		return 0.1
	if not _map.is_empty() and label in ["target move_corsair", "Ship", "Build ship", "Move ship", "target build_ship", "target move_ship"]:
		return 30.0
	if label == "Trade":
		return 0.3
	if label.begins_with("Bank "):
		return 1.0
	return 6.0


func _is_in_trade_panel(button: Button) -> bool:
	var parent := button.get_parent()
	while parent != null:
		if parent is TradePanel:
			return true
		parent = parent.get_parent()
	return false


## The trade panel: answers, confirmations and the bank tile make progress at once, one offer per turn, choosing a
## recipient, pushing down and closing rarely; the auto-decline switch is left alone.
func _trade_panel_weight(button: Button) -> float:
	if button is CheckButton:
		return 0.0
	if button is ChoiceTile:
		return 1000.0 if button.theme_type_variation == &"ChoiceTileReady" else 0.3
	if button.text.begins_with("Ask "):
		return 0.0 if _offered_on_turn == _turn() else 1000.0
	if button.text in ["Accept", "Decline", "Withdraw"]:
		return 1000.0
	if button.text == "Show trade":
		return 2.0
	return 0.1


## The steal list's tiles: the only dialog of the HUD, every choice makes progress.
func _dialog_weight(_button: Button) -> float:
	return 3.0


func _click_candidate(candidate: Dictionary) -> void:
	if candidate.has("target"):
		_click_target(candidate["board"], candidate["target"])
		return
	if candidate.has("clickable"):
		_click_clickable(candidate["board"], candidate["clickable"])
		return
	var button := candidate["button"] as Button
	if button.text.begins_with("Ask ") and _is_in_trade_panel(button):
		_offered_on_turn = _turn()
	_note_use(button)
	_click_button(button)


func _turn() -> int:
	return (_screen().get("state") as GameState).view.turn_number


func _note_use(button: Button) -> void:
	# The turn button carries its clock after two spaces.
	var kind := button.text.split("  ")[0]
	if _inside_dialog(button):
		kind = "steal picker"
	elif _is_in_trade_panel(button):
		kind = "trade answer " + button.text.get_slice(" ", 0)
	_used[kind] = true


func _click_target(board: Board3D, target: BoardTarget) -> void:
	var state := board.player
	var point := board.screen_point(target)
	_used["board " + str(target.action.to_dict()["type"])] = true
	_click_at(point)
	if not state.shown_legal_actions.is_empty():
		point = board.screen_point(target)
		_click_at(point)
	if not state.shown_legal_actions.is_empty():
		_finish(1, "UI_GAME_FAILED clicking the highlighted target at %s sent nothing %s" % [point, _describe_state()])


## A table control or board target of the table: a click on its point must send an action, unless the control
## only arms or selects something (a rack row, a card stack of a discard) and says so.
func _click_clickable(board: Board3D, clickable: Dictionary) -> void:
	var point: Vector2 = clickable["screen_point"]
	_used["table " + str(clickable["label"])] = true
	_click_at(point)
	var retry := _remeasured(board, clickable)
	if clickable["sends"] and not board.player.shown_legal_actions.is_empty() and retry.has("screen_point"):
		point = retry["screen_point"]
		_click_at(point)
	if clickable["sends"] and not board.player.shown_legal_actions.is_empty():
		_finish(1, "UI_GAME_FAILED clicking '%s' at %s sent nothing %s" % [clickable["label"], point, _describe_state()])


## The same table control as `clickable` at its current screen point; empty when it is gone.
func _remeasured(board: Board3D, clickable: Dictionary) -> Dictionary:
	for fresh in board.clickables():
		if fresh["label"] == clickable["label"]:
			return fresh
	return {}


func _click_button(button: Button) -> void:
	var pressed := [false]
	var on_pressed := func() -> void: pressed[0] = true
	button.pressed.connect(on_pressed)
	_click_at(_centre(button))
	if not pressed[0] and is_instance_valid(button) and button.is_visible_in_tree():
		_click_at(_centre(button))
	if is_instance_valid(button) and button.pressed.is_connected(on_pressed):
		button.pressed.disconnect(on_pressed)
	if not pressed[0]:
		_finish(1, "UI_GAME_FAILED clicking '%s' at %s did not press it %s" % [button.text, _centre(button), _describe_state()])


func _centre(control: Control) -> Vector2:
	return control.get_global_transform_with_canvas() * (control.size / 2.0)


## Moves the mouse there, then presses and releases the left button, through the viewport. `point` is in canvas
## pixels (the layout); the viewport expects window pixels, which differ by the stretch scale of the current size.
func _click_at(canvas_point: Vector2) -> void:
	var point := root.get_final_transform() * canvas_point
	_recent.append("%s %s" % [canvas_point, _hovered_text(canvas_point)])
	if _recent.size() > 15:
		_recent.remove_at(0)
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


func _hovered_text(point: Vector2) -> String:
	for node in root.find_children("*", "Button", true, false):
		var button := node as Button
		if button.is_visible_in_tree() and button.get_global_rect().has_point(point):
			return "'%s'" % button.text
	return ""


## Clicks into the field, selects what is there and types over it.
func _type_into(edit: LineEdit, text: String) -> void:
	_click_at(_centre(edit))
	_press_key(KEY_A, true)
	for character in text:
		var key := InputEventKey.new()
		key.unicode = character.unicode_at(0)
		key.pressed = true
		root.push_input(key)
		key = key.duplicate() as InputEventKey
		key.pressed = false
		root.push_input(key)
	if edit.text != text:
		_finish(1, "UI_GAME_FAILED typing '%s' left '%s'" % [text, edit.text])


func _press_key(keycode: Key, control: bool = false) -> void:
	for is_pressed in [true, false]:
		var key := InputEventKey.new()
		key.keycode = keycode
		key.ctrl_pressed = control
		key.pressed = is_pressed
		root.push_input(key)


func _on_server_error(message: SiServerMessageError) -> void:
	print("server error: %s" % message.message)
