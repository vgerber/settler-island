class_name TableStatusBar
extends Control
## The turn card at the top left of the 3D table, in the style of the player status cards: the seat chip, whose turn it
## is, the phase and the prompt of the shown view. Short messages for what just happened (a roll, a seven, an award, a
## refused action) fade in as small cards along the top and out after `hold_seconds`. Reads only the `EventPlayer`.

signal leave_requested

const MARGIN := 12.0
## The strip over the table that the island is fitted below: the messages (the corner buttons are lower than that).
const MESSAGE_HEIGHT := 48.0
const MESSAGE_WIDTH := 300.0
const GAP := 6.0
const RESERVED_HEIGHT := MARGIN + MESSAGE_HEIGHT
## Panels that open over the table stand below this line, under the tide strip and the toast (the longest roll toast, a seven with the draws, ends above it).
const BELOW_TOASTS := 212.0
## One message at a time, the newest replacing the last; the log keeps them all.
const MAX_VISIBLE := 1
## The prompt always has room for two lines, so the cards under the turn card (and the Roll dice and End turn
## button on the own one) never move when the prompt changes between one and two lines.
const PROMPT_LINES := 2
const HOLD_SECONDS := 2.6
const FADE_SECONDS := 0.25

## How long a message stands before it fades out.
var hold_seconds := HOLD_SECONDS
## The turn card; the status cards stand under it.
var turn_card := UiCard.new()

var _player: EventPlayer = null
var _names := SeatNames.new()
var _armed: Script = null
var _chip := HudSeatChip.new(0, 24.0)
var _who := HudUi.label("", &"SubheadingLabel")
var _phase := HudUi.label("", &"CountLabel")
var _prompt := HudUi.label("", &"SmallLabel")
## Stands under the prompt once the game is over: the one way back to the lobby browser.
var back_button := HudUi.button("Back to lobbies", leave_requested.emit, &"SecondaryButton")
var _messages := HBoxContainer.new()
## Stands over the messages until the robber is placed (or the steal chosen): the title and what to do about it.
var _banner := UiCard.new()
var _banner_title := HudUi.label("", &"SubheadingLabel")
var _banner_line := HudUi.label("", &"SmallLabel")
var _sweep := TableTurnSweep.new()
## The tide gauge above the messages, shown only in the Tide and Watchfires mode.
var tide_strip := TideStrip.new()
## The roll toast of the mode (two dice and the event die) and the pieces of its outcome line, which later events of the
## same roll (the tide rising, cards drawn) add to; empty outside the roll.
var _roll_label: Label = null
var _roll_face := ""
var _roll_dice: Array[int] = [0, 0]
var _roll_parts: Array[String] = []
var _roll_drawers: Array[String] = []
## The clock of a build turn under the prompt: bar, time and hourglass. At 5 and 6 seats its row is always reserved
## (transparent when idle), so the status cards under the turn card never move.
var _clock_row := HudUi.hbox(8)
var _clock_bar := HudClockBar.new()
var _clock_label := HudUi.label("", &"SmallLabel")
var _clock_seat := -1
var _refresh_queued := false


func _init() -> void:
	name = "TableStatusBar"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	turn_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	turn_card.custom_minimum_size = Vector2(PlayerStatusCard.WIDTH, 0.0)
	turn_card.position = Vector2(MARGIN, MARGIN)
	var title := HudUi.hbox(8)
	title.add_child(_chip)
	_who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_who.clip_text = true
	# A long name ends in an ellipsis instead of a cut-off word.
	_who.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.add_child(_who)
	title.add_child(_phase)
	_prompt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_prompt.max_lines_visible = PROMPT_LINES
	var column := HudUi.vbox(3)
	column.add_child(title)
	column.add_child(_prompt)
	_build_clock_row()
	column.add_child(_clock_row)
	back_button.visible = false
	column.add_child(back_button)
	turn_card.add_content(column)
	add_child(turn_card)
	_messages.alignment = BoxContainer.ALIGNMENT_CENTER
	_messages.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_messages.add_theme_constant_override("separation", 8)
	_build_banner()
	var top := VBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_theme_constant_override("separation", int(GAP))
	# Between the status cards on the left and the corner buttons on the right.
	top.anchor_right = 1.0
	top.offset_left = PlayerStatusCard.WIDTH + MARGIN * 2.0
	top.offset_right = -(TableCornerButtons.WIDTH + MARGIN * 2.0)
	top.offset_top = MARGIN
	tide_strip.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	top.add_child(tide_strip)
	top.add_child(_banner)
	top.add_child(_messages)
	add_child(top)
	add_child(_sweep)
	# The sweep stands where the message strip is; the strip waits until it has gone.
	_sweep.visibility_changed.connect(func() -> void: _messages.visible = not _sweep.visible)


