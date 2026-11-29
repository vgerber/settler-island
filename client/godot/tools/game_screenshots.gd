extends SceneTree
## Renders the game screen in the states the HUD design is judged on and saves one PNG each:
## setup placement, own Main turn with build mode armed, a 7 with discard, a player trade offer, game over.
## The states derive from the two board fixtures of settler_island_client_generator/tests/godot.rs
## (target/tmp/godot-board-fixtures.json); the view is edited, not simulated, so only the look is real.
## With a fifth argument `fps` it renders only the build state and prints the average frame rate over
## `FPS_SECONDS` after a warm-up of `FPS_WARMUP_FRAMES`, instead of saving pictures.
## Needs a window. Quits by itself.
## Usage: godot --path client/godot --resolution 1600x900 --position 200,200 -s tools/game_screenshots.gd -- <fixtures.json> <output directory> [suffix] [board view 2d|3d] [fps]

const SETTLE_FRAMES := 12
## A throw takes 700 ms; the picture waits for the dice to rest.
const THROW_FRAMES := 80
## The trade mat's slide takes under half a second.
const TRADE_SLIDE_FRAMES := 60
const FPS_WARMUP_FRAMES := 120
const FPS_SECONDS := 5.0
const OWN_SEAT_NAMES := ["Mira", "Rolf", "Kai", "Lin"]

var _fixtures: Dictionary = {}
var _output_directory := ""
var _suffix := ""
var _board_view := "2d"
var _steps: Array[Callable] = []
## The game screen, untyped: `GameScreen` uses the `Net` autoload, which a -s script cannot name.
var _screen: Control = null
var _name := ""
var _frames_left := -1
var _exit_code := 0
var _fps_frames := -1
var _fps_time := 0.0
var _fps_sum := 0.0
var _fps_count := 0


func _init() -> void:
	var arguments := OS.get_cmdline_user_args()
	if arguments.size() < 2:
		push_error("usage: -s tools/game_screenshots.gd -- <fixtures.json> <output directory> [suffix] [board view]")
		quit(1)
		return
	_fixtures = JSON.parse_string(FileAccess.get_file_as_string(arguments[0]))
	_output_directory = arguments[1]
	_suffix = arguments[2] if arguments.size() > 2 else ""
	_board_view = arguments[3] if arguments.size() > 3 else "2d"
	if arguments.size() > 4 and arguments[4] == "fps":
		_steps = [_fps]
		return
	_steps = [_setup, _build, _dev_cards, _log_popup, _discard, _trade, _table_trade, _table_trade_short, _table_trade_down, _table_steal, _table_robber, _table_roads, _table_card_hover, _table_ledger, _dice_stats, _dice_before_roll, _dice_after_roll, _dice_other_turn, _bank_plain, _bank_hover, _turn_start, _game_over, _feedback_turn, _feedback_waiting, _table_seven, _table_seven_held, _settings, _trade_answers, _trade_incoming, _settings_autodecline]
	var only := OS.get_environment("SHOT_ONLY")
	if not only.is_empty():
		_steps = _steps.filter(func(step: Callable) -> bool: return only.split(",").has(str(step.get_method()).trim_prefix("_")))


func _process(delta: float) -> bool:
	if _fps_frames >= 0:
		return _measure_fps(delta)
	if _frames_left > 0:
		_frames_left -= 1
		return false
	if _frames_left == 0:
		_save()
	if _steps.is_empty():
		quit(_exit_code)
		return true
	_steps.pop_front().call()
	return false


## Vsync is off so the number shows the headroom, not the monitor rate.
func _fps() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	_build()
	_fps_frames = 0


func _measure_fps(delta: float) -> bool:
	_fps_frames += 1
	if _fps_frames <= FPS_WARMUP_FRAMES:
		return false
	_fps_time += delta
	_fps_sum += Engine.get_frames_per_second()
	_fps_count += 1
	if _fps_time < FPS_SECONDS:
		return false
	var average := float(_fps_count) / _fps_time
	print("FPS %s %s board=%s frames=%d average=%.1f engine_average=%.1f" % [RenderingServer.get_current_rendering_method(), root.get_visible_rect().size, _board_view, _fps_count, average, _fps_sum / _fps_count])
	quit(0)
	return true


