extends SceneTree
## Runs inside a copy of the game project: the lobby table shows a row per lobby with its lock, player counts, status,
## points and turn time; a click expands one row at a time, Join (with the password of a locked lobby), a double click
## or Enter joins, and "New lobby" swaps the table for the create form until Cancel.
## Usage: godot --headless --path <copy of game> -s lobby_browser_test.gd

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
	for check: Callable in [_empty_failure, _rows_failure, _expand_failure, _join_failure, _join_problem_failure, _refresh_failure, _new_lobby_failure, _scenario_failure, _scenario_row_failure]:
		failure = await check.call()
		if not failure.is_empty():
			break
	root.get_node("Net").client = original
	_screen.free()
	_client.free()
	if failure.is_empty():
		SiTestSupport.finish(self, 0, "LOBBY_BROWSER_OK")
	else:
		SiTestSupport.finish(self, 1, "LOBBY_BROWSER_FAILED %s" % failure)


func _lobby(id: int, lobby_name: String, seats: int, open_seats: int, bots: int, extra: Dictionary) -> Dictionary:
	var info := {
		"id": id, "name": lobby_name, "owner": {"id": "u%d" % id, "name": "Owner%d" % id, "kind": "Guest"}, "has_password": false,
		"started": false, "points_to_win": 10, "bot_difficulty": "Heuristic", "away_policy": "BotTakesOver", "turn_seconds": 0,
		"rules": {"even_dice": false, "harbour_master": false, "newcomer_shelter": false},
	}
	info.merge(extra, true)
	return {"info": info, "seats": seats, "open_seats": open_seats, "bots": bots}


func _show(lobbies: Array) -> void:
	var message := SiServerMessageLobbies.from_dict({"request_id": 1, "page": 0, "total": lobbies.size(), "lobbies": lobbies})
	_client.lobbies_received.emit(message)


func _three_lobbies() -> Array:
	return [
		_lobby(1, "Ada's table", 4, 1, 1, {}),
		_lobby(2, "Secret", 3, 2, 0, {"has_password": true, "turn_seconds": 120, "points_to_win": 8}),
		_lobby(3, "Running", 4, 0, 2, {"started": true, "rules": {"even_dice": true, "harbour_master": true, "newcomer_shelter": false}, "away_policy": "WaitForPlayer"}),
	]


func _named(parent: Node, node_name: String) -> Control:
	return parent.find_child(node_name, true, false) as Control


func _row(id: int) -> Control:
	return _named(_screen, "LobbyRow%d" % id)


func _text(id: int, node_name: String) -> String:
	return (_named(_row(id), node_name) as Label).text


## Every label of the open part, in order, joined by spaces.
func _details_text(id: int) -> String:
	var labels := _named(_row(id), "Details").find_children("*", "Label", true, false)
	return " ".join(labels.map(func(label: Label) -> String: return label.text))


func _click(id: int, double := false) -> void:
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.double_click = double
	_named(_row(id), "Summary").gui_input.emit(click)


func _press_enter(id: int) -> void:
	var enter := InputEventKey.new()
	enter.keycode = KEY_ENTER
	enter.pressed = true
	_named(_row(id), "Summary").gui_input.emit(enter)


func _expanded() -> Array[int]:
	var open: Array[int] = []
	for id in [1, 2, 3]:
		if _row(id) != null and _named(_row(id), "Details").visible:
			open.append(id)
	return open


func _last_join() -> SiClientMessageJoinLobby:
	var last: SiClientMessage = null if _client.messages.is_empty() else _client.messages.back()
	return last as SiClientMessageJoinLobby


func _empty_failure() -> String:
	_show([])
	var empty := _named(_screen, "EmptyLabel")
	if empty == null or not empty.is_visible_in_tree():
		return "an empty list shows no empty line"
	return ""


