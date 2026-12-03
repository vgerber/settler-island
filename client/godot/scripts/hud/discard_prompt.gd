class_name DiscardPrompt
extends UiCard
## What to do while the own seat owes a discard: how many cards, how many are chosen and which (one button per chosen
## resource puts a card of it back), and the confirm button that is enabled once the choice is the owed one. It only
## shows what `show_choice` gets and says what was clicked; the cards are chosen on the `OwnHand`.

signal unchoose_requested(slot: int)
signal put_all_back_requested
signal confirm_requested

var _title := HudUi.label("", &"SubheadingLabel")
var _progress := HudUi.label("", &"CountLabel")
var _hint := HudUi.label("Click cards on your tray to choose them. Click a chosen resource below to put one back.", &"SmallLabel")
var _chosen_row := HudUi.hbox(6)
var _chips: Array[Button] = []
var _clear: Button = null
var _confirm: Button = null


func _ready() -> void:
	name = "DiscardPrompt"
	visible = false
	_clear = HudUi.button("Put all back", func() -> void: put_all_back_requested.emit(), &"SecondaryButton")
	_confirm = HudUi.button("", func() -> void: confirm_requested.emit())
	var column := HudUi.vbox(4)
	for label: Label in [_title, _progress, _hint]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_child(label)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.custom_minimum_size.x = 340.0
	_chosen_row.alignment = BoxContainer.ALIGNMENT_CENTER
	for slot in SiResource.VALUES.size():
		var chip := HudUi.button("", func() -> void: unchoose_requested.emit(slot), &"SecondaryButton")
		chip.visible = false
		_chips.append(chip)
		_chosen_row.add_child(chip)
	column.add_child(_chosen_row)
	var buttons := HudUi.hbox(8)
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_child(_clear)
	buttons.add_child(_confirm)
	column.add_child(buttons)
	add_content(column)


## The confirm button, for tests.
func confirm_button() -> Button:
	return _confirm


func progress_text() -> String:
	return _progress.text


## The texts of the buttons of the resources chosen so far.
func chip_texts() -> Array[String]:
	var texts: Array[String] = []
	for chip in _chips:
		if chip.visible:
			texts.append(chip.text)
	return texts


## Shows the discard of `required` cards with the `chosen` counts per resource; `complete` when that choice is the
## owed one. Hidden while nothing is owed.
func show_choice(required: int, chosen: Array[int], complete: bool) -> void:
	visible = required > 0
	if required == 0:
		return
	var count := HudText.total(chosen)
	_title.text = "Discard %d %s" % [required, "card" if required == 1 else "cards"]
	_progress.text = "%d of %d chosen" % [count, required]
	for slot in _chips.size():
		_chips[slot].visible = chosen[slot] > 0
		_chips[slot].text = "%d %s" % [chosen[slot], SiResource.VALUES[slot]]
		_chips[slot].tooltip_text = "Put one %s back" % SiResource.VALUES[slot]
	_clear.disabled = count == 0
	_confirm.disabled = not complete
	_confirm.text = "Discard %d %s" % [required, "card" if required == 1 else "cards"] if count == required else "Discard %d of %d" % [count, required]
	reset_size()
