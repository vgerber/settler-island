class_name TradePanel
extends Control
## The trade as a docked panel above the own hand tray: what the own
## seat gives and gets as cards with counts and bank rates, then "Trade with": the bank first, one tile per other
## player, and the primary action. Building an offer is clicking cards here, the hand tray stacks (give) and the bank
## piles (get); a bank trade is a click on the bank tile, an offer goes out with "Ask players" (a gift, with nothing to
## get, with "Gift to players"), and an open offer shows its real cards with the answers on the player tiles. "Push
## down" slides the panel to a tab so the map shows, "Close" ends the trade and drops the offer. An incoming offer
## brings it up again. It reads the player and acts through it; `TableBank` opens and closes it and `Board3D` docks it.

## The give cards changed; the hand tray reads from `giving_rooms` which of its stacks may give.
signal refreshed
## The panel was closed, pushed down or brought back; the bank refreshes what depends on it.
signal state_changed

const MAX_ASKED := 9
const EVERYONE := -1
## Seconds the panel takes between its tab and its place at animation speed 1.
const SLIDE_SECONDS := 0.25
## How far under the board's bottom edge the panel rests when pushed down.
const HIDDEN_DROP := 40.0
const ACTION_WIDTH := 104.0
const ACTION_HEIGHT := 40.0
const TILE_WIDTH := 140.0
## Five partner chips and the bank tile share one row at 1280 px.
const COMPACT_TILE_WIDTH := 120.0
const COMPACT_BANK_TILE_WIDTH := 140.0
const COMPACT_GAP := 6
## The bank tile's state line ("needs 2 more clay") is the longest.
const BANK_TILE_WIDTH := 168.0
const LABEL_WIDTH := 58.0

## What the own seat gives and gets in the offer being built, per resource.
var give: Array[int] = [0, 0, 0, 0, 0]
var receive: Array[int] = [0, 0, 0, 0, 0]
## The same in commodities (`SiCommodity.VALUES` order); only the Tide and Watchfires mode shows or sends them.
var give_commodities: Array[int] = [0, 0, 0]
var receive_commodities: Array[int] = [0, 0, 0]
## The seat the offer goes to, or `EVERYONE`.
var recipient := EVERYONE
var opened := false
## Pushed down to the tab: the trade stays open but the map shows.
var minimised := false
## The table area the panel centres in (board pixels) and where the panel's bottom edge stands: the top of the hand tray's
## count chips, asked again whenever the panel is placed.
var table_area := Rect2()
var tray_top := Callable()

var _player: EventPlayer = null
var _names := SeatNames.new()
var _legal: HudLegal = null
var _frame := UiFrame.create("Trade")
var _auto_decline := CheckButton.new()
var _push_down: Button
var _close: Button
var _give_well := HudUi.well("You give")
var _get_well := HudUi.well("You get")
var _give_slots: Array[TradeSlot] = []
var _get_slots: Array[TradeSlot] = []
var _give_commodity_slots: Array[TradeSlot] = []
var _get_commodity_slots: Array[TradeSlot] = []
var _commodity_rows: Array[Control] = []
## Under the give commodities: the rate the bank takes them at, and that ports never apply to them.
var _commodity_note := HudUi.label("", &"WellNote")
var _pedlar_note := HudUi.label("", &"WellNote")
var _bank_tile := ChoiceTile.new()
var _player_tiles: Array[ChoiceTile] = []
var _tile_seats: Array[int] = []
var _tile_actions: Array[Callable] = []
var _bank_action := Callable()
var _partner_row: HBoxContainer = null
## Stands in place of the partner chips on a build turn: why only the bank trades.
var _reason := HudUi.label(HudText.BUILD_TURN_REASON, &"WellNote")
var _primary := HudUi.button("", _press_primary, &"PrimaryButton")
var _secondary := HudUi.button("", _press_secondary, &"SecondaryButton")
var _primary_action := Callable()
var _secondary_action := Callable()
var _tab := HudUi.button("Show trade", _set_minimised.bind(false), &"SecondaryButton")
## 1 with the panel in its place, 0 pushed down.
var _slide := 1.0
var _wanted := false
var _was_wanted := false
var _was_offered := false
## The own open offer is being edited after a decline: `give`, `receive` and `recipient` start as the offer and the
## panel shows them as a draft once a card changed.
var _edited := false
## The re-offer waiting for the withdrawal of the open offer to land; sent once, when the phase is back to main.
var _queued_offer: SiActionOfferTrade = null


