extends SceneTree
## Runs inside a copy of the game project (client/godot): the 3D trade mat. The cards of a stack lie a clear step apart
## (equal heights z-fight), the give slots print the offered count over "of held" and grey a resource the hand lacks, a count change keeps
## the card nodes. The mat floats at the middle, a push down leaves the map free, its tab restores it and closing drops the offer.
## Usage: godot --headless --path <copy of client/godot> -s table_trade_mat_test.gd -- <fixtures.json>

## The default window: the mat is laid out for it.
const SLOT := Vector2(1600.0, 900.0)
## The gap of the status cards to the window edge and to the island area, as in the game screen.
const CARDS_MARGIN := 12.0
const HAND: Array[int] = [5, 0, 1, 2, 2]
## The mat lifts its cards clearly further apart than the hand tray: it is seen from further away, at a smaller scale.
const MIN_STEP_FACTOR := 1.25
## Neighbouring stacks stand at least this far apart on screen: full-size cards, not 20 px ones.
const MIN_CARD_PIXELS := 60.0

var _fixtures: Dictionary = {}
var _started := false
var _board: Board3D = null
var _client: SiRecordingClient = null
## The table area the board is fitted into.
var _area := Rect2()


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
	for check: Callable in [_stack_failure, _count_failure, _grey_failure, _in_place_failure, _minus_failure, _centred_failure, _push_down_failure, _close_failure]:
		if failure.is_empty():
			failure = await check.call()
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
	_area = Rect2(Vector2(covered, TableStatusBar.RESERVED_HEIGHT), SLOT - Vector2(covered, TableStatusBar.RESERVED_HEIGHT))
	_board.set_fit_rect(_area)
	_board.table_hud.bind(player, SeatNames.new())
	await process_frame
	await process_frame
	_board.table_hud.hand.trade_control.activated.emit()
	await _frames()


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
		var slot := mat.slot_at(1, index)
		if slot.count_label.text != str(mat.give[index]) or slot.held_label.text != "of %d" % HAND[index]:
			return "give slot %d reads '%s' '%s', not '%d' 'of %d'" % [index, slot.count_label.text, slot.held_label.text, mat.give[index], HAND[index]]
	mat.add_receive(3)
	if mat.slot_at(-1, 3).count_label.text != "1" or not mat.slot_at(-1, 3).held_label.text.is_empty():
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


## Every slot owns a minus token directly under it: shown and clickable only while the slot holds cards, the same node
## through count changes, and named for the playtest ("less give Clay").
func _minus_failure() -> String:
	var mat := _mat()
	mat.give = [0, 0, 0, 0, 0]
	mat.receive = [0, 0, 0, 0, 0]
	mat.give[2] = 1
	mat.refresh()
	var kept := {}
	for side in [-1, 1]:
		for index in SiResource.VALUES.size():
			var slot := mat.slot_at(side, index)
			kept[slot.name] = slot.minus
			var holds: bool = side > 0 and index == 2
			if slot.minus.visual.visible != holds or slot.minus.enabled != holds:
				return "the minus of %s is %s with %s" % [slot.name, "shown" if slot.minus.visual.visible else "hidden", "cards" if holds else "no cards"]
			if not is_zero_approx(slot.minus.position.x) or slot.minus.position.z <= 0.0:
				return "the minus of %s is not under its slot: %s" % [slot.name, slot.minus.position]
			if slot.minus.label != "less %s" % slot.label:
				return "the minus of %s is named %s" % [slot.name, slot.minus.label]
	mat.give[2] = 3
	mat.refresh()
	for side in [-1, 1]:
		for index in SiResource.VALUES.size():
			var slot := mat.slot_at(side, index)
			if kept[slot.name] != slot.minus:
				return "a count change re-created the minus of %s" % slot.name
	return ""


## Open, the mat floats in the middle of the table area, every slot on screen with cards a readable size apart.
func _centred_failure() -> String:
	var mat := _mat()
	var area := _area
	if not mat.visible or mat.minimised:
		return "the open mat is %s" % ("hidden" if not mat.visible else "pushed down")
	var middle := _board.camera_rig.project(mat.global_position)
	if middle.distance_to(area.get_center()) > area.size.y * 0.08:
		return "the mat stands at %s, not the middle %s" % [middle, area.get_center()]
	for slot in [mat.slot_at(-1, 0), mat.slot_at(-1, 4), mat.slot_at(1, 0), mat.slot_at(1, 4)]:
		if not Rect2(Vector2.ZERO, SLOT).grow(-20.0).has_point(_board.camera_rig.project(slot.global_position)):
			return "%s is off screen" % slot.name
	var pitch := _board.camera_rig.project(mat.slot_at(1, 0).global_position).distance_to(_board.camera_rig.project(mat.slot_at(1, 1).global_position))
	if pitch < MIN_CARD_PIXELS:
		return "the slots stand %f px apart, under %f" % [pitch, MIN_CARD_PIXELS]
	return ""


## Pushed down, the mat leaves the board's middle free for the map and shows a tab at the bottom edge; the tab restores it.
func _push_down_failure() -> String:
	var mat := _mat()
	_press("Push down")
	await _frames()
	var area := _area
	if mat.visible or not mat.tab.visible:
		return "pushed down, the mat is %s and the tab is %s" % ["shown" if mat.visible else "hidden", "shown" if mat.tab.visible else "hidden"]
	var tab := _board.camera_rig.project(mat.tab.global_position)
	if tab.y < area.end.y - area.size.y * 0.12 or not area.has_point(tab):
		return "the tab stands at %s, not at the bottom edge of %s" % [tab, area]
	var picked := _board.table_controls.pick(area.get_center())
	if picked != null:
		return "pushed down, the board's middle still lies under '%s'" % picked.label
	if not mat.opened:
		return "pushing down ended the trade"
	_press("Show trade")
	await _frames()
	if not mat.visible or mat.tab.visible or mat.minimised:
		return "the tab did not bring the mat back"
	return _centred_failure()


func _close_failure() -> String:
	var mat := _mat()
	mat.add_give(0)
	_press("Close trade")
	await _frames()
	if mat.visible or mat.opened or mat.tab.visible:
		return "closing left the mat open"
	if mat.give != [0, 0, 0, 0, 0] or mat.receive != [0, 0, 0, 0, 0]:
		return "closing kept the offer give %s get %s" % [mat.give, mat.receive]
	return ""


func _press(label: String) -> void:
	for control in _board.table_controls.clickable():
		if control.label == label:
			control.activated.emit()
			return
	push_error("no clickable control '%s'" % label)


## Long enough for the mat's slide (under half a second at normal speed) to end.
func _frames() -> void:
	await create_timer(0.9).timeout
	await process_frame
