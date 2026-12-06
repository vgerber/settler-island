extends SceneTree
## Runs inside a copy of the game project: a steal with exactly one possible victim is sent at once with a message
## saying whom the own seat robs; with two victims nothing is sent and the choice frame opens.
## Usage: godot --headless --path <copy of game> -s hud_auto_steal_test.gd -- <fixtures.json>

var _fixtures: Dictionary = {}
var _started := false


func _init() -> void:
	var text := FileAccess.get_file_as_string(SiTestSupport.argument(0))
	_fixtures = JSON.parse_string(text) if not text.is_empty() else {}


func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	var failure := "missing fixtures" if _fixtures.is_empty() else _failure()
	SiTestSupport.finish(self, 0 if failure.is_empty() else 1, "HUD_AUTO_STEAL_OK" if failure.is_empty() else "HUD_AUTO_STEAL_FAILED " + failure)
	return false


func _failure() -> String:
	var one := _run([0])
	if one["sent"].size() != 1 or not one["sent"][0] is SiActionSteal or (one["sent"][0] as SiActionSteal).victim != 0:
		return "one victim sent %s" % [one["sent"]]
	if one["notes"].size() != 1 or not str(one["notes"][0]).begins_with("You rob "):
		return "one victim said %s" % [one["notes"]]
	var two := _run([0, 2])
	if not two["sent"].is_empty():
		return "two victims sent %s without a choice" % [two["sent"]]
	if not two["list_visible"]:
		return "two victims did not open the choice"
	return _corsair_failure()


## A corsair tile with two victims opens the same choice; a click sends the move with the chosen victim.
func _corsair_failure() -> String:
	var message: Dictionary = (_fixtures["middle"] as Dictionary).duplicate(true)
	message["view"]["current"] = message["seat"]
	message["legal_actions"] = [{"type": "MoveCorsair", "tile": 0, "victim": 0}, {"type": "MoveCorsair", "tile": 0, "victim": 2}]
	var client := SiRecordingClient.new()
	var player := EventPlayer.new()
	player.speed_factor = 0.0
	var hud := Hud.new()
	root.add_child(hud)
	hud.add_child(player)
	player.bind(GameState.new(client, SiServerMessage.from_dict(message) as SiServerMessageGameStarted))
	hud.bind(player)
	var moves: Array[SiAction] = []
	moves.assign(player.legal_of(SiActionMoveCorsair))
	hud.choose_corsair_victim(moves)
	var list := hud.get("_steal_list") as Control
	var failure := ""
	var tiles := list.find_children("*", "ChoiceTile", true, false)
	if not list.visible or tiles.size() != 2 or not client.sent.is_empty():
		failure = "the corsair choice shows %d tiles, sent %d" % [tiles.size(), client.sent.size()]
	else:
		(tiles[1] as ChoiceTile).pressed.emit()
		var sent := client.sent[0] as SiActionMoveCorsair if client.sent.size() == 1 else null
		if sent == null or int(sent.victim) != 2:
			failure = "the choice did not send the move robbing seat 2"
	hud.free()
	client.free()
	return failure


func _run(victims: Array) -> Dictionary:
	var message: Dictionary = (_fixtures["middle"] as Dictionary).duplicate(true)
	var own: int = message["seat"]
	message["view"]["phase"] = {"type": "Steal", "tile": 0, "resume": "Main"}
	message["view"]["current"] = own
	var actions: Array = []
	for victim: int in victims:
		actions.append({"type": "Steal", "victim": victim})
	message["legal_actions"] = actions
	var client := SiRecordingClient.new()
	var player := EventPlayer.new()
	player.speed_factor = 0.0
	var hud := Hud.new()
	root.add_child(hud)
	hud.add_child(player)
	player.bind(GameState.new(client, SiServerMessage.from_dict(message) as SiServerMessageGameStarted))
	var notes: Array[String] = []
	hud.notified.connect(func(text: String, _kind: StringName) -> void: notes.append(text))
	hud.bind(player)
	var result := {"sent": client.sent.duplicate(), "notes": notes, "list_visible": (hud.get("_steal_list") as Control).visible}
	hud.free()
	client.free()
	return result