const SETTLE_PASSES := 3


func _init() -> void:
	name = "TradePanel"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build_header()
	var body := _frame.body
	body.add_theme_constant_override("separation", 10)
	body.add_child(_build_wells())
	body.add_child(_build_partner_row())
	_frame.mouse_filter = Control.MOUSE_FILTER_STOP
	_frame.visible = false
	add_child(_frame)
	_tab.visible = false
	add_child(_tab)
	resized.connect(_place)


func _build_header() -> void:
	_auto_decline.tooltip_text = "Refuse offers of other players without asking"
	_auto_decline.focus_mode = Control.FOCUS_NONE
	_auto_decline.toggled.connect(_toggle_auto_decline)
	var auto_label := HudUi.label("Auto-decline", &"BandSwitchLabel")
	auto_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	auto_label.mouse_filter = Control.MOUSE_FILTER_STOP
	auto_label.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	auto_label.gui_input.connect(_auto_label_input)
	_frame.header.add_child(auto_label)
	_frame.header.add_child(_auto_decline)
	_push_down = _frame.add_header_button(TradeIcons.chevron_down(), "Push down", _set_minimised.bind(true))
	_close = _frame.add_header_button(TradeIcons.cross(), "Close trade", close)


## Clicking the words flips the switch, as a label does for a switch of a form.
func _auto_label_input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT and not _auto_decline.disabled:
		_auto_decline.button_pressed = not _auto_decline.button_pressed


func _build_wells() -> HBoxContainer:
	var row := HudUi.hbox(10)
	row.add_child(_give_well)
	row.add_child(_arrow())
	row.add_child(_get_well)
	_fill_well(_give_well, _give_slots, _give_commodity_slots, false)
	_fill_well(_get_well, _get_slots, _get_commodity_slots, true)
	_commodity_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_commodity_note.custom_minimum_size.x = 300.0
	_commodity_note.visible = false
	_give_well.content.add_child(_commodity_note)
	_pedlar_note.visible = false
	_get_well.content.add_child(_pedlar_note)
	return row


## Five slots in a row for what the own seat gets (`getting`) or gives; a click adds a card and the minus takes one back.
func _fill_well(well: UiWell, slots: Array[TradeSlot], commodity_slots: Array[TradeSlot], getting: bool) -> void:
	var cards := HudUi.hbox(8)
	well.content.add_child(cards)
	for index in SiResource.VALUES.size():
		var slot := TradeSlot.new(SiResource.VALUES[index])
		slot.added.connect(func() -> void: _change(getting, index, 1))
		slot.removed.connect(func() -> void: _change(getting, index, -1))
		slots.append(slot)
		cards.add_child(slot)
	var commodities := HudUi.hbox(8)
	commodities.visible = false
	well.content.add_child(commodities)
	_commodity_rows.append(commodities)
	for index in SiCommodity.VALUES.size():
		var slot := TradeSlot.new(SiCommodity.VALUES[index])
		slot.added.connect(func() -> void: _change_commodity(getting, index, 1))
		slot.removed.connect(func() -> void: _change_commodity(getting, index, -1))
		commodity_slots.append(slot)
		commodities.add_child(slot)


func _arrow() -> Control:
	var arrow := ArrowMark.new()
	arrow.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return arrow


func _build_partner_row() -> VBoxContainer:
	var column := HudUi.vbox(10)
	column.add_child(DashedRule.new())
	var row := HudUi.hbox(10)
	_partner_row = row
	column.add_child(row)
	var label := HudUi.label("Trade\nwith", &"WellLabel")
	label.custom_minimum_size.x = LABEL_WIDTH
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(label)
	_bank_tile.custom_minimum_size.x = BANK_TILE_WIDTH
	_bank_tile.avatar.disc_color = Palette.PORT_TEAL
	_bank_tile.avatar.icon = TradeIcons.bank()
	_bank_tile.pressed.connect(_press_bank)
	row.add_child(_bank_tile)
	for index in SiLimits.MAX_SEATS - 1:
		var tile := ChoiceTile.new()
		tile.custom_minimum_size.x = TILE_WIDTH
		tile.pressed.connect(_press_tile.bind(index))
		_player_tiles.append(tile)
		_tile_seats.append(-1)
		_tile_actions.append(Callable())
		row.add_child(tile)
	_reason.name = &"BuildTurnReason"
	_reason.text = "Players trade again on the next turn (no player trades on a build turn)."
	_reason.visible = false
	_reason.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_reason.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_reason.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_reason)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	var actions := HudUi.vbox(6)
	actions.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for button: Button in [_primary, _secondary]:
		button.custom_minimum_size = Vector2(ACTION_WIDTH, ACTION_HEIGHT)
		actions.add_child(button)
	row.add_child(actions)
	return column