func _rows_failure() -> String:
	_show(_three_lobbies())
	if _named(_screen, "EmptyLabel").is_visible_in_tree():
		return "the empty line stays with three lobbies"
	if _named(_screen, "LobbyRows").get_child_count() != 3:
		return "%d rows for three lobbies" % _named(_screen, "LobbyRows").get_child_count()
	var locks := [1, 2, 3].map(func(id: int) -> bool: return _named(_row(id), "LockIcon").visible)
	if locks != [false, true, false]:
		return "locks %s, expected only the second" % [locks]
	var players := [1, 2, 3].map(func(id: int) -> String: return _text(id, "PlayersLabel"))
	if players != ["3 / 4", "1 / 3", "4 / 4"]:
		return "players %s" % [players]
	var bot_icon := _named(_row(1), "BotIcon") as HudStatIcon
	if not bot_icon.visible or bot_icon.count_text() != "1" or _named(_row(2), "BotIcon").visible:
		return "the bot hint is missing on the first row or shown on the second"
	var statuses := [1, 2, 3].map(func(id: int) -> String: return _text(id, "StatusLabel"))
	if statuses != ["Waiting", "Waiting", "Playing"]:
		return "statuses %s" % [statuses]
	if _text(2, "PointsLabel") != "8" or _text(1, "TurnLabel") != "Off" or _text(2, "TurnLabel") != "2 min":
		return "points '%s', turns '%s' and '%s'" % [_text(2, "PointsLabel"), _text(1, "TurnLabel"), _text(2, "TurnLabel")]
	if (_named(_row(1), "NameLabel") as Label).text_overrun_behavior != TextServer.OVERRUN_TRIM_ELLIPSIS:
		return "long names do not elide"
	return ""


func _expand_failure() -> String:
	if not _expanded().is_empty():
		return "rows start expanded: %s" % [_expanded()]
	_click(1)
	if _expanded() != [1]:
		return "a click on the first row expands %s" % [_expanded()]
	_click(2)
	if _expanded() != [2]:
		return "a click on the second row leaves %s expanded" % [_expanded()]
	if not _named(_row(2), "JoinPasswordEdit").visible or _named(_row(1), "JoinPasswordEdit").visible:
		return "the password field is not only on the locked lobby"
	_click(2)
	if not _expanded().is_empty():
		return "a second click does not collapse the row"
	_click(3)
	var details := _details_text(3)
	for wanted in ["Owner3", "Heuristic", "Even dice, Harbour master", "the game waits for them"]:
		if not details.contains(wanted):
			return "the details '%s' lack '%s'" % [details, wanted]
	if not _details_text(1).contains("Rules Standard"):
		return "a lobby without options does not say standard rules: '%s'" % _details_text(1)
	return ""


func _join_failure() -> String:
	_click(1)
	(_named(_row(1), "JoinButton") as Button).pressed.emit()
	var join := _last_join()
	if join == null or join.lobby != 1 or join.password != null:
		return "Join on an open lobby sent %s" % [null if join == null else join.to_dict()]
	_client.messages.clear()
	_click(2)
	(_named(_row(2), "JoinPasswordEdit") as LineEdit).text = "pw"
	(_named(_row(2), "JoinButton") as Button).pressed.emit()
	join = _last_join()
	if join == null or join.lobby != 2 or join.password != "pw":
		return "Join on a locked lobby sent %s" % [null if join == null else join.to_dict()]
	_client.messages.clear()
	(_named(_row(2), "JoinPasswordEdit") as LineEdit).text_submitted.emit("pw")
	if _last_join() == null or _last_join().password != "pw":
		return "Enter in the password field does not join"
	_client.messages.clear()
	_click(2)
	_click(2, true)
	if _last_join() != null:
		return "a double click joins a locked lobby without its password"
	if _expanded() != [2]:
		return "a double click on a locked lobby does not open it for the password: %s" % [_expanded()]
	_click(1, true)
	join = _last_join()
	if join == null or join.lobby != 1:
		return "a double click on an open lobby does not join it"
	_client.messages.clear()
	_press_enter(1)
	join = _last_join()
	if join == null or join.lobby != 1:
		return "Enter on an open lobby does not join it"
	return ""


