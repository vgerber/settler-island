class_name DiscardPanel
extends Control
## The owed discard as a docked panel above the own hand tray, built like the trade panel: the five resource cards of
## the "You discard" well with "chosen/held" under each (a click on a card chooses one more, the minus takes one
## back), "Put all back" and the confirm button, which waits for the owed count. It only shows what `show_choice` gets
## and says what was clicked; the cards are chosen on the `OwnHand`. In the Tide and Watchfires mode the lists are eight
## long, the five resources then the three commodities (`SiCommodity.VALUES` order), and a second row of commodity cards shows.

signal choose_requested(slot: int)
signal unchoose_requested(slot: int)
signal put_all_back_requested
signal confirm_requested

## Where the panel stands, as for the trade panel: centred in the table area, its bottom edge at the tray's chips.
var table_area := Rect2()
var tray_top := Callable()

var _clocks: TurnClocks = null
var _seat := 0
var _progress := ""
var _frame := UiFrame.create("Discard")
var _well := HudUi.well("You discard")
var _slots: Array[TradeSlot] = []
var _commodity_row := HudUi.hbox(8)
var _clear := HudUi.button("Put all back", put_all_back_requested.emit, &"SecondaryButton")
var _confirm := HudUi.button("", confirm_requested.emit, &"PrimaryButton")


func _init() -> void:
	name = "DiscardPanel"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false
	var cards := HudUi.hbox(8)
	_well.content.add_child(cards)
	for slot in SiResource.VALUES.size():
		_add_slot(cards, slot, SiResource.VALUES[slot])
	_commodity_row.visible = false
	_well.content.add_child(_commodity_row)
	for index in SiCommodity.VALUES.size():
		_add_slot(_commodity_row, SiResource.VALUES.size() + index, SiCommodity.VALUES[index])
	var buttons := HudUi.hbox(8)
	buttons.alignment = BoxContainer.ALIGNMENT_END
	buttons.add_child(_clear)
	buttons.add_child(_confirm)
	_frame.body.add_child(_well)
	_frame.body.add_child(buttons)
	_frame.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_frame)
	resized.connect(_place)


func _add_slot(row: HBoxContainer, slot: int, kind: String) -> void:
	var card := TradeSlot.new(kind)
	card.added.connect(func() -> void: choose_requested.emit(slot))
	card.removed.connect(func() -> void: unchoose_requested.emit(slot))
	_slots.append(card)
	row.add_child(card)


## Adds the time left on the own side clock to the note.
func bind_clocks(clocks: TurnClocks, seat: int) -> void:
	_clocks = clocks
	_seat = seat


func _show_note() -> void:
	var remaining := _clocks.remaining_ms(_seat)
	var note := _progress
	if remaining >= 0 and _clocks.kind_of(_seat) == SiClockKind.SIDE:
		note += "  -  [b]%s[/b]" % TurnClocks.format(remaining)
	_frame.note(note)


## Stands the panel centred in `area`.
func dock(area: Rect2) -> void:
	table_area = area
	_place()


func confirm_button() -> Button:
	return _confirm


## The "chosen/held" texts under the five cards, for tests.
func count_texts() -> Array[String]:
	var texts: Array[String] = []
	for card in _slots.slice(0, _slots.size() if _commodity_row.visible else SiResource.VALUES.size()):
		texts.append("%d%s" % [card.count, card.held_text()])
	return texts


## Shows the discard of `required` cards: `chosen` of the `held` cards per resource, `complete` when that choice is the
## owed one. Hidden while nothing is owed.
func show_choice(required: int, chosen: Array[int], held: Array[int], complete: bool) -> void:
	visible = required > 0
	if required == 0:
		return
	var count := HudText.total(chosen)
	var cards := "%d %s" % [required, "card" if required == 1 else "cards"]
	_frame.set_title("Discard %s" % cards)
	_progress = "[b]%d of %d[/b] chosen" % [count, required]
	_show_note()
	_commodity_row.visible = held.size() > SiResource.VALUES.size()
	for slot in mini(_slots.size(), held.size()):
		var may_add := count < required and chosen[slot] < held[slot]
		_slots[slot].show_counts(chosen[slot], held[slot], "", false, may_add, chosen[slot] > 0)
	_clear.disabled = count == 0
	_confirm.disabled = not complete
	_confirm.text = "Discard %s" % cards if count == required else "Discard %d of %d" % [count, required]
	_place()


func _process(_delta: float) -> void:
	# The hand tray moves with the camera, so the bottom edge is asked again every frame.
	if not visible:
		return
	_place()
	if _clocks != null:
		_show_note()


func _place() -> void:
	var area := table_area if table_area.has_area() else Rect2(Vector2.ZERO, size)
	var bottom := tray_top.call() as float if tray_top.is_valid() else size.y * 0.82
	_frame.size = _frame.get_combined_minimum_size()
	var left := clampf(size.x / 2.0 - _frame.size.x / 2.0, area.position.x, maxf(area.end.x - _frame.size.x, area.position.x))
	_frame.position = Vector2(left, bottom - _frame.size.y)