## Stands the panel centred in `area`.
func dock(area: Rect2) -> void:
	table_area = area
	_place()


func _process(delta: float) -> void:
	if _player == null:
		return
	var target := 0.0 if minimised else 1.0
	if _slide != target:
		_slide = move_toward(_slide, target, delta / SLIDE_SECONDS * _player.speed_factor) if _player.animated() else target
		_apply_visibility()
	# The hand tray moves with the camera, so the bottom edge is asked again every frame.
	if _frame.visible or _tab.visible:
		_place()


func _place() -> void:
	var area := table_area if table_area.has_area() else Rect2(Vector2.ZERO, size)
	var bottom := tray_top.call() as float if tray_top.is_valid() else size.y * 0.82
	_settle_frame()
	var left := clampf(size.x / 2.0 - _frame.size.x / 2.0, area.position.x, maxf(area.end.x - _frame.size.x, area.position.x))
	var rest := bottom - _frame.size.y
	_frame.position = Vector2(left, lerpf(size.y + HIDDEN_DROP, rest, smoothstep(0.0, 1.0, _slide)))
	_tab.size = _tab.get_combined_minimum_size()
	_tab.position = Vector2(area.get_center().x - _tab.size.x / 2.0, bottom - _tab.size.y)


## Sizes the frame to its content in this very frame. A wrapped label that has not been laid out yet is one pixel wide and
## reports the height of a character per line; sorting the tree gives it the width it will have, so the minimum is the
## real one and the panel neither towers out of the window nor waits a frame to shrink.
func _settle_frame() -> void:
	var wanted := _frame.get_combined_minimum_size()
	for _pass in SETTLE_PASSES:
		_frame.size = wanted
		_sort_tree(_frame)
		var measured := _frame.get_combined_minimum_size()
		if measured == wanted:
			return
		wanted = measured
	_frame.size = wanted


func _sort_tree(node: Control) -> void:
	if node is Container:
		node.notification(Container.NOTIFICATION_SORT_CHILDREN)
	for child in node.get_children():
		if child is Control and (child as Control).visible:
			_sort_tree(child as Control)


func _apply_visibility() -> void:
	_frame.visible = _wanted and _slide > 0.0
	_tab.visible = _wanted and minimised and _slide <= 0.0
	# Nothing of the panel is a widget over the board while it is neither shown nor pushed down.
	visible = _frame.visible or _tab.visible
	var building := opened and not _offered()
	_close.disabled = not building
	_auto_decline.disabled = not building
	_push_down.disabled = not _wanted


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


## The own clock ran out: the draft, the re-offer waiting for a withdrawal and the open panel all go, so nothing of
## this turn is sent in the next one.
func drop_for_timeout() -> void:
	_queued_offer = null
	_edited = false
	close()


func _toggle_auto_decline(value: bool) -> void:
	_player.auto_decline = value


func _set_minimised(value: bool) -> void:
	minimised = value
	refresh()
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
	give_commodities = [0, 0, 0]
	receive_commodities = [0, 0, 0]
	recipient = EVERYONE


## Adds one card to what the own seat gets; the bank's piles call this.
func add_receive(index: int) -> void:
	if receive_room(index):
		_touch()
		receive[index] += 1
		refresh()


## Adds one card to what the own seat gives; the hand tray's stacks call this.
func add_give(index: int) -> void:
	if give_room(index):
		_touch()
		give[index] += 1
		refresh()


func receive_room(index: int) -> bool:
	return give[index] == 0 and receive[index] < MAX_ASKED


func give_room(index: int) -> bool:
	return receive[index] == 0 and give[index] < _hand()[index]


## Which hand stacks may give a card now: only while the panel is open and building an offer.
func giving_rooms() -> Array[bool]:
	var rooms: Array[bool] = []
	var building := (interactive() and not _offered()) or (not minimised and _can_edit())
	for index in SiResource.VALUES.size():
		rooms.append(building and give_room(index))
	return rooms


## Whether the offer can be built by clicks now: open and not pushed down.
func interactive() -> bool:
	return opened and not minimised