func _setup() -> void:
	_show("setup", _fixtures["setup"])
	_hover_first_target()


func _build() -> void:
	_build_state("build", true)


## 3D table: roads armed with no dice thrown, so the targets are not held back by the throw.
func _table_roads() -> void:
	if _board_view == "3d":
		_build_state("table_roads", false)


## 3D table: the mouse over the second status card, which shows the pieces left beside it.
func _table_card_hover() -> void:
	if _board_view != "3d":
		return
	_build_state("table_card_hover", false)
	await process_frame
	await process_frame
	var cards := _screen.find_children("*", "PlayerStatusCard", true, false)
	var motion := InputEventMouseMotion.new()
	motion.position = (cards[1] as Control).get_global_rect().get_center()
	motion.global_position = motion.position
	Input.warp_mouse(motion.position)
	Input.parse_input_event(motion)


## 3D table, own roll due: the dice glow and the plum Roll dice button stands under the tray.
func _dice_before_roll() -> void:
	if _board_view == "3d":
		_roll_state("dice_before_roll", false, [{"type": "RollDice"}])


## 3D table, the roll just done: End turn instead.
func _dice_after_roll() -> void:
	if _board_view != "3d":
		return
	_roll_state("dice_after_roll", false, [{"type": "EndTurn"}])
	_emit_dice(3, 5)


## 3D table, another seat's turn before any roll: the tray stands empty.
func _dice_other_turn() -> void:
	if _board_view == "3d":
		_roll_state("dice_other_turn", true, [])


func _bank_plain() -> void:
	if _board_view == "3d":
		_roll_state("bank_plain", false, [{"type": "EndTurn"}])


func _bank_hover() -> void:
	if _board_view != "3d":
		return
	_roll_state("bank_hover", false, [{"type": "EndTurn"}])
	await process_frame
	await process_frame
	var board := _screen.call("board_3d") as Board3D
	var pile := board.table_hud.bank.rack.pile_of(SiResource.VALUES[1])
	var motion := InputEventMouseMotion.new()
	motion.position = board.get_global_transform_with_canvas() * board.table_controls.screen_point(pile)
	motion.global_position = motion.position
	Input.warp_mouse(motion.position)
	Input.parse_input_event(motion)


## 3D table: the own turn has just started, the banner sweeping in.
func _turn_start() -> void:
	if _board_view != "3d":
		return
	_roll_state("turn_start", false, [{"type": "RollDice"}])
	await process_frame
	await process_frame
	(_screen.get("player") as EventPlayer).turn_cue.emit(&"turn")
	_frames_left = 26


func _roll_state(key: String, other_turn: bool, legal: Array) -> void:
	var message := _middle_message()
	var view: Dictionary = message["view"]
	var own: int = message["seat"]
	view["phase"] = {"type": "Roll"} if not legal.is_empty() and legal[0]["type"] == "RollDice" else {"type": "Main"}
	view["current"] = (own + 1) % (view["players"] as Array).size() if other_turn else own
	view["own"]["hand"] = [2, 3, 1, 2, 2]
	message["legal_actions"] = legal
	_show(key, message)


func _build_state(key: String, throw_dice: bool) -> void:
	var message := _middle_message()
	var view: Dictionary = message["view"]
	view["phase"] = {"type": "Main"}
	var own: int = message["seat"]
	view["current"] = own
	view["own"]["hand"] = [2, 3, 1, 2, 2]
	view["own"]["development_cards"] = ["Knight", "Knight", "VictoryPoint"]
	view["own"]["new_development_cards"] = ["Monopoly"]
	message["legal_actions"] = _build_actions(view, own)
	message["legal_actions"].append({"type": "PlayKnight"})
	_show(key, message)
	_press_key(KEY_1)
	_hover_first_target()
	if throw_dice:
		_emit_dice(3, 5)


