extends SceneTree
## Runs inside a copy of the game project (client/godot): when the own clock runs out a stand-in bot plays on, and what
## the player had half done is dropped: the offer draft and a re-offer waiting for its withdrawal, the armed build, the
## cards lifted for a discard, a monopoly pick and the steal choice. The notice and the state update that follow reach
## the client in either order; nothing is sent from the old turn and the player is told.
## Usage: godot --headless --path <copy of client/godot> -s own_time_ran_out_test.gd -- <fixtures.json>

const SLOT := Vector2(1600.0, 900.0)
const HAND: Array[int] = [3, 2, 2, 1, 1]
const RATES: Array[int] = [4, 4, 4, 4, 4]
const OFFER := {"give": [0, 2, 0, 0, 0], "receive": [0, 0, 0, 1, 0], "addressed": null, "offerer": 0, "answers": [[1, false], [2, false], [3, false]]}

var _fixtures: Dictionary = {}
var _started := false
var _board: Board3D = null
var _hud: Hud = null
var _client: SiRecordingClient = null
var _notices: Array[String] = []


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
	for check: Callable in [_draft_failure, _queued_offer_failure, _armed_failure, _discard_failure, _pick_failure, _steal_failure, _waiting_failure, _other_seat_failure]:
		for update_first in [false, true]:
			if failure.is_empty():
				failure = await check.call(update_first)
				if not failure.is_empty():
					failure += " (update first: %s)" % update_first
	_finish(failure)


func _finish(failure: String) -> bool:
	_close()
	if failure.is_empty():
		SiTestSupport.finish(self, 0, "OWN_TIME_RAN_OUT_OK")
	else:
		SiTestSupport.finish(self, 1, "OWN_TIME_RAN_OUT_FAILED %s" % failure)
	return true


func _close() -> void:
	if _board != null:
		_board.player.release()
		_board.free()
		_hud.free()
		_client.free()
		_board = null


## The own seat 0 on the move in `phase` with `legal` as its choices.
func _open(phase: Dictionary, legal: Array) -> void:
	_close()
	_notices = []
	var message: Dictionary = (_fixtures["middle"] as Dictionary).duplicate(true)
	message["seat"] = 0
	message["view"]["own"]["seat"] = 0
	message["view"]["own"]["hand"] = HAND
	message["view"]["own"]["bank_rates"] = RATES
	message["view"]["current"] = 0
	message["view"]["phase"] = phase
	message["legal_actions"] = legal
	_client = SiRecordingClient.new()
	_board = Board3D.new()
	root.add_child(_board)
	_board.size = SLOT
	var player := EventPlayer.new()
	player.speed_factor = 0.0
	_board.add_child(player)
	player.bind(GameState.new(_client, SiServerMessage.from_dict(message) as SiServerMessageGameStarted))
	_board.bind(player)
	var names := SeatNames.new()
	_board.table_hud.bind(player, names)
	_hud = Hud.new()
	root.add_child(_hud)
	_hud.bind(player, names)
	_hud.armed_changed.connect(_board.table_hud.set_armed)
	_hud.pick_requested.connect(_board.table_hud.bank.begin_pick)
	_hud.notified.connect(func(text: String, _kind: StringName) -> void: _notices.append(text))
	for _frame in 4:
		await process_frame


## What the stand-in leaves: the turn is over and seat 1 is on the move; seat 0 has nothing to choose.
func _update(request_id: Variant = null) -> SiServerMessageGameUpdate:
	var message := {"type": "GameUpdate", "request_id": request_id, "events": [], "clocks": [], "legal_actions": [],
		"view": (_fixtures["middle"] as Dictionary)["view"].duplicate(true)}
	message["view"]["own"]["seat"] = 0
	message["view"]["own"]["hand"] = HAND
	message["view"]["own"]["bank_rates"] = RATES
	message["view"]["current"] = 1
	message["view"]["phase"] = {"type": "Main"}
	return SiServerMessage.from_dict(message) as SiServerMessageGameUpdate


## The turn of seat 0 again, in the main phase with an end turn: the answer to the withdrawal of an offer (request 1).
func _own_main_update() -> SiServerMessageGameUpdate:
	var update := _update(1)
	var cancelled := SiEventTradeCancelled.new()
	cancelled.seat = 0
	update.events = [cancelled] as Array[SiEvent]
	update.view.current = 0
	update.legal_actions = [SiActionEndTurn.new()] as Array[SiAction]
	return update


func _deliver(update: SiServerMessageGameUpdate, update_first: bool, seat := 0) -> void:
	var notice := SiServerMessageTimeRanOut.new()
	notice.seat = seat
	notice.kind = SiClockKind.TURN
	if update_first:
		_client.game_update_received.emit(update)
	_client.time_ran_out_received.emit(notice)
	if not update_first:
		_client.game_update_received.emit(update)
	for _frame in 4:
		await process_frame


func _panel() -> TradePanel:
	return _board.trade_panel


