extends SceneTree
## Runs inside a copy of the game project: the HUD of the Tide and Watchfires mode. The tide strip, the roll toast with the
## event die, the commodities on the status cards, in the trade panel (with the Harbour and Pedlar rates) and in the discard
## panel, the tracks popup and its raise button, the progress cards (own cards only, targets chosen step by step, board
## targets handed to the table), the forced choices (flooding, landmark, displaced watchfire, deck, give back a card), the
## arrival panel, the piece buttons and the plain-sentence log lines. Every panel must send the right action.
## Usage: godot --headless --path <copy of game> -s tide_hud_test.gd -- <fixtures.json>

var _fixtures: Dictionary = {}
var _started := false
var _nodes: Array[Node] = []
var _player: EventPlayer = null
var _client: SiRecordingClient = null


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
	for check: Callable in [_strip_failure, _status_card_failure, _prompt_failure, _toast_failure, _trade_failure, _trade_settle_failure, _discard_failure, _tracks_failure, _hand_failure, _target_failure, _target_toast_failure, _board_target_failure,
			_choice_failure, _arrival_failure, _buttons_failure, _buttons_fit_failure, _cover_failure, _text_failure]:
		if failure.is_empty():
			failure = await check.call()
		_free_nodes()
	_finish(failure)


func _free_nodes() -> void:
	# Last made, first freed: the player releases its state from the client it was bound to.
	_nodes.reverse()
	for node in _nodes:
		if node is EventPlayer:
			(node as EventPlayer).release()
		node.free()
	_nodes = []


func _finish(failure: String) -> bool:
	_free_nodes()
	if failure.is_empty():
		SiTestSupport.finish(self, 0, "TIDE_HUD_OK")
	else:
		SiTestSupport.finish(self, 1, "TIDE_HUD_FAILED %s" % failure)
	return true


## The own seat (2) on the move in the Tide and Watchfires mode: gauge 3, eight cities, defence 2+1+3, own cards.
func _message(legal: Array, phase := {"type": "Main"}) -> Dictionary:
	var message: Dictionary = (_fixtures["middle"] as Dictionary).duplicate(true)
	var own := int(message["seat"])
	var view: Dictionary = message["view"]
	view["ruleset"] = "TideAndWatchfires"
	view["phase"] = phase
	view["current"] = own
	view["partner_turn"] = false
	view["tide"] = {"commodity_bank": [12, 12, 12], "landmarks": [null, null, null], "gauge": 3, "gauge_peak": 7, "calm": false, "strength": 8,
		"defence": [2, 1, 3, 0], "progress_decks_left": [16, 17, 15]}
	view["own"]["commodities"] = [1, 3, 4]
	view["own"]["commodity_rates"] = [4, 4, 4]
	view["own"]["progress_cards"] = ["MarketBell", "Muster"]
	view["own"]["hand"] = [2, 1, 0, 3, 1]
	view["own"]["bank_rates"] = [4, 4, 4, 4, 4]
	var levels := [[2, 1, 3], [1, 0, 2], [4, 3, 1], [0, 1, 0]]
	for seat in view["players"].size():
		view["players"][seat]["city_works"] = {"commodity_count": seat + 1, "levels": levels[seat % 4], "walls": 1 if seat == 1 else 0,
			"keepers_marks": 0, "progress_card_count": 3 if seat != own else 2, "point_cards": []}
	message["legal_actions"] = legal
	return message


func _bind(message: Dictionary) -> EventPlayer:
	_client = SiRecordingClient.new()
	_nodes.append(_client)
	_player = EventPlayer.new()
	_player.speed_factor = 0.0
	_nodes.append(_player)
	root.add_child(_player)
	_player.bind(GameState.new(_client, SiServerMessage.from_dict(message) as SiServerMessageGameStarted))
	return _player


func _names() -> SeatNames:
	var names := SeatNames.new()
	names.own_seat = _player.seat
	return names


func _add(node: Node) -> Node:
	_nodes.append(node)
	root.add_child(node)
	return node


func _frames() -> void:
	await process_frame
	await process_frame


func _sent_of(script: Script) -> Array[SiAction]:
	var found: Array[SiAction] = []
	for action in _client.sent:
		if action.get_script() == script:
			found.append(action)
	return found


func _strip_failure() -> String:
	_bind(_message([]))
	var strip := _add(TideStrip.new()) as TideStrip
	strip.bind(_player, _names())
	await _frames()
	if not strip.visible:
		return "the tide strip is hidden in the mode"
	if strip.summary() != "sea at 3 of 7, cities 8, watch 6, breached if the tide came now":
		return "the strip says '%s'" % strip.summary()
	var inset_failure := _strip_inset_failure(strip, false)
	if not inset_failure.is_empty():
		return inset_failure
	var with_pedlar := _message([])
	with_pedlar["view"]["tide"]["pedlar"] = {"seat": 1, "tile": 5}
	_free_nodes()
	_bind(with_pedlar)
	strip = _add(TideStrip.new()) as TideStrip
	strip.bind(_player, _names())
	await _frames()
	inset_failure = _strip_inset_failure(strip, true)
	if not inset_failure.is_empty():
		return inset_failure
	var message := _message([])
	message["view"]["tide"]["calm"] = true
	message["view"]["tide"]["defence"] = [9, 0, 0, 0]
	_free_nodes()
	_bind(message)
	strip = _add(TideStrip.new()) as TideStrip
	strip.bind(_player, _names())
	if not strip.summary().begins_with("calm sea") or not strip.summary().ends_with("held if the tide came now"):
		return "a calm, well defended sea reads '%s'" % strip.summary()
	var classic: Dictionary = (_fixtures["middle"] as Dictionary).duplicate(true)
	_free_nodes()
	_bind(classic)
	strip = _add(TideStrip.new()) as TideStrip
	strip.bind(_player, _names())
	if strip.visible:
		return "the tide strip shows in a classic game"
	return ""


