extends SceneTree
## Runs inside a copy of the game project (client/godot): the answers of a trade offer on the 3D table. The offerer sees a
## "Trade with <name>" button per accepter (and "Waiting for answers" while there is none), the stations show a token
## per answer that clears with the offer, and an addressed seat with auto-decline refuses once and never sees the mat.
## Usage: godot --headless --path <copy of client/godot> -s table_trade_answers_test.gd -- <fixtures.json>

## A count chip reaches about this far above its centre on screen at 1280x720.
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
	for check: Callable in [_caption_failure, _confirm_failure, _waiting_failure, _chip_failure, _chip_click_failure, _tray_failure, _recipient_failure, _token_failure, _auto_decline_failure, _manual_failure, _toggle_failure]:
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


func _labels(board: Board3D) -> Array:
	return board.clickables().map(func(entry: Dictionary) -> String: return entry["label"])


## The caption of a seat-coloured button reads on every seat colour (WCAG AA, 4.5:1).
func _caption_failure() -> String:
	var button := TableButton.new(BankArt.ButtonKind.WOOD, 1.0)
	for seat in Palette.SEAT_COLORS.size():
		button.set_seat(seat)
		var ratio := Palette.contrast(button._caption.modulate, Palette.seat_color(seat))
		if ratio < 4.5:
			button.free()
			return "the caption on seat %d has a contrast of %.2f" % [seat, ratio]
	button.free()
	return ""


func _confirm_failure() -> String:
	var legal := [{"type": "ConfirmTrade", "with": 1}, {"type": "ConfirmTrade", "with": 3}, {"type": "CancelTrade"}]
	var board := await _board(_message(0, [[1, true], [2, false], [3, true]], legal))
	var names := SeatNames.new()
	var labels := _labels(board)
	for seat in [1, 3]:
		if not labels.has("Trade with %s" % names.name_of(seat)):
			return "no confirm button for the accepter %d among %s" % [seat, labels]
	if labels.has("Trade with %s" % names.name_of(2)):
		return "the decliner has a confirm button"
	if not labels.has("Withdraw"):
		return "no Withdraw button among %s" % [labels]
	if board.table_hud.bank.mat._answers.text != "Choose who to trade with":
		return "the mat reads '%s' with accepters" % board.table_hud.bank.mat._answers.text
	return ""


func _waiting_failure() -> String:
	var board := await _board(_message(0, [[2, false]], [{"type": "CancelTrade"}]))
	for label in _labels(board):
		if (label as String).begins_with("Trade with"):
			return "a confirm button without an accepter: %s" % label
	if board.table_hud.bank.mat._answers.text != "Waiting for answers":
		return "the mat reads '%s' without accepters" % board.table_hud.bank.mat._answers.text
	return ""


func _chip_of(board: Board3D, seat: int) -> TradeChip:
	for chip in board.table_hud.bank.mat._chips:
		if chip.visible and chip.seat == seat:
			return chip
	return null


## The `SeatStationArt` kind of the token a chip shows, "" when it shows none.
func _token_of(chip: TradeChip) -> String:
	if not chip._token.visible:
		return ""
	for kind in [SeatStationArt.WAITING, SeatStationArt.ACCEPTED, SeatStationArt.DECLINED, SeatStationArt.OFFERING]:
		if chip._token.mesh == SeatStationArt.token(kind):
			return kind
	return "unknown"


func _dimmed(chip: TradeChip) -> bool:
	return chip._body.mesh == TradeChip._plate(chip.seat, true)


## Accepted, declined and waiting chips show their answer; a seat the offer does not go to is dimmed and bare.
func _chip_failure() -> String:
	var offer := _message(0, [[1, true], [2, false]], [{"type": "ConfirmTrade", "with": 1}, {"type": "CancelTrade"}])
	var board := await _board(offer)
	var expected := {1: [SeatStationArt.ACCEPTED, false], 2: [SeatStationArt.DECLINED, true], 3: [SeatStationArt.WAITING, false]}
	for seat: int in expected:
		var chip := _chip_of(board, seat)
		if chip == null or _token_of(chip) != expected[seat][0] or _dimmed(chip) != expected[seat][1]:
			return "the chip of seat %d does not read %s" % [seat, expected[seat]]
	var narrowed := _message(0, [[2, true]], [{"type": "CancelTrade"}])
	narrowed["view"]["phase"]["offer"]["addressed"] = 2
	board = await _board(narrowed)
	for seat in [1, 3]:
		if _token_of(_chip_of(board, seat)) != "" or not _dimmed(_chip_of(board, seat)):
			return "the chip of the unaddressed seat %d is not dimmed and bare" % seat
	if _dimmed(_chip_of(board, 2)) or _token_of(_chip_of(board, 2)) != SeatStationArt.ACCEPTED:
		return "the addressed chip does not show its answer"
	return ""