## The development cards of the same state; in compact mode they sit behind the "Dev N" button.
func _dev_cards() -> void:
	var hud := _screen.get_node("%Hud") as Hud
	var stack := hud.find_children("*", "Button", true, false).filter(func(node: Node) -> bool: return (node as Button).text.begins_with("Dev "))
	if not stack.is_empty() and (stack[0] as Button).is_visible_in_tree():
		(stack[0] as Button).pressed.emit()
	_name = "dev_cards"
	_frames_left = SETTLE_FRAMES


## Compact mode only: the log as a popup over the side column.
func _log_popup() -> void:
	var hud := _screen.get_node("%Hud") as Hud
	var buttons := hud.find_children("*", "Button", true, false).filter(func(node: Node) -> bool: return (node as Button).text.begins_with("Log"))
	if buttons.is_empty() or not (buttons[0] as Button).is_visible_in_tree():
		return
	(buttons[0] as Button).pressed.emit()
	_name = "log_popup"
	_frames_left = SETTLE_FRAMES


func _discard() -> void:
	var message := _middle_message()
	var view: Dictionary = message["view"]
	var own: int = message["seat"]
	var hand := [3, 2, 1, 1, 1]
	view["phase"] = {"type": "Discard", "owed": [{"seat": own, "cards": 4}, {"seat": 1, "cards": 3}]}
	view["current"] = 0
	view["own"]["hand"] = hand
	view["players"][own]["resource_count"] = 8
	message["legal_actions"] = _discards(hand, 4)
	_show("discard", message)
	_emit_dice(3, 4)


func _trade() -> void:
	var message := _middle_message()
	var view: Dictionary = message["view"]
	view["phase"] = {"type": "TradeOffered", "offer": {"offerer": 1, "give": [0, 2, 0, 0, 0], "receive": [0, 0, 0, 1, 0], "answers": [[2, false]], "addressed": null}}
	view["current"] = 1
	view["own"]["hand"] = [1, 0, 2, 3, 1]
	message["legal_actions"] = [{"type": "AcceptTrade"}, {"type": "RejectTrade"}]
	_show("trade", message)
	_emit_dice(2, 5)


## 3D table: own Main turn with the trade panel open and a bank trade built (4 clay for 1 ore).
func _table_trade() -> void:
	_trade_panel("table_trade", 4, false)


## The same with too little clay for the bank: the bank tile says what is missing.
func _table_trade_short() -> void:
	_trade_panel("table_trade_short", 2, false)


## The same state with the panel pushed down to its tab so the map shows.
func _table_trade_down() -> void:
	_trade_panel("table_trade_down", 2, true)


func _trade_panel(key: String, clay: int, pushed_down: bool) -> void:
	if _board_view != "3d":
		return
	var message := _middle_message()
	var view: Dictionary = message["view"]
	view["phase"] = {"type": "Main"}
	var own: int = message["seat"]
	view["current"] = own
	view["own"]["hand"] = [4, 3, 1, 2, 2]
	view["own"]["bank_rates"] = [4, 3, 4, 2, 4]
	message["legal_actions"] = [{"type": "EndTurn"}, {"type": "BuyDevelopmentCard"}, {"type": "BankTrade", "give": "Clay", "receive": "Ore"}]
	_show(key, message)
	_emit_dice(3, 5)
	var board := _screen.get_node("%Board") as Board3D
	board.table_hud.hand.trade_control.activated.emit()
	for click in clay:
		board.trade_panel.add_give(0)
	board.trade_panel.add_receive(4)
	if pushed_down:
		board.trade_panel.minimised = true
		board.trade_panel.refresh()
	_frames_left = TRADE_SLIDE_FRAMES


## 3D table: the robber stands on a tile and two seats can be robbed.
func _table_steal() -> void:
	if _board_view != "3d":
		return
	var message := _middle_message()
	var view: Dictionary = message["view"]
	var own: int = message["seat"]
	view["phase"] = {"type": "Steal", "tile": 0, "resume": "Main"}
	view["current"] = own
	message["legal_actions"] = [{"type": "Steal", "victim": 0}, {"type": "Steal", "victim": 2}]
	_show("table_steal", message)
	_emit_dice(4, 3)