## The seventh cell, the breached note and the Pedlar stay inside the strip's drawing area, and the card's padding is
## the same on the left and right and on the top and bottom.
func _strip_inset_failure(strip: TideStrip, pedlar: bool) -> String:
	var canvas := strip.find_children("*", "TideCanvas", true, false)[0] as TideCanvas
	var width := canvas.size.x
	var cells_end := TideStrip.CELLS_LEFT + 6 * TideStrip.CELL_STEP + TideStrip.CELL.x
	if cells_end > width:
		return "the seventh cell ends at %s, past the strip's content width %s" % [cells_end, width]
	var note_width := (load(TideCanvas.SANS) as Font).get_string_size("breached if the tide came now", HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	if TideStrip.NOTE_LEFT + note_width > width:
		return "the breached note ends at %s, past the strip's content width %s" % [TideStrip.NOTE_LEFT + note_width, width]
	if pedlar and cells_end + float(UiSpacing.GAP) + TideStrip.PEDLAR_SIZE > width:
		return "the Pedlar does not fit after the seventh cell"
	var inner := Rect2(canvas.global_position, canvas.size)
	var outer := Rect2(strip.global_position, strip.size)
	var left := inner.position.x - outer.position.x
	var right := outer.end.x - inner.end.x
	var top := inner.position.y - outer.position.y
	var bottom := outer.end.y - inner.end.y
	if not is_equal_approx(left, right) or not is_equal_approx(top, bottom):
		return "the strip's padding is %s left, %s right, %s top, %s bottom" % [left, right, top, bottom]
	return ""


func _status_card_failure() -> String:
	_bind(_message([]))
	var column := _add(PlayerStatusCards.new()) as PlayerStatusCards
	column.bind(_player, _names())
	await _frames()
	for card: PlayerStatusCard in column.get_children():
		var row := card.find_child("TideRow", true, false) as Control
		var works := _player.shown_view.players[card.seat].city_works
		if not row.visible:
			return "seat %d has no tide row" % card.seat
		var commodities := card.find_child("Commodities", true, false) as HudStatIcon
		var progress := card.find_child("Progress", true, false) as HudStatIcon
		if commodities.count_text() != str(works.commodity_count) or progress.count_text() != str(works.progress_card_count):
			return "seat %d shows %s commodities and %s progress cards" % [card.seat, commodities.count_text(), progress.count_text()]
		var levels := card.find_child("Levels", true, false) as Control
		if levels.tooltip_text != "Track levels: Harbour %d, Lamplighters %d, Foundry %d" % [works.levels[0], works.levels[1], works.levels[2]]:
			return "seat %d levels read '%s'" % [card.seat, levels.tooltip_text]
		if (card.find_child("Dev", true, false) as Control).visible:
			return "seat %d shows development cards in the mode" % card.seat
		# Hidden hands: a card of another seat carries counts only, no card name anywhere.
		for label in card.find_children("*", "Label", true, false):
			for title in ProgressCardText._faces:
				if (label as Label).text.find(ProgressCardText.title(title)) >= 0:
					return "a status card of seat %d names the card %s" % [card.seat, title]
	return ""


func _event(data: Dictionary) -> SiEvent:
	return SiEvent.from_dict(data)


## The turn card has room for two lines of prompt; the tide prompts must fit them instead of being cut off.
func _prompt_failure() -> String:
	for partner_turn in [false, true]:
		var message := _message([{"type": "EndTurn"}])
		message["view"]["partner_turn"] = partner_turn
		_bind(message)
		var bar := _add(TableStatusBar.new()) as TableStatusBar
		bar.bind(_player, _names())
		await _frames()
		var prompts := bar.find_children("*", "Label", true, false).filter(func(label: Node) -> bool: return (label as Label).text == bar.prompt_text())
		if prompts.size() != 1:
			return "found %d prompt labels for '%s'" % [prompts.size(), bar.prompt_text()]
		var prompt := prompts[0] as Label
		if prompt.get_line_count() > prompt.max_lines_visible:
			return "the prompt '%s' needs %d lines of %d" % [prompt.text, prompt.get_line_count(), prompt.max_lines_visible]
		_free_nodes()
	return ""


func _toast_failure() -> String:
	_bind(_message([{"type": "EndTurn"}]))
	var bar := _add(TableStatusBar.new()) as TableStatusBar
	bar.hold_seconds = 5.0
	bar.bind(_player, _names())
	await _frames()
	if not bar.tide_strip.visible:
		return "the strip is not part of the top bar in the mode"
	_player.event_started.emit(_event({"type": "DiceRolled", "seat": 3, "first": 3, "second": 5}))
	if not bar.message_texts().is_empty():
		return "the dice alone showed a toast: %s" % [bar.message_texts()]
	_player.event_started.emit(_event({"type": "EventDieRolled", "seat": 3, "face": "Tide"}))
	_player.event_started.emit(_event({"type": "TideRose", "gauge": 4}))
	var shown := bar.message_texts()
	if shown.size() != 1 or shown[0].find("rolled") < 0 or shown[0].find("Tide rises to 4") < 0:
		return "the tide roll toast reads %s" % [shown]
	if bar.find_children("*", "TideCanvas", true, false).is_empty():
		return "the roll toast draws no dice"
	for pips in range(1, 7):
		var centres := TideCanvas.die_pips(Rect2(0.0, 0.0, 32.0, 32.0), pips)
		if centres.size() != pips or centres.any(func(centre: Vector2) -> bool: return not Rect2(0.0, 0.0, 32.0, 32.0).has_point(centre)):
			return "a die showing %d has the pips %s" % [pips, centres]
	_player.event_started.emit(_event({"type": "DiceRolled", "seat": 3, "first": 2, "second": 4}))
	_player.event_started.emit(_event({"type": "EventDieRolled", "seat": 3, "face": "Harbour"}))
	if bar.message_texts()[0].find("Harbour: nobody qualifies") < 0:
		return "a track face with no drawer reads %s" % [bar.message_texts()]
	_player.event_started.emit(_event({"type": "ProgressCardDrawn", "seat": 0, "track": "Harbour"}))
	_player.event_started.emit(_event({"type": "ProgressCardDrawn", "seat": 1, "track": "Harbour"}))
	var text: String = bar.message_texts()[0]
	if text.find("draw a card") < 0 or text.find(_names().subject(0)) < 0:
		return "the draws are not told in the roll toast: '%s'" % text
	_player.event_started.emit(_event({"type": "DiceRolled", "seat": 3, "first": 3, "second": 4}))
	_player.event_started.emit(_event({"type": "EventDieRolled", "seat": 3, "face": "Foundry"}))
	if bar.message_texts()[0].find("7!") < 0 or bar.message_texts()[0].find("Foundry") < 0:
		return "a seven with a track face reads %s" % [bar.message_texts()]
	return ""


func _trade_panel(legal: Array, message_edit := Callable(), opened := true) -> TradePanel:
	var message := _message(legal)
	if message_edit.is_valid():
		message_edit.call(message)
	_bind(message)
	var panel := _add(TradePanel.new()) as TradePanel
	panel.bind(_player, _names())
	panel.set_opened(opened)
	await _frames()
	return panel


func _trade_failure() -> String:
	var legal := [{"type": "EndTurn"}, {"type": "BankTrade", "give": [4, 0, 0, 0, 0], "receive": [0, 0, 0, 0, 1]}]
	var panel := await _trade_panel(legal)
	if panel._commodity_rows.is_empty() or not panel._commodity_rows[0].visible:
		return "the trade panel shows no commodity row in the mode"
	var captions: Array[String] = []
	for slot in panel._give_commodity_slots:
		captions.append(slot._caption.text)
	if captions != ["4:1", "4:1", "4:1"]:
		return "the commodity rates read %s" % [captions]
	if panel._commodity_note.text.find("Ports never apply") < 0:
		return "the panel does not say that ports never apply: '%s'" % panel._commodity_note.text
	# 4 ironware (index 2) for 1 wood (index 1): a bank trade with commodities.
	for click in 4:
		panel._change_commodity(false, 2, 1)
	panel._change(true, 1, 1)
	if panel._bank_trade() == null:
		return "4 ironware for a wood is not a bank trade: '%s'" % panel._bank_need()
	panel._press_bank()
	var trades := _sent_of(SiActionBankTrade)
	if trades.size() != 1:
		return "the bank trade was not sent (%d)" % trades.size()
	var trade := trades[0] as SiActionBankTrade
	if trade.give_commodities != [0, 0, 4] or trade.receive != [0, 1, 0, 0, 0] or trade.give != [0, 0, 0, 0, 0]:
		return "the bank trade carries %s" % [trade.to_dict()]
	_free_nodes()
	# Harbour 3: every commodity 2:1; the Pedlar on the own wheat tile.
	panel = await _trade_panel(legal, func(message: Dictionary) -> void:
		message["view"]["own"]["commodity_rates"] = [2, 2, 2]
		var wheat := -1
		for tile in message["view"]["board"]["tiles"].size():
			if message["view"]["board"]["tiles"][tile].get("resource") == "Wheat":
				wheat = tile
				break
		message["view"]["tide"]["pedlar"] = {"seat": message["seat"], "tile": wheat})
	if panel._give_commodity_slots[1]._caption.text != "2:1" or panel._commodity_note.text.find("Harbour 3") < 0:
		return "Harbour 3 does not show 2:1 (%s, '%s')" % [panel._give_commodity_slots[1]._caption.text, panel._commodity_note.text]
	if not panel._pedlar_note.visible or panel._pedlar_note.text.find("Pedlar on your wheat tile") < 0:
		return "the Pedlar's tile is not named: visible %s '%s'" % [panel._pedlar_note.visible, panel._pedlar_note.text]
	panel._change_commodity(false, 2, 1)
	panel._change_commodity(false, 2, 1)
	panel._change_commodity(true, 1, 1)
	if panel._bank_trade() == null:
		return "2 ironware at 2:1 are not a bank trade for a card: '%s'" % panel._bank_need()
	# An offer to the players carries the commodities too.
	panel.reset_offer()
	panel._change_commodity(false, 1, 2)
	panel._change(true, 4, 1)
	panel._send_offer()
	var offers := _client.sent.filter(func(action: SiAction) -> bool: return action is SiActionOfferTrade)
	if offers.size() != 1 or (offers[0] as SiActionOfferTrade).give_commodities != [0, 2, 0]:
		return "the offer does not carry the commodities: %s" % [offers.map(func(offer: SiAction) -> Dictionary: return offer.to_dict())]
	return ""


## An offer of another seat shown right after the wide draft stands at its content's size at once: no wrapped label is
## squeezed to a sliver (which stacks it a character per line and makes the frame tower out of the window), and the title
## band stays inside the window, in the very frame the offer arrives and in the ones after it.
func _trade_settle_failure() -> String:
	for opened in [true, false]:
		var failure := await _trade_settle_case(opened)
		_free_nodes()
		if not failure.is_empty():
			return failure
	return ""


## `opened`: the offer arrives while the wide draft is open; otherwise the panel opens for the offer out of hiding. Then the
## offers of the other seats and the own one follow each other, each checked in the frame it arrives and in the next two.
func _trade_settle_case(opened: bool) -> String:
	var legal := [{"type": "EndTurn"}, {"type": "BankTrade", "give": [4, 0, 0, 0, 0], "receive": [0, 0, 0, 0, 1]}]
	var panel := await _trade_panel(legal, Callable(), opened)
	var own := int(_fixtures["middle"]["seat"])
	var steps := [[1, [{"type": "AcceptTrade"}, {"type": "RejectTrade"}], []], [own, [{"type": "CancelTrade"}], [[0, true]]], [3, [{"type": "AcceptTrade"}, {"type": "RejectTrade"}], []],
		[own, [{"type": "CancelTrade"}], [[1, false]]], [1, [{"type": "AcceptTrade"}, {"type": "RejectTrade"}], []]]
	for entry in steps:
		var offer := {"offerer": entry[0], "give": [0, 2, 0, 0, 0], "receive": [0, 0, 0, 1, 0], "addressed": null, "answers": entry[2]}
		var incoming := _message(entry[1], {"type": "TradeOffered", "offer": offer})
		incoming["view"]["current"] = entry[0]
		var started := SiServerMessage.from_dict(incoming) as SiServerMessageGameStarted
		var update := SiServerMessageGameUpdate.new()
		update.events.append(SiEventTradeCancelled.new())
		update.view = started.view
		update.legal_actions = started.legal_actions
		_client.game_update_received.emit(update)
		for step in 3:
			var failure := _trade_settled(panel)
			if not failure.is_empty():
				return "opened %s, offer of seat %d, step %d: %s" % [opened, entry[0], step, failure]
			await process_frame
	# The note label of a frame that was hidden stands 1 pixel wide until the first layout; the panel must not take its
	# stacked height for its own.
	panel._frame._note_label.size = Vector2(1.0, 20.0)
	panel._frame.note("Bot 4 offers a trade")
	panel._place()
	var squeezed := _trade_settled(panel)
	return "opened %s, a note label still 1 pixel wide: %s" % [opened, squeezed] if not squeezed.is_empty() else ""


func _trade_settled(panel: TradePanel) -> String:
	var frame := panel._frame
	var wanted := frame.get_combined_minimum_size()
	if frame.size.y > wanted.y + 0.5 or frame.position.y < 0.0 or frame.size.y > root.get_visible_rect().size.y * 0.8:
		return "the panel is %s at %s, its content needs %s" % [frame.size, frame.position, wanted]
	for label in frame.find_children("*", "RichTextLabel", true, false):
		if (label as Control).is_visible_in_tree() and (label as Control).size.x < 40.0:
			return "the label '%s' is squeezed to %s" % [(label as RichTextLabel).text, (label as Control).size]
	return ""


func _discard_failure() -> String:
	_bind(_message([]))
	var panel := _add(DiscardPanel.new()) as DiscardPanel
	panel.bind_clocks(_player.clocks(), _player.seat)
	var chosen: Array[int] = [0, 0, 0, 0, 0, 0, 1, 0]
	var held: Array[int] = [1, 0, 2, 0, 3, 0, 2, 3]
	panel.show_choice(2, chosen, held, false)
	await _frames()
	if panel.count_texts().size() != 8 or panel.count_texts()[6] != "1/2":
		return "the discard panel counts %s with commodities" % [panel.count_texts()]
	var requested: Array[int] = []
	panel.choose_requested.connect(requested.append)
	var slot: TradeSlot = panel._slots[7]
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = Vector2(30.0, 30.0)
	slot._card.gui_input.emit(click)
	if requested != [7]:
		return "a click on the ironware card requests %s" % [requested]
	var classic: Array[int] = [0, 0, 0, 0, 0]
	panel.show_choice(2, classic, [1, 0, 2, 0, 3] as Array[int], false)
	if panel.count_texts().size() != 5:
		return "the classic discard panel counts %d cards" % panel.count_texts().size()
	return ""


func _tracks_failure() -> String:
	var message := _message([{"type": "EndTurn"}, {"type": "RaiseTrack", "track": "Lamplighters"}])
	message["view"]["tide"]["landmarks"] = [{"seat": 1, "corner": 5}, null, null]
	_bind(message)
	var popup := _add(TracksPopup.new()) as TracksPopup
	popup.bind(_player, _names())
	popup.open_centered()
	await _frames()
	if not popup.visible:
		return "the tracks popup did not open"
	await _frames()
	if popup.size.y > popup.get_combined_minimum_size().y + 1.0:
		return "the tracks popup is %s high but its content needs %s" % [popup.size.y, popup.get_combined_minimum_size().y]
	var lamp := popup.raise_button(SiTrack.LAMPLIGHTERS)
	if lamp.disabled or lamp.text != "Raise Lamplighters to %d" % (TideText.levels_of(_player.shown_view.players[_player.seat])[1] + 1):
		return "the Lamplighters raise reads '%s' (disabled %s)" % [lamp.text, lamp.disabled]
	var harbour := popup.raise_button(SiTrack.HARBOUR)
	if not harbour.disabled or popup.reason_text(SiTrack.HARBOUR).is_empty():
		return "a track that cannot be raised gives no reason: '%s'" % popup.reason_text(SiTrack.HARBOUR)
	if popup.find_children("*", "TideCanvas", true, false).size() != 3:
		return "the popup draws %d ladders, not 3" % popup.find_children("*", "TideCanvas", true, false).size()
	lamp.pressed.emit()
	var raised := _sent_of(SiActionRaiseTrack)
	if raised.size() != 1 or (raised[0] as SiActionRaiseTrack).track != SiTrack.LAMPLIGHTERS:
		return "the raise sent %s" % [raised.map(func(action: SiAction) -> Dictionary: return action.to_dict())]
	return ""


func _hand_failure() -> String:
	var legal := [{"type": "EndTurn"}, {"type": "PlayProgress", "card": "Muster", "targets": []}]
	var message := _message(legal)
	message["view"]["own"]["progress_cards"] = ["MarketBell", "Muster", "SeaCharter"]
	message["view"]["players"][0]["city_works"]["progress_card_count"] = 4
	_bind(message)
	var popup := _add(ProgressHandPopup.new()) as ProgressHandPopup
	popup.bind(_player)
	popup.open_centered()
	await _frames()
	if popup.listed() != ["MarketBell", "Muster", "SeaCharter"]:
		return "the hand popup lists %s: only the own cards belong in it" % [popup.listed()]
	if popup.find_children("*", "Button", true, false).filter(func(button: Node) -> bool: return (button as Button).text.begins_with("Market Bell")).is_empty():
		return "the hand popup has no entry for Market Bell"
	if not popup.play_button().disabled or popup.find_child("Why", true, false).text.is_empty():
		return "Market Bell (no legal play) can be played, or says no reason"
	popup.select(1)
	if popup.play_button().disabled:
		return "Muster has a legal play but its Play button is off"
	var played: Array[String] = []
	popup.play_requested.connect(played.append)
	popup.play_button().pressed.emit()
	if played != ["Muster"]:
		return "Play asked for %s" % [played]
	if popup.visible:
		return "the popup stays open after Play"
	return ""


func _targets(card: String, targets: Array) -> Dictionary:
	return {"type": "PlayProgress", "card": card, "targets": targets}


func _target_panel(legal: Array) -> ProgressTargetPanel:
	_bind(_message(legal))
	var panel := _add(ProgressTargetPanel.new()) as ProgressTargetPanel
	panel.bind(_player, _names())
	await _frames()
	return panel


func _target_failure() -> String:
	var resources := ["Clay", "Wood", "Sheep", "Wheat", "Ore"]
	var bell: Array = [{"type": "EndTurn"}]
	for resource in resources:
		bell.append(_targets("MarketBell", [{"type": "Resource", "resource": resource}]))
	var panel := await _target_panel(bell)
	panel.begin("MarketBell")
	if not panel.visible or panel.chips().size() != 5:
		return "Market Bell shows %d resource tiles" % panel.chips().size()
	if panel.find_child("Head", true, false).text != "Market Bell: name a resource":
		return "the step says '%s'" % panel.find_child("Head", true, false).text
	panel.chips()[1].pressed.emit()
	var sent := _sent_of(SiActionPlayProgress)
	if sent.size() != 1 or (sent[0] as SiActionPlayProgress).targets.size() != 1 or ((sent[0] as SiActionPlayProgress).targets[0] as SiProgressTargetResource).resource != "Wood":
		return "the wood tile sent %s" % [sent.map(func(action: SiAction) -> Dictionary: return action.to_dict())]
	if panel.visible or panel.is_active():
		return "the panel stays open after the card was sent"
	_free_nodes()
	# A card with no target is sent at once; a card with two targets asks twice (Set the Dice: two die values).
	panel = await _target_panel([{"type": "EndTurn"}, _targets("Muster", [])])
	panel.begin("Muster")
	if _sent_of(SiActionPlayProgress).size() != 1:
		return "Muster, which needs no target, was not sent at once"
	_free_nodes()
	var dice: Array = [{"type": "RollDice"}]
	for first in [2, 5]:
		for second in [3, 6]:
			dice.append(_targets("SetTheDice", [{"type": "Die", "value": first}, {"type": "Die", "value": second}]))
	panel = await _target_panel(dice)
	panel.begin("SetTheDice")
	if panel.chips().size() != 2:
		return "the first die offers %d values, not the 2 that are legal" % panel.chips().size()
	panel.chips()[1].pressed.emit()
	if not panel.is_active() or panel.chips().size() != 2 or not _sent_of(SiActionPlayProgress).is_empty():
		return "after the first die the panel is %s with %d tiles and %d sent" % [panel.is_active(), panel.chips().size(), _sent_of(SiActionPlayProgress).size()]
	panel.chips()[0].pressed.emit()
	var set_dice := _sent_of(SiActionPlayProgress)
	if set_dice.size() != 1 or (set_dice[0] as SiActionPlayProgress).targets.size() != 2:
		return "Set the Dice sent %s" % [set_dice.map(func(action: SiAction) -> Dictionary: return action.to_dict())]
	var values := ((set_dice[0] as SiActionPlayProgress).targets).map(func(target: SiProgressTarget) -> int: return (target as SiProgressTargetDie).value)
	if values != [5, 3]:
		return "the chosen dice were %s, not [5, 3]" % [values]
	_free_nodes()
	# A seat target (Guild Factor) lists only the legal seats, by name.
	panel = await _target_panel([{"type": "EndTurn"}, _targets("GuildFactor", [{"type": "Seat", "seat": 0}]), _targets("GuildFactor", [{"type": "Seat", "seat": 1}])])
	panel.begin("GuildFactor")
	if panel.chips().size() != 2:
		return "Guild Factor offers %d seats" % panel.chips().size()
	panel.cancel()
	if panel.visible or not _sent_of(SiActionPlayProgress).is_empty():
		return "Cancel left the panel open or sent a card"
	return ""


## The panel of a progress card's target never covers the roll toast, even the longest one (a seven with a track face and
## the draws), at the window sizes of the game.
func _target_toast_failure() -> String:
	for window in [Vector2i(1280, 720), Vector2i(1600, 900)]:
		root.size = window
		var bell: Array = [{"type": "EndTurn"}]
		for resource in ["Clay", "Wood", "Sheep", "Wheat", "Ore"]:
			bell.append(_targets("MarketBell", [{"type": "Resource", "resource": resource}]))
		var panel := await _target_panel(bell)
		var bar := _add(TableStatusBar.new()) as TableStatusBar
		bar.hold_seconds = 5.0
		bar.bind(_player, _names())
		bar.size = Vector2(window.x, TableStatusBar.RESERVED_HEIGHT)
		panel.size = Vector2(window)
		panel.begin("MarketBell")
		_player.event_started.emit(_event({"type": "DiceRolled", "seat": 3, "first": 3, "second": 4}))
		_player.event_started.emit(_event({"type": "EventDieRolled", "seat": 3, "face": "Foundry"}))
		_player.event_started.emit(_event({"type": "ProgressCardDrawn", "seat": 0, "track": "Foundry"}))
		_player.event_started.emit(_event({"type": "ProgressCardDrawn", "seat": 1, "track": "Foundry"}))
		await _frames()
		var toast := bar._messages.get_global_rect()
		var card := panel._panel.get_global_rect()
		root.size = Vector2i(1280, 720)
		if bar.message_texts().is_empty() or card.intersects(toast):
			return "at %s the target panel %s meets the roll toast %s (%s)" % [window, card, toast, bar.message_texts()]
		_free_nodes()
	return ""


func _board_target_failure() -> String:
	var tiles := [3, 4]
	var legal: Array = [{"type": "EndTurn"}]
	for tile in tiles:
		legal.append(_targets("Pedlar", [{"type": "Tile", "tile": tile}]))
	_bind(_message(legal))
	var hud := _add(Hud.new()) as Hud
	var panel := _add(ProgressTargetPanel.new()) as ProgressTargetPanel
	panel.bind(_player, _names())
	hud.bind(_player, _names())
	hud.attach_progress(panel)
	var picks: Array = []
	hud.progress_pick_requested.connect(func(card: String, options: Array[SiProgressTarget]) -> void: picks.append([card, options.size()]))
	var ended: Array[bool] = []
	hud.progress_pick_ended.connect(func() -> void: ended.append(true))
	await _frames()
	panel.begin("Pedlar")
	if picks != [["Pedlar", 2]]:
		return "the board step was announced as %s" % [picks]
	if not panel.chips().is_empty():
		return "a board target shows tiles in the HUD"
	var wrong := SiProgressTargetTile.new()
	wrong.tile = 99
	hud.choose_progress_target(wrong)
	if not _sent_of(SiActionPlayProgress).is_empty():
		return "an illegal tile was sent"
	var right := SiProgressTargetTile.new()
	right.tile = 4
	hud.choose_progress_target(right)
	var sent := _sent_of(SiActionPlayProgress)
	if sent.size() != 1 or ((sent[0] as SiActionPlayProgress).targets[0] as SiProgressTargetTile).tile != 4 or ended.is_empty():
		return "the board pick sent %s (ended %s)" % [sent.map(func(action: SiAction) -> Dictionary: return action.to_dict()), ended]
	return ""


func _choice_panel(legal: Array, phase: Dictionary, edit := Callable()) -> TideChoicePanel:
	var message := _message(legal, phase)
	if edit.is_valid():
		edit.call(message)
	_bind(message)
	var panel := _add(TideChoicePanel.new()) as TideChoicePanel
	panel.bind(_player, _names())
	await _frames()
	return panel


func _choice_failure() -> String:
	var own := int(_fixtures["middle"]["seat"])
	var flood := await _choice_panel([{"type": "FloodCity", "corner": 0}, {"type": "FloodCity", "corner": 1}], {"type": "Flooding", "owed": [own], "total": 6}, func(message: Dictionary) -> void:
		message["view"]["tide"]["landmarks"] = [null, {"seat": message["seat"], "corner": 2}, null])
	if flood.kind() != "flood" or flood.tiles().size() != 3 or not flood.tiles()[2].disabled:
		return "flooding shows %d tiles (kind %s), the landmark city must stand locked" % [flood.tiles().size(), flood.kind()]
	flood.tiles()[1].pressed.emit()
	var flooded := _sent_of(SiActionFloodCity)
	if flooded.size() != 1 or (flooded[0] as SiActionFloodCity).corner != 1:
		return "the second city sent %s" % [flooded.map(func(action: SiAction) -> Dictionary: return action.to_dict())]
	_free_nodes()
	var landmark := await _choice_panel([{"type": "PlaceLandmark", "corner": 4}], {"type": "PlaceLandmark", "seat": own, "track": "Foundry", "resume": "Main"})
	if landmark.kind() != "landmark" or landmark.tiles().size() != 1:
		return "the landmark choice shows kind %s with %d tiles" % [landmark.kind(), landmark.tiles().size()]
	landmark.tiles()[0].pressed.emit()
	if _sent_of(SiActionPlaceLandmark).size() != 1:
		return "the landmark city was not sent"
	_free_nodes()
	var displaced := await _choice_panel([{"type": "MoveWatchfire", "from": 3, "to": 5}, {"type": "MoveWatchfire", "from": 3, "to": 6}],
		{"type": "Displaced", "seat": own, "watchfire": {"seat": own, "rank": 2, "lit": false, "ready": false}, "from": 3, "resume": "Main"})
	if displaced.kind() != "displaced" or displaced.tiles().size() != 2:
		return "a displaced watchfire shows kind %s with %d tiles" % [displaced.kind(), displaced.tiles().size()]
	displaced.tiles()[1].pressed.emit()
	var moved := _sent_of(SiActionMoveWatchfire)
	if moved.size() != 1 or (moved[0] as SiActionMoveWatchfire).to != 6:
		return "the relocation sent %s" % [moved.map(func(action: SiAction) -> Dictionary: return action.to_dict())]
	_free_nodes()
	var decks := await _choice_panel([{"type": "ChooseProgressDeck", "track": "Harbour"}, {"type": "ChooseProgressDeck", "track": "Foundry"}], {"type": "ChooseProgressDeck", "owed": [own], "total": 6})
	if decks.kind() != "deck" or decks.tiles().size() != 2:
		return "the deck choice shows kind %s with %d tiles" % [decks.kind(), decks.tiles().size()]
	decks.tiles()[1].pressed.emit()
	if (_sent_of(SiActionChooseProgressDeck)[0] as SiActionChooseProgressDeck).track != SiTrack.FOUNDRY:
		return "the Foundry deck tile sent another track"
	_free_nodes()
	var give_back := await _choice_panel([{"type": "DiscardProgress", "card": "MarketBell"}, {"type": "DiscardProgress", "card": "Muster"}], {"type": "DiscardProgress"})
	if give_back.kind() != "discard" or give_back.tiles().size() != 2:
		return "giving back a card shows kind %s with %d tiles" % [give_back.kind(), give_back.tiles().size()]
	give_back.tiles()[0].pressed.emit()
	if (_sent_of(SiActionDiscardProgress)[0] as SiActionDiscardProgress).card != "MarketBell":
		return "the first card tile gave back another card"
	_free_nodes()
	var idle := await _choice_panel([{"type": "EndTurn"}], {"type": "Main"})
	if idle.visible:
		return "the forced choice panel shows in the Main phase"
	return await _choice_many_failure(own)


## A relocation can offer dozens of corners: the tiles wrap into rows, a few rows show, and the panel stays inside the window above the tray.
func _choice_many_failure(own: int) -> String:
	_free_nodes()
	var moves: Array = []
	for corner in range(10, 50):
		moves.append({"type": "MoveWatchfire", "from": 3, "to": corner})
	var panel := await _choice_panel(moves, {"type": "Displaced", "seat": own, "watchfire": {"seat": own, "rank": 2, "lit": false, "ready": false}, "from": 3, "resume": "Main"})
	panel.tray_top = func() -> float: return 700.0
	await _frames()
	var frame := panel.get_node("Frame") as Control
	var rect := Rect2(frame.position, frame.size)
	if not root.get_visible_rect().encloses(rect) or rect.end.y > 700.5:
		return "%d relocation tiles make a panel %s in the window %s" % [moves.size(), rect, root.get_visible_rect()]
	return ""


func _arrival_failure() -> String:
	_bind(_message([]))
	var names := _names()
	var panel := _add(TideArrivalPanel.new()) as TideArrivalPanel
	panel.bind(_player, names)
	var held := _event({"type": "TideArrived", "strength": 8, "defence": [3, 2, 1, 0], "held": true}) as SiEventTideArrived
	_player.event_started.emit(held)
	if not panel.visible or panel.verdict() != "HELD" or panel.outcome_text().find("Keeper's mark") < 0:
		return "a held tide reads %s '%s'" % [panel.verdict(), panel.outcome_text()]
	panel.continue_button().pressed.emit()
	if panel.visible:
		return "Continue left the arrival open"
	var tied := _event({"type": "TideArrived", "strength": 4, "defence": [2, 2, 0, 0], "held": true}) as SiEventTideArrived
	_player.event_started.emit(tied)
	if panel.outcome_text().find("progress card") < 0:
		return "tied defenders do not draw cards: '%s'" % panel.outcome_text()
	var breached := _event({"type": "TideArrived", "strength": 8, "defence": [2, 1, 1, 0], "held": false}) as SiEventTideArrived
	_player.event_started.emit(breached)
	if panel.verdict() != "BREACHED" or panel.outcome_text().find("lowest defence") < 0:
		return "a breach reads %s '%s'" % [panel.verdict(), panel.outcome_text()]
	var word := (load(TideCanvas.SERIF) as Font).get_string_size("BREACHED", HORIZONTAL_ALIGNMENT_LEFT, -1, TideArrivalPanel.VERDICT_SIZE).x
	if TideArrivalPanel.VERDICT_LEFT + word > TideArrivalPanel.DETAIL_LEFT - 4.0:
		return "the word BREACHED (%s wide) runs into the numbers at %s" % [word, TideArrivalPanel.DETAIL_LEFT]
	return await _arrival_place_failure(panel)


## The arrival panel stays in the middle of the window, under the roll toast and above the hand tray: it covers neither
## the stations at the sides, nor the dice tray, the bank and the hand at the bottom, whatever the seat count.
func _arrival_place_failure(panel: TideArrivalPanel) -> String:
	# The canvas stays 1600x900 for every 16:9 window, so the zone is measured in canvas pixels.
	for window: Vector2i in [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080)]:
		root.size = window
		await _frames()
		for seats in [3, 4, 5, 6]:
			var defence: Array = []
			for seat in seats:
				defence.append(3)
			panel.show_arrival(_event({"type": "TideArrived", "strength": 12, "defence": defence, "held": false}) as SiEventTideArrived)
			await _frames()
			var frame := panel.get_node("Frame") as Control
			var rect := Rect2(frame.position, frame.size)
			var zone := Rect2(panel.size * Vector2(0.3, 0.19), panel.size * Vector2(0.4, 0.46))
			if not zone.encloses(rect):
				return "the arrival panel %s at %d seats is not inside the middle %s of %s" % [rect, seats, zone, window]
	root.size = Vector2i(1280, 720)
	return ""


