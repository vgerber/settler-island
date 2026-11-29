class_name TradeMat
extends Node3D
## The trade mat, floating in the middle of the table area over the board and facing the camera: felt with a half for what the own seat gets (left) and a half for what it
## gives (right), one card stack per resource in each. Building an offer is clicking the hand tray stacks (what to give), the
## bank piles (what to get) and the minus tokens that take one back; the wood buttons send the offer, trade with the bank
## at the rate printed over each give stack, answer an open offer and withdraw it. An open offer shows its real cards.
## "Push down" slides it to a small tab at the bottom edge so the map shows again, the tab brings it back and "Close"
## ends the trade and drops the offer. An incoming offer brings it up again. It reads the player and acts through it;
## `TableBank` opens and closes it.

## The give stacks changed; the hand tray reads from `giving_rooms` which of its stacks may give.
signal refreshed
## The mat was closed, pushed down or brought back; the bank refreshes what depends on it.
signal state_changed

const MAX_ASKED := 9
const MAX_SHOWN_CARDS := 6
const COUNT_Z := 0.06
const HELD_Z := 0.19
const MINUS_Z := 0.34
const RATE_Z := -0.47
const ANSWER_Z := 0.36
const ANSWER_WIDTH := 2.2
const BUTTON_Z := 0.78
const CHIP_Z := 0.52
const MAX_CHIPS := 5
## Width of the chip row in mat units; chips shrink to fit it.
const CHIP_ROW_WIDTH := 2.3
const CHIP_GAP := 0.06
const CORNER_Z := -0.69
const CORNER_X := 1.08
const CORNER_SCALE := 0.5
## Seconds the mat takes between its tab and the middle at animation speed 1.
const SLIDE_SECONDS := 0.45
const SLOT_PICK_RADIUS := 0.14
const MINUS_RADIUS := 0.08
## Cards of a stack lie this far apart (in card units), clearly more than a card's printed top: the stack is seen
## from far away and equal depths z-fight.
const CARD_STEP := CardArt.STACK_STEP * 1.5
## The stack stands this high above the felt, clear of the frame lines and the pad under it.
const STACK_LIFT := 0.006
## Text lies this high above the felt, clear of the frame lines (which end 0.003 above it).
const TEXT_LIFT := 0.008
const BUTTON_SCALES: Array[float] = [1.0, 1.0, 1.0, 0.95, 0.7]
const BUTTON_GAP := 0.04
const TEXT_HEIGHT := 0.095
const COUNT_TEXT_HEIGHT := 0.16
const HELD_TEXT_HEIGHT := 0.09
const SMALL_TEXT_HEIGHT := 0.12
## "4:1" at this height (13 px at 1280x720) is just narrower than a slot pitch, so neighbours do not touch.
const RATE_TEXT_HEIGHT := 0.11
const SIDES: Array[int] = [-1, 1]
const EVERYONE := -1
## Idle sway of the mat cards in radians.
const MAT_SWAY := 0.025

## One resource card stack of a mat half; clicking a get stack adds a card, the give cards come from the hand tray.
class Slot:
	extends TableControl

	var side := 0
	var index := 0
	var cards := Node3D.new()
	var chip := Node3D.new()
	var count_label: Label3D = null
	var held_label: Label3D = null
	var rate_label: Label3D = null
	var minus := TableControl.new()
	var shown := -1

## What the own seat gives and gets in the offer being built, per resource.
var give: Array[int] = [0, 0, 0, 0, 0]
var receive: Array[int] = [0, 0, 0, 0, 0]
## The seat the offer goes to, or `EVERYONE`.
var recipient := EVERYONE
var opened := false
## Pushed down to the tab: the trade stays open but the map shows.
var minimised := false
## The bottom-edge tab that brings the mat back; `TableBank` puts it in the scene.
var tab := TableButton.new(BankArt.ButtonKind.WOOD, 1.0)