func _draft_failure(update_first: bool) -> String:
	await _open({"type": "Main"}, [{"type": "EndTurn"}])
	_board.table_hud.hand.trade_control.activated.emit()
	await process_frame
	_panel().add_give(0)
	_panel().add_receive(3)
	if _panel().give[0] != 1 or not _panel().opened:
		return "the draft was not set up"
	await _deliver(_update(), update_first)
	if _panel().opened or _panel().visible or _panel().give != [0, 0, 0, 0, 0] or _panel().receive != [0, 0, 0, 0, 0]:
		return "the offer draft stands after the clock ran out"
	return _quiet_failure()


## A re-offer after a decline waits for the withdrawal; the withdrawal lands in a new turn of the seat and must not
## send the old offer. The server sends the notice before the withdrawal, so only that order exists here; an update
## ahead of the notice would send the offer legitimately, the client cannot know the clock ran out.
func _queued_offer_failure(update_first: bool) -> String:
	if update_first:
		return ""
	await _open({"type": "TradeOffered", "offer": OFFER}, [{"type": "CancelTrade"}])
	_panel().add_give(0)
	_panel()._send_offer()
	if _client.sent.size() != 1 or not _client.sent[0] is SiActionCancelTrade:
		return "the withdrawal was not sent to make room for the re-offer"
	await _deliver(_own_main_update(), update_first)
	if _client.sent.size() != 1:
		return "the queued re-offer was sent after the clock ran out"
	return ""


func _armed_failure(update_first: bool) -> String:
	await _open({"type": "Main"}, [{"type": "EndTurn"}, {"type": "BuildRoad", "edge": 0}])
	_hud.toggle_build(SiActionBuildRoad)
	if _hud._armed != SiActionBuildRoad:
		return "the road was not armed"
	await _deliver(_update(), update_first)
	if _hud._armed != null:
		return "the build stays armed after the clock ran out"
	return _quiet_failure()


func _discard_failure(update_first: bool) -> String:
	await _open({"type": "Discard", "owed": [{"seat": 0, "cards": 1}]}, [{"type": "Discard", "resources": [1, 0, 0, 0, 0]}, {"type": "Discard", "resources": [0, 1, 0, 0, 0]}])
	var hand := _board.table_hud.hand
	hand.choose(2)
	if hand.chosen_cards() != [0, 0, 1, 0, 0]:
		return "the discard card was not chosen"
	await _deliver(_update(), update_first)
	if hand.chosen_cards() != [0, 0, 0, 0, 0] or hand.required() != 0:
		return "cards stay lifted after the clock ran out"
	return _quiet_failure()


func _pick_failure(update_first: bool) -> String:
	await _open({"type": "Main"}, [{"type": "EndTurn"}, {"type": "PlayMonopoly", "resource": "Clay"}])
	var bank := _board.table_hud.bank
	_hud.play_card(SiDevelopmentCard.MONOPOLY)
	if bank._pick != SiActionPlayMonopoly:
		return "the monopoly pick did not start"
	await _deliver(_update(), update_first)
	if bank._pick != null:
		return "the monopoly pick stays open after the clock ran out"
	return _quiet_failure()


func _steal_failure(update_first: bool) -> String:
	await _open({"type": "Main"}, [{"type": "Steal", "victim": 1}, {"type": "Steal", "victim": 2}])
	if not _hud._steal_list.visible:
		return "the steal choice did not open"
	await _deliver(_update(), update_first)
	if _hud._steal_list.visible:
		return "the steal choice stays open after the clock ran out"
	return _quiet_failure()


## An Act waits for its reply when the clock runs out: the choices of the update must not stay held back.
func _waiting_failure(update_first: bool) -> String:
	await _open({"type": "Main"}, [{"type": "EndTurn"}])
	_hud._act_first(SiActionEndTurn)
	if not _board.player.shown_legal_actions.is_empty():
		return "the choices were not held back while the Act waits"
	var update := _update()
	update.legal_actions = [SiActionRollDice.new()] as Array[SiAction]
	await _deliver(update, update_first)
	if _board.player.legal_of(SiActionRollDice).is_empty():
		return "the choices of the update stay held back for an Act nobody answers"
	return ""


func _other_seat_failure(_update_first: bool) -> String:
	await _open({"type": "Main"}, [{"type": "EndTurn"}, {"type": "BuildRoad", "edge": 0}])
	_hud.toggle_build(SiActionBuildRoad)
	await _deliver(_update(), false, 2)
	if _hud._armed != SiActionBuildRoad or not _notices.is_empty():
		return "another seat's clock reset the own build"
	return ""


## The seat is told and no action went out because of the timeout.
func _quiet_failure() -> String:
	if _notices.size() != 1 or not _notices[0].begins_with("Time ran out"):
		return "the notice for the player is %s" % [_notices]
	if not _client.sent.is_empty():
		return "an action was sent after the clock ran out"
	return ""
