extends SceneTree
## Runs inside a copy of the game project: the player status cards of the 3D table. Checks that the own card comes
## first and the others follow in seat order, that every card shows the values of the shown view (points toward the win,
## hand, development cards, knights, pieces, awards, status), that only the own card carries a Roll dice or End
## turn button, shown only while that action is legal, and sending it when pressed, and that the column fits a 1280x720 window.
## Usage: godot --headless --path <copy of client/godot> -s status_cards_test.gd -- <fixtures.json>

var _fixtures: Dictionary = {}
var _started := false
var _nodes: Array[Node] = []
var _player: EventPlayer = null
var _client: SiRecordingClient = null


func _init() -> void:
	var text := FileAccess.get_file_as_string(SiTestSupport.argument(0))
	_fixtures = JSON.parse_string(text) if not text.is_empty() else {}


func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	root.size = Vector2i(1280, 720)
	if _fixtures.is_empty():
		return _finish("missing fixtures")
	_run()
	return false


func _run() -> void:
	var failure := ""
	for check: Callable in [_order_failure, _values_failure, _status_failure, _turn_button_failure, _click_failure, _fit_failure, _refresh_failure]:
		if failure.is_empty():
			failure = await check.call()
	_finish(failure)


func _finish(failure: String) -> bool:
	for node in _nodes:
		node.free()
	if failure.is_empty():
		SiTestSupport.finish(self, 0, "STATUS_CARDS_OK")
	else:
		SiTestSupport.finish(self, 1, "STATUS_CARDS_FAILED %s" % failure)
	return true


func _order_failure() -> String:
	for own in 4:
		var column := await _column(_message(own))
		var seats: Array[int] = []
		for card: PlayerStatusCard in column.get_children():
			seats.append(card.seat)
		var expected: Array[int] = [own, (own + 1) % 4, (own + 2) % 4, (own + 3) % 4]
		if seats != expected:
			return "own seat %d: cards are in the order %s, expected %s" % [own, seats, expected]
	return ""


func _values_failure() -> String:
	var message := _message(2)
	message["view"]["longest_road"] = 1
	message["view"]["largest_army"] = 3
	var players: Array = message["view"]["players"]
	players[1]["resource_count"] = 9
	players[0]["points"] = 5
	players[1]["points"] = 7
	players[2]["points"] = 5
	players[3]["points"] = 2
	players[3]["development_card_count"] = 4
	players[3]["knights_played"] = 3
	var column := await _column(message)
	for card: PlayerStatusCard in column.get_children():
		var failure := _card_failure(card, _player.shown_view)
		if not failure.is_empty():
			return failure
	return ""


func _card_failure(card: PlayerStatusCard, view: SiPlayerView) -> String:
	var player := view.players[card.seat]
	var expected := {
		"Points": str(player.points),
		"Hand": str(player.resource_count),
		"Dev": str(player.development_card_count),
		"Knights": str(player.knights_played),
		"Roads": str(player.roads_left),
		"Towns": str(player.settlements_left),
		"Cities": str(player.cities_left),
	}
	for key: String in expected:
		var node := card.find_child(key, true, false)
		var shown := (node as Label).text if node is Label else (node as HudStatIcon).count_text()
		if shown != expected[key]:
			return "seat %d shows '%s' for %s, expected '%s'" % [card.seat, shown, key, expected[key]]
	var tooltips := {
		"Dev": "Development cards: %d" % player.development_card_count,
		"Knights": "Knights played: %d" % player.knights_played,
		"Points": "%d victory points, %d to win" % [player.points, view.points_to_win],
	}
	for key: String in tooltips:
		if (card.find_child(key, true, false) as Control).tooltip_text != tooltips[key]:
			return "seat %d tooltip of %s is '%s'" % [card.seat, key, (card.find_child(key, true, false) as Control).tooltip_text]
	return _awards_failure(card) + _rank_failure(card, view)