var _player: EventPlayer = null
var _names := SeatNames.new()
var _legal: HudLegal = null
var _slots: Array[Slot] = []
var _buttons: Array[TableButton] = []
var _chips: Array[TradeChip] = []
var _chip_actions: Array[Callable] = []
var _button_actions: Array[Callable] = []
var _titles: Dictionary[int, Label3D] = {}
var _answers: Label3D = null
var _ghost := StandardMaterial3D.new()
var _life: CardLife
var _anchors: BankAnchors = null
var _close := TableButton.new(BankArt.ButtonKind.EMBER, CORNER_SCALE)
var _push_down := TableButton.new(BankArt.ButtonKind.WOOD, CORNER_SCALE)
var _auto_decline := TableButton.new(BankArt.ButtonKind.WOOD, CORNER_SCALE)
## 1 with the mat at the middle, 0 at its tab.
var _slide := 1.0
var _wanted := false
var _was_wanted := false
var _was_offered := false
var _synced_scale := 0.0


func _init(controls: TableControls, card_life := CardLife.new()) -> void:
	_life = card_life
	name = "TradeMat"
	_ghost.vertex_color_use_as_albedo = true
	_ghost.albedo_color = Color(1.0, 1.0, 1.0, 0.45)
	_ghost.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_build_mat()
	for side in SIDES:
		_titles[side] = _add_label("", Vector3(side * BankArt.MAT_HALF_X, BankArt.MAT_FELT + TEXT_LIFT, BankArt.MAT_LABEL_Z), TEXT_HEIGHT)
		for index in SiResource.VALUES.size():
			_build_slot(controls, side, index)
	_answers = _add_label("", Vector3(0.0, BankArt.MAT_FELT + TEXT_LIFT, ANSWER_Z), SMALL_TEXT_HEIGHT)
	for index in MAX_CHIPS:
		var chip := TradeChip.new()
		chip.position = Vector3(0.0, BankArt.MAT_FELT, CHIP_Z)
		chip.activated.connect(_press_chip.bind(index))
		_chips.append(chip)
		_chip_actions.append(Callable())
		controls.add(chip)
		add_child(chip)
	for index in 4:
		var button := TableButton.new(BankArt.ButtonKind.WOOD, 1.0)
		button.position = Vector3(0.0, BankArt.MAT_BORDER, BUTTON_Z)
		button.activated.connect(_press.bind(index))
		_buttons.append(button)
		_button_actions.append(Callable())
		controls.add(button)
		add_child(button)
	_build_corner_button(controls, _push_down, -1, "Push down", _set_minimised.bind(true))
	_build_corner_button(controls, _close, 1, "Close", close)
	_build_corner_button(controls, _auto_decline, 0, "Auto", _toggle_auto_decline)
	tab.set_caption("Trade", "Show trade")
	tab.sends_action = false
	tab.activated.connect(_set_minimised.bind(false))
	tab.visible = false
	controls.add(tab)
	visible = false


func _build_corner_button(controls: TableControls, button: TableButton, side: int, caption: String, run: Callable) -> void:
	button.position = Vector3(side * CORNER_X, BankArt.MAT_BORDER, CORNER_Z)
	button.set_caption(caption, "Close trade" if caption == "Close" else caption)
	button.sends_action = false
	button.activated.connect(run)
	controls.add(button)
	add_child(button)


## Stands the mat where `anchors` say, at its middle pose.
func dock(table_anchors: BankAnchors) -> void:
	_anchors = table_anchors
	_slide = 1.0
	_apply_pose()


func _process(delta: float) -> void:
	if _anchors == null:
		return
	var target := 0.0 if minimised else 1.0
	_slide = target if _life.rate <= 0.0 else move_toward(_slide, target, delta * _life.rate / SLIDE_SECONDS)
	_apply_pose()
	_apply_visibility()


func _apply_pose() -> void:
	transform = _anchors.mat_pose(_slide)
	tab.transform = _anchors.tab_pose()
	if not is_equal_approx(scale.x, _synced_scale):
		_sync_pick_radii()


