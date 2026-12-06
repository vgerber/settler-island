extends SceneTree
## Runs inside a copy of the game project (game): the docked trade panel of the 3D table. The give cards print the
## offered count over "of held" with the bank rate and grey a resource the hand lacks, every card with a count has a
## minus that takes one back, the bank tile trades when the stacks are a legal bank trade and says what is missing
## otherwise, a click on a player limits the offer to them, nothing asked back makes the offer a gift the bank refuses, and the panel stands centred above the hand tray's count chips,
## pushes down to a tab and closes with the offer dropped.
## Usage: godot --headless --path <copy of game> -s table_trade_panel_test.gd -- <fixtures.json>

const SLOT := Vector2(1600.0, 900.0)
const HAND: Array[int] = [5, 0, 1, 2, 2]
const RATES: Array[int] = [4, 3, 4, 2, 4]
## A count chip reaches about this far above its centre on screen.
const CHIP_RADIUS_PIXELS := 18.0

var _fixtures: Dictionary = {}
var _started := false
var _board: Board3D = null
var _extra: Array[Node] = []
var _client: SiRecordingClient = null
var _panel_client: SiRecordingClient = null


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
	for check: Callable in [_count_failure, _grey_and_rate_failure, _minus_failure, _bank_failure, _bank_multiple_failure, _offer_failure, _gift_failure, _docked_failure, _push_down_failure, _close_failure, _six_seat_failure, _build_turn_failure]:
		if failure.is_empty():
			failure = await check.call()
		for node in _extra:
			if node is EventPlayer:
				(node as EventPlayer).release()
			node.free()
		_extra = []
	_finish(failure)


func _finish(failure: String) -> bool:
	if _board != null:
		_board.player.release()
		_board.free()
	if _client != null:
		_client.free()
	if failure.is_empty():
		SiTestSupport.finish(self, 0, "TABLE_TRADE_PANEL_OK")
	else:
		SiTestSupport.finish(self, 1, "TABLE_TRADE_PANEL_FAILED %s" % failure)
	return true


## The own seat on the move with `hand` and the panel open.
func _open_board(hand: Array[int] = HAND) -> void:
	var message: Dictionary = (_fixtures["middle"] as Dictionary).duplicate(true)
	message["view"]["phase"] = {"type": "Main"}
	message["view"]["current"] = message["seat"]
	message["view"]["own"]["hand"] = hand
	message["view"]["own"]["bank_rates"] = RATES
	message["legal_actions"] = [{"type": "EndTurn"}, {"type": "BankTrade", "give": [4, 0, 0, 0, 0], "receive": [0, 0, 0, 0, 1]}]
	_client = SiRecordingClient.new()
	_board = Board3D.new()
	root.add_child(_board)
	_board.size = SLOT
	var player := EventPlayer.new()
	_board.add_child(player)
	player.bind(GameState.new(_client, SiServerMessage.from_dict(message) as SiServerMessageGameStarted))
	_board.bind(player)
	var covered := 12.0 * 2.0 + PlayerStatusCard.WIDTH
	_board.set_fit_rect(Rect2(Vector2(covered, TableStatusBar.RESERVED_HEIGHT), SLOT - Vector2(covered, TableStatusBar.RESERVED_HEIGHT)))
	_board.table_hud.bind(player, SeatNames.new())
	await process_frame
	await process_frame
	_board.table_hud.hand.trade_control.activated.emit()
	await _frames()


func _panel() -> TradePanel:
	return _board.trade_panel


## A fresh board: an action sent clears the legal actions until the server answers, which closes the panel.
func _reset(hand: Array[int] = HAND) -> void:
	_board.player.release()
	_board.free()
	_client.free()
	await _open_board(hand)


## A left click at `point` of the card of `slot`, as the mouse sends it.
func _click(slot: TradeSlot, point: Vector2) -> void:
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = point
	slot._card.gui_input.emit(click)


