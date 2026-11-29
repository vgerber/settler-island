extends SceneTree
## Runs inside a copy of the game project (client/godot): the 3D trade mat. The cards of a stack lie a clear step apart
## (equal heights z-fight), the give slots print "offered/held" and grey a resource the hand lacks, a count change keeps
## the card nodes, and the mat stands clear of the hand tray and the bank rack.
## Usage: godot --headless --path <copy of client/godot> -s table_trade_mat_test.gd -- <fixtures.json>

## The default window: the mat is laid out for it.
const SLOT := Vector2(1600.0, 900.0)
## The gap of the status cards to the window edge and to the island area, as in the game screen.
const CARDS_MARGIN := 12.0
const HAND: Array[int] = [5, 0, 1, 2, 2]
## The mat lifts its cards clearly further apart than the hand tray: it is seen from further away, at a smaller scale.
const MIN_STEP_FACTOR := 1.25

var _fixtures: Dictionary = {}
var _started := false
var _board: Board3D = null
var _client: SiRecordingClient = null


func _init() -> void:
	var text := FileAccess.get_file_as_string(SiTestSupport.argument(0))
	_fixtures = JSON.parse_string(text) if not text.is_empty() else {}


func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	root.size = Vector2i(1600, 900)
	if _fixtures.is_empty():
		return _finish("missing fixtures")
	_run()
	return false


func _run() -> void:
	var failure := ""
	await _open_board()
	for check: Callable in [_stack_failure, _count_failure, _grey_failure, _in_place_failure, _footprint_failure]:
		if failure.is_empty():
			failure = check.call()
	_finish(failure)


func _finish(failure: String) -> bool:
	if _board != null:
		_board.player.release()
		_board.free()
	if _client != null:
		_client.free()
	if failure.is_empty():
		SiTestSupport.finish(self, 0, "TABLE_TRADE_MAT_OK")
	else:
		SiTestSupport.finish(self, 1, "TABLE_TRADE_MAT_FAILED %s" % failure)
	return true


## The own seat on the move with `HAND` and the mat open.
func _open_board() -> void:
	var message: Dictionary = (_fixtures["middle"] as Dictionary).duplicate(true)
	message["view"]["phase"] = {"type": "Main"}
	message["view"]["current"] = message["seat"]
	message["view"]["own"]["hand"] = HAND
	message["view"]["own"]["bank_rates"] = [4, 3, 4, 2, 4]
	message["legal_actions"] = [{"type": "EndTurn"}, {"type": "BankTrade", "give": "Clay", "receive": "Ore"}]
	_client = SiRecordingClient.new()
	_board = Board3D.new()
	root.add_child(_board)
	_board.size = SLOT
	var player := EventPlayer.new()
	_board.add_child(player)
	player.bind(GameState.new(_client, SiServerMessage.from_dict(message) as SiServerMessageGameStarted))
	_board.bind(player)
	var covered := CARDS_MARGIN * 2.0 + PlayerStatusCard.WIDTH
	_board.set_fit_rect(Rect2(Vector2(covered, TableStatusBar.RESERVED_HEIGHT), SLOT - Vector2(covered, TableStatusBar.RESERVED_HEIGHT)))
	_board.table_hud.bind(player, SeatNames.new())
	await process_frame
	await process_frame
	_board.table_hud.hand.trade_control.activated.emit()
	await process_frame


func _mat() -> TradeMat:
	return _board.table_hud.bank.mat


func _stack_failure() -> String:
	var mat := _mat()
	for click in 5:
		mat.add_give(0)
	for click in 9:
		mat.add_receive(4)
	for slot in [mat.slot_at(1, 0), mat.slot_at(-1, 4)]:
		var heights: Array[float] = []
		for card: Node3D in slot.cards.get_children():
			heights.append(CardLife.rest_of(card).origin.y)
		if heights.size() < 5:
			return "%s shows %d card nodes for a count above 4" % [slot.name, heights.size()]
		for index in range(1, heights.size()):
			if heights[index] - heights[index - 1] < CardArt.STACK_STEP * MIN_STEP_FACTOR:
				return "cards %d and %d of %s lie %f apart, less than the mat step" % [index - 1, index, slot.name, heights[index] - heights[index - 1]]
	mat.receive[4] = 0
	mat.refresh()
	return ""


func _count_failure() -> String:
	var mat := _mat()
	for index in SiResource.VALUES.size():
		var want := "%d/%d" % [mat.give[index], HAND[index]]
		if mat.slot_at(1, index).count_label.text != want:
			return "give slot %d reads '%s', not '%s'" % [index, mat.slot_at(1, index).count_label.text, want]
	mat.add_receive(3)
	if mat.slot_at(-1, 3).count_label.text != "1":
		return "the get slot of wheat reads '%s', not '1'" % mat.slot_at(-1, 3).count_label.text
	return ""


func _grey_failure() -> String:
	var mat := _mat()
	for index in SiResource.VALUES.size():
		for card: MeshInstance3D in mat.slot_at(1, index).cards.get_children():
			var greyed := card.material_override == ClayMaterials.stock_greyed()
			if greyed != (HAND[index] == 0):
				return "the give card of resource %d is %s with %d held" % [index, "grey" if greyed else "not grey", HAND[index]]
	return ""


## A count change adds or removes the top card only: the nodes below stay, a rebuilt node is blank for a frame.
func _in_place_failure() -> String:
	var mat := _mat()
	mat.give[0] = 2
	mat.refresh()
	var slot := mat.slot_at(1, 0)
	var before := slot.cards.get_children()
	mat.add_give(0)
	var after := slot.cards.get_children()
	if after.size() != before.size() + 1:
		return "one more card changed the shown stack from %d to %d nodes" % [before.size(), after.size()]
	for index in before.size():
		if before[index] != after[index]:
			return "card %d of the give stack was re-created by a count change" % index
	return ""


func _footprint_failure() -> String:
	var anchors := TableAnchors.new(_board.camera_rig)
	var bank := BankAnchors.new(_board.camera_rig)
	var mat := _footprint(bank.mat_origin(), Vector2(BankArt.MAT_HALF_WIDTH, BankArt.MAT_HALF_DEPTH) * BankAnchors.MAT_SCALE)
	var hand := _footprint(anchors.hand_point() + Vector3(0.0, 0.0, 0.04 * TableAnchors.HAND_SCALE), Vector2(OwnSideArt.HAND_HALF_WIDTH, 0.38) * TableAnchors.HAND_SCALE)
	var rack := _footprint(bank.bank_origin(), Vector2(BankArt.RACK_HALF_WIDTH, BankArt.RACK_HALF_DEPTH) * BankAnchors.BANK_SCALE)
	if mat.intersects(hand):
		return "the trade mat overlaps the hand tray"
	if mat.intersects(rack):
		return "the trade mat overlaps the bank rack"
	return ""


func _footprint(centre: Vector3, half: Vector2) -> Rect2:
	return Rect2(Vector2(centre.x, centre.z) - half, half * 2.0)
