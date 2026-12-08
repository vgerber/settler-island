extends SceneTree
## Runs inside a copy of the game project: the menu backdrop shows the board of every Game choice entry (its tiles,
## land and sea, from the generated backdrop file), swaps at once with animations off and after a fade otherwise, and
## the create form and the lobby room show their game while the other screens show the welcome board.
## Usage: godot --headless --path <copy of game> -s lobby_backdrop_test.gd

const WELCOME_TILES := 19

var _started := false


func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	root.size = Vector2i(1600, 900)
	_run()
	return false


func _run() -> void:
	var settings := root.get_node("Settings")
	var speed: int = settings.animation_speed
	settings.animation_speed = 0
	var failure := await _entries_failure()
	if failure.is_empty():
		failure = await _fade_failure(settings)
	settings.animation_speed = 0
	if failure.is_empty():
		failure = await _screens_failure()
	settings.animation_speed = speed
	SiTestSupport.finish(self, 0 if failure.is_empty() else 1, "LOBBY_BACKDROP_OK" if failure.is_empty() else "LOBBY_BACKDROP_FAILED " + failure)


func _backdrop() -> Control:
	# Loaded at run time: the backdrop names autoloads, which a `-s` script cannot see while it compiles.
	var backdrop: Control = (load("res://scripts/screens/welcome_backdrop.gd") as GDScript).new()
	root.add_child(backdrop)
	return backdrop


## Every entry's board is on show right after `show_game` with animations off, and matches its generated file.
func _entries_failure() -> String:
	var backdrop := _backdrop()
	await process_frame
	var failure := ""
	var counts := {}
	for entry: Dictionary in GameChoice.entries():
		var started := Time.get_ticks_usec()
		backdrop.call("show_game", entry)
		var milliseconds := (Time.get_ticks_usec() - started) / 1000.0
		print("backdrop %s built in %.1f ms" % [entry.name, milliseconds])
		failure = _board_failure(backdrop, entry)
		if not failure.is_empty():
			break
		counts[entry.name] = (backdrop.call("shown_scene") as BoardScene).tile_nodes().size()
	if failure.is_empty() and counts.get("Outer Reefs", 0) <= WELCOME_TILES:
		failure = "a map shows no more tiles than the classic island: %s" % counts
	if failure.is_empty():
		failure = _tide_pieces_failure(backdrop)
	if failure.is_empty():
		backdrop.call("show_game", {})
		var scene := backdrop.call("shown_scene") as BoardScene
		if backdrop.call("shown_key") != "Default" or scene.tile_nodes().size() != WELCOME_TILES:
			failure = "the empty entry does not bring the welcome board back"
	backdrop.free()
	return failure


func _board_failure(backdrop: Control, entry: Dictionary) -> String:
	var path: String = backdrop.call("board_path", backdrop.call("key_of", entry))
	if not ResourceLoader.exists(path):
		return "no backdrop file %s for %s" % [path, entry.name]
	var board := SiBoard.from_dict((load(path) as JSON).data)
	var land := board.tiles.filter(func(tile: SiTile) -> bool: return tile.kind == null or tile.kind == SiTileKind.LAND or tile.kind == SiTileKind.LODE)
	var scene := backdrop.call("shown_scene") as BoardScene
	if backdrop.call("shown_key") != backdrop.call("key_of", entry) or not scene.visible:
		return "%s is not on show with animations off" % entry.name
	if scene.tile_nodes().size() != board.tiles.size() or scene.dealt_tiles().size() != land.size():
		return "%s shows %d tiles (%d land), its board has %d (%d land)" % [entry.name, scene.tile_nodes().size(), scene.dealt_tiles().size(), board.tiles.size(), land.size()]
	var has_sea := board.tiles.any(func(tile: SiTile) -> bool: return tile.kind == SiTileKind.SEA)
	if has_sea != ScenarioText.is_map(entry.scenario):
		return "%s has sea %s" % [entry.name, has_sea]
	var visible_boards := backdrop.find_children("*", "BoardScene", true, false).filter(func(node: Node) -> bool: return (node as Node3D).visible)
	if visible_boards.size() != 1:
		return "%d boards visible at once" % visible_boards.size()
	return ""