func _count_failure() -> String:
	var panel := _panel()
	for click in 3:
		panel.add_give(0)
	panel.add_receive(3)
	for index in SiResource.VALUES.size():
		var slot := panel._give_slots[index]
		if slot._count_label.text != str(panel.give[index]) or slot._held_label.text != "/%d" % HAND[index]:
			return "give slot %d reads '%s' '%s', not '%d' '/%d'" % [index, slot._count_label.text, slot._held_label.text, panel.give[index], HAND[index]]
	var wanted := panel._get_slots[3]
	if wanted._count_label.text != "1" or not wanted._held_label.text.is_empty():
		return "the get slot of wheat reads '%s' '%s', not '1' and no limit" % [wanted._count_label.text, wanted._held_label.text]
	if panel._give_well.note_label.text != "3 clay" or panel._get_well.note_label.text != "1 wheat":
		return "the wells say '%s' and '%s'" % [panel._give_well.note_label.text, panel._get_well.note_label.text]
	await _reset()
	return ""


## A resource the hand lacks is grey and cannot be given; a port rate is teal, the plain 4:1 grey.
func _grey_and_rate_failure() -> String:
	var panel := _panel()
	for index in SiResource.VALUES.size():
		var slot := panel._give_slots[index]
		if (slot._card.modulate != Color.WHITE) != (HAND[index] == 0):
			return "the give card of resource %d is %s with %d held" % [index, "grey" if HAND[index] != 0 else "not grey", HAND[index]]
		if slot._caption.text != "%d:1" % RATES[index]:
			return "the rate of resource %d reads '%s'" % [index, slot._caption.text]
		if slot._caption.theme_type_variation != (&"PortBadge" if RATES[index] < 4 else &"RateBadge"):
			return "the rate badge of resource %d is %s" % [index, slot._caption.theme_type_variation]
	panel.add_give(1)
	if panel.give[1] != 0:
		return "a resource the hand lacks was given"
	return ""


## The minus of a card shows only while the card holds a count, takes one back on a click on it, and a click elsewhere
## on the card adds one.
func _minus_failure() -> String:
	var panel := _panel()
	panel.add_give(2)
	for side in [panel._give_slots, panel._get_slots]:
		for index in SiResource.VALUES.size():
			var holds: bool = side == panel._give_slots and index == 2
			if (side[index] as TradeSlot).can_remove != holds:
				return "the minus of %s card %d is %s" % ["give" if side == panel._give_slots else "get", index, "missing" if holds else "shown without cards"]
	var slot := panel._give_slots[0]
	_click(slot, Vector2(TradeSlot.WIDTH / 2.0, TradeSlot.CARD.y / 2.0))
	_click(slot, Vector2(TradeSlot.WIDTH / 2.0, TradeSlot.CARD.y / 2.0))
	if panel.give[0] != 2:
		return "two clicks on the clay card give %d" % panel.give[0]
	_click(slot, TradeSlot.MINUS_CENTER)
	if panel.give[0] != 1:
		return "the minus left %d clay" % panel.give[0]
	_click(panel._get_slots[0], Vector2(TradeSlot.WIDTH / 2.0, TradeSlot.CARD.y / 2.0))
	if panel.receive[0] != 0:
		return "clay was asked while it is given"
	await _reset()
	return ""


## Four clay for one ore is the bank trade of the fixture: the bank tile glows and a click sends it; two clay lacks two.
func _bank_failure() -> String:
	var panel := _panel()
	panel.add_give(0)
	panel.add_give(0)
	panel.add_receive(4)
	var tile := panel._bank_tile
	if tile.theme_type_variation != &"ChoiceTileUnavailable" or tile._line_label.text != "needs 2 more clay" or not tile.disabled:
		return "the bank tile with 2 clay is %s '%s'" % [tile.theme_type_variation, tile._line_label.text]
	panel.add_give(0)
	panel.add_give(0)
	if tile.theme_type_variation != &"ChoiceTileReady" or tile._line_label.text != "accepts 4:1" or tile.disabled:
		return "the bank tile with 4 clay is %s '%s'" % [tile.theme_type_variation, tile._line_label.text]
	var failure := _bank_sent_failure([4, 0, 0, 0, 0], [0, 0, 0, 0, 1])
	await _reset()
	return failure


