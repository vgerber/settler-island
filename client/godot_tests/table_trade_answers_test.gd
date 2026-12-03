extends SceneTree
## Runs inside a copy of the game project (client/godot): the answers of a trade offer on the 3D table. The offerer sees a
## player tile per other seat with its answer and may confirm an accepter by a click on the tile (the panel says "Waiting
## for answers" while there is none), an incoming gift says what it gives with Accept and Decline, the stations show a token per answer that clears with the offer, and an addressed
## seat with auto-decline refuses once and never sees the panel.
## Usage: godot --headless --path <copy of client/godot> -s table_trade_answers_test.gd -- <fixtures.json>

## A count chip reaches about this far above its centre on screen.
const CHIP_RADIUS_PIXELS := 18.0
const SLOT := Vector2(1600.0, 900.0)
const OFFER := {"give": [0, 2, 0, 0, 0], "receive": [0, 0, 0, 1, 0], "addressed": null}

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
	for check: Callable in [_confirm_failure, _waiting_failure, _tile_failure, _tile_click_failure, _withdraw_failure, _edit_failure, _edit_refused_failure, _incoming_failure, _gift_failure, _tray_failure, _recipient_failure, _token_failure, _auto_decline_failure, _manual_failure, _toggle_failure]:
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
		SiTestSupport.finish(self, 0, "TABLE_TRADE_ANSWERS_OK")
	else:
		SiTestSupport.finish(self, 1, "TABLE_TRADE_ANSWERS_FAILED %s" % failure)
	return true


## `answers` is the list of [seat, accepted] pairs of an offer from `offerer`, seen from seat 0.
func _message(offerer: int, answers: Array, legal: Array) -> Dictionary:
	var message: Dictionary = (_fixtures["middle"] as Dictionary).duplicate(true)
	message["seat"] = 0
	message["view"]["own"]["seat"] = 0
	message["view"]["current"] = offerer
	var offer := OFFER.duplicate(true)
	offer["offerer"] = offerer
	offer["answers"] = answers
	message["view"]["phase"] = {"type": "TradeOffered", "offer": offer}
	message["legal_actions"] = legal
	return message


func _board(message: Dictionary, auto_decline := false) -> Board3D:
	for previous in _boards:
		previous.visible = false
	var client := SiRecordingClient.new()
	_clients.append(client)
	var board := Board3D.new()
	_boards.append(board)
	root.add_child(board)
	board.size = SLOT
	var player := EventPlayer.new()
	player.speed_factor = 0.0
	player.auto_decline = auto_decline
	board.add_child(player)
	player.bind(GameState.new(client, SiServerMessage.from_dict(message) as SiServerMessageGameStarted))
	board.bind(player)
	board.table_hud.bind(player, SeatNames.new())
	for _frame in 4:
		await process_frame
	return board


func _panel(board: Board3D) -> TradePanel:
	return board.trade_panel


func _note(board: Board3D) -> String:
	return _panel(board)._frame._note_label.text


func _tile_of(board: Board3D, seat: int) -> ChoiceTile:
	var panel := _panel(board)
	for index in panel._player_tiles.size():
		if panel._player_tiles[index].visible and panel._tile_seats[index] == seat:
			return panel._player_tiles[index]
	return null


## What a tile shows: its theme variation and the badge of its avatar.
func _shown(tile: ChoiceTile) -> Array:
	return [tile.theme_type_variation, tile.avatar.badge]


func _confirm_failure() -> String:
	var legal := [{"type": "ConfirmTrade", "with": 1}, {"type": "ConfirmTrade", "with": 3}, {"type": "CancelTrade"}]
	var board := await _board(_message(0, [[1, true], [2, false], [3, true]], legal))
	var panel := _panel(board)
	for seat in [1, 3]:
		var tile := _tile_of(board, seat)
		if tile == null or tile.disabled or tile._hint_label.text != "Click to trade":
			return "no confirm tile for the accepter %d" % seat
	if not _tile_of(board, 2).disabled:
		return "the decliner has a confirm tile"
	if panel._secondary.text != "Withdraw" or not panel._secondary.visible:
		return "no Withdraw button, the secondary reads '%s'" % panel._secondary.text
	if not _note(board).contains("Choose who to trade with"):
		return "the panel reads '%s' with accepters" % _note(board)
	return ""


func _waiting_failure() -> String:
	var board := await _board(_message(0, [[2, false]], [{"type": "CancelTrade"}]))
	for seat in [1, 2, 3]:
		if not _tile_of(board, seat).disabled:
			return "a confirm tile without an accepter: seat %d" % seat
	if _note(board) != "Waiting for answers":
		return "the panel reads '%s' without accepters" % _note(board)
	return ""