func refresh() -> void:
	if _player == null or _player.shown_view == null:
		return
	_auto_decline.set_pressed_no_signal(_player.auto_decline)
	_send_queued_offer()
	var phase := _player.shown_view.phase
	var shown_offer := phase is SiPhaseTradeOffered and not _player.declines_automatically()
	if not shown_offer:
		_edited = false
	_wanted = shown_offer or opened
	if shown_offer and not _was_offered:
		minimised = false
	_was_offered = shown_offer
	if not _player.animated():
		_slide = 0.0 if minimised else 1.0
	elif _wanted and not _was_wanted and not minimised:
		_slide = 0.0
	_was_wanted = _wanted
	var offer := (phase as SiPhaseTradeOffered).offer if shown_offer else null
	if offer != null and _editable(offer) and not _edited:
		_mirror(offer)
	if offer != null and _editable(offer):
		_show_edit(offer)
	elif shown_offer:
		_show_offer(offer)
	elif opened:
		_show_build()
	_apply_visibility()
	_place()
	refreshed.emit()


func _show_build() -> void:
	_keep_offer_valid()
	_show_builder_slots()
	_show_bank_tile()
	_fit_tiles()
	_reason.visible = _build_turn()
	if _build_turn():
		_show_bank_only()
		return
	_show_recipient_tiles()
	_show_ask_button()


## A build turn has no player trades: the partner row gives way to the reason and the bank is the one action.
func _build_turn() -> bool:
	return _player.shown_view.partner_turn


func _show_bank_only() -> void:
	for index in _player_tiles.size():
		_tile_actions[index] = Callable()
		_player_tiles[index].visible = false
	_show_actions("Trade with bank", _bank_action, true, "", Callable())
	_frame.note("Build turn: bank and ports only.")


## Five chips fit beside the bank tile only when narrower.
func _fit_tiles() -> void:
	var compact := _player.shown_view.players.size() >= HudText.PAIRED_TURN_SEATS
	_partner_row.add_theme_constant_override("separation", COMPACT_GAP if compact else 10)
	_bank_tile.custom_minimum_size.x = COMPACT_BANK_TILE_WIDTH if compact else BANK_TILE_WIDTH
	for tile in _player_tiles:
		tile.custom_minimum_size.x = COMPACT_TILE_WIDTH if compact else TILE_WIDTH


func _show_builder_slots() -> void:
	var rates := _player.shown_view.own.bank_rates
	var hand := _hand()
	for index in SiResource.VALUES.size():
		var rate := "%d:1" % rates[index]
		_give_slots[index].show_counts(give[index], hand[index], rate, rates[index] < 4, give_room(index), give[index] > 0)
		_get_slots[index].show_counts(receive[index], -1, SiResource.VALUES[index], false, receive_room(index), receive[index] > 0)
	_show_commodity_slots()
	_show_notes(_all(give, give_commodities), _all(receive, receive_commodities), "You give", "You get")


## The three commodity cards of each well with the bank rates, only in the mode.
func _show_commodity_slots() -> void:
	var tide := _tide()
	for row in _commodity_rows:
		row.visible = tide
	_commodity_note.visible = tide
	_pedlar_note.visible = false
	if not tide:
		return
	var view := _player.shown_view
	var rates := TideText.own_commodity_rates(view)
	var held := TideText.own_commodities(view)
	for index in SiCommodity.VALUES.size():
		var better := rates[index] < 4
		_give_commodity_slots[index].show_counts(give_commodities[index], held[index], "%d:1" % rates[index], better, give_commodity_room(index), give_commodities[index] > 0)
		_get_commodity_slots[index].show_counts(receive_commodities[index], -1, TideText.commodity_name(index), false, receive_commodity_room(index), receive_commodities[index] > 0)
	var best: int = rates.min()
	_commodity_note.text = "Harbour 3: commodities trade %d:1. Ports never apply to them." % best if best < 4 else "Commodities trade 4:1. Ports never apply to them."
	_pedlar_note.visible = TideText.pedlar_holder(view) == _names.own_seat
	if _pedlar_note.visible:
		_pedlar_note.text = "Pedlar on your %s tile: it trades 2:1." % TideText.tile_name(view, view.tide.pedlar.tile).split(" ")[0]


func _tide() -> bool:
	return TideText.is_tide(_player.shown_view)


## Resources then commodities as one list of eight, the order of `_kind_names`.
func _all(resources: Array, commodities: Array) -> Array[int]:
	var combined: Array[int] = []
	combined.assign(resources)
	if _tide():
		combined.append_array(commodities)
	return combined


