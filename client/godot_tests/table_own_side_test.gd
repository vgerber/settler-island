extends SceneTree
## Runs inside a copy of the game project (client/godot): the own side of the 3D table. The supply rack shows exactly
## the pieces the view says are left, standing at the anchors; its rows arm a build kind only when it is legal; the
## hand tray has one stack per resource with the held count, every card on the anchor of its stack; a discard is
## chosen on the tray and sent by its token; playable development cards are clickable.
## Usage: godot --headless --path <copy of client/godot> -s table_own_side_test.gd -- <fixtures.json>

const SLOT := Vector2(1260.0, 676.0)
const TOLERANCE := 0.001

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
	var failure := ""
	for check: Callable in [_supply_failure, _build_rows_failure, _hand_failure, _cost_grey_failure, _refresh_failure, _discard_failure, _development_failure]:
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
		SiTestSupport.finish(self, 0, "TABLE_OWN_SIDE_OK")
	else:
		SiTestSupport.finish(self, 1, "TABLE_OWN_SIDE_FAILED %s" % failure)
	return true


## A table board of the middle fixture with `edit` applied to the view and exactly `legal` as legal actions;
## returns [board, client, own seat].
func _board(legal: Array, edit: Callable) -> Array:
	var message: Dictionary = (_fixtures["middle"] as Dictionary).duplicate(true)
	message["view"]["phase"] = {"type": "Main"}
	message["view"]["current"] = message["seat"]
	message["legal_actions"] = legal
	edit.call(message["view"], int(message["seat"]))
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


func _anchors(board: Board3D, seat: int) -> TableAnchors:
	var anchors := TableAnchors.new(board.camera_rig)
	anchors.own_seat = seat
	return anchors


func _click(board: Board3D, control: TableControl) -> void:
	var button := InputEventMouseButton.new()
	button.button_index = MOUSE_BUTTON_LEFT
	button.pressed = true
	button.position = board.table_controls.screen_point(control)
	board._gui_input(button)


func _supply_failure() -> String:
	var edit := func(view: Dictionary, seat: int) -> void:
		view["players"][seat]["roads_left"] = 11
		view["players"][seat]["settlements_left"] = 2
		view["players"][seat]["cities_left"] = 4
	var bound := await _board([], edit)
	var board := bound[0] as Board3D
	var anchors := _anchors(board, bound[2])
	var supply := board.table_hud.supply
	var left := {"road": 11, "settlement": 2, "city": 4}
	for kind: String in left:
		var pieces := supply.row_control(kind).visual.get_children()
		if pieces.size() != left[kind]:
			return "the rack shows %d %ss, the view says %d left" % [pieces.size(), kind, left[kind]]
		var slots := supply.piece_slots(kind)
		for index in pieces.size():
			var piece := pieces[index] as Node3D
			if piece.global_position.distance_to(anchors.supply_slot(bound[2], kind, slots[index])) > TOLERANCE:
				return "%s %d does not stand on its supply anchor" % [kind, index]
	return ""


func _build_rows_failure() -> String:
	var bound := await _board([{"type": "BuildRoad", "edge": 0}, {"type": "EndTurn"}], func(_view: Dictionary, _seat: int) -> void: pass)
	var board := bound[0] as Board3D
	var supply := board.table_hud.supply
	var armed: Array[Script] = []
	board.table_hud.build_requested.connect(func(kind: Script) -> void: armed.append(kind))
	if not supply.row_control("road").enabled or supply.row_control("settlement").enabled or supply.row_control("city").enabled:
		return "only the road row is armable while only a road is legal"
	_click(board, supply.row_control("road"))
	if armed != [SiActionBuildRoad] or not (bound[1] as SiRecordingClient).sent.is_empty():
		return "clicking the road row armed %s and sent actions" % [armed]
	_click(board, supply.row_control("city"))
	if armed.size() != 1:
		return "an illegal city row armed a build"
	board.table_hud.set_armed(SiActionBuildRoad)
	await process_frame
	await process_frame
	if not supply.row_control("road").selected:
		return "the armed road row is not held up"
	return ""