## Pick radii are world units, so they follow the mat's size.
func _sync_pick_radii() -> void:
	_synced_scale = scale.x
	for slot in _slots:
			slot.minus.pick_radius = MINUS_RADIUS * scale.x
	for button in _buttons:
		button.pick_radius = BankArt.BUTTON_HALF_WIDTH * button.scale.x * scale.x
	for chip in _chips:
		chip.pick_radius = TradeChip.HALF.z * 2.0 * chip.scale.x * scale.x
	for button in [_close, _push_down, _auto_decline]:
		button.pick_radius = BankArt.BUTTON_HALF_WIDTH * button.scale.x * scale.x
	tab.pick_radius = BankArt.BUTTON_HALF_WIDTH * tab.transform.basis.get_scale().x


func _apply_visibility() -> void:
	visible = _wanted and _slide > 0.0
	tab.visible = _wanted and minimised and _slide <= 0.0
	_close.enabled = opened and not _offered()
	_push_down.enabled = _wanted
	_auto_decline.enabled = opened and not _offered()


func _offered() -> bool:
	return _player != null and _player.shown_view != null and _player.shown_view.phase is SiPhaseTradeOffered


## Ends the trade and drops the offer being built.
func close() -> void:
	minimised = false
	_slide = 1.0
	set_opened(false)
	reset_offer()
	refresh()
	state_changed.emit()


func _toggle_auto_decline() -> void:
	_player.auto_decline = not _player.auto_decline


## The toggle reads armed (teal) while offers are refused automatically.
func _show_auto_decline() -> void:
	var on := _player.auto_decline
	_auto_decline.set_kind(BankArt.ButtonKind.TEAL if on else BankArt.ButtonKind.WOOD)
	_auto_decline.set_caption("Auto", "Auto-decline: %s" % ("on" if on else "off"))


func _set_minimised(value: bool) -> void:
	minimised = value
	state_changed.emit()


func bind(event_player: EventPlayer, seat_names: SeatNames) -> void:
	_player = event_player
	_names = seat_names
	_legal = HudLegal.new(event_player)
	event_player.auto_decline_changed.connect(func(_value: bool) -> void: refresh())
	refresh()


func show_names(seat_names: SeatNames) -> void:
	_names = seat_names
	refresh()


## Opens or closes the building of an offer; an open offer shows regardless.
func set_opened(value: bool) -> void:
	if value and not opened:
		reset_offer()
		minimised = false
	opened = value
	refresh()


func reset_offer() -> void:
	give = [0, 0, 0, 0, 0]
	receive = [0, 0, 0, 0, 0]
	recipient = EVERYONE


## Adds one card to what the own seat gets; the bank's piles call this.
func add_receive(index: int) -> void:
	if receive_room(index):
		receive[index] += 1
		refresh()


func receive_room(index: int) -> bool:
	return give[index] == 0 and receive[index] < MAX_ASKED


func give_room(index: int) -> bool:
	var hand := _hand()
	return receive[index] == 0 and give[index] < hand[index]


## Which hand stacks may give a card now: only while the mat is open and building an offer.
func giving_rooms() -> Array[bool]:
	var rooms: Array[bool] = []
	var building := interactive() and not _player.shown_view.phase is SiPhaseTradeOffered
	for index in SiResource.VALUES.size():
		rooms.append(building and give_room(index))
	return rooms


## Whether the offer can be built by clicks now: open and not pushed down.
func interactive() -> bool:
	return opened and not minimised


func slot_at(side: int, index: int) -> Slot:
	return _slots[(0 if side < 0 else 1) * SiResource.VALUES.size() + index]


func refresh() -> void:
	if _player == null or _player.shown_view == null:
		return
	_show_auto_decline()
	var phase := _player.shown_view.phase
	_wanted = (phase is SiPhaseTradeOffered and not _player.declines_automatically()) or opened
	var shown_offer := phase is SiPhaseTradeOffered and not _player.declines_automatically()
	if shown_offer and not _was_offered:
		minimised = false
	_was_offered = shown_offer
	if _wanted and not _was_wanted:
		_slide = 0.0
	_was_wanted = _wanted
	if _anchors != null:
		_slide = 0.0 if minimised else 1.0 if _life.rate <= 0.0 else _slide
		_apply_pose()
		_apply_visibility()
	if shown_offer:
		_show_offer((phase as SiPhaseTradeOffered).offer)
	elif opened:
		_show_build()
	refreshed.emit()