func _buttons_failure() -> String:
	_bind(_message([{"type": "EndTurn"}, {"type": "BuildWatchfire", "corner": 2}, {"type": "BuildWall", "corner": 3}]))
	var buttons := _add(TideButtons.new()) as TideButtons
	buttons.bind(_player)
	var armed: Array[Script] = []
	buttons.arm_requested.connect(armed.append)
	await _frames()
	if not buttons.visible:
		return "the tide buttons are hidden in the mode"
	if not buttons.piece_button(SiActionBuildWatchfire).visible or not buttons.piece_button(SiActionBuildWall).visible:
		return "a legal piece action has no button"
	if buttons.piece_button(SiActionLightWatchfire).visible or buttons.piece_button(SiActionRaiseWatchfire).visible:
		return "a piece action that is not legal has a button"
	if buttons.cards_button().text != "Cards 2":
		return "the Cards button says '%s' with 2 cards held" % buttons.cards_button().text
	buttons.piece_button(SiActionBuildWall).pressed.emit()
	if armed != [SiActionBuildWall]:
		return "the wall button armed %s" % [armed]
	var opened: Array[bool] = []
	buttons.tracks_requested.connect(func() -> void: opened.append(true))
	buttons.tracks_button().pressed.emit()
	return "" if not opened.is_empty() else "the Tracks button opened nothing"