## 3D table: every tile marked as a robber target.
func _table_robber() -> void:
	if _board_view != "3d":
		return
	var message := _middle_message()
	var view: Dictionary = message["view"]
	view["phase"] = {"type": "MoveRobber", "then_steal": true, "resume": "Main"}
	view["current"] = message["seat"]
	var actions: Array = []
	for tile in view["board"]["tiles"].size():
		actions.append({"type": "MoveRobber", "tile": tile})
	message["legal_actions"] = actions
	_show("table_robber", message)
	_hover_first_target()


## 3D table: the history popup under the book button after a few events.
func _table_ledger() -> void:
	if _board_view != "3d":
		return
	var message := _middle_message()
	var view: Dictionary = message["view"]
	view["phase"] = {"type": "Main"}
	view["current"] = message["seat"]
	message["legal_actions"] = _build_actions(view, message["seat"])
	_show("table_ledger", message)
	var hud := _screen.get_node("%Hud") as Hud
	for turn in 9:
		hud.line_logged.emit("%s rolled 2 + %d = %d" % [OWN_SEAT_NAMES[turn % 4], 1 + turn % 6, 3 + turn % 6], turn % 4)
	await process_frame
	await process_frame
	(_screen.find_child("TableCornerButtons", true, false) as TableCornerButtons).book.pressed.emit()


## 3D table: the dice popup under the chart button after a few dozen rolls spread over the seats.
func _dice_stats() -> void:
	if _board_view != "3d":
		return
	var message := _middle_message()
	var view: Dictionary = message["view"]
	view["phase"] = {"type": "Main"}
	view["current"] = message["seat"]
	message["legal_actions"] = _build_actions(view, message["seat"])
	var per_seat := [[0, 1, 2, 2, 3, 2, 2, 1, 1, 0, 0], [1, 0, 1, 2, 1, 3, 3, 1, 0, 1, 0], [0, 1, 0, 1, 2, 2, 1, 2, 1, 0, 1], [0, 0, 1, 1, 2, 1, 2, 1, 1, 1, 0]]
	for seat in (view["players"] as Array).size():
		view["players"][seat]["dice_totals"] = per_seat[seat % per_seat.size()]
	_show("dice_stats", message)
	await process_frame
	await process_frame
	(_screen.find_child("TableCornerButtons", true, false) as TableCornerButtons).chart.pressed.emit()


## Own turn: the turn banner and an error toast over the board.
func _feedback_turn() -> void:
	var message := _middle_message()
	var view: Dictionary = message["view"]
	view["phase"] = {"type": "Main"}
	view["current"] = message["seat"]
	view["own"]["hand"] = [2, 3, 1, 2, 2]
	message["legal_actions"] = _build_actions(view, message["seat"])
	_show("feedback-turn", message)
	var hud := _screen.get_node("%Hud") as Hud
	if _board_view == "3d":
		hud.notify("Not enough resources for a city", &"error")
		return
	var log := hud.get("_log") as HudEventLog
	for turn in 14:
		var rolled := SiEvent.from_dict({"type": "DiceRolled", "seat": turn % 4, "first": 2, "second": 1 + turn % 6})
		log.add_events([rolled] as Array[SiEvent], hud.names)
	hud.call("_on_turn_cue", &"turn")
	hud.toasts.push("Not enough resources for a city", &"error")
	hud.toasts.push("Rolf stole a card from you", &"alert")


## A bot's turn: the active glow, the hourglass badge and the waiting line.
func _feedback_waiting() -> void:
	var message := _middle_message()
	var view: Dictionary = message["view"]
	view["phase"] = {"type": "Main"}
	view["current"] = 1
	message["legal_actions"] = []
	_show("feedback-waiting", message)
	(_screen.get_node("%Hud") as Hud).notify("While you were away: Rolf rolled 3 + 5 = 8", &"info")


## 3D table: a rolled seven while its status bar message fades in.
func _table_seven() -> void:
	await _seven_message("table_seven", 0.12)


## 3D table: the same seven once its message has fully faded in.
func _table_seven_held() -> void:
	await _seven_message("table_seven_held", 0.7)