func _show_build() -> void:
	_keep_offer_valid()
	_titles[-1].text = "You get"
	_titles[1].text = "You give"
	_answers.text = ""
	var rates := _player.shown_view.own.bank_rates
	for slot in _slots:
		var counts := receive if slot.side < 0 else give
		_show_stack(slot, counts[slot.index], -1 if slot.side < 0 else _hand()[slot.index])
		slot.sends_action = false
		slot.enabled = slot.side < 0 and receive_room(slot.index)
		slot.minus.enabled = counts[slot.index] > 0
		slot.rate_label.text = "%d:1" % rates[slot.index] if slot.side > 0 else ""
	_show_chips(_build_chips())
	_show_buttons(_build_buttons())


## Cards left the hand or the hand shrank: the offer never gives more than the hand holds.
func _keep_offer_valid() -> void:
	var hand := _hand()
	for index in SiResource.VALUES.size():
		give[index] = mini(give[index], hand[index])
		if give[index] > 0:
			receive[index] = 0


func _show_offer(offer: SiTradeOffer) -> void:
	var own_seat := _names.own_seat
	var mine := offer.offerer == own_seat
	var addressed := offer.addressed == null or int(offer.addressed) == own_seat
	var offerer := _names.name_of(offer.offerer)
	var left: Array[int] = offer.receive if mine else offer.give
	var right: Array[int] = offer.give if mine else offer.receive
	_titles[-1].text = "You get" if mine or addressed else "%s gives" % offerer
	_titles[1].text = "You give" if mine or addressed else "%s wants" % offerer
	var gives := mine or addressed
	var hand := _hand()
	for slot in _slots:
		var held := hand[slot.index] if gives and slot.side > 0 else -1
		_show_stack(slot, (left if slot.side < 0 else right)[slot.index], held)
		slot.enabled = false
		slot.minus.enabled = false
		slot.rate_label.text = ""
	_answers.text = _offerer_hint(offer) if mine else ""
	var fitted := minf(SMALL_TEXT_HEIGHT, ANSWER_WIDTH / (maxf(_answers.text.length(), 1.0) * TableText.GLYPH_WIDTH))
	_answers.pixel_size = fitted / TableText.FONT_SIZE
	_show_chips(_offer_chips(offer, mine))
	_show_buttons(_offer_buttons(mine))


## The offerer sees the answers on the table; the mat says what is left to do.
func _offerer_hint(offer: SiTradeOffer) -> String:
	var accepted := offer.answers.any(func(answer: Array) -> bool: return bool(answer[1]))
	return "Choose who to trade with" if accepted else "Waiting for answers"


## The buttons while building: the bank trade the stacks make, who the offer goes to, and the offer.
func _build_buttons() -> Array[Dictionary]:
	var specs: Array[Dictionary] = []
	var bank := _bank_trade()
	if bank != null:
		specs.append({"caption": "Bank", "name": "Bank trade", "kind": BankArt.ButtonKind.TEAL, "run": _act_and_reset.bind(bank), "local": false})
	var target := "Everyone" if recipient == EVERYONE else _names.name_of(recipient)
	specs.append({"caption": target, "name": "To %s" % target, "kind": BankArt.ButtonKind.WOOD, "run": _cycle_recipient, "local": true})
	if HudText.total(give) > 0 and HudText.total(receive) > 0 and _legal.can_offer_trade():
		specs.append({"caption": "Offer", "name": "Offer", "kind": BankArt.ButtonKind.EMBER, "run": _send_offer, "local": false})
	return specs


