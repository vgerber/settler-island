extends SceneTree
## Renders the game screen in the states the HUD design is judged on and saves one PNG each:
## Setup placement, own Main turn with build mode armed, a 7 with discard, a player trade offer, game over.
## The states derive from the two board fixtures of settler_island_client_generator/tests/godot.rs
## (server/target/tmp/godot-board-fixtures.json); the view is edited, not simulated, so only the look is real.
## With a fourth argument `fps` it renders only the build state and prints the average frame rate over
## `FPS_SECONDS` after a warm-up of `FPS_WARMUP_FRAMES`, instead of saving pictures.
## Needs a window. Quits by itself.
## Usage: godot --path game --resolution 1600x900 --position 200,200 -s tools/game_screenshots.gd -- <fixtures.json> <output directory> [suffix] [fps]

const SETTLE_FRAMES := 12
## A throw takes 700 ms; the picture waits for the dice to rest.
const THROW_FRAMES := 80
## The trade mat's slide takes under half a second.
const TRADE_SLIDE_FRAMES := 60
const FPS_WARMUP_FRAMES := 120
const FPS_SECONDS := 5.0
const OWN_SEAT_NAMES := ["Mira", "Rolf", "Kai", "Lin", "Ada", "Noor"]

var _fixtures: Dictionary = {}
var _output_directory := ""
var _suffix := ""
var _steps: Array[Callable] = []
## The game screen, untyped: `GameScreen` uses the `Net` autoload, which a -s script cannot name.
var _screen: Control = null
var _name := ""
## Seat 1 is a human, so its clock survives the lobby check.
var _second_human := false
var _frames_left := -1
var _exit_code := 0
var _fps_frames := -1
var _fps_time := 0.0
var _fps_sum := 0.0
var _fps_count := 0


func _init() -> void:
	var arguments := OS.get_cmdline_user_args()
	if arguments.size() < 2:
		push_error("usage: -s tools/game_screenshots.gd -- <fixtures.json> <output directory> [suffix]")
		quit(1)
		return
	_fixtures = JSON.parse_string(FileAccess.get_file_as_string(arguments[0]))
	_output_directory = arguments[1]
	_suffix = arguments[2] if arguments.size() > 2 else ""
	if arguments.size() > 3 and arguments[3] == "fps":
		_steps = [_fps]
		return
	_steps = [_setup, _build, _discard, _discard_chosen, _trade, _table_trade, _table_trade_short, _table_trade_down, _table_steal, _table_robber, _table_roads, _table_card_hover, _table_ledger, _dice_stats, _dice_before_roll, _dice_after_roll, _dice_other_turn, _bank_plain, _bank_hover, _turn_start, _game_over, _feedback_turn, _feedback_waiting, _table_seven, _table_seven_held, _settings, _clock_own, _clock_urgent, _clock_other, _clock_discard, _trade_answers, _trade_declined, _trade_edit, _trade_incoming, _rule_options, _six_build_turn, _six_partner_tag, _six_build_trade]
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
	print("FPS %s %s frames=%d average=%.1f engine_average=%.1f" % [RenderingServer.get_current_rendering_method(), root.get_visible_rect().size, _fps_count, average, _fps_sum / _fps_count])
	quit(0)
	return true


func _setup() -> void:
	_show("setup", _fixtures["setup"])
	_hover_first_target()


func _build() -> void:
	_build_state("build", true)


## Roads armed with no dice thrown, so the targets are not held back by the throw.
func _table_roads() -> void:
	_build_state("table_roads", false)


## The mouse over the second status card, which shows the pieces left beside it.
func _table_card_hover() -> void:
	_build_state("table_card_hover", false)
	await process_frame
	await process_frame
	var cards := _screen.find_children("*", "PlayerStatusCard", true, false)
	var motion := InputEventMouseMotion.new()
	motion.position = (cards[1] as Control).get_global_rect().get_center()
	motion.global_position = motion.position
	Input.warp_mouse(motion.position)
	Input.parse_input_event(motion)