## With every piece action legal the column still ends inside the window, docked where the game docks it (the tray's front
## edge sits near x 1275 on a 1600 pixel wide canvas at four seats and further right at six).
func _buttons_fit_failure() -> String:
	_bind(_message([{"type": "EndTurn"}, {"type": "BuildWatchfire", "corner": 2}, {"type": "LightWatchfire", "corner": 4}, {"type": "RaiseWatchfire", "corner": 4}, {"type": "BuildWall", "corner": 3}]))
	var buttons := _add(TideButtons.new()) as TideButtons
	buttons.bind(_player)
	await _frames()
	var window := root.get_visible_rect()
	for tray in [Vector2(1275.0, 340.0), Vector2(1410.0, 790.0)]:
		buttons.dock(tray)
		await _frames()
		var turn_button := Rect2(tray + Vector2(-TableTurnButton.ROLL_SIZE.x / 2.0, TableTurnButton.GAP), TableTurnButton.ROLL_SIZE)
		for button in buttons.find_children("*", "Button", true, false):
			var rect := (button as Button).get_global_rect()
			if button.visible and not window.encloses(rect):
				return "docked at %s the %s button %s leaves the window %s" % [tray, (button as Button).text, rect, window]
			if button.visible and rect.intersects(turn_button):
				return "docked at %s the %s button %s covers the turn button %s" % [tray, (button as Button).text, rect, turn_button]
	return ""


