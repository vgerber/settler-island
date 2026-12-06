extends SceneTree
## Runs inside a copy of the game project: the seafaring parts of the HUD. The lode panel sends the legal choice of the
## picked cards and refuses cards no legal choice holds; the ship buttons show only while their action is legal and
## "Move ship" arms the ship move; the prompt says "Move the robber or the corsair" while a corsair move is legal; the
## road award is the longest trade route on a map; the pieces popup counts ships and landfalls.
## Usage: godot --headless --path <copy of game> -s hud_ships_test.gd -- <fixtures.json>

var _fixtures: Dictionary = {}
var _started := false
var _nodes: Array[Node] = []


func _init() -> void:
	var text := FileAccess.get_file_as_string(SiTestSupport.argument(0))
	_fixtures = JSON.parse_string(text) if not text.is_empty() else {}


func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	root.size = Vector2i(1280, 720)
	var failure := "missing fixtures" if _fixtures.is_empty() else _failure()
	for node in _nodes:
		node.free()
	SiTestSupport.finish(self, 0 if failure.is_empty() else 1, "HUD_SHIPS_OK" if failure.is_empty() else "HUD_SHIPS_FAILED " + failure)
	return false


func _failure() -> String:
	for check: Callable in [_lode_failure, _ship_buttons_failure, _corsair_failure, _route_award_failure, _pieces_failure]:
		var failure: String = check.call()
		if not failure.is_empty():
			return failure
	return ""


## A player bound to the fixture with `phase`, the legal actions and the view changes in `view_changes`.
func _player(phase: Dictionary, legal: Array, view_changes := {}) -> Dictionary:
	var message: Dictionary = (_fixtures["middle"] as Dictionary).duplicate(true)
	var own: int = message["seat"]
	message["view"]["phase"] = phase
	message["view"]["current"] = own
	message["view"].merge(view_changes, true)
	message["legal_actions"] = legal
	var client := SiRecordingClient.new()
	var player := EventPlayer.new()
	player.speed_factor = 0.0
	root.add_child(player)
	player.bind(GameState.new(client, SiServerMessage.from_dict(message) as SiServerMessageGameStarted))
	_nodes.append(client)
	_nodes.append(player)
	return {"player": player, "client": client, "seat": own}


func _choice(resources: Array) -> Dictionary:
	return {"type": "ChooseLode", "resources": resources}


func _lode_failure() -> String:
	var own: Dictionary = _player({"type": "ChooseLode", "owed": [{"seat": 0, "cards": 2}]}, [])
	var seat: int = own["seat"]
	var legal := [_choice([1, 1, 0, 0, 0]), _choice([0, 0, 2, 0, 0]), _choice([0, 0, 1, 1, 0])]
	own = _player({"type": "ChooseLode", "owed": [{"seat": seat, "cards": 2}]}, legal)
	var panel := LodePanel.new()
	_nodes.append(panel)
	root.add_child(panel)
	panel.bind(own["player"])
	if not panel.visible:
		return "the lode panel is hidden while a choice is owed"
	if panel.slot(4).can_add or not panel.slot(0).can_add:
		return "a resource no legal choice holds can be added, or the first cannot"
	panel.slot(0).added.emit()
	panel.slot(0).added.emit()
	if panel.slot(0).count != 1:
		return "a second wood was accepted although no legal choice takes two"
	if not panel.confirm_button().disabled:
		return "confirming one of two cards is enabled"
	panel.slot(1).added.emit()
	if panel.confirm_button().disabled:
		return "the complete choice cannot be confirmed"
	panel.slot(2).added.emit()
	if panel.slot(2).count != 0:
		return "a third card was added to a full choice"
	panel.confirm_button().pressed.emit()
	var sent: Array[SiAction] = (own["client"] as SiRecordingClient).sent
	if sent.size() != 1 or not sent[0] is SiActionChooseLode or (sent[0] as SiActionChooseLode).resources != [1, 1, 0, 0, 0]:
		return "the confirmed lode choice sent %s" % [sent.map(func(action: SiAction) -> Dictionary: return action.to_dict())]
	if panel.visible:
		return "the lode panel stays open after the choice"
	return ""