func _kind_names() -> Array[String]:
	var kinds: Array[String] = []
	for resource in SiResource.VALUES:
		kinds.append(resource.to_lower())
	if _tide():
		for commodity in SiCommodity.VALUES:
			kinds.append(commodity.to_lower())
	return kinds


func _rates() -> Array[int]:
	var rates: Array[int] = []
	rates.assign(_player.shown_view.own.bank_rates)
	if _tide():
		rates.append_array(TideText.own_commodity_rates(_player.shown_view))
	return rates


func give_commodity_room(index: int) -> bool:
	return receive_commodities[index] == 0 and give_commodities[index] < TideText.own_commodities(_player.shown_view)[index]


func receive_commodity_room(index: int) -> bool:
	return give_commodities[index] == 0 and receive_commodities[index] < MAX_ASKED


func _change_commodity(getting: bool, index: int, delta: int) -> void:
	var counts := receive_commodities if getting else give_commodities
	if delta > 0 and not (receive_commodity_room(index) if getting else give_commodity_room(index)):
		return
	counts[index] = maxi(counts[index] + delta, 0)
	_touch()
	refresh()


## The own open offer with a decline: its cards can be changed, which turns it into a draft that re-offers.
func _show_edit(offer: SiTradeOffer) -> void:
	_reason.visible = false
	_keep_offer_valid()
	_show_builder_slots()
	if not _edited:
		_bank_tile.visible = true
		_bank_tile.show_state(ChoiceTile.State.UNAVAILABLE, "Bank", "offer is open")
		_bank_tile.disabled = true
		_show_answer_tiles(offer, true)
		_frame.note(_offer_note(offer, true))
		_show_offer_actions(true)
		return
	_bank_tile.visible = false
	_show_recipient_tiles()
	_show_ask_button()
	_frame.note("Change the offer, then ask again. Answers start over.")


## Whether the own open offer may be changed: someone declined it (or a change is under way) and it can be withdrawn.
func _editable(offer: SiTradeOffer) -> bool:
	if offer.offerer != _names.own_seat:
		return false
	if _edited:
		return true
	return _first(SiActionCancelTrade) != null and offer.answers.any(func(answer: Array) -> bool: return not bool(answer[1]))


func _drafting() -> bool:
	return _edited and _offered()


## Whether the open offer shown now is the own one and may be changed.
func _can_edit() -> bool:
	return _offered() and _editable((_player.shown_view.phase as SiPhaseTradeOffered).offer)


## A card of the offer changed: an open own offer turns into a draft.
func _touch() -> void:
	_edited = _edited or _can_edit()


func _counts_or_zero(counts: Variant) -> Array[int]:
	var result: Array[int] = [0, 0, 0]
	if counts != null:
		result.assign(counts)
	return result


func _mirror(offer: SiTradeOffer) -> void:
	give = offer.give.duplicate()
	receive = offer.receive.duplicate()
	give_commodities = _counts_or_zero(offer.give_commodities)
	receive_commodities = _counts_or_zero(offer.receive_commodities)
	recipient = EVERYONE if offer.addressed == null else int(offer.addressed)


## Sends the queued re-offer once the withdrawal landed; a refused withdrawal (the open offer is back with its
## choices) or a state without the main choices drops it, so a stale offer never goes out.
func _send_queued_offer() -> void:
	if _queued_offer != null and not _player.is_my_turn():
		_queued_offer = null
	if _queued_offer == null or _player.shown_legal_actions.is_empty():
		return
	var action := _queued_offer
	_queued_offer = null
	if _offered() or not _legal.has(SiActionEndTurn):
		return
	_edited = false
	reset_offer()
	_player.offer_trade(action)


## Cards left the hand or the hand shrank: the offer never gives more than the hand holds.
func _keep_offer_valid() -> void:
	var hand := _hand()
	for index in SiResource.VALUES.size():
		give[index] = mini(give[index], hand[index])
		if give[index] > 0:
			receive[index] = 0
	var held := TideText.own_commodities(_player.shown_view)
	for index in SiCommodity.VALUES.size():
		give_commodities[index] = mini(give_commodities[index], held[index])
		if give_commodities[index] > 0:
			receive_commodities[index] = 0


func _show_notes(gives: Array[int], gets: Array[int], give_title: String, get_title: String) -> void:
	_give_well.title_label.text = give_title.to_upper()
	_get_well.title_label.text = get_title.to_upper()
	_give_well.note_label.text = _summary(gives)
	_get_well.note_label.text = _summary(gets)


