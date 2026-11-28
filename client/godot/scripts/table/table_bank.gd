class_name TableBank
extends Node3D
## The bank and trade fixtures of the 3D table: the bank rack with its piles and the development deck, the trade
## token that opens the mat, the trade mat itself, the "Rob" buttons on the seats the thief may steal from and the
## cancel button of a pile pick (monopoly, year of plenty). It follows the `EventPlayer` and acts through it; legal
## actions decide what can be clicked, as in the 2D HUD.

const STEAL_SCALE := 2.2
const STEAL_GAP := 1.3
const STEAL_HEIGHT := 0.012
const TOKEN_SCALE := 3.0
const TOKEN_PICK_RADIUS := 0.18
const CANCEL_SCALE := 0.8

var rack: BankRack
## What is in the air: the heaps show the bank counts after the flights that change them.
var holds := CountHolds.new()
var mat: TradeMat
var token := TableControl.new()

var _controls: TableControls
var _player: EventPlayer = null
var _legal: HudLegal = null
var _names := SeatNames.new()
var _cancel := TableButton.new(BankArt.ButtonKind.WOOD, CANCEL_SCALE)
var _steal_buttons: Array[TableButton] = []
var _steal_victims: Array[int] = []
## The play action whose resources the piles pick (monopoly, year of plenty), null when none.
var _pick: Script = null
var _picks: Array[String] = []
var _bounds := Rect2()
var _anchors: BankAnchors = null
var _seat_anchors: SeatAnchors = null


func _init(controls: TableControls) -> void:
	_controls = controls
	name = "TableBank"
	rack = BankRack.new(controls)
	rack.scale = Vector3.ONE * BankAnchors.BANK_SCALE
	mat = TradeMat.new(controls)
	add_child(rack)
	add_child(mat)
	_build_token()
	_build_cancel()
	for index in SiLimits.MAX_SEATS:
		var button := TableButton.new(BankArt.ButtonKind.EMBER, STEAL_SCALE)
		button.activated.connect(_steal.bind(index))
		_steal_buttons.append(button)
		_steal_victims.append(-1)
		controls.add(button)
		add_child(button)
	for pile in rack.piles:
		pile.activated.connect(_pile_clicked.bind(pile))


func place(anchors: BankAnchors, seat_anchors: SeatAnchors, board_bounds: Rect2) -> void:
	_anchors = anchors
	_seat_anchors = seat_anchors
	_bounds = board_bounds
	rack.position = anchors.bank_origin()
	mat.position = anchors.mat_origin()
	token.position = anchors.trade_token_point()
	_cancel.position = anchors.trade_token_point()
	_place_steal_buttons()


func bind(event_player: EventPlayer, seat_names: SeatNames) -> void:
	_player = event_player
	_names = seat_names
	_legal = HudLegal.new(event_player)
	mat.bind(event_player, seat_names)
	_player.committed.connect(refresh)
	refresh()


func show_names(seat_names: SeatNames) -> void:
	_names = seat_names
	mat.show_names(seat_names)
	refresh()


## The 2D HUD's play buttons for monopoly and year of plenty ask for a pick on the piles.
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
	rack.show_counts(bank, holds.shown(CountHolds.DECK_KEY, view.development_cards_left, view))
	if _pick != null and not _legal.has(_pick):
		_pick = null
	var offered := view.phase is SiPhaseTradeOffered
	var can_trade := _legal.has(SiActionBankTrade) or _legal.can_offer_trade()
	if not can_trade and not offered:
		mat.set_opened(false)
	token.enabled = _pick == null and not offered and (can_trade or mat.opened)
	_cancel.enabled = _pick != null
	mat.refresh()
	_refresh_piles(offered)
	_refresh_steals()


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
	return mat.opened and not offered and mat.receive_room(index)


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
		mat.add_receive(SiResource.VALUES.find(pile.resource))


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


func _refresh_steals() -> void:
	var steals := _player.legal_of(SiActionSteal)
	for index in _steal_buttons.size():
		var enabled := index < steals.size()
		_steal_buttons[index].enabled = enabled
		_steal_victims[index] = (steals[index] as SiActionSteal).victim if enabled else -1
	_place_steal_buttons()
	for index in steals.size():
		var victim := _steal_victims[index]
		var cards := _player.shown_view.players[victim].resource_count
		# The name stands on the plate beside the button; a short caption keeps its letters readable.
		_steal_buttons[index].set_caption("Rob (%d)" % cards, "Rob %s" % _names.name_of(victim))


## A "Rob" button stands beside the victim's name plate, towards the island.
func _place_steal_buttons() -> void:
	for index in _steal_buttons.size():
		if _steal_victims[index] < 0:
			continue
		var stand: Vector3 = _seat_anchors.plate_origin(_steal_victims[index])
		var centre := Vector3(_bounds.get_center().x, 0.0, _bounds.get_center().y)
		var point := stand + (centre - stand).normalized() * STEAL_GAP
		_steal_buttons[index].position = Vector3(point.x, WaterArt.HEIGHT + STEAL_HEIGHT, point.z)


func _steal(index: int) -> void:
	var steals := _player.legal_of(SiActionSteal)
	for action in steals:
		if (action as SiActionSteal).victim == _steal_victims[index]:
			_player.act(action)
			return


func _build_token() -> void:
	token.name = "TradeToken"
	token.label = "Trade"
	token.sends_action = false
	token.scale = Vector3.ONE * TOKEN_SCALE
	token.pick_radius = TOKEN_PICK_RADIUS * TOKEN_SCALE
	token.pick_offset = Vector3(0.0, BankArt.TOKEN_HEIGHT, 0.0)
	var body := MeshInstance3D.new()
	body.mesh = BankArt.trade_token()
	body.material_override = ClayMaterials.terrain()
	token.visual.add_child(body)
	token.set_rim_radius(BankArt.TOKEN_RADIUS + 0.03)
	var shadow := BlobShadow.create(1.0, 0.4)
	shadow.scale = Vector3(0.4, 1.0, 0.4)
	token.add_child(shadow)
	token.add_child(TableText.label("Trade", 0.09, Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0.0, 0.002, 0.16))))
	token.activated.connect(_toggle_mat)
	_controls.add(token)
	add_child(token)


func _build_cancel() -> void:
	_cancel.set_caption("Cancel")
	_cancel.sends_action = false
	_cancel.activated.connect(_cancel_pick)
	_controls.add(_cancel)
	add_child(_cancel)


func _toggle_mat() -> void:
	mat.set_opened(not mat.opened)
	refresh()


func _cancel_pick() -> void:
	_pick = null
	_picks = []
	refresh()