func _build_clock_row() -> void:
	_clock_row.visible = false
	_clock_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_clock_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_clock_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_clock_label.name = &"Clock"
	_clock_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_clock_row.add_child(_clock_bar)
	_clock_row.add_child(_clock_label)
	_clock_row.add_child(HudHourglass.new())


func _build_banner() -> void:
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_banner.visible = false
	var column := HudUi.vbox(2)
	for label: Label in [_banner_title, _banner_line]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_child(label)
	_banner.add_content(column)


## What the banner says, as [title, line]; empty while nobody moves the robber.
func banner_text() -> Array[String]:
	var texts: Array[String] = []
	if _banner.visible:
		texts.assign([_banner_title.text, _banner_line.text])
	return texts


func _show_banner(view: SiPlayerView) -> void:
	var robber := view.phase is SiPhaseMoveRobber or view.phase is SiPhaseSteal
	_banner.visible = robber
	if not robber:
		return
	var pending := HudText.pending_seats(view)
	var own := pending.has(_player.seat)
	var stealing := view.phase is SiPhaseSteal
	var mover := "the robber or the corsair" if view.board.corsair != null and not stealing else "the robber"
	if not own:
		_banner_title.text = "%s moves %s" % [_names.name_of(pending[0] if not pending.is_empty() else view.current), mover]
		_banner_line.text = ""
	else:
		_banner_title.text = "Choose whom to rob" if stealing else HudText.CORSAIR_BANNER if view.board.corsair != null else "Move the robber"
		_banner_line.text = "Pick one of the players next to it" if stealing else ("Click a land or a sea tile" if view.board.corsair != null else "Click a tile to place it")
	_banner_line.visible = not _banner_line.text.is_empty()
	_banner.reset_size()


func _ready() -> void:
	_reserve_prompt()


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED and is_inside_tree():
		_reserve_prompt()


func _process(_delta: float) -> void:
	if _player == null or _clock_seat < 0:
		return
	var clocks := _player.clocks()
	var remaining := clocks.remaining_ms(_clock_seat)
	_clock_bar.show_time(remaining, clocks.total_ms(_clock_seat))
	_clock_label.text = TurnClocks.format(remaining) if remaining >= 0 else ""
	_clock_label.theme_type_variation = &"DangerLabel" if clocks.is_urgent(_clock_seat) else &"SmallLabel"


func _reserve_prompt() -> void:
	_prompt.custom_minimum_size.y = (_prompt.get_line_height() + _prompt.get_theme_constant("line_spacing")) * PROMPT_LINES


## Where the status cards start: right under the turn card.
func cards_top() -> float:
	return MARGIN + turn_card.get_combined_minimum_size().y + GAP


func bind(event_player: EventPlayer, seat_names: SeatNames) -> void:
	_player = event_player
	_names = seat_names
	_player.committed.connect(_queue_refresh)
	_player.event_started.connect(_on_event_started)
	_player.turn_cue.connect(_on_turn_cue)
	tide_strip.bind(_player, _names)
	_refresh()


## The own turn started: sweep "Your turn" in (a new duty needs no banner; its toast and chime are enough).
func _on_turn_cue(kind: StringName) -> void:
	if kind == &"turn" and _player.animated():
		_sweep.announce("Your turn", turn_card.global_position + turn_card.size / 2.0)


## How often the "Your turn" banner played, for tests.
func sweeps() -> int:
	return _sweep.plays


