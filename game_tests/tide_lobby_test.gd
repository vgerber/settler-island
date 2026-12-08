extends SceneTree
## Runs inside a copy of the game project: the one Game row of the create-lobby form lists the base game, the three maps and
## Tide and Watchfires, each entry sends exactly one (scenario, ruleset) pair with its seat limit, points and hint, the
## server's TideModeDisabled refusal shows inline in the form, and the lobby table and room show one game name.
## Usage: godot --headless --path <copy of game> -s tide_lobby_test.gd

var _started := false
var _client: SiRecordingClient = null
var _screen: Control = null


func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	root.size = Vector2i(1280, 720)
	_run()
	return false


func _run() -> void:
	_client = SiRecordingClient.new()
	var original: SiClient = root.get_node("Net").client
	root.get_node("Net").client = _client
	_screen = load("res://scenes/lobby_browser.tscn").instantiate()
	root.add_child(_screen)
	await process_frame
	var failure := ""
	for check: Callable in [_default_failure, _entries_failure, _tide_failure, _error_failure, _row_failure, _room_failure]:
		failure = await check.call()
		if not failure.is_empty():
			break
	root.get_node("Net").client = original
	_screen.free()
	_client.free()
	if failure.is_empty():
		SiTestSupport.finish(self, 0, "TIDE_LOBBY_OK")
	else:
		SiTestSupport.finish(self, 1, "TIDE_LOBBY_FAILED %s" % failure)


func _named(node_name: String) -> Node:
	return _screen.find_child(node_name, true, false)


func _last_created() -> SiClientMessageCreateLobby:
	for index in range(_client.messages.size() - 1, -1, -1):
		if _client.messages[index] is SiClientMessageCreateLobby:
			return _client.messages[index]
	return null


func _create() -> int:
	var before := _client.messages.size()
	(_named("CreateButton") as Button).pressed.emit()
	return _client.messages.size() - before


func _choose(option_name: String, index: int) -> void:
	var option := _named(option_name) as OptionButton
	option.select(index)
	option.item_selected.emit(index)


func _default_failure() -> String:
	_create()
	var created := _last_created()
	if created.ruleset != null or created.scenario != null:
		return "a form left alone sends ruleset %s, scenario %s" % [created.ruleset, created.scenario]
	if _named("RulesetOption") != null or _named("ScenarioOption") != null:
		return "the form still has a separate Mode or Map choice"
	var option := _named("GameOption") as OptionButton
	var names := ["Classic island", "Outer Reefs", "Misty Reach", "Scattered Isles", "Tide and Watchfires"]
	if option.item_count != names.size():
		return "the Game row lists %d entries" % option.item_count
	for index in names.size():
		if option.get_item_text(index) != names[index]:
			return "Game entry %d is '%s'" % [index, option.get_item_text(index)]
	if int((_named("PointsSpin") as SpinBox).value) != SiLimits.DEFAULT_POINTS_TO_WIN:
		return "the classic default is not %d points" % SiLimits.DEFAULT_POINTS_TO_WIN
	return ""


## Every entry sends its own pair, sets seats and points, and shows one hint.
func _entries_failure() -> String:
	var expected := [
		[null, null, 14, 10], [SiScenario.OUTER_REEFS, null, 4, 13], [SiScenario.MISTY_REACH, null, 4, 13],
		[SiScenario.SCATTERED_ISLES, null, 4, 14], [null, SiRuleset.TIDE_AND_WATCHFIRES, 6, 13],
	]
	var seats := _named("SeatsOption") as OptionButton
	var hint := _named("GameHint") as Label
	var hints := {}
	for index in expected.size():
		_choose("GameOption", index)
		var want: Array = expected[index]
		if hints.has(hint.text) or hint.text.is_empty():
			return "entry %d shows a repeated or empty hint '%s'" % [index, hint.text]
		hints[hint.text] = true
		if int((_named("PointsSpin") as SpinBox).value) != want[3]:
			return "entry %d sets %d points" % [index, int((_named("PointsSpin") as SpinBox).value)]
		seats.select(0)
		_create()
		var created := _last_created()
		if created.scenario != want[0] or created.ruleset != want[1] or created.seats != minf(want[2], SiLimits.MAX_SEATS):
			return "entry %d sends scenario %s, ruleset %s, %s seats" % [index, created.scenario, created.ruleset, created.seats]
	_choose("GameOption", 0)
	return ""


