extends SceneTree
## Runs inside a copy of the game project: the Mode row of the create-lobby form (Classic, Tide and Watchfires) sends the
## chosen ruleset with 13 points, keeps the mode and a scenario map apart (the mode fixes the map, a map takes the mode out
## of the choice, a forced combination is blocked), shows the server's TideModeDisabled refusal inline in the form, and the
## lobby table and room name the mode.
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
	for check: Callable in [_default_failure, _tide_failure, _combination_failure, _error_failure, _row_failure, _room_failure]:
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
	if created.ruleset != null:
		return "a form left alone sends ruleset %s" % created.ruleset
	var option := _named("RulesetOption") as OptionButton
	if option.item_count != 2 or option.get_item_text(0) != "Classic" or option.get_item_text(1) != "Tide and Watchfires":
		return "the Mode row lists %d entries" % option.item_count
	if int((_named("PointsSpin") as SpinBox).value) != SiLimits.DEFAULT_POINTS_TO_WIN:
		return "the classic default is not %d points" % SiLimits.DEFAULT_POINTS_TO_WIN
	return ""


func _tide_failure() -> String:
	_choose("RulesetOption", 1)
	if int((_named("PointsSpin") as SpinBox).value) != 13:
		return "the mode does not default to 13 points"
	var scenario := _named("ScenarioOption") as OptionButton
	if not scenario.disabled or scenario.selected != SiScenario.VALUES.find(SiScenario.CLASSIC):
		return "the map stays choosable beside the mode"
	if (_named("ScenarioHint") as Label).text.find("classic map") < 0:
		return "nothing says why the map is fixed: '%s'" % (_named("ScenarioHint") as Label).text
	_create()
	var created := _last_created()
	if created.ruleset != SiRuleset.TIDE_AND_WATCHFIRES or created.scenario != null or int(created.points_to_win) != 13:
		return "the mode sends ruleset %s, scenario %s, %s points" % [created.ruleset, created.scenario, created.points_to_win]
	return ""


func _combination_failure() -> String:
	_choose("RulesetOption", 0)
	var scenario := _named("ScenarioOption") as OptionButton
	if scenario.disabled:
		return "the map stays locked after the mode went back to classic"
	_choose("ScenarioOption", 1)
	var option := _named("RulesetOption") as OptionButton
	if not option.is_item_disabled(1):
		return "a chosen map leaves the mode choosable"
	if (_named("RulesetHint") as Label).text.find("do not combine") < 0:
		return "nothing says why the mode is off: '%s'" % (_named("RulesetHint") as Label).text
	# Forced past the choice (as a script could): the form still refuses to send it.
	option.select(1)
	var sent := _create()
	var problem := _named("CreateProblemLabel") as Label
	if sent != 0 or not problem.visible or problem.text.is_empty():
		return "the combination of mode and map was sent (%d messages) or not explained" % sent
	option.select(0)
	_choose("ScenarioOption", 0)
	return ""


func _error_failure() -> String:
	_choose("RulesetOption", 1)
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
	_choose("RulesetOption", 0)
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
	var lobbies := [_lobby(1, {}), _lobby(2, {"ruleset": "TideAndWatchfires", "points_to_win": 13})]
	_client.lobbies_received.emit(SiServerMessageLobbies.from_dict({"request_id": 1, "page": 0, "total": 2, "lobbies": lobbies}))
	await process_frame
	var plain := _named("LobbyRow1")
	var tide := _named("LobbyRow2")
	if (plain.find_child("MapLabel", true, false) as Control).visible:
		return "a classic lobby row names a mode"
	var label := tide.find_child("MapLabel", true, false) as Label
	if not label.visible or label.text != "Tide and Watchfires":
		return "the tide lobby row says '%s'" % label.text
	if (tide.find_child("ModeDetail", true, false) as Label).text != "Tide and Watchfires" or (plain.find_child("ModeDetail", true, false) as Label).text != "Classic":
		return "the row details do not name the mode"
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
	if text != "Mode: Tide and Watchfires":
		return "the room says '%s' for the mode" % text
	return ""