func _awards_failure(card: PlayerStatusCard) -> String:
	var holders := {"AwardRoad": 1, "AwardArmy": 3}
	var titles := {"AwardRoad": "Longest road", "AwardArmy": "Largest army"}
	for key: String in holders:
		var icon := card.find_child(key, true, false) as HudStatIcon
		var held: bool = holders[key] == card.seat
		var wanted := "%s: %s" % [titles[key], "held" if held else "not held"]
		if icon.held != held or not icon.tooltip_text.begins_with(wanted):
			return "seat %d award %s held=%s tooltip '%s', expected '%s'" % [card.seat, key, icon.held, icon.tooltip_text, wanted]
	return ""


## Ties share the best rank, so the expected rank comes from the view itself.
func _rank_failure(card: PlayerStatusCard, view: SiPlayerView) -> String:
	var better := 0
	for other in view.players:
		if other.points > view.players[card.seat].points:
			better += 1
	var wanted: String = ["1st", "2nd", "3rd", "4th"][better]
	var shown := (card.find_child("Rank", true, false) as Label).text
	if shown != wanted:
		return "seat %d shows rank '%s', expected '%s'" % [card.seat, shown, wanted]
	return ""


func _status_failure() -> String:
	var message := _message(0)
	message["view"]["current"] = 1
	message["view"]["phase"] = {"type": "TradeOffered", "offer": {"offerer": 1, "give": [0, 2, 0, 0, 0], "receive": [0, 0, 0, 1, 0], "answers": [[2, false]], "addressed": null}}
	var column := await _column(message)
	var expected := {0: "", 1: "offering a trade", 2: "", 3: ""}
	for card: PlayerStatusCard in column.get_children():
		var status := card.find_child("Status", true, false) as Label
		var shown := status.text if status.visible else ""
		if shown != expected[card.seat]:
			return "seat %d shows status '%s', expected '%s'" % [card.seat, shown, expected[card.seat]]
	for card: PlayerStatusCard in column.get_children():
		var status := card.find_child("Status", true, false) as Label
		var needed := status.get_theme_font("font").get_string_size(status.text, HORIZONTAL_ALIGNMENT_LEFT, -1, status.get_theme_font_size("font_size")).x
		if status.visible and needed > status.size.x:
			return "seat %d status '%s' needs %.0f px of %.0f" % [card.seat, status.text, needed, status.size.x]
	var badges := {0: "Waiting", 1: "", 2: "Declined", 3: "Waiting"}
	for card: PlayerStatusCard in column.get_children():
		var badge := card.find_child("Answer", true, false) as Control
		var shown_badge := (badge.get_child(0) as Label).text if badge.visible else ""
		if shown_badge != badges[card.seat]:
			return "seat %d shows answer badge '%s', expected '%s'" % [card.seat, shown_badge, badges[card.seat]]
	column = await _column(_message(0))
	for card: PlayerStatusCard in column.get_children():
		if (card.find_child("Answer", true, false) as Control).visible:
			return "seat %d keeps its answer badge after the offer closed" % card.seat
	column = await _column(_message(0))
	var own_status := (column.get_child(0).find_child("Status", true, false) as Label).text
	if own_status != "your turn":
		return "the own seat on the move shows '%s'" % own_status
	return ""


func _turn_button_failure() -> String:
	var cases := [[[], ""], [[{"type": "EndTurn"}], "End turn"], [[{"type": "RollDice"}], "Roll dice"]]
	for entry: Array in cases:
		var message := _message(1)
		message["legal_actions"] = entry[0]
		var column := await _column(message)
		for card: PlayerStatusCard in column.get_children():
			var wanted: String = entry[1] if card.seat == 1 else ""
			var shown := card.turn_button.text if card.turn_button.visible else ""
			if shown != wanted:
				return "seat %d shows the turn button '%s' for legal %s, expected '%s'" % [card.seat, shown, entry[0], wanted]
	var message := _message(1)
	message["legal_actions"] = [{"type": "EndTurn"}]
	var own := (await _column(message)).get_child(0) as PlayerStatusCard
	own.turn_button.pressed.emit()
	if _client.sent.size() != 1 or not _client.sent[0] is SiActionEndTurn:
		return "pressing End turn sent %s" % [_client.sent]
	return ""