## Presses the ready bank tile and checks it sent exactly `give` for `receive` and emptied the stacks.
func _bank_sent_failure(give: Array[int], receive: Array[int]) -> String:
	var panel := _panel()
	panel._bank_tile.pressed.emit()
	var sent := _client.sent
	if sent.size() != 1 or not sent[0] is SiActionBankTrade or (sent[0] as SiActionBankTrade).give != give or (sent[0] as SiActionBankTrade).receive != receive:
		return "the bank tile sent %s, not %s for %s" % [sent.map(func(action: SiAction) -> String: return str(action.to_dict())), give, receive]
	if panel.give != [0, 0, 0, 0, 0]:
		return "the bank trade kept the cards"
	return ""


## The legal actions list single-card bank trades only, yet 6 wood at 3:1 buys 2 ore, and 4 clay at 4:1 with 2 wheat at
## 2:1 buy an ore and a sheep: the panel builds those trades itself and says what a near miss lacks.
func _bank_multiple_failure() -> String:
	await _reset([5, 6, 1, 2, 2])
	var panel := _panel()
	var tile := panel._bank_tile
	for click in 5:
		panel.add_give(1)
	panel.add_receive(4)
	if tile._line_label.text != "needs 1 more wood" or not tile.disabled:
		return "the bank tile with 5 wood reads '%s'" % tile._line_label.text
	panel.add_give(1)
	if tile._line_label.text != "get 2 cards" or not tile.disabled:
		return "the bank tile with 6 wood for 1 ore reads '%s'" % tile._line_label.text
	panel.add_receive(4)
	if tile.theme_type_variation != &"ChoiceTileReady" or tile._line_label.text != "accepts 3:1" or tile.disabled:
		return "the bank tile with 6 wood for 2 ore is %s '%s'" % [tile.theme_type_variation, tile._line_label.text]
	var failure := _bank_sent_failure([0, 6, 0, 0, 0], [0, 0, 0, 0, 2])
	if not failure.is_empty():
		return failure
	await _reset([5, 6, 1, 2, 2])
	panel = _panel()
	for resource in [0, 0, 0, 0, 3, 3]:
		panel.add_give(resource)
	panel.add_receive(4)
	panel.add_receive(2)
	if panel._bank_tile.theme_type_variation != &"ChoiceTileReady" or panel._bank_tile._line_label.text != "accepts this":
		return "the bank tile with 4 clay and 2 wheat for ore and sheep reads '%s'" % panel._bank_tile._line_label.text
	failure = _bank_sent_failure([4, 0, 0, 2, 0], [0, 0, 1, 0, 1])
	await _reset()
	return failure


## "Ask players" sends the offer to everyone; after a click on a player the button reads "Ask <name>" and the offer goes to
## that seat only, a second click goes back to everyone.
func _offer_failure() -> String:
	var panel := _panel()
	if panel._primary.disabled == false:
		return "Ask players is enabled without cards"
	panel.add_give(0)
	panel.add_give(0)
	panel.add_receive(3)
	if panel._primary.text != "Ask players" or panel._primary.disabled:
		return "the primary reads '%s' (disabled %s) with an offer built" % [panel._primary.text, panel._primary.disabled]
	var names := SeatNames.new()
	var seat := panel._tile_seats[1]
	panel._player_tiles[1].pressed.emit()
	if panel.recipient != seat or panel._primary.text != "Ask %s" % names.name_of(seat):
		return "choosing a player left recipient %d and the button '%s'" % [panel.recipient, panel._primary.text]
	if panel._player_tiles[0].theme_type_variation != &"ChoiceTileUnavailable" or panel._player_tiles[1].theme_type_variation != &"ChoiceTile":
		return "the tiles do not show who is asked"
	panel._player_tiles[1].pressed.emit()
	if panel.recipient != TradePanel.EVERYONE or panel._primary.text != "Ask players":
		return "choosing the chosen player again did not go back to everyone"
	panel._player_tiles[1].pressed.emit()
	panel._primary.pressed.emit()
	var sent := _client.sent
	if sent.size() != 1 or not sent[0] is SiActionOfferTrade:
		return "Ask sent %s" % [sent.map(func(action: SiAction) -> String: return str(action.to_dict()))]
	var offer := sent[0] as SiActionOfferTrade
	if offer.give != [2, 0, 0, 0, 0] or offer.receive != [0, 0, 0, 1, 0] or offer.to != seat:
		return "the offer is give %s, get %s, to %s" % [offer.give, offer.receive, offer.to]
	await _reset()
	return ""