func _seven_message(key: String, wait_seconds: float) -> void:
	if _board_view != "3d":
		return
	var message := _middle_message()
	var view: Dictionary = message["view"]
	view["phase"] = {"type": "Main"}
	view["current"] = 1
	message["legal_actions"] = []
	_show(key, message)
	_frames_left = 1 << 30
	await create_timer(0.4).timeout
	var state := _screen.get("state") as GameState
	var event := SiEvent.from_dict({"type": "DiceRolled", "seat": 1, "first": 3, "second": 4})
	state.changed.emit([event] as Array[SiEvent])
	await create_timer(wait_seconds).timeout
	_frames_left = 0


## The settings popup under the gear button, over an own turn.
func _settings(key := "settings") -> void:
	var message := _middle_message()
	var view: Dictionary = message["view"]
	view["phase"] = {"type": "Main"}
	view["current"] = message["seat"]
	message["legal_actions"] = _build_actions(view, message["seat"])
	_show(key, message)
	# The gear button has its place only after the first layout pass.
	await process_frame
	await process_frame
	if _board_view == "3d":
		(_screen.find_child("TableCornerButtons", true, false) as TableCornerButtons).gear.pressed.emit()
		return
	_screen.call("_open_settings")


## 3D table: the own offer to everyone; Rolf accepted, Kai declined and Lin has not answered yet.
func _trade_answers() -> void:
	if _board_view != "3d":
		return
	var message := _middle_message()
	var view: Dictionary = message["view"]
	var own: int = message["seat"]
	view["current"] = own
	view["own"]["hand"] = [4, 3, 1, 2, 2]
	view["phase"] = {"type": "TradeOffered", "offer": {"offerer": own, "give": [2, 0, 0, 0, 0], "receive": [0, 0, 0, 0, 1], "answers": [[1, true], [2, false]], "addressed": null}}
	message["legal_actions"] = [{"type": "ConfirmTrade", "with": 1}, {"type": "CancelTrade"}]
	_show("trade_answers", message)
	_emit_dice(3, 5)
	_frames_left = TRADE_SLIDE_FRAMES


## 3D table: another seat's offer to the own seat, answered with Accept or Decline.
func _trade_incoming() -> void:
	if _board_view != "3d":
		return
	var message := _middle_message()
	var view: Dictionary = message["view"]
	view["current"] = 1
	view["own"]["hand"] = [1, 4, 2, 3, 1]
	view["phase"] = {"type": "TradeOffered", "offer": {"offerer": 1, "give": [0, 2, 0, 0, 0], "receive": [0, 0, 0, 1, 0], "answers": [[2, false]], "addressed": null}}
	message["legal_actions"] = [{"type": "AcceptTrade"}, {"type": "RejectTrade"}]
	_show("trade_incoming", message)
	_emit_dice(3, 5)
	_frames_left = TRADE_SLIDE_FRAMES


## The settings with "Auto-decline trade offers" switched on.
func _settings_autodecline() -> void:
	root.get_node("Settings").call("update", "auto_decline_trades", true)
	_settings("settings_autodecline")


func _game_over() -> void:
	var message := _middle_message()
	var view: Dictionary = message["view"]
	view["phase"] = {"type": "Finished", "winner": 1}
	view["current"] = 1
	view["players"][1]["points"] = view["points_to_win"]
	view["longest_road"] = 1
	message["legal_actions"] = []
	_show("game_over", message)


func _middle_message() -> Dictionary:
	return (_fixtures["middle"] as Dictionary).duplicate(true)