## Only the chip of an accepter confirms; a click on it sends ConfirmTrade for that seat.
func _chip_click_failure() -> String:
	var legal := [{"type": "ConfirmTrade", "with": 1}, {"type": "CancelTrade"}]
	var board := await _board(_message(0, [[1, true], [2, false]], legal))
	if _chip_of(board, 2).is_clickable() or _chip_of(board, 3).is_clickable():
		return "a chip without an acceptance can be clicked"
	var accepted := _chip_of(board, 1)
	if not accepted.is_clickable():
		return "the chip of the accepter cannot be clicked"
	accepted.activated.emit()
	var sent := _clients[-1].sent
	if sent.size() != 1 or not sent[0] is SiActionConfirmTrade or (sent[0] as SiActionConfirmTrade).with != 1:
		return "clicking the accepted chip sent %s" % [sent.map(func(action: SiAction) -> String: return str(action.to_dict()))]
	return ""


## While building, the chips show who gets the offer; clicking one picks the recipient, clicking it again goes back to everyone.
func _recipient_failure() -> String:
	var building := (_fixtures["middle"] as Dictionary).duplicate(true)
	building["view"]["phase"] = {"type": "Main"}
	building["view"]["current"] = building["seat"]
	building["legal_actions"] = [{"type": "EndTurn"}]
	var board := await _board(building)
	board.table_hud.hand.trade_control.activated.emit()
	for _frame in 4:
		await process_frame
	var mat: TradeMat = board.table_hud.bank.mat
	var others: Array[int] = []
	for chip in mat._chips:
		if chip.visible:
			others.append(chip.seat)
			if _dimmed(chip):
				return "a chip is dimmed while the offer goes to everyone"
	if others.size() < 2:
		return "fewer than two player chips while building"
	_chip_of(board, others[1]).activated.emit()
	if mat.recipient != others[1] or _dimmed(_chip_of(board, others[0])) == false or _dimmed(_chip_of(board, others[1])):
		return "choosing a chip did not address that seat only"
	_chip_of(board, others[1]).activated.emit()
	if mat.recipient != TradeMat.EVERYONE or _dimmed(_chip_of(board, others[0])):
		return "choosing the chosen chip again did not go back to everyone"
	return ""


## The mat, drawn at its middle, never covers the count chips of the own hand tray.
func _tray_failure() -> String:
	var board := await _board(_message(0, [[1, true]], [{"type": "CancelTrade"}]))
	for size in [Vector2i(1600, 900), Vector2i(1280, 720)]:
		board.size = Vector2(size)
		for _frame in 4:
			await process_frame
		var mat: TradeMat = board.table_hud.bank.mat
		var rig := board.camera_rig
		var quad := PackedVector2Array()
		for corner in [Vector3(-1, 0, -1), Vector3(1, 0, -1), Vector3(1, 0, 1), Vector3(-1, 0, 1)]:
			quad.append(rig.project(mat.to_global(Vector3(corner.x * BankArt.MAT_HALF_WIDTH, BankArt.MAT_FELT, corner.z * BankArt.MAT_HALF_DEPTH))))
		for chip: Node3D in board.table_hud.hand._stack_chips:
			if Geometry2D.is_point_in_polygon(rig.project(chip.global_position) - Vector2(0.0, CHIP_RADIUS_PIXELS), quad):
				return "the mat covers the hand count chip %s at %s" % [chip.name, size]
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
	if board.table_hud.bank.mat.visible:
		return "the mat opened for an automatically declined offer"
	return ""


func _manual_failure() -> String:
	var board := await _board(_message(1, [], _answer_actions()), false)
	if not _clients[-1].sent.is_empty():
		return "an offer was answered without the setting"
	if not board.table_hud.bank.mat.visible:
		return "the mat did not open for an offer to answer"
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
	var labels := _labels(board)
	if not labels.has("Auto-decline: off"):
		return "no auto-decline toggle on the mat among %s" % [labels]
	board.table_hud.bank.mat._toggle_auto_decline()
	await process_frame
	if not board.player.auto_decline or not _labels(board).has("Auto-decline: on"):
		return "the toggle did not switch auto-decline on"
	return ""