func show_names(seat_names: SeatNames) -> void:
	_names = seat_names
	tide_strip.show_names(seat_names)
	_queue_refresh()


## The build kind the `Hud` armed (an action variant), null when none.
func set_armed(script: Script) -> void:
	_armed = script
	_refresh()


## A message for the player that is not an event (a refused action, news from a while away).
func notify(text: String, kind: StringName = &"info") -> void:
	# Events have their own contact sounds; a plain note gets a soft tick (refusals sound `sfx_error` elsewhere).
	if kind == &"info" and _player != null:
		_player.play_sound(&"sfx_status_tick")
	_push(text, kind)


func prompt_text() -> String:
	return _prompt.text


func turn_text() -> String:
	return _who.text if _phase.text.is_empty() else "%s - %s" % [_who.text, _phase.text]


## The texts of the messages that are not on their way out, oldest first; none while the strip is hidden.
func message_texts() -> Array[String]:
	var texts: Array[String] = []
	if not _messages.visible:
		return texts
	for message in _messages.get_children():
		if not message.is_queued_for_deletion():
			var parts: Array[String] = []
			for label in message.find_children("*", "Label", true, false):
				parts.append((label as Label).text)
			texts.append(" ".join(parts))
	return texts


func _on_event_started(event: SiEvent) -> void:
	if TideText.is_tide(_player.shown_view) and _take_tide_roll_event(event):
		return
	var text := HudText.event_message(event, _player.shown_view, _names)
	if not text.is_empty():
		_push(text, &"info")


## In the mode the roll is one toast: the dice, the event die and what the event die did. The dice wait for the event die
## that follows them; the later events of the roll fill in the outcome. True when the event was part of that toast.
func _take_tide_roll_event(event: SiEvent) -> bool:
	if event is SiEventDiceRolled:
		var rolled := event as SiEventDiceRolled
		_roll_dice = [rolled.first, rolled.second]
		_roll_parts = [_seven_part(rolled)]
		_roll_label = null
		return true
	if event is SiEventEventDieRolled:
		_push_roll(event as SiEventEventDieRolled)
		return true
	if not is_instance_valid(_roll_label):
		return false
	if event is SiEventTideRose:
		_roll_parts[1] = "Tide rises to %d" % (event as SiEventTideRose).gauge
	elif event is SiEventProgressCardDrawn:
		_roll_drawers.append(_names.subject((event as SiEventProgressCardDrawn).seat))
		_roll_parts[1] = "%s: %s draw%s a card" % [_roll_face, " and ".join(_roll_drawers), "s" if _roll_drawers.size() == 1 and _roll_drawers[0] != "You" else ""]
	else:
		_roll_label = null
		return false
	_roll_label.text = "  |  ".join(_roll_parts.filter(func(part: String) -> bool: return not part.is_empty()))
	return true


func _seven_part(rolled: SiEventDiceRolled) -> String:
	return HudText.event_message(rolled, _player.shown_view, _names) if rolled.first + rolled.second == 7 else ""


func _push_roll(rolled: SiEventEventDieRolled) -> void:
	_roll_face = rolled.face
	_roll_drawers = []
	var outcome := "Tide rises" if rolled.face == SiDieFace.TIDE else "%s: nobody qualifies" % rolled.face
	_roll_parts.append(outcome)
	var card := UiCard.new(Vector4(14.0, 8.0, 14.0, 9.0))
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row := HudUi.hbox(8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	var who := HudUi.label("%s rolled" % _names.subject(rolled.seat), &"SmallLabel")
	who.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(who)
	# The faces are bound by value: a later roll must not repaint the dice of a toast that is still showing.
	row.add_child(TideCanvas.new(Vector2(112.0, 34.0), _paint_roll.bind(_roll_dice[0], _roll_dice[1], rolled.face)))
	_roll_label = HudUi.label("  |  ".join(_roll_parts.filter(func(part: String) -> bool: return not part.is_empty())), &"SmallLabel")
	_roll_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_roll_label.custom_minimum_size = Vector2(MESSAGE_WIDTH - 120.0, 0.0)
	_roll_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_roll_label)
	card.add_content(row)
	_show(card)