func _refusal(request_id: int, code: Dictionary) -> void:
	_client.error_received.emit(SiServerMessageError.from_dict({"code": code, "message": "raw server text", "request_id": request_id}))


## A refused join says why under its own row in plain words; a wrong password also outlines the field, and typing clears both.
func _join_problem_failure() -> String:
	_client.messages.clear()
	_click(2)
	var password := _named(_row(2), "JoinPasswordEdit") as LineEdit
	password.text = "wrong"
	(_named(_row(2), "JoinButton") as Button).pressed.emit()
	var problem := _named(_row(2), "JoinProblemLabel") as Label
	if problem.is_visible_in_tree():
		return "a join problem shows before any refusal"
	_refusal(_client.messages.size(), {"type": "WrongPassword"})
	if not problem.is_visible_in_tree() or problem.text != "That password is not right.":
		return "a wrong password shows '%s' (visible %s)" % [problem.text, problem.is_visible_in_tree()]
	if password.theme_type_variation != &"LineEditDanger":
		return "the password field has no danger outline"
	if problem.theme_type_variation != &"DangerNote":
		return "the problem line is not in the danger colour"
	password.text_changed.emit("wrong2")
	if problem.visible or password.theme_type_variation != &"":
		return "typing does not clear the problem and the outline"
	_refusal(_client.messages.size() + 5, {"type": "WrongPassword"})
	if problem.visible:
		return "a refusal of another request shows under the row"
	_click(2)
	_client.messages.clear()
	_click(1, true)
	_refusal(_client.messages.size(), {"type": "LobbyFull"})
	if (_named(_row(1), "JoinProblemLabel") as Label).text != "That table is full." or not _named(_row(1), "Details").visible:
		return "a full lobby does not open its row with a message"
	if _named(_row(1), "JoinPasswordEdit").theme_type_variation == &"LineEditDanger":
		return "a full lobby outlines a password field"
	return ""


func _refresh_failure() -> String:
	_click(2)
	if _expanded() != [2]:
		_click(2)
	_show(_three_lobbies())
	if _expanded() != [2]:
		return "a refresh collapses the open row: %s" % [_expanded()]
	return ""


func _new_lobby_failure() -> String:
	var table := _named(_screen, "LobbyTableFrame")
	var form := _named(_screen, "CreateFrame")
	if not table.is_visible_in_tree() or form.is_visible_in_tree():
		return "the create form shows before New lobby"
	(_named(_screen, "NewLobbyButton") as Button).pressed.emit()
	if table.is_visible_in_tree() or not form.is_visible_in_tree():
		return "New lobby does not swap the table for the form"
	(_named(_screen, "CancelButton") as Button).pressed.emit()
	if not table.is_visible_in_tree() or form.is_visible_in_tree():
		return "Cancel does not bring the table back"
	(_named(_screen, "NewLobbyButton") as Button).pressed.emit()
	(_named(_screen, "LobbyNameEdit") as LineEdit).text = "  Fresh  "
	(_named(_screen, "SeatsOption") as OptionButton).select(1)
	(_named(_screen, "PointsSpin") as SpinBox).value = 7
	(_named(_screen, "CreatePasswordEdit") as LineEdit).text = "key"
	(_named(_screen, "CreateButton") as Button).pressed.emit()
	var created := _client.messages.back() as SiClientMessageCreateLobby
	if created == null or created.name != "Fresh" or created.seats != SiLimits.MAX_SEATS - 1 or created.points_to_win != 7 or created.password != "key":
		return "Create sent %s" % [null if created == null else created.to_dict()]
	var problem := _named(_screen, "CreateProblemLabel") as Label
	if problem.is_visible_in_tree():
		return "a create problem shows before any refusal"
	_refusal(_client.messages.size(), {"type": "InvalidSeatCount"})
	if not problem.is_visible_in_tree() or problem.text != ErrorText.sentence(SiErrorCodeInvalidSeatCount.new()) or problem.theme_type_variation != &"DangerNote":
		return "a refused seat count shows '%s' (visible %s)" % [problem.text, problem.is_visible_in_tree()]
	if not _screen.call("answers_create", SiServerMessageError.from_dict({"code": {"type": "InvalidSeatCount"}, "message": "", "request_id": _client.messages.size()})):
		return "the app would still show a notice for the refused create"
	return ""