## Own roll due: the dice glow and the plum Roll dice button stands under the tray.
func _dice_before_roll() -> void:
	_roll_state("dice_before_roll", false, [{"type": "RollDice"}])


## The roll just done: End turn instead.
func _dice_after_roll() -> void:
	_roll_state("dice_after_roll", false, [{"type": "EndTurn"}])
	_emit_dice(3, 5)


## Another seat's turn before any roll: the tray stands empty.
func _dice_other_turn() -> void:
	_roll_state("dice_other_turn", true, [])


func _bank_plain() -> void:
	_roll_state("bank_plain", false, [{"type": "EndTurn"}])


func _bank_hover() -> void:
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


## The own turn has just started, the banner sweeping in.
func _turn_start() -> void:
	_roll_state("turn_start", false, [{"type": "RollDice"}])
	await process_frame
	await process_frame
	(_screen.get("player") as EventPlayer).turn_cue.emit(&"turn")
	_frames_left = 26


## Even dice and harbour master on: "N cards left" by the dice tray and the award on the status card of seat 1.
func _rule_options() -> void:
	var message := _middle_message()
	var view: Dictionary = message["view"]
	view["phase"] = {"type": "Roll"}
	view["current"] = message["seat"]
	view["rules"] = {"even_dice": true, "harbour_master": true, "newcomer_shelter": false}
	view["dice_deck_left"] = 17
	view["harbour_master"] = 1
	message["legal_actions"] = [{"type": "RollDice"}]
	_show("rule_options", message)


## Six seats, the own seat on its build turn: the prompt with its reason and clock, "End build turn".
func _six_build_turn() -> void:
	_six_seat_state("six_build_turn", true, true)


## Six seats, the seat three places before the own one on the move: the own card says "builds next".
func _six_partner_tag() -> void:
	_six_seat_state("six_partner_tag", false, false)


## The own build turn with the trade panel open: no partner chips, the bank only.
func _six_build_trade() -> void:
	_six_seat_state("six_build_trade", true, true)
	await process_frame
	await process_frame
	var board := _screen.get_node("%Board") as Board3D
	board.table_hud.hand.trade_control.activated.emit()
	_frames_left = TRADE_SLIDE_FRAMES


## The middle fixture as a six-seat game: two players copied from the last, the own seat on the move or its partner seat.
func _six_seat_state(key: String, build_turn: bool, own_moves: bool) -> void:
	var message := _middle_message()
	var view: Dictionary = message["view"]
	var players: Array = view["players"]
	while players.size() < 6:
		var copy: Dictionary = (players.back() as Dictionary).duplicate(true)
		copy["seat"] = players.size()
		players.append(copy)
	view["partner_turn"] = build_turn
	view["phase"] = {"type": "Main"}
	var own: int = message["seat"]
	var current_seat := own if own_moves else (own + 3) % 6
	view["current"] = current_seat
	view["own"]["hand"] = [4, 3, 1, 2, 2]
	view["own"]["bank_rates"] = [4, 3, 4, 2, 4]
	message["legal_actions"] = [{"type": "EndTurn"}, {"type": "BankTrade", "give": [4, 0, 0, 0, 0], "receive": [0, 0, 0, 0, 1]}] if own_moves else []
	message["clocks"] = [{"seat": current_seat, "kind": "Turn", "remaining_ms": 41000}]
	_show(key, message)


func _roll_state(key: String, other_turn: bool, legal: Array, clocks: Array = []) -> void:
	var message := _middle_message()
	var view: Dictionary = message["view"]
	var own: int = message["seat"]
	view["phase"] = {"type": "Roll"} if not legal.is_empty() and legal[0]["type"] == "RollDice" else {"type": "Main"}
	view["current"] = (own + 1) % (view["players"] as Array).size() if other_turn else own
	view["own"]["hand"] = [2, 3, 1, 2, 2]
	message["legal_actions"] = legal
	for clock: Dictionary in clocks:
		clock["seat"] = own if clock["seat"] == 0 else clock["seat"]
	if other_turn and _second_human:
		view["current"] = 1
	message["clocks"] = clocks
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