## Accepted, declined and waiting tiles show their answer; a seat the offer does not go to is dashed and bare.
func _tile_failure() -> String:
	var offer := _message(0, [[1, true], [2, false]], [{"type": "ConfirmTrade", "with": 1}, {"type": "CancelTrade"}])
	var board := await _board(offer)
	var expected := {1: [&"ChoiceTileReady", AvatarDisc.Badge.ACCEPTED], 2: [&"ChoiceTileDeclined", AvatarDisc.Badge.DECLINED], 3: [&"ChoiceTile", AvatarDisc.Badge.WAITING]}
	for seat: int in expected:
		var tile := _tile_of(board, seat)
		if tile == null or _shown(tile) != expected[seat]:
			return "the tile of seat %d shows %s, not %s" % [seat, _shown(tile) if tile != null else "nothing", expected[seat]]
	var narrowed := _message(0, [[2, true]], [{"type": "CancelTrade"}])
	narrowed["view"]["phase"]["offer"]["addressed"] = 2
	board = await _board(narrowed)
	for seat in [1, 3]:
		if _shown(_tile_of(board, seat)) != [&"ChoiceTileUnavailable", AvatarDisc.Badge.NONE]:
			return "the tile of the unaddressed seat %d is not dashed and bare" % seat
	if _shown(_tile_of(board, 2)) != [&"ChoiceTileReady", AvatarDisc.Badge.ACCEPTED]:
		return "the addressed tile does not show its answer"
	return ""


## Only the tile of an accepter confirms; a click on it sends ConfirmTrade for that seat.
func _tile_click_failure() -> String:
	var legal := [{"type": "ConfirmTrade", "with": 1}, {"type": "CancelTrade"}]
	var board := await _board(_message(0, [[1, true], [2, false]], legal))
	if not _tile_of(board, 2).disabled or not _tile_of(board, 3).disabled:
		return "a tile without an acceptance can be clicked"
	var accepted := _tile_of(board, 1)
	if accepted.disabled:
		return "the tile of the accepter cannot be clicked"
	accepted.pressed.emit()
	var sent := _clients[-1].sent
	if sent.size() != 1 or not sent[0] is SiActionConfirmTrade or (sent[0] as SiActionConfirmTrade).with != 1:
		return "clicking the accepted tile sent %s" % [sent.map(func(action: SiAction) -> String: return str(action.to_dict()))]
	return ""


func _withdraw_failure() -> String:
	var board := await _board(_message(0, [[2, false]], [{"type": "CancelTrade"}]))
	_panel(board)._secondary.pressed.emit()
	var sent := _clients[-1].sent
	if sent.size() != 1 or not sent[0] is SiActionCancelTrade:
		return "Withdraw sent %s" % [sent.map(func(action: SiAction) -> String: return str(action.to_dict()))]
	return ""


## A server update after the own action `request` (null for an unrelated one): `message` as the new state.
func _deliver(board: Board3D, message: Dictionary, request: Variant) -> void:
	var started := SiServerMessage.from_dict(message) as SiServerMessageGameStarted
	var update := SiServerMessageGameUpdate.new()
	var cancelled := SiEventTradeCancelled.new()
	cancelled.seat = 0
	update.events.append(cancelled)
	update.view = started.view
	update.legal_actions = started.legal_actions
	update.request_id = request
	_clients[-1].game_update_received.emit(update)
	for _frame in 2:
		await process_frame


func _main_message() -> Dictionary:
	var message := _message(0, [], [{"type": "EndTurn"}])
	message["view"]["phase"] = {"type": "Main"}
	return message


func _sent_types(board: Board3D) -> Array:
	return _clients[-1].sent.map(func(action: SiAction) -> String: return action.get_script().get_global_name())