func _pick_scenario(scenario: String) -> void:
	var option := _named(_screen, "ScenarioOption") as OptionButton
	option.select(SiScenario.VALUES.find(scenario))
	option.item_selected.emit(option.selected)


## A map clamps the seats to 3 or 4 and sets its own points; Classic brings the full range back; a refusal because
## the server has maps off is said under the form's buttons.
func _scenario_failure() -> String:
	await process_frame
	(_named(_screen, "NewLobbyButton") as Button).pressed.emit()
	var seats := _named(_screen, "SeatsOption") as OptionButton
	var points := _named(_screen, "PointsSpin") as SpinBox
	seats.select(0)
	_pick_scenario(SiScenario.OUTER_REEFS)
	if seats.item_count != 2 or seats.selected != 0 or seats.get_item_text(0) != "4 players":
		return "a map leaves %d seat choices, selected %d" % [seats.item_count, seats.selected]
	if int(points.value) != 13:
		return "Outer Reefs sets %d points" % int(points.value)
	_pick_scenario(SiScenario.SCATTERED_ISLES)
	if int(points.value) != 14:
		return "Scattered Isles sets %d points" % int(points.value)
	_client.messages.clear()
	(_named(_screen, "CreateButton") as Button).pressed.emit()
	var created := _client.messages.back() as SiClientMessageCreateLobby
	if created == null or created.scenario != SiScenario.SCATTERED_ISLES or created.seats != 4 or created.points_to_win != 14:
		return "creating a map sent %s" % [null if created == null else created.to_dict()]
	var problem := _named(_screen, "CreateProblemLabel") as Label
	_refusal(_client.messages.size(), {"type": "ScenariosDisabled"})
	if not problem.is_visible_in_tree() or problem.text != ErrorText.sentence(SiErrorCodeScenariosDisabled.new()) or problem.theme_type_variation != &"DangerNote":
		return "a refused map shows '%s' (visible %s)" % [problem.text, problem.is_visible_in_tree()]
	if not _screen.call("answers_create", SiServerMessageError.from_dict({"code": {"type": "ScenariosDisabled"}, "message": "", "request_id": _client.messages.size()})):
		return "the app would show a notice for the refused map"
	_pick_scenario(SiScenario.CLASSIC)
	if seats.item_count != SiLimits.MAX_SEATS - SiLimits.MIN_SEATS + 1 or int(points.value) != SiLimits.DEFAULT_POINTS_TO_WIN:
		return "Classic leaves %d seat choices and %d points" % [seats.item_count, int(points.value)]
	_client.messages.clear()
	(_named(_screen, "CreateButton") as Button).pressed.emit()
	created = _client.messages.back() as SiClientMessageCreateLobby
	if created == null or created.scenario != null:
		return "the classic map sent scenario %s" % [null if created == null else created.scenario]
	await process_frame
	(_named(_screen, "CancelButton") as Button).pressed.emit()
	return ""


## The table names the map under the table name and in the open row; classic tables say nothing under the name.
func _scenario_row_failure() -> String:
	_show([_lobby(1, "Ada's table", 4, 1, 1, {}), _lobby(4, "Reefs", 3, 2, 0, {"scenario": SiScenario.OUTER_REEFS, "points_to_win": 13})])
	if _named(_row(1), "MapLabel").visible:
		return "a classic table shows a map under its name"
	var map := _named(_row(4), "MapLabel") as Label
	if not map.visible or map.text != "Outer Reefs":
		return "a map table shows '%s' (visible %s)" % [map.text, map.visible]
	_click(4)
	if not _details_text(4).contains("Outer Reefs"):
		return "the open row does not name the map: '%s'" % _details_text(4)
	_click(4)
	return ""