func _tide_failure() -> String:
	_choose("GameOption", 4)
	if (_named("GameHint") as Label).text != TideText.RULESET_HINTS[SiRuleset.TIDE_AND_WATCHFIRES]:
		return "the mode shows hint '%s'" % (_named("GameHint") as Label).text
	_create()
	var created := _last_created()
	if created.ruleset != SiRuleset.TIDE_AND_WATCHFIRES or created.scenario != null or int(created.points_to_win) != 13:
		return "the mode sends ruleset %s, scenario %s, %s points" % [created.ruleset, created.scenario, created.points_to_win]
	_choose("GameOption", 1)
	if (_named("SeatsOption") as OptionButton).item_count != 2:
		return "a map after the mode keeps %d seat choices" % (_named("SeatsOption") as OptionButton).item_count
	_choose("GameOption", 0)
	return ""


func _error_failure() -> String:
	_choose("GameOption", 4)
	_create()
	var request := _client.messages.size()
	var refusal := SiServerMessageError.from_dict({"request_id": request, "message": "tide mode is off", "code": {"type": "TideModeDisabled"}})
	if not _screen.call("answers_create", refusal):
		return "the form does not own the TideModeDisabled refusal, so the app would show a notice"
	_client.error_received.emit(refusal)
	var problem := _named("CreateProblemLabel") as Label
	if not problem.visible or problem.text != ErrorText.sentence(refusal.code) or problem.text.find("Tide and Watchfires") < 0:
		return "the refusal shows '%s' (visible %s)" % [problem.text, problem.visible]
	if problem.theme_type_variation != &"DangerNote":
		return "the refusal is not in the danger note style"
	_choose("GameOption", 0)
	return ""


func _lobby(id: int, extra: Dictionary) -> Dictionary:
	var info := {
		"id": id, "name": "Table %d" % id, "owner": {"id": "u%d" % id, "name": "Owner%d" % id, "kind": "Guest"}, "has_password": false,
		"started": false, "points_to_win": 10, "bot_difficulty": "Heuristic", "away_policy": "BotTakesOver", "turn_seconds": 0,
		"rules": {"even_dice": false, "harbour_master": false, "newcomer_shelter": false},
	}
	info.merge(extra, true)
	return {"info": info, "seats": 4, "open_seats": 1, "bots": 0}


func _row_failure() -> String:
	var lobbies := [_lobby(1, {}), _lobby(2, {"ruleset": "TideAndWatchfires", "points_to_win": 13}), _lobby(3, {"scenario": "OuterReefs", "points_to_win": 13})]
	_client.lobbies_received.emit(SiServerMessageLobbies.from_dict({"request_id": 1, "page": 0, "total": 3, "lobbies": lobbies}))
	await process_frame
	var plain := _named("LobbyRow1")
	var tide := _named("LobbyRow2")
	if (plain.find_child("MapLabel", true, false) as Control).visible:
		return "a classic lobby row names a mode"
	var label := tide.find_child("MapLabel", true, false) as Label
	if not label.visible or label.text != "Tide and Watchfires":
		return "the tide lobby row says '%s'" % label.text
	if (tide.find_child("GameDetail", true, false) as Label).text.begins_with("Tide and Watchfires") == false or (plain.find_child("GameDetail", true, false) as Label).text != "Classic island":
		return "the row details do not name the game"
	if (_named("LobbyRow3").find_child("MapLabel", true, false) as Label).text != "Outer Reefs":
		return "a map lobby row does not name the map"
	if _named("LobbyRow1").find_child("ModeDetail", true, false) != null or _named("LobbyRow1").find_child("MapDetail", true, false) != null:
		return "a row still has separate mode and map details"
	return ""


func _room_failure() -> String:
	var room: Control = load("res://scenes/lobby_room.tscn").instantiate()
	root.add_child(room)
	await process_frame
	var label := room.find_child("RulesLabel", true, false) as Label
	var info: Dictionary = _lobby(1, {"ruleset": "TideAndWatchfires", "points_to_win": 13})["info"]
	room.call("show_lobby", SiLobbyDetails.from_dict({"info": info, "seats": [{"type": "Open"}]}))
	var text := label.text
	room.free()
	if text != "Game: Tide and Watchfires":
		return "the room says '%s' for the game" % text
	return ""