## "2 clay" for one kind, "5 cards" for several, empty for none.
func _summary(counts: Array[int]) -> String:
	var total := HudText.total(counts)
	if total == 0:
		return ""
	var kind := _only_resource(counts)
	return "%d %s" % [total, _kind_names()[kind]] if kind >= 0 else "%d cards" % total


func _show_bank_tile() -> void:
	_bank_tile.visible = true
	var bank := _bank_trade()
	_bank_action = _trade_with_bank.bind(bank) if bank != null else Callable()
	if bank == null:
		_bank_tile.show_state(ChoiceTile.State.UNAVAILABLE, "Bank", _bank_need())
		_bank_tile.disabled = true
		return
	_bank_tile.show_state(ChoiceTile.State.READY, "Bank", "accepts %s" % _bank_rate_text(), "Click to trade")
	_bank_tile.disabled = false


## Why the stacks are no bank trade, as the bank tile's state line; empty when they are one: each given resource a
## whole multiple of its rate, one card got per multiple.
func _bank_need() -> String:
	var rates := _rates()
	var giving := _all(give, give_commodities)
	var getting := _all(receive, receive_commodities)
	if HudText.total(giving) == 0:
		return "pick cards to give"
	if HudText.total(getting) == 0:
		return "needs a card back"
	var paid_for := 0
	for index in giving.size():
		var short := (rates[index] - giving[index] % rates[index]) % rates[index]
		if short > 0:
			return "needs %d more %s" % [short, _kind_names()[index]]
		@warning_ignore("integer_division")
		paid_for += giving[index] / rates[index]
	if HudText.total(getting) != paid_for:
		return "get %d card%s" % [paid_for, "" if paid_for == 1 else "s"]
	# A single-card bank trade is listed whenever the turn allows any; the bank's piles may still be short.
	if not _legal.has(SiActionBankTrade) or not _bank_holds(getting):
		return "bank cannot trade"
	return ""


func _bank_holds(counts: Array[int]) -> bool:
	var piles: Array[int] = []
	piles.assign(_player.shown_view.bank)
	if _tide():
		piles.append_array(_player.shown_view.tide.commodity_bank)
	for index in counts.size():
		if counts[index] > piles[index]:
			return false
	return true


## The rate the bank takes the stacks at: "3:1" for one kind given, "this" for a mix.
func _bank_rate_text() -> String:
	var given := _only_resource(_all(give, give_commodities))
	return "this" if given < 0 else "%d:1" % _rates()[given]


func _show_recipient_tiles() -> void:
	var seats := _other_seats(-1)
	for index in _player_tiles.size():
		_tile_actions[index] = Callable()
		_player_tiles[index].visible = index < seats.size()
		if index >= seats.size():
			continue
		var seat := seats[index]
		var chosen := recipient == seat
		var state := ChoiceTile.State.UNAVAILABLE if recipient != EVERYONE and not chosen else ChoiceTile.State.NORMAL
		var line := "only %s" % _names.name_of(seat) if chosen else "not asked"
		_show_player_tile(index, seat, state, line, "", _set_recipient.bind(EVERYONE if chosen else seat))
		_player_tiles[index].disabled = false


func _show_player_tile(index: int, seat: int, state: ChoiceTile.State, line: String, hint: String, run: Callable) -> void:
	var tile := _player_tiles[index]
	_tile_seats[index] = seat
	_tile_actions[index] = run
	tile.avatar.seat = seat
	tile.avatar.disc_color = Palette.seat_color(seat)
	tile.avatar.queue_redraw()
	tile.show_state(state, _names.name_of(seat), line, hint)
	tile.disabled = not run.is_valid()
	tile.mark_builds_next(seat == HudText.builds_next(_player.shown_view))


func _other_seats(skipped: int) -> Array[int]:
	var seats: Array[int] = []
	for seat in _player.shown_view.players.size():
		if seat != _names.own_seat and seat != skipped:
			seats.append(seat)
	return seats


func _show_ask_button() -> void:
	var target := "players" if recipient == EVERYONE else _names.name_of(recipient)
	var giving := HudText.total(_all(give, give_commodities)) > 0
	# Nothing asked back makes the offer a gift; the recipient still has to accept it.
	var gift := giving and HudText.total(_all(receive, receive_commodities)) == 0
	var withdraw := _first(SiActionCancelTrade)
	var offerable := giving and (_legal.can_offer_trade() or (_drafting() and withdraw != null))
	_show_actions(("Gift to %s" if gift else "Ask %s") % target, _send_offer if offerable else Callable(), true, "", Callable())
	_primary.disabled = not offerable or _queued_offer != null
	_frame.note(_building_note(gift))