## With nothing asked back the button reads "Gift to players" (or "Gift to <name>"), the bank tile says it needs a card back,
## and the gift goes out as an offer with an empty receive.
func _gift_failure() -> String:
	var panel := _panel()
	panel.add_give(0)
	if panel._primary.text != "Gift to players" or panel._primary.disabled:
		return "the primary reads '%s' (disabled %s) with a gift built" % [panel._primary.text, panel._primary.disabled]
	var tile := panel._bank_tile
	if tile.theme_type_variation != &"ChoiceTileUnavailable" or tile._line_label.text != "needs a card back" or not tile.disabled:
		return "the bank tile for a gift is %s '%s'" % [tile.theme_type_variation, tile._line_label.text]
	var seat := panel._tile_seats[0]
	panel._player_tiles[0].pressed.emit()
	if panel._primary.text != "Gift to %s" % SeatNames.new().name_of(seat):
		return "the primary reads '%s' with a gift to one player" % panel._primary.text
	panel._primary.pressed.emit()
	var sent := _client.sent
	if sent.size() != 1 or not sent[0] is SiActionOfferTrade:
		return "Gift sent %s" % [sent.map(func(action: SiAction) -> String: return str(action.to_dict()))]
	var offer := sent[0] as SiActionOfferTrade
	if offer.give != [1, 0, 0, 0, 0] or offer.receive != [0, 0, 0, 0, 0] or offer.to != seat:
		return "the gift is give %s, get %s, to %s" % [offer.give, offer.receive, offer.to]
	await _reset()
	return ""


## Open, the panel stands centred in the board (right of the status cards in a small window), whole on screen, with its bottom edge above the count chips of the hand
## tray, also in a smaller window.
func _docked_failure() -> String:
	var panel := _panel()
	if not panel._frame.visible:
		return "the open panel is hidden"
	for size in [Vector2i(1600, 900), Vector2i(1280, 720)]:
		_board.size = Vector2(size)
		_board.set_fit_rect(Rect2(Vector2(268.0, TableStatusBar.RESERVED_HEIGHT), Vector2(size) - Vector2(268.0, TableStatusBar.RESERVED_HEIGHT)))
		await _frames()
		var rect := panel._frame.get_global_rect()
		if not Rect2(Vector2.ZERO, Vector2(size)).encloses(rect):
			return "the panel %s is not on screen at %s" % [rect, size]
		if size.x == SLOT.x and absf(rect.get_center().x - size.x / 2.0) > 2.0:
			return "the panel is centred at %f, not %f" % [rect.get_center().x, size.x / 2.0]
		if rect.position.x < 268.0:
			return "the panel %s covers the status cards" % rect
		for point in _board.table_hud.hand.chip_points():
			if rect.end.y > _board.camera_rig.project(point).y - CHIP_RADIUS_PIXELS:
				return "the panel (bottom %f) covers a hand count chip at %s, size %s" % [rect.end.y, _board.camera_rig.project(point), size]
	return ""


## Pushed down, the panel leaves the map free and shows a tab; the tab restores it, and the trade stays open meanwhile.
func _push_down_failure() -> String:
	var panel := _panel()
	panel._push_down.pressed.emit()
	await _frames()
	if panel._frame.visible or not panel._tab.visible:
		return "pushed down, the panel is %s and the tab is %s" % ["shown" if panel._frame.visible else "hidden", "shown" if panel._tab.visible else "hidden"]
	if not panel.opened:
		return "pushing down ended the trade"
	if panel.interactive():
		return "a pushed down panel still builds offers from clicks"
	panel._tab.pressed.emit()
	await _frames()
	if not panel._frame.visible or panel._tab.visible or panel.minimised:
		return "the tab did not bring the panel back"
	return ""