func _hand_failure() -> String:
	var held := [2, 0, 1, 9, 4]
	var edit := func(view: Dictionary, _seat: int) -> void:
		view["own"]["hand"] = held
		view["own"]["development_cards"] = ["Knight", "Knight", "VictoryPoint"]
	var bound := await _board([], edit)
	var board := bound[0] as Board3D
	var anchors := _anchors(board, bound[2])
	for slot in SiResource.VALUES.size():
		var resource: String = SiResource.VALUES[slot]
		var stack := board.table_hud.hand.stack_control(resource)
		var cards := stack.visual.get_children()
		if cards.size() != mini(held[slot], OwnHand.MAX_LAYERS) or stack.visible != (held[slot] > 0):
			return "the %s stack shows %d cards for %d held" % [resource, cards.size(), held[slot]]
		for index in cards.size():
			if (cards[index] as Node3D).global_position.distance_to(anchors.hand_card(resource, index)) > TOLERANCE:
				return "%s card %d does not lie on its anchor" % [resource, index]
	return _chip_line_failure(board)


## Every count chip, whatever its stack holds, rests on one screen line instead of riding on its top card.
func _chip_line_failure(board: Board3D) -> String:
	var heights: Array[float] = []
	for holder: Node3D in board.table_hud.hand.get_children().filter(func(node: Node) -> bool: return node.name.begins_with("Count") or node.name == "DevCount"):
		if not holder.visible:
			continue
		var mesh := holder.get_child(0) as MeshInstance3D
		heights.append(board.camera_rig.project(mesh.global_position).y)
	if heights.size() < 4:
		return "only %d count chips are visible on the tray" % heights.size()
	if heights.max() - heights.min() > 1.0:
		return "the tray's count chips sit on different lines: %s" % [heights]
	return ""


## A hand that pays a settlement but not a city: the settlement's cost cards stay in colour, the city's missing ore is grey.
func _cost_grey_failure() -> String:
	var bound := await _board([], func(view: Dictionary, _seat: int) -> void: view["own"]["hand"] = [1, 1, 1, 2, 1])
	var supply := (bound[0] as Board3D).table_hud.supply
	var costs := supply.get_node("Costs")
	for kind: String in ["road", "settlement", "city"]:
		var cost: Array = SiLimits.COSTS[OwnSupply.COST_KEYS[kind]]
		for resource in cost.size():
			if int(cost[resource]) == 0:
				continue
			var card := costs.get_node("Cost%s%d" % [OwnSupply.COST_KEYS[kind], resource]) as MeshInstance3D
			var covered: bool = [1, 1, 1, 2, 1][resource] >= int(cost[resource])
			if (card.material_override == ClayMaterials.stock()) != covered or (card.material_override == ClayMaterials.stock_greyed()) == covered:
				return "the %s cost card of resource %d is %s although the hand %s it" % [kind, resource, "full colour" if covered else "grey", "covers" if covered else "lacks"]
	return ""


## A refresh that changes no count must leave the cards, pieces and cost cards alone: a rebuilt node is blank for a
## frame, which made the whole own side blink on every flight that landed.
func _refresh_failure() -> String:
	var bound := await _board([{"type": "BuildRoad", "edge": 0}], func(view: Dictionary, _seat: int) -> void: view["own"]["hand"] = [2, 0, 1, 9, 4])
	var board := bound[0] as Board3D
	var stack := board.table_hud.hand.stack_control("Clay")
	var supply := board.table_hud.supply
	var before: Array[Node] = stack.visual.get_children() + supply.row_control("road").visual.get_children() + supply.get_node("Costs").get_children()
	board.table_hud.set_armed(SiActionBuildRoad)
	await process_frame
	await process_frame
	var after: Array[Node] = stack.visual.get_children() + supply.row_control("road").visual.get_children() + supply.get_node("Costs").get_children()
	if before.is_empty() or before != after:
		return "a refresh without a count change rebuilt the hand stack, the rack or its cost cards"
	return ""