## After a decline the rows of the own open offer can be changed; asking again withdraws first and offers once the main
## phase is back, in that order and once.
func _edit_failure() -> String:
	var open := _message(0, [[1, true], [2, false]], [{"type": "ConfirmTrade", "with": 1}, {"type": "CancelTrade"}])
	open["view"]["own"]["hand"] = [4, 3, 1, 2, 2]
	var board := await _board(open)
	var panel := _panel(board)
	if not panel.giving_rooms()[0] or not panel.receive_room(4):
		return "the rows of an offer with a decline stay locked"
	panel._give_slots[0].added.emit()
	if panel._primary.text != "Ask players" or panel._primary.disabled:
		return "an edited offer shows '%s' (disabled %s), not a draft to ask again" % [panel._primary.text, panel._primary.disabled]
	if not _clients[-1].sent.is_empty():
		return "editing sent %s" % [_sent_types(board)]
	panel._primary.pressed.emit()
	panel._primary.pressed.emit()
	if _sent_types(board) != ["SiActionCancelTrade"]:
		return "asking again sent %s, not one withdrawal" % [_sent_types(board)]
	var main := _main_message()
	main["view"]["own"]["hand"] = [4, 3, 1, 2, 2]
	await _deliver(board, main, 1)
	if _sent_types(board) != ["SiActionCancelTrade", "SiActionOfferTrade"]:
		return "after the withdrawal %s were sent" % [_sent_types(board)]
	var offer := _clients[-1].sent[1] as SiActionOfferTrade
	if str(offer.give) != "[1, 2, 0, 0, 0]" or str(offer.receive) != "[0, 0, 0, 1, 0]":
		return "the new offer is %s" % [str(offer.to_dict())]
	await _deliver(board, main, null)
	if _clients[-1].sent.size() != 2:
		return "a late state sent %d actions" % _clients[-1].sent.size()
	return ""


## Without a decline the rows stay locked, and a refused withdrawal drops the queued offer for good.
func _edit_refused_failure() -> String:
	var open := _message(0, [[1, true]], [{"type": "CancelTrade"}])
	var board := await _board(open)
	if _panel(board).giving_rooms().has(true):
		return "the rows of an offer nobody declined can be changed"
	open = _message(0, [[2, false]], [{"type": "ConfirmTrade", "with": 1}, {"type": "CancelTrade"}])
	open["view"]["own"]["hand"] = [4, 3, 1, 2, 2]
	board = await _board(open)
	var panel := _panel(board)
	panel._get_slots[4].added.emit()
	panel._primary.pressed.emit()
	await _deliver(board, open, 1)
	var main := _main_message()
	await _deliver(board, main, null)
	if _sent_types(board) != ["SiActionCancelTrade"]:
		return "a refused withdrawal still led to %s" % [_sent_types(board)]
	return ""


## An offer of another seat shows its cards from the own side with Accept and Decline, and the answers of the others.
func _incoming_failure() -> String:
	var board := await _board(_message(1, [[2, false]], _answer_actions()))
	var panel := _panel(board)
	if panel._primary.text != "Accept" or panel._secondary.text != "Decline":
		return "the actions read '%s' and '%s'" % [panel._primary.text, panel._secondary.text]
	if panel._give_slots[3].count != 1 or panel._get_slots[1].count != 2:
		return "the offer's cards are not shown from the own side"
	panel._primary.pressed.emit()
	if _clients[-1].sent.size() != 1 or not _clients[-1].sent[0] is SiActionAcceptTrade:
		return "Accept did not send AcceptTrade"
	return ""


## A gift of another seat says who gives what and still waits for Accept or Decline.
func _gift_failure() -> String:
	var message := _message(1, [], _answer_actions())
	message["view"]["phase"]["offer"]["receive"] = [0, 0, 0, 0, 0]
	var board := await _board(message)
	var panel := _panel(board)
	var expected := "gives you %s" % HudText.counts(OFFER["give"])
	if not _note(board).contains(SeatNames.new().name_of(1)) or not _note(board).ends_with(expected):
		return "the gift reads '%s', not the giver and '%s'" % [_note(board), expected]
	if panel._primary.text != "Accept" or panel._secondary.text != "Decline" or panel._primary.disabled:
		return "the gift's actions read '%s' and '%s'" % [panel._primary.text, panel._secondary.text]
	return ""


## While building, clicking a player tile picks the recipient and another click goes back to everyone.
func _recipient_failure() -> String:
	var building := (_fixtures["middle"] as Dictionary).duplicate(true)
	building["view"]["phase"] = {"type": "Main"}
	building["view"]["current"] = building["seat"]
	building["legal_actions"] = [{"type": "EndTurn"}]
	var board := await _board(building)
	board.table_hud.hand.trade_control.activated.emit()
	for _frame in 4:
		await process_frame
	var panel := _panel(board)
	var others: Array[int] = []
	for index in panel._player_tiles.size():
		if panel._player_tiles[index].visible:
			others.append(panel._tile_seats[index])
			if panel._player_tiles[index].theme_type_variation != &"ChoiceTile":
				return "a tile is dimmed while the offer goes to everyone"
	if others.size() < 2:
		return "fewer than two player tiles while building"
	_tile_of(board, others[1]).pressed.emit()
	if panel.recipient != others[1] or _shown(_tile_of(board, others[0]))[0] != &"ChoiceTileUnavailable" or _shown(_tile_of(board, others[1]))[0] != &"ChoiceTile":
		return "choosing a tile did not address that seat only"
	_tile_of(board, others[1]).pressed.emit()
	if panel.recipient != TradePanel.EVERYONE or _shown(_tile_of(board, others[0]))[0] != &"ChoiceTile":
		return "choosing the chosen tile again did not go back to everyone"
	return ""