func _paint_roll(item: TideCanvas, first: int, second: int, face: String) -> void:
	TideCanvas.die_face(item, Rect2(0.0, 1.0, 32.0, 32.0), first)
	TideCanvas.die_face(item, Rect2(38.0, 1.0, 32.0, 32.0), second)
	TideCanvas.event_face(item, Rect2(76.0, -1.0, 36.0, 36.0), face)


func _queue_refresh() -> void:
	if _refresh_queued:
		return
	_refresh_queued = true
	_refresh.call_deferred()


func _refresh() -> void:
	_refresh_queued = false
	var view := _player.shown_view
	var finished := _player.is_finished()
	# During a seven the seat on the move is not the one the game waits for; a discard owed by this seat is its own.
	var own_discard := view.phase is SiPhaseDiscard and HudText.pending_seats(view).has(_player.seat)
	_chip.seat = _player.seat if own_discard else view.current
	_chip.visible = not finished
	if own_discard:
		_who.text = "Your discard"
		_phase.text = ""
	elif finished:
		_who.text = "Game over"
		_phase.text = ""
	else:
		_who.text = _turn_title(view)
		_phase.text = HudText.turn_phase_name(view)
	_show_build_clock(view, finished)
	back_button.visible = finished
	_show_banner(view)
	_prompt.text = _result_line(view) if finished else HudText.prompt_line(_player, _names, _armed)


func _turn_title(view: SiPlayerView) -> String:
	var mine := _player.is_my_turn()
	if view.partner_turn:
		return "Your build turn" if mine else "%s builds" % _names.name_of(view.current)
	return "Your turn" if mine else _names.name_of(view.current)


## The clock row stands for the own build turn only; at 5 and 6 seats it keeps its room the rest of the time.
func _show_build_clock(view: SiPlayerView, finished: bool) -> void:
	var paired := view.players.size() >= HudText.PAIRED_TURN_SEATS
	var own_build := view.partner_turn and _player.is_my_turn() and not finished
	_clock_row.visible = paired
	_clock_row.modulate.a = 1.0 if own_build else 0.0
	_clock_seat = view.current if own_build else -1
	if not own_build:
		_clock_label.text = ""


func _result_line(view: SiPlayerView) -> String:
	var winner := (view.phase as SiPhaseFinished).winner
	var who := "You win" if winner == _names.own_seat else "%s wins" % _names.name_of(winner)
	return "%s with %d points" % [who, view.players[winner].points]


func _push(text: String, kind: StringName) -> void:
	_show(_build(text, kind))


func _show(message: Control) -> void:
	_messages.add_child(message)
	# Dropped at once: a message that only fades stays a child, and the limit must hold within this call.
	while _messages.get_child_count() > MAX_VISIBLE:
		var oldest := _messages.get_child(0)
		_messages.remove_child(oldest)
		oldest.queue_free()
	if _fades():
		message.modulate.a = 0.0
		message.create_tween().tween_property(message, "modulate:a", 1.0, _fade_seconds())
	get_tree().create_timer(hold_seconds).timeout.connect(_remove.bind(message))


func _build(text: String, kind: StringName) -> PanelContainer:
	var message := UiCard.new()
	message.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var label := HudUi.label(text, &"DangerLabel" if kind == &"error" else &"SmallLabel")
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size = Vector2(MESSAGE_WIDTH, 0.0)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	message.add_content(label)
	return message


## Untyped: the timer of a message that was dropped for the limit fires with an instance that is already freed.
func _remove(message: Variant) -> void:
	if not is_instance_valid(message) or (message as Control).is_queued_for_deletion():
		return
	var shown := message as Control
	if not _fades():
		shown.queue_free()
		return
	var fade := shown.create_tween()
	fade.tween_property(shown, "modulate:a", 0.0, _fade_seconds())
	fade.tween_callback(shown.queue_free)


func _fades() -> bool:
	return _player != null and _player.animated()


## The fade runs at the speed setting, as the motion does.
func _fade_seconds() -> float:
	return FADE_SECONDS / maxf(_player.speed_factor, 0.1)