func _discard_failure() -> String:
	var edit := func(view: Dictionary, seat: int) -> void:
		view["own"]["hand"] = [2, 1, 0, 0, 0]
		view["phase"] = {"type": "Discard", "owed": [{"seat": seat, "cards": 2}]}
	var legal := [{"type": "Discard", "resources": [2, 0, 0, 0, 0]}, {"type": "Discard", "resources": [1, 1, 0, 0, 0]}]
	var bound := await _board(legal, edit)
	var board := bound[0] as Board3D
	var hand := board.table_hud.hand
	var prompt := DiscardPrompt.new()
	root.add_child(prompt)
	var show := func() -> void: prompt.show_choice(hand.required(), hand.chosen_cards(), hand.matching() != null)
	hand.choice_changed.connect(show)
	prompt.confirm_requested.connect(hand.confirm)
	show.call()
	var clay := hand.stack_control("Clay")
	if not clay.enabled or not prompt.visible or not prompt.confirm_button().disabled:
		return "a discard offers no stack to pick from, hides the prompt or enables an empty choice"
	if prompt.progress_text() != "0 of 2 chosen" or prompt.confirm_button().text != "Discard 0 of 2":
		return "the empty choice reads '%s' and '%s'" % [prompt.progress_text(), prompt.confirm_button().text]
	var stack_nodes := clay.visual.get_children()
	_click(board, clay)
	if prompt.progress_text() != "1 of 2 chosen" or not prompt.confirm_button().disabled:
		return "one pick of two reads '%s', confirm disabled %s" % [prompt.progress_text(), prompt.confirm_button().disabled]
	_click(board, hand.stack_control("Wood"))
	if hand.chosen_cards() != [1, 1, 0, 0, 0] or prompt.confirm_button().disabled:
		return "two picks gave %s and the confirm is disabled %s" % [hand.chosen_cards(), prompt.confirm_button().disabled]
	if prompt.chip_texts() != ["1 Clay", "1 Wood"] or prompt.confirm_button().text != "Discard 2 cards":
		return "the chosen cards read %s and '%s'" % [prompt.chip_texts(), prompt.confirm_button().text]
	# Choosing a card only lifts it: a re-created stack node is blank for a frame and the tray blinked on every pick.
	if clay.visual.get_children() != stack_nodes:
		return "picking a card for the discard re-created the nodes of its stack"
	hand.unchoose(SiResource.VALUES.find("Wood"))
	if hand.chosen_cards() != [1, 0, 0, 0, 0] or prompt.chip_texts() != ["1 Clay"] or not prompt.confirm_button().disabled:
		return "unchoosing a Wood gave %s and %s" % [hand.chosen_cards(), prompt.chip_texts()]
	hand.put_back_all()
	if clay.visual.get_children() != stack_nodes:
		return "putting the cards back re-created the nodes of the stack"
	if hand.chosen_cards() != [0, 0, 0, 0, 0] or not prompt.chip_texts().is_empty():
		return "put all back did not empty the choice"
	for pick in 3:
		_click(board, clay)
	if hand.chosen_cards() != [2, 0, 0, 0, 0]:
		return "a third pick went beyond the held cards: %s" % [hand.chosen_cards()]
	prompt.confirm_button().pressed.emit()
	var sent: Array[SiAction] = (bound[1] as SiRecordingClient).sent
	hand.choice_changed.disconnect(show)
	prompt.free()
	if sent.size() != 1 or (sent[0] as SiActionDiscard).resources != [2, 0, 0, 0, 0]:
		return "confirming sent %d actions" % sent.size()
	return ""


func _development_failure() -> String:
	var edit := func(view: Dictionary, _seat: int) -> void:
		view["own"]["development_cards"] = ["Knight", "Knight", "VictoryPoint"]
		view["own"]["new_development_cards"] = ["Monopoly"]
	var bound := await _board([{"type": "PlayKnight"}, {"type": "EndTurn"}], edit)
	var board := bound[0] as Board3D
	var hand := board.table_hud.hand
	var knight := hand.dev_control(SiDevelopmentCard.KNIGHT)
	var victory := hand.dev_control(SiDevelopmentCard.VICTORY_POINT)
	if not knight.enabled or not knight.visible or knight.visual.get_child_count() != 2:
		return "the two knights are not one playable stack"
	if victory.enabled or not victory.visible:
		return "a victory point card is playable or missing"
	if hand.dev_control(SiDevelopmentCard.MONOPOLY).visible:
		return "a card bought this turn is clickable"
	var played: Array[String] = []
	board.table_hud.play_requested.connect(func(card: String) -> void: played.append(card))
	_click(board, knight)
	if played != [SiDevelopmentCard.KNIGHT]:
		return "clicking the knights requested %s" % [played]
	return ""
