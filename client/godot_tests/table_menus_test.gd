extends SceneTree
## Runs inside a copy of the game project: the 3D table at 1280x720 has no widget over the board (only the sub viewport
## that draws it), every visible `Label3D` of the table is at least 13 px tall (nothing held up, the game-over sign, the trade
## mat, a steal), and the game-over sign takes every click away from the board and offers one way back.
## Usage: godot --headless --path <copy of client/godot> -s table_menus_test.gd -- <fixtures.json>

const MIN_PIXELS := 13.0
const WINDOW := Vector2(1280.0, 720.0)
## The status cards stand left of the island.
const FIT_LEFT := 210.0

var _fixtures: Dictionary = {}
var _started := false
var _boards: Array[Board3D] = []
var _clients: Array[SiRecordingClient] = []


func _init() -> void:
	var text := FileAccess.get_file_as_string(SiTestSupport.argument(0))
	_fixtures = JSON.parse_string(text) if not text.is_empty() else {}


func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	root.size = Vector2i(WINDOW)
	if _fixtures.is_empty():
		return _finish("missing fixtures")
	_run()
	return false


func _run() -> void:
	var failure := ""
	for check: Callable in [_default_failure, _game_over_failure, _trade_failure, _steal_failure]:
		if failure.is_empty():
			failure = await check.call()
	_finish(failure)


func _finish(failure: String) -> bool:
	for board in _boards:
		board.player.release()
		board.free()
	for client in _clients:
		client.free()
	if failure.is_empty():
		SiTestSupport.finish(self, 0, "MENUS_OK")
	else:
		SiTestSupport.finish(self, 1, "MENUS_FAILED %s" % failure)
	return true


func _default_failure() -> String:
	var board := await _board(_message("Main"))
	var widgets := board.find_children("*", "Control", true, false).filter(func(node: Node) -> bool: return (node as Control).is_visible_in_tree() and not node is SubViewportContainer)
	if not widgets.is_empty():
		return "the board has the widget %s over it" % widgets[0].get_path()
	var failure := _label_failure(board, "table")
	if not failure.is_empty():
		return failure
	return _board_target_failure(board)


func _game_over_failure() -> String:
	var board := await _board(_message("Finished"))
	if not board.table_hud.menus.game_over.visible:
		return "the game-over sign does not open by itself"
	var failure := _label_failure(board, "game over")
	if not failure.is_empty():
		return failure
	var labels: Array[String] = []
	for clickable in board.clickables():
		labels.append(str(clickable["label"]))
	labels.sort()
	if labels != ["Show board"]:
		return "the game-over sign offers %s" % [labels]
	if not board.table_hud.menus.is_open():
		return "the game-over sign is not the open menu"
	return await _way_back_failure(board)


## The finished game offers exactly one visible way back, the button on the turn card, and pressing it asks to leave.
func _way_back_failure(board: Board3D) -> String:
	var status := TableStatusBar.new()
	root.add_child(status)
	status.bind(board.player, SeatNames.new())
	await _frames(2)
	var leaves := []
	status.leave_requested.connect(func() -> void: leaves.append(true))
	var ways := root.find_children("*", "Button", true, false).filter(func(node: Node) -> bool: return (node as Button).is_visible_in_tree() and (node as Button).text == "Back to lobbies")
	var sign_ways := board.clickables().filter(func(clickable: Dictionary) -> bool: return str(clickable["label"]).contains("lobb"))
	var failure := "" if ways.size() == 1 and sign_ways.is_empty() else "the game over offers %d buttons and %d table controls back" % [ways.size(), sign_ways.size()]
	if failure.is_empty():
		(ways[0] as Button).pressed.emit()
		failure = "" if leaves.size() == 1 else "pressing the way back did not ask to leave"
	status.free()
	return failure