## The answers, the withdrawal and the confirmations the own seat may send to the open offer.
func _offer_buttons(mine: bool) -> Array[Dictionary]:
	var specs: Array[Dictionary] = []
	for kind: Array in [["Accept", SiActionAcceptTrade, BankArt.ButtonKind.TEAL], ["Decline", SiActionRejectTrade, BankArt.ButtonKind.EMBER]]:
		var action := _first(kind[1])
		if action != null:
			specs.append({"caption": kind[0], "name": kind[0], "kind": kind[2], "run": _player.act.bind(action), "local": false})
	var withdraw := _first(SiActionCancelTrade)
	if withdraw != null:
		specs.append({"caption": "Withdraw", "name": "Withdraw", "kind": BankArt.ButtonKind.WOOD, "run": _player.act.bind(withdraw), "local": false})
	return specs


## One chip per other player while building: who the offer goes to, picked by a click.
func _build_chips() -> Array[Dictionary]:
	var specs: Array[Dictionary] = []
	for seat in _player.shown_view.players.size():
		if seat == _names.own_seat:
			continue
		var chosen := recipient == EVERYONE or recipient == seat
		var picked := EVERYONE if recipient == seat else seat
		specs.append({"seat": seat, "token": SeatStationArt.OFFERING if chosen else "", "dim": not chosen, "name": "Send to %s" % _names.name_of(seat), "run": _set_recipient.bind(picked), "local": true})
	return specs


## One chip per other player with the answer to the open offer; an accepter of the own offer is the confirm control.
func _offer_chips(offer: SiTradeOffer, mine: bool) -> Array[Dictionary]:
	var specs: Array[Dictionary] = []
	for seat in _player.shown_view.players.size():
		if seat == _names.own_seat or seat == offer.offerer:
			continue
		var spec := {"seat": seat, "token": "", "dim": true, "name": _names.name_of(seat), "run": Callable(), "local": false}
		specs.append(spec)
		if offer.addressed != null and int(offer.addressed) != seat:
			continue
		var accepted: Variant = _answer_of(offer, seat)
		spec["token"] = SeatStationArt.WAITING if accepted == null else SeatStationArt.ACCEPTED if accepted else SeatStationArt.DECLINED
		spec["dim"] = accepted == false
		var confirm := _confirm_of(seat) if mine and accepted == true else null
		if confirm != null:
			spec["name"] = "Trade with %s" % _names.name_of(seat)
			spec["run"] = _player.act.bind(confirm)
	return specs


## Whether `seat` accepted (true) or declined (false) the offer, null while it has not answered.
func _answer_of(offer: SiTradeOffer, seat: int) -> Variant:
	for answer: Array in offer.answers:
		if int(answer[0]) == seat:
			return bool(answer[1])
	return null


func _confirm_of(seat: int) -> SiAction:
	for action in _player.legal_of(SiActionConfirmTrade):
		if (action as SiActionConfirmTrade).with == seat:
			return action
	return null


func _show_chips(specs: Array[Dictionary]) -> void:
	var size_scale := minf(1.0, (CHIP_ROW_WIDTH + CHIP_GAP) / (maxi(specs.size(), 1) * (TradeChip.HALF.x * 2.0 + CHIP_GAP)))
	var spacing := (TradeChip.HALF.x * 2.0) * size_scale + CHIP_GAP
	for index in _chips.size():
		var chip := _chips[index]
		chip.visible = index < specs.size()
		chip.enabled = false
		_chip_actions[index] = Callable()
		if index >= specs.size():
			continue
		var spec := specs[index]
		chip.scale = Vector3.ONE * size_scale
		chip.pick_radius = TradeChip.HALF.z * 2.0 * size_scale * scale.x
		chip.position.x = (index - (specs.size() - 1) * 0.5) * spacing
		chip.show_player(spec["seat"], _names.name_of(spec["seat"]), spec["token"], spec["dim"])
		chip.label = spec["name"]
		chip.sends_action = not spec["local"]
		_chip_actions[index] = spec["run"]
		chip.enabled = spec["run"].is_valid()


func _press_chip(index: int) -> void:
	var run := _chip_actions[index]
	if run.is_valid():
		run.call()