## The own turn with 62 s left on the clock: the countdown on the button and the status card.
func _clock_own() -> void:
	_second_human = true
	_roll_state("clock_own", false, [{"type": "EndTurn"}], [{"seat": 0, "remaining_ms": 62000, "kind": "Turn"}])


## The last seconds: the bar and the button turn danger red.
func _clock_urgent() -> void:
	_second_human = true
	_roll_state("clock_urgent", false, [{"type": "EndTurn"}], [{"seat": 0, "remaining_ms": 7500, "kind": "Turn"}])


## Another human's turn: their status card carries the clock.
func _clock_other() -> void:
	_second_human = true
	_roll_state("clock_other", true, [], [{"seat": 1, "remaining_ms": 41000, "kind": "Turn"}])


func _clock_discard() -> void:
	_second_human = true
	_discard(true)
	_name = "clock_discard"


func _discard(with_clock: bool = false) -> void:
	var message := _middle_message()
	var view: Dictionary = message["view"]
	var own: int = message["seat"]
	var hand := [3, 2, 1, 1, 1]
	view["phase"] = {"type": "Discard", "owed": [{"seat": own, "cards": 4}, {"seat": 1, "cards": 3}]}
	view["current"] = 0
	view["own"]["hand"] = hand
	view["players"][own]["resource_count"] = 8
	message["legal_actions"] = _discards(hand, 4)
	message["clocks"] = [{"seat": own, "remaining_ms": 24000, "kind": "Side"}] if with_clock else []
	_show("discard", message)
	_emit_dice(3, 4)


## The same discard with two cards of Clay and one of Wood picked on the tray.
func _discard_chosen() -> void:
	_discard()
	await process_frame
	await process_frame
	var board := _screen.get_node("%Board") as Board3D
	var hand := board.table_hud.hand
	for resource in ["Clay", "Clay", "Wood"]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = true
		click.position = board.table_controls.screen_point(hand.stack_control(resource))
		board._gui_input(click)
	_name = "discard_chosen"
	_frames_left = THROW_FRAMES


func _trade() -> void:
	var message := _middle_message()
	var view: Dictionary = message["view"]
	view["phase"] = {"type": "TradeOffered", "offer": {"offerer": 1, "give": [0, 2, 0, 0, 0], "receive": [0, 0, 0, 1, 0], "answers": [[2, false]], "addressed": null}}
	view["current"] = 1
	view["own"]["hand"] = [1, 0, 2, 3, 1]
	message["legal_actions"] = [{"type": "AcceptTrade"}, {"type": "RejectTrade"}]
	_show("trade", message)
	_emit_dice(2, 5)


## Own Main turn with the trade panel open and a bank trade built (4 clay for 1 ore).
func _table_trade() -> void:
	_trade_panel("table_trade", 4, false)


## The same with too little clay for the bank: the bank tile says what is missing.
func _table_trade_short() -> void:
	_trade_panel("table_trade_short", 2, false)


## The same state with the panel pushed down to its tab so the map shows.
func _table_trade_down() -> void:
	_trade_panel("table_trade_down", 2, true)


func _trade_panel(key: String, clay: int, pushed_down: bool) -> void:
	var message := _middle_message()
	var view: Dictionary = message["view"]
	view["phase"] = {"type": "Main"}
	var own: int = message["seat"]
	view["current"] = own
	view["own"]["hand"] = [4, 3, 1, 2, 2]
	view["own"]["bank_rates"] = [4, 3, 4, 2, 4]
	message["legal_actions"] = [{"type": "EndTurn"}, {"type": "BuyDevelopmentCard"}, {"type": "BankTrade", "give": [4, 0, 0, 0, 0], "receive": [0, 0, 0, 0, 1]}]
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