## A panel standing over the column hides it; the arrival, trade and discard panels share one middle.
func _cover_failure() -> String:
	_bind(_message([{"type": "EndTurn"}, {"type": "BuildWatchfire", "corner": 2}]))
	var buttons := _add(TideButtons.new()) as TideButtons
	buttons.bind(_player)
	await _frames()
	buttons.dock(Vector2(640.0, 340.0))
	buttons.covered = true
	if buttons.visible:
		return "the tide buttons stay shown under a panel"
	buttons.covered = false
	if not buttons.visible or not buttons.column_rect().has_area():
		return "the tide buttons do not return when the panel closes"
	var holder := _add(Control.new()) as Control
	var over := UiFrame.new()
	holder.add_child(over)
	over.position = buttons.column_rect().position + Vector2(10.0, 10.0)
	over.size = Vector2(200.0, 120.0)
	var panels: Array[Control] = [holder]
	buttons.hide_under(panels)
	if buttons.visible:
		return "the tide buttons stay shown under an open panel's frame"
	over.position = buttons.column_rect().end + Vector2(40.0, 40.0)
	buttons.hide_under(panels)
	if not buttons.visible:
		return "the tide buttons stay hidden after the panel's frame moved away"
	var area := Rect2(Vector2(256.0, 80.0), Vector2(1344.0, 820.0))
	if not is_equal_approx(PanelDock.left(400.0, 1600.0, area), 600.0) or not is_equal_approx(PanelDock.left(1200.0, 1600.0, area), 256.0):
		return "the panel dock does not centre on the window and keep inside the table area"
	var panel := _add(TideArrivalPanel.new()) as TideArrivalPanel
	panel.bind(_player, _names())
	panel.dock(area)
	panel.size = Vector2(1600.0, 900.0)
	panel.show_arrival(_event({"type": "TideArrived", "strength": 8, "defence": [3, 2, 1, 0], "held": true}) as SiEventTideArrived)
	await _frames()
	var frame := panel.get_node("Frame") as Control
	if absf(frame.position.x + frame.size.x / 2.0 - 800.0) > 1.0:
		return "the arrival panel is centred on %s, not the window's middle" % (frame.position.x + frame.size.x / 2.0)
	return ""


