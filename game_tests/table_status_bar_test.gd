extends SceneTree
## Runs inside a copy of the game project: the turn card on top of the 3D table says the phase, whose turn it is and the
## prompt of the shown view, and shows a short message for a rolled seven and an award that is gone after its hold time;
## at most three stand at once and events without news show nothing.
## Usage: godot --headless --path <copy of game> -s table_status_bar_test.gd -- <fixtures.json>

const HOLD_SECONDS := 0.2

var _fixtures: Dictionary = {}
var _started := false
var _nodes: Array[Node] = []
var _player: EventPlayer = null


func _init() -> void:
	var text := FileAccess.get_file_as_string(SiTestSupport.argument(0))
	_fixtures = JSON.parse_string(text) if not text.is_empty() else {}


func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	root.size = Vector2i(1280, 720)
	if _fixtures.is_empty():
		return _finish("missing fixtures")
	_run()
	return false


func _run() -> void:
	var failure := ""
	for check: Callable in [_prompt_failure, _stable_top_failure, _turn_failure, _build_turn_failure, _messages_failure, _banner_failure, _turn_sweep_failure, _limit_failure]:
		if failure.is_empty():
			failure = await check.call()
	_finish(failure)


func _finish(failure: String) -> bool:
	for node in _nodes:
		node.free()
	if failure.is_empty():
		SiTestSupport.finish(self, 0, "STATUS_BAR_OK")
	else:
		SiTestSupport.finish(self, 1, "STATUS_BAR_FAILED %s" % failure)
	return true


## The status cards stand under the turn card, so its height must not change with the prompt: the Roll dice and
## End turn button is not on a card any more, but the cards must not jump when the prompt changes between one and two lines.
func _stable_top_failure() -> String:
	var tops := {}
	for legal in [[{"type": "RollDice"}], [{"type": "EndTurn"}], []]:
		var bar := await _bar(_message(1, legal))
		tops[bar.prompt_text()] = bar.cards_top()
	if tops.values().any(func(top: float) -> bool: return not is_equal_approx(top, tops.values()[0])):
		return "the status cards start at a different height for each prompt: %s" % [tops]
	return ""


func _prompt_failure() -> String:
	var bar := await _bar(_message(1, [{"type": "EndTurn"}]))
	if bar.prompt_text() != "Build or trade, then end the turn":
		return "an own Main turn says '%s'" % bar.prompt_text()
	bar.set_armed(SiActionBuildRoad)
	if bar.prompt_text() != "Place a road (Esc to cancel)":
		return "an armed road says '%s'" % bar.prompt_text()
	bar = await _bar(_message(1, [{"type": "RollDice"}]))
	if bar.prompt_text() != "Roll the dice":
		return "a due roll says '%s'" % bar.prompt_text()
	bar = await _bar(_message(1, [], 2))
	if bar.prompt_text() != "Waiting for Seat 3":
		return "another seat's Main turn says '%s'" % bar.prompt_text()
	return ""


func _turn_failure() -> String:
	var own := await _bar(_message(1, [{"type": "EndTurn"}]))
	if not own.turn_text().begins_with("Your turn"):
		return "the own turn reads '%s'" % own.turn_text()
	var other := await _bar(_message(1, [], 2))
	if not other.turn_text().begins_with("Seat 3"):
		return "another seat's turn reads '%s'" % other.turn_text()
	return ""


## A seven and an award each show one message, a turn change shows none, and each is gone after its hold time.
## A build turn says so in the title, the reason in the prompt and shows the clock row; the cards under the card stay put.
func _build_turn_failure() -> String:
	var own := await _bar(SiTestSupport.six_seats(_message(1, [{"type": "EndTurn"}]), true))
	if own.turn_text() != "Your build turn":
		return "the own build turn reads '%s'" % own.turn_text()
	if own.prompt_text() != HudText.BUILD_TURN_REASON:
		return "the own build turn says '%s'" % own.prompt_text()
	var other := await _bar(SiTestSupport.six_seats(_message(1, [], 4), true))
	if other.turn_text() != "Seat 5 builds":
		return "another seat's build turn reads '%s'" % other.turn_text()
	var plain := await _bar(SiTestSupport.six_seats(_message(1, [{"type": "EndTurn"}])))
	if not is_equal_approx(plain.cards_top(), own.cards_top()) or not is_equal_approx(plain.cards_top(), other.cards_top()):
		return "the cards start at %s, %s and %s for a turn, an own and another build turn" % [plain.cards_top(), own.cards_top(), other.cards_top()]
	var partner := await _bar(SiTestSupport.six_seats(_message(4, [], 1)))
	if partner.prompt_text() != "You build next: plan with the bank and ports.":
		return "the partner waiting says '%s'" % partner.prompt_text()
	return ""