## The panel, drawn in its place, never covers the count chips of the own hand tray.
func _tray_failure() -> String:
	var board := await _board(_message(0, [[1, true]], [{"type": "CancelTrade"}]))
	for size in [Vector2i(1600, 900), Vector2i(1280, 720)]:
		board.size = Vector2(size)
		for _frame in 4:
			await process_frame
		var rect := _panel(board)._frame.get_global_rect()
		for point in board.table_hud.hand.chip_points():
			if rect.end.y > board.camera_rig.project(point).y - CHIP_RADIUS_PIXELS:
				return "the panel (bottom %f) covers a hand count chip at %s" % [rect.end.y, size]
	return ""


func _token_failure() -> String:
	var board := await _board(_message(0, [[1, true], [2, false]], [{"type": "CancelTrade"}]))
	var expected := {1: SeatStationArt.ACCEPTED, 2: SeatStationArt.DECLINED, 3: SeatStationArt.WAITING}
	for seat: int in expected:
		if not _shows(board, seat, expected[seat]):
			return "seat %d shows no %s token" % [seat, expected[seat]]
	var closed := (_fixtures["middle"] as Dictionary).duplicate(true)
	closed["seat"] = 0
	closed["view"]["own"]["seat"] = 0
	closed["view"]["phase"] = {"type": "Main"}
	closed["legal_actions"] = []
	board = await _board(closed)
	for seat in [1, 2, 3]:
		var plate := board.table_hud.stations.station(seat).get_node_or_null("Plate") as Node3D
		if plate != null and plate.get_child_count() > 0:
			return "seat %d keeps a token after the offer closed" % seat
	return ""


func _shows(board: Board3D, seat: int, kind: String) -> bool:
	var plate := board.table_hud.stations.station(seat).get_node_or_null("Plate") as Node3D
	var token := SeatStationArt.token(kind)
	return plate != null and plate.find_children("*", "MeshInstance3D", false, false).any(func(node: Node) -> bool: return (node as MeshInstance3D).mesh == token)


func _answer_actions() -> Array:
	return [{"type": "AcceptTrade"}, {"type": "RejectTrade"}]


func _auto_decline_failure() -> String:
	var board := await _board(_message(1, [], _answer_actions()), true)
	var sent := _clients[-1].sent
	if sent.size() != 1 or not sent[0] is SiActionRejectTrade:
		return "auto-decline sent %s instead of one RejectTrade" % [sent.map(func(action: SiAction) -> String: return str(action.to_dict()))]
	for _frame in 4:
		await process_frame
	if _clients[-1].sent.size() != 1:
		return "auto-decline sent %d actions after more frames" % _clients[-1].sent.size()
	if _panel(board)._frame.visible:
		return "the panel opened for an automatically declined offer"
	return ""


func _manual_failure() -> String:
	var board := await _board(_message(1, [], _answer_actions()), false)
	if not _clients[-1].sent.is_empty():
		return "an offer was answered without the setting"
	if not _panel(board)._frame.visible:
		return "the panel did not open for an offer to answer"
	return ""


func _toggle_failure() -> String:
	var building := (_fixtures["middle"] as Dictionary).duplicate(true)
	building["view"]["phase"] = {"type": "Main"}
	building["view"]["current"] = building["seat"]
	building["legal_actions"] = [{"type": "EndTurn"}]
	var board := await _board(building)
	board.table_hud.hand.trade_control.activated.emit()
	for _frame in 4:
		await process_frame
	var panel := _panel(board)
	if panel._auto_decline.button_pressed or panel._auto_decline.disabled:
		return "the auto-decline switch is %s while building" % ("on" if panel._auto_decline.button_pressed else "disabled")
	panel._auto_decline.button_pressed = true
	await process_frame
	if not board.player.auto_decline:
		return "the switch did not turn auto-decline on"
	board.player.auto_decline = false
	if panel._auto_decline.button_pressed:
		return "the switch did not follow auto-decline turned off elsewhere"
	return ""
