class_name TableBank
extends Node3D
## The bank and trade fixtures of the 3D table: the bank rack with its piles and the development deck, the
## handle on the trade panel and the cancel button of a pile pick (monopoly, year of plenty). It follows the
## `EventPlayer` and acts through it; legal
## actions decide what can be clicked, as in `Hud`.

const CANCEL_SCALE := 0.8

var rack: BankRack
## What is in the air: the heaps show the bank counts after the flights that change them.
var holds := CountHolds.new()
var panel: TradePanel
## The token on the own hand tray that opens the trade panel; this class enables it.
var token: TableControl

var _controls: TableControls
var _player: EventPlayer = null
var _legal: HudLegal = null
var _names := SeatNames.new()
var _cancel := TableButton.new(BankArt.ButtonKind.WOOD, CANCEL_SCALE)
## The play action whose resources the piles pick (monopoly, year of plenty), null when none.
var _pick: Script = null
var _picks: Array[String] = []
var _anchors: BankAnchors = null


func _init(controls: TableControls, trade_token: TableControl, trade_panel: TradePanel, card_life := CardLife.new()) -> void:
	_controls = controls
	token = trade_token
	name = "TableBank"
	rack = BankRack.new(controls, card_life)
	rack.scale = Vector3.ONE * BankAnchors.BANK_SCALE
	panel = trade_panel
	add_child(rack)
	panel.state_changed.connect(refresh)
	token.activated.connect(_toggle_panel)
	_build_cancel()
	for pile in rack.piles:
		pile.activated.connect(_pile_clicked.bind(pile))


func place(anchors: BankAnchors, _seat_anchors: SeatAnchors, _board_bounds: Rect2) -> void:
	_anchors = anchors
	rack.position = anchors.bank_origin()
	_cancel.position = anchors.cancel_point()


func bind(event_player: EventPlayer, seat_names: SeatNames) -> void:
	_player = event_player
	_names = seat_names
	_legal = HudLegal.new(event_player)
	panel.bind(event_player, seat_names)
	_player.committed.connect(refresh)
	refresh()


func show_names(seat_names: SeatNames) -> void:
	_names = seat_names
	panel.show_names(seat_names)
	refresh()


## The play buttons for monopoly and year of plenty ask for a pick on the piles.
func begin_pick(script: Script) -> void:
	if _legal == null or not _legal.has(script):
		return
	_pick = script
	_picks = []
	refresh()


func refresh() -> void:
	if _player == null or _player.shown_view == null:
		return
	var view := _player.shown_view
	var bank: Array[int] = []
	for index in view.bank.size():
		bank.append(holds.shown(CountHolds.bank_key(SiResource.VALUES[index]), view.bank[index], view))
	# The mode has no development cards: its decks are the progress decks behind the rack.
	var deck := 0 if view.tide != null else holds.shown(CountHolds.DECK_KEY, view.development_cards_left, view)
	rack.show_counts(bank, deck)
	rack.show_tide(view.tide)
	if _pick != null and not _legal.has(_pick):
		_pick = null
	var offered := view.phase is SiPhaseTradeOffered
	var can_trade := _legal.has(SiActionBankTrade) or _legal.can_offer_trade()
	if not can_trade and not offered:
		panel.set_opened(false)
	token.enabled = _pick == null and not offered and (can_trade or panel.opened)
	_cancel.enabled = _pick != null
	panel.refresh()
	_refresh_piles(offered)


func _refresh_piles(offered: bool) -> void:
	for pile in rack.piles:
		pile.sends_action = false
		if pile.resource.is_empty():
			pile.sends_action = true
			pile.enabled = _pick == null and _legal.has(SiActionBuyDevelopmentCard)
			continue
		pile.enabled = _pile_pickable(pile.resource, offered)
		pile.sends_action = _picks_last()


func _pile_pickable(resource: String, offered: bool) -> bool:
	if _pick != null:
		return resource in _pick_options()
	var index := SiResource.VALUES.find(resource)
	return panel.interactive() and not offered and panel.receive_room(index)


## The resources the next pick may take among the legal plays.
func _pick_options() -> Array[String]:
	var properties := _pick_properties()
	var filter := {}
	for earlier in _picks.size():
		filter[properties[earlier]] = _picks[earlier]
	return _legal.distinct(_pick, properties[_picks.size()], filter)


func _pick_properties() -> Array[String]:
	if _pick == SiActionPlayMonopoly:
		return ["resource"]
	return ["first", "second"]


## Whether the next pile click completes a pick and sends the action.
func _picks_last() -> bool:
	return _pick != null and _picks.size() + 1 == _pick_properties().size()


func _pile_clicked(pile: BankRack.Pile) -> void:
	if pile.resource.is_empty():
		_act_first(SiActionBuyDevelopmentCard)
	elif _pick != null:
		_pick_resource(pile.resource)
	else:
		panel.add_receive(SiResource.VALUES.find(pile.resource))


func _pick_resource(resource: String) -> void:
	_picks.append(resource)
	var properties := _pick_properties()
	if _picks.size() < properties.size():
		refresh()
		return
	var filter := {}
	for index in properties.size():
		filter[properties[index]] = _picks[index]
	var action := _legal.find(_pick, filter)
	_pick = null
	_picks = []
	if action != null:
		_player.act(action)


func _act_first(script: Script) -> void:
	var matching := _player.legal_of(script)
	if not matching.is_empty():
		_player.act(matching[0])


func _build_cancel() -> void:
	_cancel.set_caption("Cancel")
	_cancel.sends_action = false
	_cancel.activated.connect(cancel_pick)
	_controls.add(_cancel)
	add_child(_cancel)


func _toggle_panel() -> void:
	if panel.opened and panel.minimised:
		panel.minimised = false
	else:
		panel.set_opened(not panel.opened)
	refresh()


## Drops a monopoly or year of plenty pick in progress.
func cancel_pick() -> void:
	_pick = null
	_picks = []
	refresh()