func _messages_failure() -> String:
	var bar := await _bar(_message(1, [{"type": "EndTurn"}]))
	_player.event_started.emit(_dice(2, 5))
	var shown := bar.message_texts()
	if shown.size() != 1 or not shown[0].begins_with("7"):
		return "a seven shows %s" % [shown]
	if not "robber" in shown[0]:
		return "the seven's message '%s' does not say the robber moves" % shown[0]
	_player.event_started.emit(SiEventTurnEnded.new())
	if bar.message_texts().size() != 1:
		return "a turn change added a message: %s" % [bar.message_texts()]
	var award := SiEventLongestRoadChanged.new()
	award.length = 5
	award.holder = 2
	_player.event_started.emit(award)
	shown = bar.message_texts()
	if shown.size() != 1 or not shown[0].begins_with("Longest road"):
		return "an award shows %s, wanted it alone in place of the seven" % [shown]
	await create_timer(HOLD_SECONDS + 0.3).timeout
	if not bar.message_texts().is_empty():
		return "the messages stay after their time: %s" % [bar.message_texts()]
	return ""


## The "Your turn" banner sweeps in once per own turn start and never for another seat's turn.
func _turn_sweep_failure() -> String:
	var bar := await _bar(_message(1, [], 2))
	_player.speed_factor = 1.0
	var own := SiPlayerView.from_dict(_message(1, [])["view"])
	var other := SiPlayerView.from_dict(_message(1, [], 2)["view"])
	var cues: Array[StringName] = []
	_player.turn_cue.connect(cues.append)
	_player.call("_cue_turn", other, other)
	_player.call("_cue_turn", own, other)
	if not cues.is_empty() or bar.sweeps() != 0:
		return "another seat's turn cued %s and swept %d times" % [cues, bar.sweeps()]
	_player.call("_cue_turn", other, own)
	if cues != [&"turn"] or bar.sweeps() != 1:
		return "an own turn start cued %s and swept %d times, wanted one each" % [cues, bar.sweeps()]
	_player.event_started.emit(_dice(2, 5))
	if not bar.message_texts().is_empty():
		return "a message shows under the sweep: %s" % [bar.message_texts()]
	_player.call("_cue_turn", own, own)
	if bar.sweeps() != 1:
		return "the same own turn swept again"
	_player.speed_factor = 0.0
	_player.call("_cue_turn", other, own)
	if bar.sweeps() != 1:
		return "the banner swept with animations off"
	return ""


func _limit_failure() -> String:
	var bar := await _bar(_message(1, []))
	for total in 5:
		_player.event_started.emit(_dice(1, total % 4 + 1))
	if bar.message_texts().size() != 1:
		return "five messages leave %d standing, wanted 1" % bar.message_texts().size()
	return ""


func _dice(first: int, second: int) -> SiEventDiceRolled:
	var event := SiEventDiceRolled.new()
	event.seat = 2
	event.first = first
	event.second = second
	return event


## The banner stands while the robber is to be moved: the own seat gets the instruction, the others the name.
func _banner_failure() -> String:
	var own := _message(1, [{"type": "MoveRobber", "tile": 0}])
	own["view"]["phase"] = {"type": "MoveRobber", "then_steal": true, "resume": "Main"}
	var bar := await _bar(own)
	if bar.banner_text() != ["Move the robber", "Click a tile to place it"]:
		return "the own robber banner says %s" % [bar.banner_text()]
	var other := _message(1, [], 2)
	other["view"]["phase"] = {"type": "MoveRobber", "then_steal": true, "resume": "Main"}
	bar = await _bar(other)
	var text := bar.banner_text()
	if text.is_empty() or not "moves the robber" in text[0]:
		return "another seat's robber banner says %s" % [text]
	if not (await _bar(_message(1, []))).banner_text().is_empty():
		return "a plain turn shows a robber banner"
	own["view"]["board"]["corsair"] = 7
	own["legal_actions"].append({"type": "MoveCorsair", "tile": 9, "victim": null})
	bar = await _bar(own)
	if bar.banner_text() != ["Move the robber or the corsair", "Click a land or a sea tile"]:
		return "the own banner on a map with a corsair says %s" % [bar.banner_text()]
	if bar.prompt_text() != "Move the robber or the corsair":
		return "the prompt on a map with a corsair says '%s'" % bar.prompt_text()
	return ""


func _message(own: int, legal: Array, current := -1) -> Dictionary:
	var message: Dictionary = (_fixtures["middle"] as Dictionary).duplicate(true)
	message["seat"] = own
	message["view"]["own"]["seat"] = own
	message["view"]["phase"] = {"type": "Main"}
	message["view"]["current"] = own if current < 0 else current
	message["legal_actions"] = legal
	return message


func _bar(message: Dictionary) -> TableStatusBar:
	var started := SiServerMessage.from_dict(message) as SiServerMessageGameStarted
	var client := SiRecordingClient.new()
	_player = EventPlayer.new()
	_player.speed_factor = 0.0
	_nodes.append(client)
	_nodes.append(_player)
	root.add_child(_player)
	_player.bind(GameState.new(client, started))
	var bar := TableStatusBar.new()
	bar.hold_seconds = HOLD_SECONDS
	_nodes.append(bar)
	root.add_child(bar)
	var names := SeatNames.new()
	names.own_seat = int(message["seat"])
	bar.bind(_player, names)
	await process_frame
	await process_frame
	return bar
