extends SceneTree
## Runs inside a copy of the game project (client/godot): the cards of the 3D table are alive only while animations
## run. In instant mode (speed Off, or skipping while unfocused) idle sway and hover move nothing; with animations a
## hovered stack lifts its top card and the lift returns to rest, and the cards sway without their origins moving.
## Usage: godot --headless --path <copy of client/godot> -s card_life_test.gd -- <fixtures.json>

const SLOT := Vector2(1260.0, 676.0)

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
	root.size = Vector2i(1600, 900)
	if _fixtures.is_empty():
		return _finish("missing fixtures")
	_run()
	return false


func _run() -> void:
	_finish(await _failure())


func _finish(failure: String) -> bool:
	for board in _boards:
		board.player.release()
		board.free()
	for client in _clients:
		client.free()
	if failure.is_empty():
		SiTestSupport.finish(self, 0, "CARD_LIFE_OK")
	else:
		SiTestSupport.finish(self, 1, "CARD_LIFE_FAILED %s" % failure)
	return true


## A table board of the middle fixture with `edit` applied to the view and exactly `legal` as legal actions;
## returns [board, client, own seat].
func _board() -> Array:
	var message: Dictionary = (_fixtures["middle"] as Dictionary).duplicate(true)
	message["view"]["phase"] = {"type": "Main"}
	message["view"]["current"] = message["seat"]
	message["legal_actions"] = [{"type": "Discard", "resources": [1, 0, 0, 0, 0]}]
	message["view"]["phase"] = {"type": "Discard", "owed": [{"seat": message["seat"], "cards": 1}]}
	message["view"]["own"]["hand"] = [3, 1, 0, 0, 0]
	message["view"]["own"]["development_cards"] = ["Knight", "Monopoly", "Monopoly", "VictoryPoint"]
	var client := SiRecordingClient.new()
	var board := Board3D.new()
	for previous in _boards:
		previous.visible = false
	_boards.append(board)
	_clients.append(client)
	root.add_child(board)
	board.size = SLOT
	var player := EventPlayer.new()
	board.add_child(player)
	player.bind(GameState.new(client, SiServerMessage.from_dict(message) as SiServerMessageGameStarted))
	board.bind(player)
	board.table_hud.bind(player, SeatNames.new())
	await process_frame
	await process_frame
	return [board, client, int(message["seat"])]



func _rests(holder: Node3D) -> Array[Transform3D]:
	var rests: Array[Transform3D] = []
	for card in holder.get_children():
		rests.append(CardLife.rest_of(card as Node3D))
	return rests


func _drift(holder: Node3D, rests: Array[Transform3D]) -> float:
	var worst := 0.0
	for index in rests.size():
		var pose := (holder.get_child(index) as Node3D).transform
		worst = maxf(worst, pose.origin.distance_to(rests[index].origin))
		worst = maxf(worst, (pose.basis.get_euler() - rests[index].basis.get_euler()).length())
	return worst


func _failure() -> String:
	var bound := await _board()
	var board := bound[0] as Board3D
	var hud := board.table_hud
	var stack := hud.hand.stack_control("Clay")
	var rests := _rests(stack.visual)
	if rests.size() < 2 or not stack.enabled:
		return "the fixture has no usable stack of several cards to hover"
	var player := board.player
	player.speed_factor = 0.0
	hud._process(0.0)
	stack.set_hovered(true)
	for step in 40:
		hud.life.advance(0.1)
	if _drift(stack.visual, rests) > 0.0:
		return "cards move in instant mode (speed Off)"
	player.speed_factor = 1.0
	player.skip_when_unfocused = true
	player._unfocused = true
	hud._process(0.0)
	if hud.life.rate != 0.0:
		return "skipping while unfocused leaves the cards moving"
	player._unfocused = false
	hud._process(0.0)
	for step in 40:
		hud.life.advance(0.1)
	var top := stack.visual.get_child(stack.visual.get_child_count() - 1) as Node3D
	var lifted := top.position.y - rests[rests.size() - 1].origin.y
	if lifted < CardLife.HOVER_RISE * 0.9:
		return "a hovered stack lifted its top card by %.4f only" % lifted
	var swayed := false
	stack.set_hovered(false)
	for step in 60:
		hud.life.advance(0.1)
		swayed = swayed or _drift(stack.visual, rests) > 0.002
	if not swayed:
		return "the cards of a resting stack do not sway"
	var back := top.position.distance_to(rests[rests.size() - 1].origin)
	if back > 0.001:
		return "the top card is %.4f from its rest after the hover ended" % back
	for card in stack.visual.get_children():
		if CardLife.rest_of(card as Node3D).origin.distance_to(rests[card.get_index()].origin) > 0.0:
			return "motion changed the resting pose of a card"
	var failure := await _gap_failure(hud, stack)
	return failure if not failure.is_empty() else _fan_failure(hud)


## Under the liveliest sway, a hover and a wobble no card dips into the printed top of the card below it.
func _gap_failure(hud: TableHud, stack: TableControl) -> String:
	var cards := stack.visual.get_children()
	var printed_top := CardArt.THICKNESS + CardArt.FIELD_LIFT * 2.5
	if CardArt.STACK_STEP - printed_top < 0.002:
		return "stacked cards rest only %.4f apart above the printed top" % (CardArt.STACK_STEP - printed_top)
	hud.hand.set_active(true)
	hud.life.kick(stack.visual, 1.8)
	stack.set_hovered(true)
	var least := INF
	for step in 400:
		hud.life.advance(0.03)
		if step == 200:
			stack.set_hovered(false)
		for index in range(1, cards.size()):
			for corner in [Vector3(-1, 0, -1), Vector3(1, 0, -1), Vector3(-1, 0, 1), Vector3(1, 0, 1)]:
				var local := Vector3(corner.x * CardArt.HALF.x, 0.0, corner.z * CardArt.HALF.y)
				var below: float = ((cards[index - 1] as Node3D).transform * local).y
				var above: float = ((cards[index] as Node3D).transform * local).y
				least = minf(least, above - below)
	if least < printed_top + 0.0005:
		return "a card comes within %.4f of the printed top of the card below it" % (least - printed_top)
	return ""


## The fanned development stacks overlap sideways: each one must lie wholly above the cards of the stack before it, or
## the overlapping faces share a plane and z-fight.
func _fan_failure(hud: TableHud) -> String:
	var printed_top := CardArt.THICKNESS + CardArt.FIELD_LIFT * 2.5
	var stacks: Array[TableControl] = []
	for card in SiDevelopmentCard.VALUES:
		var control := hud.hand.dev_control(card)
		if control.visible:
			stacks.append(control)
	stacks.sort_custom(func(left: TableControl, right: TableControl) -> bool: return left.position.x < right.position.x)
	if stacks.size() < 3:
		return "the fixture fans only %d development stacks" % stacks.size()
	var slot := OwnSideArt.hand_slot(OwnHand.DEV_SLOT).affine_inverse()
	for index in range(1, stacks.size()):
		var lowest := INF
		for card in stacks[index].visual.get_children():
			lowest = minf(lowest, (slot * stacks[index].transform * (card as Node3D).transform).origin.y)
		var highest := -INF
		for card in stacks[index - 1].visual.get_children():
			highest = maxf(highest, (slot * stacks[index - 1].transform * (card as Node3D).transform).origin.y)
		if lowest - highest < printed_top + 0.0005:
			return "development stack %d starts %.4f above the top card of the stack it overlaps (needs %.4f)" % [index, lowest - highest, printed_top]
	return ""