func _text_failure() -> String:
	_bind(_message([]))
	var names := _names()
	var cases := {
		"EventDieRolled": [{"type": "EventDieRolled", "seat": 0, "face": "Lamplighters"}, "event die"],
		"TideRose": [{"type": "TideRose", "gauge": 5}, "rose to 5"],
		"TideArrived": [{"type": "TideArrived", "strength": 8, "defence": [3, 1, 0, 0], "held": true}, "held"],
		"KeepersMarkTaken": [{"type": "KeepersMarkTaken", "seat": 1}, "Keeper's mark"],
		"CityFlooded": [{"type": "CityFlooded", "seat": 1, "corner": 4, "removed": false}, "settlement again"],
		"WallBuilt": [{"type": "WallBuilt", "seat": 1, "corner": 4}, "wall"],
		"WatchfireBuilt": [{"type": "WatchfireBuilt", "seat": 1, "corner": 4}, "torch"],
		"WatchfireRaised": [{"type": "WatchfireRaised", "seat": 1, "corner": 4, "rank": 2}, "rank 2"],
		"WatchfireDisplaced": [{"type": "WatchfireDisplaced", "seat": 1, "from": 4}, "lost"],
		"TrackRaised": [{"type": "TrackRaised", "seat": 1, "track": "Foundry", "level": 3}, "Foundry to level 3"],
		"LandmarkChanged": [{"type": "LandmarkChanged", "track": "Harbour", "seat": 1}, "Tide Exchange"],
		"ProgressCardPlayed": [{"type": "ProgressCardPlayed", "seat": 1, "card": "MarketBell"}, "Market Bell"],
		"ProgressCardDrawn": [{"type": "ProgressCardDrawn", "seat": 1, "track": "Harbour"}, "Harbour progress card"],
		"PedlarMoved": [{"type": "PedlarMoved", "seat": 1, "tile": 3}, "Pedlar"],
		"CardsTaken": [{"type": "CardsTaken", "seat": 1, "resources": [2, 0, 0, 0, 0], "commodities": [0, 1, 0], "from": 0}, "2 Clay and 1 sailcloth"],
		"ResourcesProduced": [{"type": "ResourcesProduced", "seat": 1, "resources": [1, 0, 0, 0, 0], "commodities": [0, 0, 1]}, "1 ironware"],
	}
	for type: String in cases:
		var line := HudText.event_line(_event(cases[type][0]), names)
		if line == type or line.find(cases[type][1]) < 0 or line.find("Event die:") >= 0:
			return "the line of %s reads '%s', expected a sentence with '%s'" % [type, line, cases[type][1]]
	# The phases of the mode have their own words and the waiting seats.
	var flooding := SiPhaseFlooding.from_dict({"owed": [2], "total": 6})
	if HudText.phase_name(flooding) != "Flooding" or HudText.pending_seats(_player.shown_view).is_empty():
		return "the flooding phase has no name"
	return ""