func _tide_pieces_failure(backdrop: Control) -> String:
	backdrop.call("show_game", GameChoice.entries()[-1])
	var scene := backdrop.call("shown_scene") as BoardScene
	if scene.piece_count() == 0:
		return "the tide board shows no pieces"
	var board := SiBoard.from_dict((load("res://assets/backdrops/TideAndWatchfires.json") as JSON).data)
	for corner in board.watchfires.size():
		if board.watchfires[corner] != null and scene.node_of("f%d" % corner) == null:
			return "the tide board does not show the watchfire on corner %d" % corner
	return ""


## With animations on the old board stays until the fade's midpoint, then the new one shows and fades back in.
func _fade_failure(settings: Node) -> String:
	settings.animation_speed = 2
	var backdrop := _backdrop()
	await process_frame
	var reefs := GameChoice.entries()[1]
	backdrop.call("show_game", reefs)
	if backdrop.call("shown_key") != "Default":
		backdrop.free()
		return "the board swapped at once with animations on"
	var deadline := SiTestSupport.deadline_in(3000)
	while backdrop.call("shown_key") != "OuterReefs" and not SiTestSupport.expired(deadline):
		await process_frame
	# A second wish during the fade wins once the fade ends.
	backdrop.call("show_game", {})
	backdrop.call("show_game", GameChoice.entries()[2])
	while backdrop.call("shown_key") != "MistyReach" and not SiTestSupport.expired(deadline):
		await process_frame
	var container := backdrop.get_child(0) as CanvasItem
	while container.modulate.a < 1.0 and not SiTestSupport.expired(deadline):
		await process_frame
	var failure := ""
	if backdrop.call("shown_key") != "MistyReach":
		failure = "the fade ended on %s" % backdrop.call("shown_key")
	elif container.modulate.a < 1.0:
		failure = "the backdrop stayed faded at %.2f" % container.modulate.a
	backdrop.free()
	return failure


## The create form shows the chosen game and the welcome board once closed; the lobby room shows its lobby's game.
func _screens_failure() -> String:
	var net := root.get_node("Net")
	var original: SiClient = net.client
	var client := SiRecordingClient.new()
	net.client = client
	var main := (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	net.online.emit(SiUser.from_dict({"id": "u1", "name": "Ada", "kind": "Guest"}), null)
	await process_frame
	var failure := await _form_failure(main)
	if failure.is_empty():
		failure = await _room_failure(main, client)
	main.free()
	client.free()
	net.client = original
	return failure


func _shown(main: Node) -> String:
	var backdrop: Control = main.get("_backdrop")
	return "none" if backdrop == null else backdrop.call("shown_key")


func _form_failure(main: Node) -> String:
	if _shown(main) != "Default":
		return "the lobby browser shows %s before the form opens" % _shown(main)
	(main.find_child("NewLobbyButton", true, false) as Button).pressed.emit()
	# The form takes the focus a frame later.
	await process_frame
	var option := main.find_child("GameOption", true, false) as OptionButton
	for index in GameChoice.entries().size():
		option.select(index)
		option.item_selected.emit(index)
		var expected: String = (load("res://scripts/screens/welcome_backdrop.gd") as GDScript).call("key_of", GameChoice.entries()[index])
		if _shown(main) != expected:
			return "choosing %s shows %s" % [GameChoice.entries()[index].name, _shown(main)]
	(main.find_child("CancelButton", true, false) as Button).pressed.emit()
	if _shown(main) != "Default":
		return "closing the form leaves %s on show" % _shown(main)
	return ""


func _room_failure(main: Node, client: SiClient) -> String:
	var info := {
		"id": 7, "name": "Reach", "owner": {"id": "u1", "name": "Ada", "kind": "Guest"}, "has_password": false,
		"started": false, "points_to_win": 13, "bot_difficulty": "Heuristic", "away_policy": "BotTakesOver", "turn_seconds": 0,
		"rules": {"even_dice": false, "harbour_master": false, "newcomer_shelter": false}, "scenario": "MistyReach", "ruleset": "Classic",
	}
	var details := {"info": info, "seats": [{"type": "Open"}]}
	client.lobby_state_received.emit(SiServerMessageLobbyState.from_dict({"lobby": details}))
	await process_frame
	if _shown(main) != "MistyReach":
		return "the lobby room of a Misty Reach lobby shows %s" % _shown(main)
	client.lobby_left_received.emit(SiServerMessageLobbyLeft.new())
	await process_frame
	if _shown(main) != "Default":
		return "the lobby browser after leaving shows %s" % _shown(main)
	return ""