func _set_recipient(seat: int) -> void:
	recipient = seat
	refresh()


func _show_buttons(specs: Array[Dictionary]) -> void:
	var size_scale := BUTTON_SCALES[mini(specs.size(), BUTTON_SCALES.size() - 1)]
	var spacing := BankArt.BUTTON_HALF_WIDTH * 2.0 * size_scale + BUTTON_GAP
	for index in _buttons.size():
		var button := _buttons[index]
		button.enabled = index < specs.size()
		if index >= specs.size():
			_button_actions[index] = Callable()
			continue
		var spec := specs[index]
		button.resize(size_scale, scale.x)
		button.position.x = (index - (specs.size() - 1) * 0.5) * spacing
		button.set_kind(spec["kind"])
		if spec.has("seat"):
			button.set_seat(spec["seat"])
		button.set_caption(spec["caption"], spec["name"])
		button.sends_action = not spec["local"]
		_button_actions[index] = spec["run"]


## The legal bank trade the stacks describe: one resource given at its rate, one resource got.
func _bank_trade() -> SiAction:
	var given := _only_resource(give)
	var got := _only_resource(receive)
	if given < 0 or got < 0 or receive[got] != 1:
		return null
	if give[given] != _player.shown_view.own.bank_rates[given]:
		return null
	return _legal.find(SiActionBankTrade, {"give": SiResource.VALUES[given], "receive": SiResource.VALUES[got]})


## The index of the only resource with a count, or -1 when there are none or several.
func _only_resource(counts: Array[int]) -> int:
	var found := -1
	for index in counts.size():
		if counts[index] == 0:
			continue
		if found >= 0:
			return -1
		found = index
	return found


func _press(index: int) -> void:
	var run := _button_actions[index]
	if run.is_valid():
		run.call()


func _act_and_reset(action: SiAction) -> void:
	_player.act(action)
	reset_offer()
	refresh()


func _send_offer() -> void:
	var action := SiActionOfferTrade.new()
	action.give = give.duplicate()
	action.receive = receive.duplicate()
	action.to = null if recipient == EVERYONE else recipient
	reset_offer()
	_player.offer_trade(action)
	refresh()


func _cycle_recipient() -> void:
	var seats: Array[int] = [EVERYONE]
	for seat in _player.shown_view.players.size():
		if seat != _names.own_seat:
			seats.append(seat)
	recipient = seats[(seats.find(recipient) + 1) % seats.size()]
	refresh()


func _first(script: Script) -> SiAction:
	var matching := _player.legal_of(script)
	return null if matching.is_empty() else matching[0]


func _hand() -> Array[int]:
	var own := _player.shown_view.own
	return [0, 0, 0, 0, 0] if own == null else own.hand


func _change(slot: Slot, delta: int) -> void:
	var counts := receive if slot.side < 0 else give
	if delta > 0 and not receive_room(slot.index):
		return
	counts[slot.index] = maxi(counts[slot.index] + delta, 0)
	refresh()


## Adds one card to what the own seat gives; the hand tray's stacks call this.
func add_give(index: int) -> void:
	if give_room(index):
		give[index] += 1
		refresh()


func _build_mat() -> void:
	var body := MeshInstance3D.new()
	body.mesh = BankArt.trade_mat()
	body.material_override = ClayMaterials.terrain()
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(body)


func _add_label(text: String, point: Vector3, height: float) -> Label3D:
	var flat := Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), point)
	var result := TableText.label(text, height, flat)
	add_child(result)
	return result