## The legal actions of a Main turn: roads next to the own network, a city on every own settlement, and the always-legal rest.
func _build_actions(view: Dictionary, own: int) -> Array:
	var board: Dictionary = view["board"]
	var reachable := {}
	for corner in board["buildings"].size():
		var building: Variant = board["buildings"][corner]
		if building != null and int(building["seat"]) == own:
			reachable[corner] = true
	for edge in board["edges"].size():
		if board["roads"][edge] != null and int(board["roads"][edge]) == own:
			for corner in board["edges"][edge]["corners"]:
				reachable[int(corner)] = true
	var actions: Array = [{"type": "EndTurn"}, {"type": "BuyDevelopmentCard"}]
	for edge in board["edges"].size():
		var corners: Array = board["edges"][edge]["corners"]
		if board["roads"][edge] == null and (reachable.has(int(corners[0])) or reachable.has(int(corners[1]))):
			actions.append({"type": "BuildRoad", "edge": edge})
	for corner in board["buildings"].size():
		var building: Variant = board["buildings"][corner]
		if building != null and int(building["seat"]) == own and building["kind"] == "Settlement":
			actions.append({"type": "BuildCity", "corner": corner})
	actions.append({"type": "BankTrade", "give": "Wood", "receive": "Ore"})
	return actions


## Every way to discard `count` cards out of `hand`.
func _discards(hand: Array, count: int) -> Array:
	var actions: Array = []
	for first in range(mini(hand[0], count) + 1):
		for second in range(mini(hand[1], count - first) + 1):
			for third in range(mini(hand[2], count - first - second) + 1):
				for fourth in range(mini(hand[3], count - first - second - third) + 1):
					var fifth := count - first - second - third - fourth
					if fifth <= hand[4]:
						actions.append({"type": "Discard", "resources": [first, second, third, fourth, fifth]})
	return actions


func _show(key: String, message: Dictionary) -> void:
	if _screen != null:
		_screen.free()
	_name = key
	root.get_node("Settings").set("board_view", _board_view)
	var net := root.get_node("Net")
	net.set("lobby", _lobby(int(message["seat"]), (message["view"]["players"] as Array).size()))
	message["type"] = "GameStarted"
	_screen = (load("res://scenes/game.tscn") as PackedScene).instantiate() as Control
	root.add_child(_screen)
	_screen.call("begin", SiServerMessage.from_dict(message) as SiServerMessageGameStarted)
	_frames_left = SETTLE_FRAMES


func _lobby(own_seat: int, seat_count: int) -> SiLobbyDetails:
	var seats: Array = []
	for seat in seat_count:
		if seat == own_seat:
			seats.append({"type": "Human", "user": {"id": "me", "name": OWN_SEAT_NAMES[seat], "kind": "Guest"}})
		else:
			seats.append({"type": "Bot", "difficulty": "Heuristic"})
	var owner := {"id": "me", "name": OWN_SEAT_NAMES[own_seat], "kind": "Guest"}
	var info := {"id": 1, "name": "Screenshots", "owner": owner, "has_password": false, "started": true, "points_to_win": 10, "bot_difficulty": "Heuristic"}
	return SiLobbyDetails.from_dict({"info": info, "seats": seats})


## Feeds a roll through the state's own signal, as an update from the server would.
func _emit_dice(first: int, second: int) -> void:
	var state := _screen.get("state") as GameState
	var event := SiEvent.from_dict({"type": "DiceRolled", "seat": 0, "first": first, "second": second})
	state.changed.emit([event] as Array[SiEvent])
	_frames_left = THROW_FRAMES


func _press_key(keycode: Key) -> void:
	for pressed in [true, false]:
		var key := InputEventKey.new()
		key.keycode = keycode
		key.pressed = pressed
		root.push_input(key)


func _hover_first_target() -> void:
	var board := _screen.get_node("%Board") as BoardView
	# Hover waits one frame: the board is only sized after the first layout pass.
	await process_frame
	await process_frame
	var targets := board.targets()
	if targets.is_empty():
		return
	var target := targets[targets.size() / 2]
	var motion := InputEventMouseMotion.new()
	motion.position = board.screen_point(target)
	motion.global_position = motion.position
	root.push_input(motion)


func _save() -> void:
	var path := _output_directory.path_join("%s%s.png" % [_name, _suffix])
	var error := root.get_viewport().get_texture().get_image().save_png(path)
	print("saved %s (%d)" % [path, error])
	if error != OK:
		push_error("game_screenshots: saving %s failed (%d)" % [path, error])
		_exit_code = 1
	_frames_left = -1