func _building_note(gift: bool) -> String:
	if gift:
		return "Nothing back makes it a [b]gift[/b]."
	if _bank_trade() != null:
		return "The [b]bank[/b] accepts %s. Click it, or ask the players." % _bank_rate_text()
	return "Pick what to give and what to get."


func _show_actions(primary_text: String, primary_run: Callable, primary_shown: bool, secondary_text: String, secondary_run: Callable) -> void:
	_primary.text = primary_text
	_primary_action = primary_run
	_primary.visible = primary_shown
	_primary.disabled = not primary_run.is_valid()
	_secondary.text = secondary_text
	_secondary_action = secondary_run
	_secondary.visible = secondary_run.is_valid()


func _show_offer(offer: SiTradeOffer) -> void:
	_reason.visible = false
	_fit_tiles()
	var own_seat := _names.own_seat
	var mine := offer.offerer == own_seat
	var addressed := offer.addressed == null or int(offer.addressed) == own_seat
	var offerer := _names.name_of(offer.offerer)
	var gives := mine or addressed
	var given: Array[int] = offer.give if mine else offer.receive
	var got: Array[int] = offer.receive if mine else offer.give
	var hand := _hand()
	for index in SiResource.VALUES.size():
		_give_slots[index].show_counts(given[index], hand[index] if gives else -1, "", false, false, false)
		_get_slots[index].show_counts(got[index], -1, SiResource.VALUES[index], false, false, false)
	var given_commodities := _counts_or_zero(offer.give_commodities if mine else offer.receive_commodities)
	var got_commodities := _counts_or_zero(offer.receive_commodities if mine else offer.give_commodities)
	var held := TideText.own_commodities(_player.shown_view)
	for row in _commodity_rows:
		row.visible = _tide()
	_commodity_note.visible = false
	_pedlar_note.visible = false
	for index in SiCommodity.VALUES.size():
		_give_commodity_slots[index].show_counts(given_commodities[index], held[index] if gives else -1, "", false, false, false)
		_get_commodity_slots[index].show_counts(got_commodities[index], -1, TideText.commodity_name(index), false, false, false)
	_show_notes(_all(given, given_commodities), _all(got, got_commodities), "You give" if gives else "%s wants" % offerer, "You get" if gives else "%s gives" % offerer)
	_bank_tile.visible = mine
	if mine:
		_bank_tile.show_state(ChoiceTile.State.UNAVAILABLE, "Bank", "offer is open")
		_bank_tile.disabled = true
	_show_answer_tiles(offer, mine)
	_frame.note(_offer_note(offer, mine))
	_show_offer_actions(mine)


func _show_answer_tiles(offer: SiTradeOffer, mine: bool) -> void:
	var seats := _other_seats(offer.offerer)
	for index in _player_tiles.size():
		_tile_actions[index] = Callable()
		_player_tiles[index].visible = index < seats.size()
		if index < seats.size():
			_show_answer_tile(index, seats[index], offer, mine)


func _show_answer_tile(index: int, seat: int, offer: SiTradeOffer, mine: bool) -> void:
	if offer.addressed != null and int(offer.addressed) != seat:
		_show_player_tile(index, seat, ChoiceTile.State.UNAVAILABLE, "not asked", "", Callable())
		return
	var answer: Variant = _answer_of(offer, seat)
	if answer == null:
		_show_player_tile(index, seat, ChoiceTile.State.WAITING, "thinking...", "", Callable())
	elif not answer:
		_show_player_tile(index, seat, ChoiceTile.State.DECLINED, "declines", "", Callable())
	else:
		var confirm := _confirm_of(seat) if mine else null
		var run := _player.act.bind(confirm) if confirm != null else Callable()
		_show_player_tile(index, seat, ChoiceTile.State.READY, "accepts", "Click to trade" if confirm != null else "", run)


## What the panel says in the title band for the open offer.
func _offer_note(offer: SiTradeOffer, mine: bool) -> String:
	if not mine and HudText.total(offer.receive) == 0:
		var addressed := offer.addressed == null or int(offer.addressed) == _names.own_seat
		var receiver := "you" if addressed else "a player"
		return "[b]%s[/b] gives %s %s" % [_names.name_of(offer.offerer), receiver, HudText.counts(offer.give)]
	if not mine:
		return "[b]%s[/b] offers a trade" % _names.name_of(offer.offerer)
	var accepters: Array[String] = []
	for seat in _other_seats(offer.offerer):
		if _answer_of(offer, seat) == true:
			accepters.append(_names.name_of(seat))
	if accepters.is_empty():
		return "Waiting for answers"
	if accepters.size() == 1:
		return "[b]%s[/b] accepts. Click the player to trade." % accepters[0]
	return "[b]%d players[/b] accept. Choose who to trade with." % accepters.size()