## The trade mat open with a card asked and one given shows its rates and counts.
func _trade_failure() -> String:
	var message := _message("Main")
	message["view"]["own"]["hand"] = [4, 3, 1, 2, 2]
	message["view"]["own"]["bank_rates"] = [4, 3, 4, 2, 4]
	message["legal_actions"] = [{"type": "EndTurn"}, {"type": "BankTrade", "give": "Clay", "receive": "Ore"}]
	var board := await _board(message)
	var bank := board.table_hud.bank
	board.table_hud.hand.trade_control.activated.emit()
	for click in 4:
		bank.mat.slot_at(1, 0).activated.emit()
	bank.mat.slot_at(-1, 4).activated.emit()
	await create_timer(0.9).timeout
	await _frames(2)
	return _label_failure(board, "trade")


## Two seats can be robbed: their "Rob" captions stand at the seats.
func _steal_failure() -> String:
	var message := _message("Main")
	message["view"]["phase"] = {"type": "Steal", "tile": 0, "resume": "Main"}
	message["legal_actions"] = [{"type": "Steal", "victim": 0}, {"type": "Steal", "victim": 2}]
	var board := await _board(message)
	await _frames(2)
	var failure := _label_failure(board, "steal")
	if not failure.is_empty():
		return failure
	var captions := board.table_hud.find_children("*", "Label3D", true, false).filter(func(node: Node) -> bool: return (node as Label3D).is_visible_in_tree() and (node as Label3D).text.begins_with("Rob"))
	return "" if captions.size() == 2 else "steal shows %d 'Rob' captions instead of 2" % captions.size()


func _board_target_failure(board: Board3D) -> String:
	if board.clickables().filter(func(clickable: Dictionary) -> bool: return str(clickable["label"]).begins_with("target")).is_empty():
		return "no board target is listed while no menu is open"
	return ""


## Every visible text is at least `MIN_PIXELS` tall (its letter height, the size of the font) at the default camera.
func _label_failure(board: Board3D, state: String) -> String:
	var small: PackedStringArray = []
	for node in board.table_hud.find_children("*", "Label3D", true, false):
		var label := node as Label3D
		if not label.is_visible_in_tree() or label.text.is_empty():
			continue
		var pixels := _letter_pixels(board, label)
		if pixels < MIN_PIXELS:
			small.append("'%s' (%s, %.1f px)" % [label.text.left(14), label.get_parent().name, pixels])
	return "" if small.is_empty() else "%s: %s" % [state, ", ".join(small)]


func _letter_pixels(board: Board3D, label: Label3D) -> float:
	var world := label.pixel_size * label.font_size * label.global_basis.x.length()
	var centre := label.global_position
	var up := board.camera_rig.camera.global_basis.y
	return board.camera_rig.project(centre).distance_to(board.camera_rig.project(centre + up * world))


func _message(phase: String) -> Dictionary:
	var message: Dictionary = (_fixtures["middle"] as Dictionary).duplicate(true)
	var own: int = message["seat"]
	message["view"]["current"] = own
	message["view"]["own"]["hand"] = [2, 3, 1, 2, 2]
	if phase == "Finished":
		message["view"]["phase"] = {"type": "Finished", "winner": 1}
		message["legal_actions"] = []
		return message
	message["view"]["phase"] = {"type": phase}
	message["legal_actions"] = [{"type": "EndTurn"}, {"type": "BuyDevelopmentCard"}, {"type": "BuildRoad", "edge": _free_edge(message["view"])}]
	return message


func _free_edge(view: Dictionary) -> int:
	var roads: Array = view["board"]["roads"]
	return roads.find(null)


func _board(message: Dictionary) -> Board3D:
	var started := SiServerMessage.from_dict(message) as SiServerMessageGameStarted
	for previous in _boards:
		previous.visible = false
	var client := SiRecordingClient.new()
	_clients.append(client)
	var board := Board3D.new()
	_boards.append(board)
	root.add_child(board)
	board.size = WINDOW
	var player := EventPlayer.new()
	board.add_child(player)
	player.bind(GameState.new(client, started))
	board.bind(player)
	board.table_hud.bind(player, SeatNames.new())
	board.table_hud.menus.bind(player, SeatNames.new())
	board.set_fit_rect(Rect2(FIT_LEFT, 0.0, WINDOW.x - FIT_LEFT, WINDOW.y))
	await _frames(2)
	return board


func _frames(count: int) -> void:
	for _frame in count:
		await process_frame
