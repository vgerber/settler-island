class_name ProgressTargetPanel
extends Control
## Plays one progress card: asks for its targets one step at a time and sends the `PlayProgress` that the legal actions
## list for the chosen targets. The targets that are not on the board (a seat, a resource, a commodity, a track, a die
## value) are chosen here on small tiles; the targets on the board (a tile, a corner, an edge) are announced through
## `board_pick_requested`, and the 3D table answers a click with `choose`. Every step reads only the legal actions, so
## nothing illegal can be picked, and a card without targets is sent at once.

## The next target is on the board: the card and the legal targets of that step.
signal board_pick_requested(card: String, options: Array[SiProgressTarget])
## The play ended, by being sent or cancelled; the 3D table drops its picking.
signal ended

var _player: EventPlayer = null
var _names := SeatNames.new()
var _card := ""
var _prefix: Array[SiProgressTarget] = []
var _panel := UiCard.new(Vector4(14.0, 8.0, 14.0, 10.0))
var _head := HudUi.label("", &"SubheadingLabel")
var _hint := HudUi.label("", &"WellNote")
var _chips := HBoxContainer.new()
var _done := HudUi.button("Done", _send_prefix, &"PrimaryButton")
var _cancel := HudUi.button("Cancel", cancel, &"SecondaryButton")


func _init() -> void:
	add_to_group(PanelDock.GROUP)
	name = "ProgressTargetPanel"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false
	var column := HudUi.vbox(6)
	_head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_chips.add_theme_constant_override("separation", 8)
	_chips.alignment = BoxContainer.ALIGNMENT_CENTER
	var buttons := HudUi.hbox(8)
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_child(_cancel)
	buttons.add_child(_done)
	for part: Control in [_head, _hint, _chips, buttons]:
		column.add_child(part)
	_panel.add_content(column)
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_panel)
	_chips.name = "Chips"
	_done.name = "DoneButton"
	_cancel.name = "CancelButton"
	_head.name = "Head"


func bind(event_player: EventPlayer, seat_names: SeatNames) -> void:
	_player = event_player
	_names = seat_names
	_player.committed.connect(_on_committed)


func show_names(seat_names: SeatNames) -> void:
	_names = seat_names


func is_active() -> bool:
	return not _card.is_empty()


func card() -> String:
	return _card


## The targets chosen so far.
func prefix() -> Array[SiProgressTarget]:
	return _prefix


func chips() -> Array[TideChip]:
	var found: Array[TideChip] = []
	for chip in _chips.get_children():
		found.append(chip as TideChip)
	return found


## Starts playing `played`; the first step shows at once.
func begin(played: String) -> void:
	_card = played
	_prefix = []
	_advance()


func cancel() -> void:
	if _card.is_empty():
		return
	_card = ""
	_prefix = []
	visible = false
	ended.emit()


## Takes one more target (a tile of the HUD or a pick of the board) when a legal action still holds it.
func choose(target: SiProgressTarget) -> void:
	if not is_active() or not _options().any(func(option: SiProgressTarget) -> bool: return ProgressCardText.key(option) == ProgressCardText.key(target)):
		return
	_prefix.append(target)
	_advance()


func _on_committed() -> void:
	# The action's answer came (the card is played) or the state changed under a half done pick.
	if is_active() and _matching().is_empty():
		cancel()


## The legal plays of the card whose targets start with the chosen ones.
func _matching() -> Array[SiActionPlayProgress]:
	var found: Array[SiActionPlayProgress] = []
	for action in _player.legal_of(SiActionPlayProgress):
		var play := action as SiActionPlayProgress
		if play.card == _card and _starts_with_prefix(play):
			found.append(play)
	return found


func _starts_with_prefix(play: SiActionPlayProgress) -> bool:
	if play.targets.size() < _prefix.size():
		return false
	for step in _prefix.size():
		if ProgressCardText.key(play.targets[step]) != ProgressCardText.key(_prefix[step]):
			return false
	return true


## The distinct next targets of the longer legal plays, in the order the legal actions give them.
func _options() -> Array[SiProgressTarget]:
	var options: Array[SiProgressTarget] = []
	var seen := {}
	for play in _matching():
		if play.targets.size() <= _prefix.size():
			continue
		var next := play.targets[_prefix.size()]
		if not seen.has(ProgressCardText.key(next)):
			seen[ProgressCardText.key(next)] = true
			options.append(next)
	return options


func _advance() -> void:
	var options := _options()
	var complete := _complete_play()
	if options.is_empty():
		if complete == null:
			cancel()
			return
		_finish(complete)
		return
	_show_step(options, complete != null)


func _complete_play() -> SiActionPlayProgress:
	for play in _matching():
		if play.targets.size() == _prefix.size():
			return play
	return null


func _send_prefix() -> void:
	var complete := _complete_play()
	if complete != null:
		_finish(complete)


func _finish(play: SiActionPlayProgress) -> void:
	_card = ""
	_prefix = []
	visible = false
	_player.act(play)
	ended.emit()


func _show_step(options: Array[SiProgressTarget], can_stop: bool) -> void:
	visible = true
	_head.text = "%s: %s" % [ProgressCardText.title(_card), ProgressCardText.ask(options[0]).to_lower()]
	_head.text = _head.text.substr(0, 1).to_upper() + _head.text.substr(1)
	var on_board := ProgressCardText.is_board_target(options[0])
	_hint.text = "Click it on the board (Esc cancels)" if on_board else ""
	_hint.visible = on_board
	_done.visible = can_stop
	_clear_chips()
	if on_board:
		board_pick_requested.emit(_card, options)
		return
	for option in options:
		var chip := _chip_for(option)
		if chip != null:
			chip.pressed.connect(choose.bind(option))
			_chips.add_child(chip)


func _clear_chips() -> void:
	for chip in _chips.get_children():
		_chips.remove_child(chip)
		chip.queue_free()


func _chip_for(option: SiProgressTarget) -> TideChip:
	if option is SiProgressTargetSeat:
		var seat := (option as SiProgressTargetSeat).seat
		return TideChip.seat(seat, _names.name_of(seat))
	if option is SiProgressTargetResource:
		return TideChip.resource(SiResource.VALUES.find((option as SiProgressTargetResource).resource))
	if option is SiProgressTargetCommodity:
		return TideChip.commodity(SiCommodity.VALUES.find((option as SiProgressTargetCommodity).commodity))
	if option is SiProgressTargetTrack:
		return TideChip.track(SiTrack.VALUES.find((option as SiProgressTargetTrack).track))
	if option is SiProgressTargetDie:
		return TideChip.die((option as SiProgressTargetDie).value)
	return null


## Stands the card at the top centre of `area`, under the tide strip and the roll toast.
func dock(area: Rect2) -> void:
	_panel.reset_size()
	_panel.position = Vector2(area.get_center().x - _panel.size.x / 2.0, TableStatusBar.BELOW_TOASTS).round()


func _process(_delta: float) -> void:
	if visible:
		_panel.reset_size()
		dock(Rect2(Vector2.ZERO, size))


func _unhandled_key_input(event: InputEvent) -> void:
	if is_active() and event.is_action_pressed("ui_cancel"):
		cancel()
		get_viewport().set_input_as_handled()