## The answers, the withdrawal and the confirmations the own seat may send to the open offer.
func _show_offer_actions(mine: bool) -> void:
	var accept := _first(SiActionAcceptTrade)
	var decline := _first(SiActionRejectTrade)
	var withdraw := _first(SiActionCancelTrade)
	var primary := _player.act.bind(accept) if accept != null else Callable()
	var secondary := _player.act.bind(decline) if decline != null else (_player.act.bind(withdraw) if withdraw != null else Callable())
	_show_actions("Accept", primary, accept != null, "Decline" if decline != null else "Withdraw", secondary)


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


func _set_recipient(seat: int) -> void:
	recipient = seat
	refresh()


## The bank trade the stacks describe, built here: the legal actions list only the single-card trades, while the
## server takes any whole multiple of the rates, mixed too (6 wood at 3:1 for 2 cards).
func _bank_trade() -> SiActionBankTrade:
	if not _bank_need().is_empty():
		return null
	var trade := SiActionBankTrade.new()
	trade.give.assign(give)
	trade.receive.assign(receive)
	if _tide():
		trade.give_commodities = give_commodities.duplicate()
		trade.receive_commodities = receive_commodities.duplicate()
	return trade


func _trade_with_bank(action: SiActionBankTrade) -> void:
	_player.trade_with_bank(action)
	reset_offer()
	refresh()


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


func _press_bank() -> void:
	if _bank_action.is_valid():
		_bank_action.call()


func _press_tile(index: int) -> void:
	if _tile_actions[index].is_valid():
		_tile_actions[index].call()


func _press_primary() -> void:
	if _primary_action.is_valid():
		_primary_action.call()


func _press_secondary() -> void:
	if _secondary_action.is_valid():
		_secondary_action.call()


func _act_and_reset(action: SiAction) -> void:
	_player.act(action)
	reset_offer()
	refresh()


func _send_offer() -> void:
	var action := SiActionOfferTrade.new()
	action.give = give.duplicate()
	action.receive = receive.duplicate()
	if _tide():
		action.give_commodities = give_commodities.duplicate()
		action.receive_commodities = receive_commodities.duplicate()
	action.to = null if recipient == EVERYONE else recipient
	if _drafting():
		# The server has no edit: withdraw first, the offer follows when the main phase is back.
		_queued_offer = action
		_player.act(_first(SiActionCancelTrade))
		refresh()
		return
	reset_offer()
	_player.offer_trade(action)
	refresh()


func _first(script: Script) -> SiAction:
	var matching := _player.legal_of(script)
	return null if matching.is_empty() else matching[0]


func _hand() -> Array[int]:
	var own := _player.shown_view.own
	return [0, 0, 0, 0, 0] if own == null else own.hand


## One more (or less, `delta` -1) card of `index` of what the own seat gets (`getting`) or gives.
func _change(getting: bool, index: int, delta: int) -> void:
	var counts := receive if getting else give
	if delta > 0 and not (receive_room(index) if getting else give_room(index)):
		return
	counts[index] = maxi(counts[index] + delta, 0)
	_touch()
	refresh()


## The brass arrow between the give and the get well.
class ArrowMark:
	extends Control

	const POINTS: Array[Vector2] = [Vector2(2, 14), Vector2(16, 14), Vector2(16, 5), Vector2(28, 20), Vector2(16, 35), Vector2(16, 26), Vector2(2, 26)]

	func _init() -> void:
		custom_minimum_size = Vector2(30.0, 40.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var outline := PackedVector2Array(POINTS)
		draw_colored_polygon(outline, Palette.BRASS)
		outline.append(POINTS[0])
		draw_polyline(outline, Palette.BRASS_DARK, 2.0, true)


## The dashed line above the "Trade with" row.
class DashedRule:
	extends Control

	const DASH := 6.0
	const GAP := 4.0

	func _init() -> void:
		custom_minimum_size.y = 2.0
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var left := 0.0
		while left < size.x:
			draw_line(Vector2(left, 1.0), Vector2(minf(left + DASH, size.x), 1.0), Palette.WELL_BORDER, 2.0)
			left += DASH + GAP
