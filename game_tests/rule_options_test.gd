extends SceneTree
## Runs inside a copy of the game project: the three rule switches of the create-lobby form send the chosen options,
## the lobby list and room name the active ones (and say nothing when all are off).
## Usage: godot --headless --path <copy of game> -s rule_options_test.gd

var _started := false
var _client: SiRecordingClient = null
var _nodes: Array[Node] = []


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
	var failure := await _form_failure()
	if failure.is_empty():
		failure = await _room_failure()
	if failure.is_empty():
		failure = _text_failure()
	root.get_node("Net").client = original
	_client.free()
	for node in _nodes:
		node.free()
	if failure.is_empty():
		SiTestSupport.finish(self, 0, "RULE_OPTIONS_OK")
	else:
		SiTestSupport.finish(self, 1, "RULE_OPTIONS_FAILED %s" % failure)


func _form_failure() -> String:
	var screen: Control = load("res://scenes/lobby_browser.tscn").instantiate()
	_nodes.append(screen)
	root.add_child(screen)
	await process_frame
	var created := screen.find_child("CreateButton", true, false) as Button
	created.pressed.emit()
	var rules := _last_created().rules
	if rules == null or rules.even_dice or rules.harbour_master or rules.newcomer_shelter:
		return "a form left alone does not send every option off"
	var box := screen.find_child("RuleSwitches", true, false) as Control
	var more := screen.find_child("MoreRulesButton", true, false) as Button
	if box.visible or more.text != "More rules" or more.icon != HudGlyphs.chevron(false):
		return "the rules start open or the row says '%s'" % more.text
	more.pressed.emit()
	if not box.visible or more.text != "More rules" or more.icon != HudGlyphs.chevron(true):
		return "the row does not open the switches"
	(screen.find_child("EvenDiceSwitch", true, false) as CheckButton).button_pressed = true
	(screen.find_child("HarbourMasterSwitch", true, false) as CheckButton).button_pressed = true
	more.pressed.emit()
	if more.text != "More rules  \u00b7  Even dice, Harbour master" or more.icon != HudGlyphs.chevron(false):
		return "the closed row says '%s' with two options on" % more.text
	created.pressed.emit()
	rules = _last_created().rules
	if not rules.even_dice or not rules.harbour_master or rules.newcomer_shelter:
		return "even dice and harbour master on sent %s" % [rules.to_dict()]
	return ""


func _room_failure() -> String:
	var room: Control = load("res://scenes/lobby_room.tscn").instantiate()
	_nodes.append(room)
	root.add_child(room)
	await process_frame
	var label := room.find_child("RulesLabel", true, false) as Label
	var cases := [[{"even_dice": false, "harbour_master": false, "newcomer_shelter": false}, false, ""], [{"even_dice": true, "harbour_master": false, "newcomer_shelter": true}, true, "Rules: Newcomer shelter, Even dice"]]
	for entry: Array in cases:
		var info := {
			"id": 1, "name": "T", "owner": {"id": "u", "name": "O", "kind": "Guest"}, "has_password": false, "started": false,
			"points_to_win": 10, "bot_difficulty": "random", "away_policy": "bot", "turn_seconds": 0, "rules": entry[0],
		}
		room.call("show_lobby", SiLobbyDetails.from_dict({"info": info, "seats": [{"type": "Open"}]}))
		if label.visible != entry[1] or label.text != entry[2]:
			return "the room shows '%s' (visible %s) for %s" % [label.text, label.visible, entry[0]]
	return ""


func _last_created() -> SiClientMessageCreateLobby:
	for index in range(_client.messages.size() - 1, -1, -1):
		if _client.messages[index] is SiClientMessageCreateLobby:
			return _client.messages[index]
	return null


func _text_failure() -> String:
	var rules := SiRuleOptions.new()
	if RuleOptionsText.summary(rules) != "":
		return "all off still names options: '%s'" % RuleOptionsText.summary(rules)
	rules.even_dice = true
	rules.harbour_master = true
	var wanted := "Rules: Even dice, Harbour master"
	if RuleOptionsText.summary(rules) != wanted:
		return "summary is '%s', expected '%s'" % [RuleOptionsText.summary(rules), wanted]
	return ""