func _build_slot(controls: TableControls, side: int, index: int) -> void:
	var slot := Slot.new()
	slot.side = side
	slot.index = index
	slot.name = "Slot%d_%d" % [side, index]
	var resource: String = SiResource.VALUES[index]
	slot.label = ("get %s" if side < 0 else "give %s") % resource
	slot.position = BankAnchors.mat_slot_local(side, index)
	slot.pick_radius = SLOT_PICK_RADIUS * scale.x
	slot.pick_offset = Vector3(0.0, 0.03, 0.0)
	slot.cards.scale = Vector3.ONE * BankAnchors.SLOT_SCALE
	slot.cards.position.y = STACK_LIFT
	slot.visual.add_child(slot.cards)
	# The stack stays on the mat when it cannot be clicked.
	slot.set_lid(Node3D.new())
	var count_point := Vector3(0.0, TEXT_LIFT, COUNT_Z - BankArt.MAT_CARD_Z)
	slot.count_label = TableText.label("", COUNT_TEXT_HEIGHT, Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), count_point))
	slot.chip.name = "Chip"
	slot.add_child(slot.chip)
	slot.chip.add_child(slot.count_label)
	var held_point := Vector3(0.0, TEXT_LIFT, HELD_Z - BankArt.MAT_CARD_Z)
	slot.held_label = TableText.label("", HELD_TEXT_HEIGHT, Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), held_point))
	slot.chip.add_child(slot.held_label)
	_life.watch(slot.cards, MAT_SWAY, slot)
	_life.watch_chip(slot.chip)
	var rate_point := Vector3(0.0, TEXT_LIFT, RATE_Z - BankArt.MAT_CARD_Z)
	slot.rate_label = TableText.label("", RATE_TEXT_HEIGHT, Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), rate_point))
	slot.add_child(slot.rate_label)
	_build_minus(controls, slot)
	slot.activated.connect(_change.bind(slot, 1))
	slot.minus.activated.connect(_change.bind(slot, -1))
	_slots.append(slot)
	controls.add(slot)
	add_child(slot)


func _build_minus(controls: TableControls, slot: Slot) -> void:
	var minus := slot.minus
	minus.label = "less %s" % slot.label
	minus.sends_action = false
	minus.position = Vector3(0.0, 0.0, MINUS_Z - BankArt.MAT_CARD_Z)
	minus.pick_offset = Vector3(0.0, 0.04, 0.0)
	minus.set_rim_radius(MINUS_RADIUS)
	var body := MeshInstance3D.new()
	body.mesh = BankArt.minus_token()
	body.material_override = ClayMaterials.terrain()
	minus.visual.add_child(body)
	controls.add(minus)
	slot.add_child(minus)


## Shows `count` cards of the slot's resource, or a faint single card for none. `held` is how many the hand holds
## (-1 for a get slot): "of held" stands under the count, and a resource the hand lacks is grey.
func _show_stack(slot: Slot, count: int, held: int) -> void:
	slot.count_label.text = str(count)
	slot.held_label.text = "" if held < 0 else "of %d" % held
	var tone := Palette.CREAM.darkened(0.45) if held == 0 else Palette.CREAM
	slot.count_label.modulate = tone
	slot.held_label.modulate = tone
	var material: Material = ClayMaterials.stock_greyed() if held == 0 else (_ghost if count == 0 else ClayMaterials.stock())
	for card: MeshInstance3D in slot.cards.get_children():
		card.material_override = material
	if slot.shown == count:
		return
	var before := slot.shown
	slot.shown = count
	var layers := maxi(1, mini(count, MAX_SHOWN_CARDS))
	var mesh := CardArt.resource_card(SiResource.VALUES[slot.index])
	# Cards come and go at the top of the stack; the others are kept, because a re-created node is blank for a frame.
	while slot.cards.get_child_count() > layers:
		var top := slot.cards.get_child(slot.cards.get_child_count() - 1)
		slot.cards.remove_child(top)
		top.queue_free()
	for layer in range(slot.cards.get_child_count(), layers):
		var card := MeshInstance3D.new()
		card.mesh = mesh
		card.material_override = material
		card.position = Vector3(0.012 * layer, layer * CARD_STEP, 0.0)
		slot.cards.add_child(card)
	if before < 0 or count == before:
		return
	_life.kick(slot.cards, 1.0 if count > before else 0.6)
	_life.kick(slot.chip)
	if count > before:
		_life.enter(slot.cards.get_child(slot.cards.get_child_count() - 1) as Node3D, Vector3(0.0, 0.012, 0.0))
