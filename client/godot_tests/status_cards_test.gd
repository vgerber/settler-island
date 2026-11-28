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
	for check: Callable in [_order_failure, _values_failure, _status_failure, _turn_button_failure, _fit_failure]:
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
		"Points": "%d / %d" % [player.points, view.points_to_win],
		"Hand": "%d cards" % player.resource_count,
		"Dev": "dev %d" % player.development_card_count,
		"Knights": "knights %d" % player.knights_played,
		"Pieces": "roads %d  towns %d  cities %d" % [player.roads_left, player.settlements_left, player.cities_left],
	}
	for key: String in expected:
		var shown := (card.find_child(key, true, false) as Label).text
		if shown != expected[key]:
			return "seat %d shows '%s' for %s, expected '%s'" % [card.seat, shown, key, expected[key]]
	var awards := card.find_child("Awards", true, false) as Label
	var expected_awards := ("Longest road" if card.seat == 1 else "") + ("Largest army" if card.seat == 3 else "")
	if awards.text.replace("  ", "") != expected_awards or awards.visible != (not expected_awards.is_empty()):
		return "seat %d shows awards '%s', expected '%s'" % [card.seat, awards.text, expected_awards]
	var bar := card.find_children("*", "HudProgressBar", true, false)[0] as HudProgressBar
	if absf(bar.fraction - float(player.points) / view.points_to_win) > 0.001:
		return "seat %d fills its bar %.2f for %d of %d points" % [card.seat, bar.fraction, player.points, view.points_to_win]
	return ""


func _status_failure() -> String:
	var message := _message(0)
	message["view"]["current"] = 1
	message["view"]["phase"] = {"type": "TradeOffered", "offer": {"offerer": 1, "give": [0, 2, 0, 0, 0], "receive": [0, 0, 0, 1, 0], "answers": [[2, false]], "addressed": null}}
	var column := await _column(message)
	var expected := {0: "answering trade", 1: "offering a trade", 2: "", 3: "answering trade"}
	for card: PlayerStatusCard in column.get_children():
		var status := card.find_child("Status", true, false) as Label
		var shown := status.text if status.visible else ""
		if shown != expected[card.seat]:
			return "seat %d shows status '%s', expected '%s'" % [card.seat, shown, expected[card.seat]]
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
