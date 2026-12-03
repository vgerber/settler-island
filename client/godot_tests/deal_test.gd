extends SceneTree
## Runs inside a copy of the game project (client/godot): the opening deal of `Board3D`. It starts only in a fresh
## first setup turn with animations on (not on a mid-game rejoin, not in the second setup round, not with animations
## off), it takes no board input while it plays, a key skips it, and the skip (like the end of the clock) leaves every
## tile face up on its hex with its props, chip and the robber and piers in place. The board reports itself shown (the
## game screen then tells the server it is ready) at once without a deal and only once a deal is over.
## Usage: godot --headless --path <copy of client/godot> -s deal_test.gd -- <fixtures.json>

const SLOT := Vector2(1260.0, 676.0)

var _fixtures: Dictionary = {}
var _begun := false
var _failures: PackedStringArray = []
var _boards: Array[Board3D] = []
var _clients: Array[SiRecordingClient] = []
## The boards that emitted `board_shown`.
var _shown: Array[Board3D] = []


func _init() -> void:
	var text := FileAccess.get_file_as_string(SiTestSupport.argument(0))
	_fixtures = JSON.parse_string(text) if not text.is_empty() else {}


func _process(_delta: float) -> bool:
	if _begun:
		return false
	_begun = true
	_run()
	return false


func _run() -> void:
	if _fixtures.is_empty():
		SiTestSupport.finish(self, 1, "DEAL_FAILED missing fixtures")
		return
	root.size = Vector2i(1600, 900)
	_check_starts_only_in_a_fresh_setup()
	_check_board_input_is_blocked()
	_check_skip_ends_with_everything_in_place()
	await _check_a_key_skips()
	await _check_the_clock_ends_the_deal()
	for board in _boards:
		board.player.release()
		board.free()
	for client in _clients:
		client.free()
	if _failures.is_empty():
		SiTestSupport.finish(self, 0, "DEAL_OK")
		return
	SiTestSupport.finish(self, 1, "DEAL_FAILED %s" % "; ".join(_failures))


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)


func _board(message: Dictionary, speed := 1.0) -> Board3D:
	var started := SiServerMessage.from_dict(message) as SiServerMessageGameStarted
	var client := SiRecordingClient.new()
	_clients.append(client)
	var board := Board3D.new()
	root.add_child(board)
	board.size = SLOT
	var player := EventPlayer.new()
	board.add_child(player)
	player.bind(GameState.new(client, started))
	player.speed_factor = speed
	board.board_shown.connect(func() -> void: _shown.append(board))
	board.bind(player)
	_boards.append(board)
	return board


func _second_round() -> Dictionary:
	var message: Dictionary = (_fixtures["setup"] as Dictionary).duplicate(true)
	message["view"]["phase"]["round"] = "Second"
	return message


func _check_starts_only_in_a_fresh_setup() -> void:
	var fresh := _board(_fixtures["setup"])
	_expect(fresh.motion.deal.is_playing(), "a fresh setup does not deal")
	_expect(not _shown.has(fresh), "the board is reported shown while the deal plays")
	var rejoined := _board(_fixtures["middle"])
	_expect(not rejoined.motion.deal.is_playing(), "a game in progress deals on rejoin")
	_expect(_shown.has(rejoined), "a rejoined board is not reported shown")
	_expect(not _board(_second_round()).motion.deal.is_playing(), "the second setup round deals")
	var still := _board(_fixtures["setup"], 0.0)
	_expect(not still.motion.deal.is_playing(), "the deal plays with animations off")
	_expect(_shown.has(still), "a board without a deal is not reported shown")


func _check_board_input_is_blocked() -> void:
	var board := _board(_fixtures["setup"])
	var target := board.targets()[0]
	var pixel := board.screen_point(target)
	_expect(board.target_at(pixel) == null, "a target can be picked during the deal")
	_expect(board.clickables().is_empty(), "the deal lists clickables")
	var client := _clients[_clients.size() - 1]
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = pixel
	board._gui_input(click)
	_expect(client.sent.is_empty(), "a click during the deal sent an action")
	board.motion.deal.finish_all()
	_expect(board.target_at(pixel) != null, "the target is not pickable after the deal")


func _check_skip_ends_with_everything_in_place() -> void:
	var board := _board(_fixtures["setup"])
	var scene := board.scene
	var tiles := scene.tile_nodes()
	_expect(tiles[0].transform.basis != Basis.IDENTITY or tiles[0].position.x < -3.0, "the stack is not beside the board")
	board.motion.deal.finish_all()
	_expect(not board.motion.deal.is_playing(), "the skip leaves the deal running")
	_expect(_shown.count(board) == 1, "a skipped deal does not report the board shown once")
	var board_state := board.player.shown_view.board
	for index in tiles.size():
		var tile := tiles[index]
		var rest := board.geometry.tile_centers[index]
		_expect(tile.position.is_equal_approx(Vector3(rest.x, 0.0, rest.y)), "tile %d is not on its hex" % index)
		_expect(tile.basis.is_equal_approx(Basis.IDENTITY), "tile %d is not face up" % index)
		_expect((tile.get_node("Props") as Node3D).visible, "tile %d shows no props" % index)
		_expect(tile.get_child_count() == (2 if board_state.tiles[index].number != null else 1), "tile %d keeps a back or loses a chip" % index)
		var chip := tile.get_node_or_null("Chip") as Node3D
		if chip != null:
			_expect(chip.visible and is_equal_approx(chip.position.y, HexSlabArt.HEIGHT + HexSlabArt.chip_lift(HexSlabArt.terrain_of(board_state.tiles[index].resource))), "chip of tile %d is not placed" % index)
	var robber := scene.node_of("robber")
	_expect(robber.visible and is_equal_approx(robber.position.y, scene.robber_point(board_state.robber, board.geometry.tile_centers[board_state.robber]).y), "the robber is not placed")
	for pier in scene.port_nodes():
		_expect(pier.visible and is_equal_approx(pier.position.y, BoardArt.PIER_LIFT), "a pier is not up")


func _check_a_key_skips() -> void:
	var board := _board(_fixtures["setup"])
	await process_frame
	var key := InputEventKey.new()
	key.keycode = KEY_SPACE
	key.pressed = true
	board._input(key)
	_expect(not board.motion.deal.is_playing(), "a key does not skip the deal")


## At eight times the speed the clock runs out by itself.
func _check_the_clock_ends_the_deal() -> void:
	var board := _board(_fixtures["setup"], 8.0)
	await create_timer(DealMotion.DURATION / 8.0 + 0.6).timeout
	_expect(not board.motion.deal.is_playing(), "the deal never ends by itself")
	_expect(_shown.has(board), "the end of the deal does not report the board shown")