func _close_failure() -> String:
	var panel := _panel()
	panel.add_give(0)
	panel._close.pressed.emit()
	await _frames()
	if panel._frame.visible or panel.opened or panel._tab.visible:
		return "closing left the panel open"
	if panel.give != [0, 0, 0, 0, 0] or panel.receive != [0, 0, 0, 0, 0]:
		return "closing kept the offer give %s get %s" % [panel.give, panel.receive]
	return ""


## Five partner chips share the row with the bank tile at six seats, all inside the panel.
func _six_seat_failure() -> String:
	var panel := await _six_seat_panel(false)
	var shown := panel._player_tiles.filter(func(tile: ChoiceTile) -> bool: return tile.visible)
	if shown.size() != 5 or panel._reason.visible:
		return "six seats show %d partner chips (reason visible %s)" % [shown.size(), panel._reason.visible]
	var frame := panel._frame.get_global_rect()
	# The table area beside the status cards of a 1280 px window is 1280 - 256 wide.
	if frame.size.x > 1024.0:
		return "the panel is %d px wide, wider than the table area of a 1280 px window" % frame.size.x
	var partner := (int(_fixtures["middle"]["seat"]) + 3) % 6
	for tile: ChoiceTile in shown:
		var seat: int = panel._tile_seats[panel._player_tiles.find(tile)]
		if (tile.find_child("BuildsNext", true, false) as Control).visible != (seat == partner):
			return "the chip of seat %d has the wrong builds-next tag (partner %d)" % [seat, partner]
	for tile: ChoiceTile in shown:
		if tile.size.x > TradePanel.COMPACT_TILE_WIDTH + 0.5 or not frame.encloses(tile.get_global_rect()):
			return "a partner chip is %s, outside the panel %s" % [tile.get_global_rect(), frame]
	return ""


## A build turn offers the bank only: no partner chips, the reason in their place and "Trade with bank" as the action.
func _build_turn_failure() -> String:
	var panel := await _six_seat_panel(true)
	if panel._player_tiles.any(func(tile: ChoiceTile) -> bool: return tile.visible):
		return "a build turn shows partner chips"
	if panel.find_children("BuildsNext", "", true, false).any(func(tag: Node) -> bool: return (tag as Control).visible):
		return "a build turn shows a builds-next tag"
	if not panel._reason.visible or not panel._bank_tile.visible or panel._primary.text != "Trade with bank":
		return "a build turn shows reason %s, bank tile %s, action '%s'" % [panel._reason.visible, panel._bank_tile.visible, panel._primary.text]
	for _card in 4:
		panel.add_give(0)
	panel.add_receive(4)
	panel._primary.pressed.emit()
	var sent := _panel_client.sent
	if sent.size() != 1 or not sent[0] is SiActionBankTrade:
		return "Trade with bank sent %s" % [sent.map(func(action: SiAction) -> String: return str(action.to_dict()))]
	return ""


## An open panel of a six-seat game on its own, without the 3D table (which seats up to four until its own wave).
func _six_seat_panel(build_turn: bool) -> TradePanel:
	var message := SiTestSupport.six_seats(_fixtures["middle"], build_turn)
	message["view"]["phase"] = {"type": "Main"}
	message["view"]["current"] = message["seat"]
	message["view"]["own"]["hand"] = HAND
	message["view"]["own"]["bank_rates"] = RATES
	message["legal_actions"] = [{"type": "EndTurn"}, {"type": "BankTrade", "give": [4, 0, 0, 0, 0], "receive": [0, 0, 0, 0, 1]}]
	_panel_client = SiRecordingClient.new()
	var player := EventPlayer.new()
	player.speed_factor = 0.0
	root.add_child(player)
	player.bind(GameState.new(_panel_client, SiServerMessage.from_dict(message) as SiServerMessageGameStarted))
	var panel := TradePanel.new()
	root.add_child(panel)
	panel.size = SLOT
	panel.bind(player, SeatNames.new())
	panel.set_opened(true)
	await process_frame
	await process_frame
	_extra = [player, panel, _panel_client]
	return panel


## Long enough for the panel's slide (a quarter second at normal speed) to end.
func _frames() -> void:
	await create_timer(0.6).timeout
	await process_frame