func _ship_buttons_failure() -> String:
	var move := {"type": "MoveShip", "from": 3, "to": 8}
	var own: Dictionary = _player({"type": "Main"}, [{"type": "EndTurn"}, move, {"type": "BuildShip", "edge": 5}])
	var hud := Hud.new()
	root.add_child(hud)
	_nodes.append(hud)
	var buttons := TableShipButtons.new()
	root.add_child(buttons)
	_nodes.append(buttons)
	hud.bind(own["player"])
	buttons.bind(own["player"])
	hud.armed_changed.connect(buttons.set_armed)
	buttons.arm_requested.connect(hud.toggle_build)
	if not buttons.move_button().visible or not buttons.build_button().visible or not buttons.visible:
		return "the ship buttons are hidden although both actions are legal"
	buttons.move_button().pressed.emit()
	if hud.get("_armed") != SiActionMoveShip or not buttons.move_button().button_pressed:
		return "Move ship did not arm the ship move"
	if not HudText.prompt(own["player"], hud.names, SiActionMoveShip).begins_with("Pick a ship"):
		return "an armed ship move says '%s'" % HudText.prompt(own["player"], hud.names, SiActionMoveShip)
	buttons.move_button().pressed.emit()
	if hud.get("_armed") != null:
		return "a second press did not disarm the ship move"
	var idle: Dictionary = _player({"type": "Main"}, [{"type": "EndTurn"}])
	var plain := TableShipButtons.new()
	root.add_child(plain)
	_nodes.append(plain)
	plain.bind(idle["player"])
	if plain.visible or plain.move_button().visible or plain.build_button().visible:
		return "the ship buttons show without a legal ship action"
	var spent: Dictionary = _player({"type": "Main"}, [{"type": "EndTurn"}, {"type": "BuildShip", "edge": 5}])
	var after_move := TableShipButtons.new()
	root.add_child(after_move)
	_nodes.append(after_move)
	after_move.bind(spent["player"])
	if after_move.move_button().visible or not after_move.build_button().visible:
		return "Move ship shows without a legal move, or Build ship is missing"
	return ""


func _corsair_failure() -> String:
	var phase := {"type": "MoveRobber", "then_steal": true, "resume": "Main"}
	var both: Dictionary = _player(phase, [{"type": "MoveRobber", "tile": 4}, {"type": "MoveCorsair", "tile": 9, "victim": null}])
	var names := SeatNames.new()
	var line := HudText.prompt(both["player"], names, null)
	if line != "Move the robber or the corsair":
		return "a 7 with a corsair says '%s'" % line
	var robber_only: Dictionary = _player(phase, [{"type": "MoveRobber", "tile": 4}])
	line = HudText.prompt(robber_only["player"], names, null)
	if line != "Move the robber":
		return "a 7 without a corsair says '%s'" % line
	var lode: Dictionary = _player({"type": "ChooseLode", "owed": [{"seat": both["seat"], "cards": 1}]}, [_choice([1, 0, 0, 0, 0])])
	line = HudText.prompt(lode["player"], names, null)
	if line != "Choose 1 card from the lode":
		return "a lode choice says '%s'" % line
	return ""


func _route_award_failure() -> String:
	var event := SiEventLongestRoadChanged.new()
	event.length = 6
	event.holder = 1
	var names := SeatNames.new()
	if not HudText.event_line(event, names).begins_with("Longest road (6)"):
		return "the classic award reads '%s'" % HudText.event_line(event, names)
	names.seafaring = true
	if not HudText.event_line(event, names).begins_with("Longest trade route (6)"):
		return "the map award reads '%s'" % HudText.event_line(event, names)
	var landfall := SiEventLandfallEarned.new()
	landfall.seat = 1
	if not HudText.event_line(landfall, names).contains("landfall"):
		return "a landfall reads '%s'" % HudText.event_line(landfall, names)
	return ""


func _pieces_failure() -> String:
	var own: Dictionary = _player({"type": "Main"}, [{"type": "EndTurn"}], {"scenario": "OuterReefs"})
	var view: SiPlayerView = (own["player"] as EventPlayer).shown_view
	view.players[0].ships_left = 11
	view.players[0].landfalls.assign([2, 3])
	var names := SeatNames.new()
	names.seafaring = HudText.is_seafaring(view)
	var card := PlayerStatusCard.new(0)
	root.add_child(card)
	_nodes.append(card)
	card.show_player(view.players[0], view, names, "")
	var ships := card.find_child("Ships", true, false) as HudStatIcon
	var landfalls := card.find_child("Landfalls", true, false) as HudStatIcon
	if ships.count_text() != "11" or landfalls.count_text() != "2" or not ships.is_visible() or not landfalls.is_visible():
		return "the pieces popup shows ships '%s' and landfalls '%s'" % [ships.count_text(), landfalls.count_text()]
	names.seafaring = false
	card.show_player(view.players[0], view, names, "")
	if ships.visible or landfalls.visible:
		return "ships and landfalls show on the classic map"
	return ""