## A click on the centre of the own turn button right after a refresh presses it, in each state and when the
## refresh changes the state (the card changes its height between Roll dice and End turn).
func _click_failure() -> String:
	var message := _message(1)
	message["legal_actions"] = [{"type": "EndTurn"}]
	var column := await _column(message)
	var own := column.get_child(0) as PlayerStatusCard
	var states: Array[Script] = [SiActionRollDice, SiActionEndTurn, SiActionRollDice, SiActionEndTurn, SiActionEndTurn, SiActionRollDice]
	var pressed := [0]
	own.turn_button.pressed.connect(func() -> void: pressed[0] += 1)
	for script in states:
		var action := script.new() as SiAction
		_player.shown_legal_actions = [action]
		column.refresh()
		var before: int = pressed[0]
		var point := own.turn_button.get_global_rect().get_center()
		_click(point)
		if pressed[0] != before + 1:
			return "a click at %s right after a refresh to '%s' did not press the button (rect %s)" % [point, own.turn_button.text, own.turn_button.get_global_rect()]
		await process_frame
	return ""


## Pushes the click in window coordinates, as the stretch mode of the project scales the canvas into the window.
func _click(canvas_point: Vector2) -> void:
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


func _fit_failure() -> String:
	var message := _message(0)
	message["legal_actions"] = [{"type": "EndTurn"}]
	var column := await _column(message)
	if column.size.y > 720.0 - 16.0 or column.size.x > 1280.0 * 0.25:
		return "the column is %s in a window of 1280x720" % column.size
	return ""


## The `middle` fixture seen from seat `own`, on the move.
func _message(own: int) -> Dictionary:
	var message: Dictionary = (_fixtures["middle"] as Dictionary).duplicate(true)
	message["seat"] = own
	message["view"]["own"]["seat"] = own
	message["view"]["phase"] = {"type": "Main"}
	message["view"]["current"] = own
	message["legal_actions"] = []
	return message


## A refresh that changes nothing keeps the breathing glow of the seat on the move running (a restart jumps its
## alpha back to full, a visible blink) and rebuilds no icon.
func _refresh_failure() -> String:
	var column := await _column(_message(1))
	_player.speed_factor = 1.0
	column.refresh()
	var active: PlayerStatusCard = null
	for card: PlayerStatusCard in column.get_children():
		if card.has_meta(HudGlow.GLOW_META):
			active = card
	if active == null:
		return "no status card breathes for the seat on the move"
	var tween: Variant = active.get_meta(HudGlow.GLOW_META)
	var nodes := active.find_children("*", "", true, false).size()
	column.refresh()
	column.refresh()
	if active.get_meta(HudGlow.GLOW_META) != tween:
		return "a refresh with the same values restarted the breathing glow of the active card"
	if active.find_children("*", "", true, false).size() != nodes:
		return "a refresh with the same values rebuilt nodes of a status card"
	return ""


func _column(message: Dictionary) -> PlayerStatusCards:
	var started := SiServerMessage.from_dict(message) as SiServerMessageGameStarted
	var client := SiRecordingClient.new()
	_client = client
	_player = EventPlayer.new()
	_player.speed_factor = 0.0
	_nodes.append(client)
	_nodes.append(_player)
	root.add_child(_player)
	_player.bind(GameState.new(client, started))
	var column := PlayerStatusCards.new()
	_nodes.append(column)
	root.add_child(column)
	column.bind(_player, SeatNames.new())
	await process_frame
	await process_frame
	return column
