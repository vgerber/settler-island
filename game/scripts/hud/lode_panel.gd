class_name LodePanel
extends Control
## The lode choice (phase `ChooseLode`): the owed number of cards of any resource, picked on five resource cards like the
## discard panel's. The legal actions are every choice the bank can cover, so a card may be added only while some legal
## choice still holds it, and the confirm button waits for one of them. Docked above the hand tray like the other panels.

## Where the panel stands: centred in the table area, its bottom edge at the tray's chips.
var table_area := Rect2()
var tray_top := Callable()

var _player: EventPlayer = null
var _chosen: Array[int] = [0, 0, 0, 0, 0]
var _frame := UiFrame.create("Lode")
var _well := HudUi.well("You take")
var _slots: Array[TradeSlot] = []
var _clear := HudUi.button("Clear", _reset, &"SecondaryButton")
var _confirm := HudUi.button("", _send, &"PrimaryButton")


func _init() -> void:
	add_to_group(PanelDock.GROUP)
	name = "LodePanel"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false
	var cards := HudUi.hbox(8)
	_well.content.add_child(cards)
	for slot in SiResource.VALUES.size():
		var card := TradeSlot.new(SiResource.VALUES[slot])
		card.added.connect(_add.bind(slot, 1))
		card.removed.connect(_add.bind(slot, -1))
		_slots.append(card)
		cards.add_child(card)
	var buttons := HudUi.hbox(8)
	buttons.alignment = BoxContainer.ALIGNMENT_END
	buttons.add_child(_clear)
	buttons.add_child(_confirm)
	_frame.body.add_child(_well)
	_frame.body.add_child(buttons)
	_frame.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_frame)
	for named: Array in [["Frame", _frame], ["ClearButton", _clear], ["ConfirmButton", _confirm]]:
		(named[1] as Node).name = named[0]
	resized.connect(_place)


func bind(event_player: EventPlayer) -> void:
	_player = event_player
	_player.committed.connect(refresh)
	refresh()


func dock(area: Rect2) -> void:
	table_area = area
	_place()


func confirm_button() -> Button:
	return _confirm


func slot(resource_index: int) -> TradeSlot:
	return _slots[resource_index]


## Shows or hides the panel after the legal actions changed; a choice that is no longer possible starts over.
func refresh() -> void:
	var choices := _player.legal_of(SiActionChooseLode)
	visible = not choices.is_empty()
	if choices.is_empty():
		_chosen = [0, 0, 0, 0, 0]
		return
	if _choice_holding(_chosen) == null and _chosen != [0, 0, 0, 0, 0]:
		_chosen = [0, 0, 0, 0, 0]
	_show(choices)


func _show(choices: Array[SiAction]) -> void:
	var required := HudText.total((choices[0] as SiActionChooseLode).resources)
	var count := HudText.total(_chosen)
	var cards := "%d %s" % [required, "card" if required == 1 else "cards"]
	# In the mode the same choice is the Foundry's: an empty production roll pays one resource of the owner's choice.
	var foundry := TideText.is_tide(_player.shown_view)
	_frame.set_title("Foundry: take %s" % cards if foundry else "Lode: take %s" % cards)
	_frame.note("[b]%d of %d[/b] chosen%s" % [count, required, "  -  the empty roll pays you" if foundry else ""])
	for index in _slots.size():
		var more := _chosen.duplicate()
		more[index] += 1
		_slots[index].show_counts(_chosen[index], -1, SiResource.VALUES[index], false, _choice_holding(more) != null, _chosen[index] > 0)
	_clear.disabled = count == 0
	var exact := _exact_choice()
	_confirm.disabled = exact == null
	_confirm.text = "Take %s" % cards if count == required else "Take %d of %d" % [count, required]
	_place()


## A legal choice that includes at least `counts` (a pick that can still grow into one), or null.
func _choice_holding(counts: Array[int]) -> SiActionChooseLode:
	for action in _player.legal_of(SiActionChooseLode):
		var resources := (action as SiActionChooseLode).resources
		if range(counts.size()).all(func(index: int) -> bool: return resources[index] >= counts[index]):
			return action as SiActionChooseLode
	return null


func _exact_choice() -> SiActionChooseLode:
	for action in _player.legal_of(SiActionChooseLode):
		if (action as SiActionChooseLode).resources == _chosen:
			return action as SiActionChooseLode
	return null


func _add(slot_index: int, step: int) -> void:
	var next := _chosen.duplicate()
	next[slot_index] += step
	if next[slot_index] < 0 or _choice_holding(next) == null:
		return
	_chosen = next
	_show(_player.legal_of(SiActionChooseLode))


func _reset() -> void:
	_chosen = [0, 0, 0, 0, 0]
	refresh()


func _send() -> void:
	var action := _exact_choice()
	if action == null:
		return
	hide()
	_chosen = [0, 0, 0, 0, 0]
	_player.act(action)


func _process(_delta: float) -> void:
	# The hand tray moves with the camera, so the bottom edge is asked again every frame.
	if visible:
		_place()


func _place() -> void:
	var area := table_area if table_area.has_area() else Rect2(Vector2.ZERO, size)
	var bottom := tray_top.call() as float if tray_top.is_valid() else size.y * 0.82
	_frame.size = _frame.get_combined_minimum_size()
	var left := clampf(size.x / 2.0 - _frame.size.x / 2.0, area.position.x, maxf(area.end.x - _frame.size.x, area.position.x))
	_frame.position = Vector2(left, bottom - _frame.size.y)