## The robber stands on a tile and two seats can be robbed.
func _table_steal() -> void:
	var message := _middle_message()
	var view: Dictionary = message["view"]
	var own: int = message["seat"]
	view["phase"] = {"type": "Steal", "tile": 0, "resume": "Main"}
	view["current"] = own
	message["legal_actions"] = [{"type": "Steal", "victim": 0}, {"type": "Steal", "victim": 2}]
	_show("table_steal", message)
	_emit_dice(4, 3)


## Every tile marked as a robber target.
func _table_robber() -> void:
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


## The history popup under the book button after a few events.
func _table_ledger() -> void:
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


## The dice popup under the chart button after a few dozen rolls spread over the seats.
func _dice_stats() -> void:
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
	hud.notify("Not enough resources for a city", &"error")


## A bot's turn: the active glow, the hourglass badge and the waiting line.
func _feedback_waiting() -> void:
	var message := _middle_message()
	var view: Dictionary = message["view"]
	view["phase"] = {"type": "Main"}
	view["current"] = 1
	message["legal_actions"] = []
	_show("feedback-waiting", message)
	(_screen.get_node("%Hud") as Hud).notify("While you were away: Rolf rolled 3 + 5 = 8", &"info")


## A rolled seven while its status bar message fades in.
func _table_seven() -> void:
	await _seven_message("table_seven", 0.12)


## The same seven once its message has fully faded in.
func _table_seven_held() -> void:
	await _seven_message("table_seven_held", 0.7)


func _seven_message(key: String, wait_seconds: float) -> void:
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
	(_screen.find_child("TableCornerButtons", true, false) as TableCornerButtons).gear.pressed.emit()


## The own offer to everyone; Rolf accepted, Kai declined and Lin has not answered yet.
func _trade_answers() -> void:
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


## The own offer after two declines, still locked as it was sent.
func _trade_declined() -> void:
	_declined_offer("trade_declined")


## The same offer with one more clay given: the draft that asks again.
func _trade_edit() -> void:
	_declined_offer("trade_edit")
	var board := _screen.get_node("%Board") as Board3D
	board.trade_panel.add_give(0)


func _declined_offer(key: String) -> void:
	var message := _middle_message()
	var view: Dictionary = message["view"]
	var own: int = message["seat"]
	view["current"] = own
	view["own"]["hand"] = [4, 3, 1, 2, 2]
	view["phase"] = {"type": "TradeOffered", "offer": {"offerer": own, "give": [2, 0, 0, 0, 0], "receive": [0, 0, 0, 0, 1], "answers": [[1, false], [2, false]], "addressed": null}}
	message["legal_actions"] = [{"type": "CancelTrade"}]
	_show(key, message)
	_emit_dice(3, 5)
	_frames_left = TRADE_SLIDE_FRAMES


## Another seat's offer to the own seat, answered with Accept or Decline.
func _trade_incoming() -> void:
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
	actions.append({"type": "BankTrade", "give": [0, 4, 0, 0, 0], "receive": [0, 0, 0, 0, 1]})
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
		if seat == own_seat or (_second_human and seat == 1):
			seats.append({"type": "Human", "user": {"id": "me" if seat == own_seat else "user%d" % seat, "name": OWN_SEAT_NAMES[seat], "kind": "Guest"}})
		else:
			seats.append({"type": "Bot", "difficulty": "Heuristic"})
	var owner := {"id": "me", "name": OWN_SEAT_NAMES[own_seat], "kind": "Guest"}
	var info := {"id": 1, "name": "Screenshots", "owner": owner, "has_password": false, "started": true, "points_to_win": 10, "bot_difficulty": "Heuristic", "away_policy": "BotTakesOver", "turn_seconds": 90, "rules": {}}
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
	var board := _screen.get_node("%Board") as Board3D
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
