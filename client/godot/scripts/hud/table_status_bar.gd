class_name TableStatusBar
extends VBoxContainer
## The slim bar at the top of the 3D table: whose turn in which phase with the seat's colour, the prompt of the shown
## view, and below it a short queue of messages for what just happened (a roll, a seven, an award, a refused action)
## that fade in when the event starts and out after `hold_seconds`. Reads only the `EventPlayer`.

const MARGIN := 12.0
## The bar and the row of messages under it; the table fits its island below `RESERVED_HEIGHT`.
const BAR_HEIGHT := 44.0
const MESSAGE_HEIGHT := 48.0
const MESSAGE_WIDTH := 320.0
const GAP := 6.0
const RESERVED_HEIGHT := MARGIN + BAR_HEIGHT + GAP + MESSAGE_HEIGHT
const MAX_VISIBLE := 3
const HOLD_SECONDS := 2.6
const FADE_SECONDS := 0.25
const EDGE_COLORS := {&"error": Color("#C8372D"), &"info": Color("#6B5A45")}

## How long a message stands before it fades out.
var hold_seconds := HOLD_SECONDS

var _player: EventPlayer = null
var _names := SeatNames.new()
var _armed: Script = null
var _bar := HudUi.panel(&"TopBarPanel")
var _chip := HudSeatChip.new(0, 22.0)
var _turn := HudUi.label("", &"CreamCountLabel")
var _prompt := HudUi.label("", &"CreamLabel")
var _messages := HBoxContainer.new()
var _message_area := MarginContainer.new()
var _refresh_queued := false


func _init() -> void:
	name = "TableStatusBar"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", int(GAP))
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar.custom_minimum_size = Vector2(0.0, BAR_HEIGHT)
	var row := HudUi.hbox(10)
	row.add_child(_chip)
	row.add_child(_turn)
	_prompt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt.clip_text = true
	row.add_child(_prompt)
	_bar.add_child(row)
	add_child(_bar)
	_messages.custom_minimum_size = Vector2(0.0, MESSAGE_HEIGHT)
	_messages.alignment = BoxContainer.ALIGNMENT_CENTER
	_messages.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_messages.add_theme_constant_override("separation", 8)
	# The messages stand right of the status cards, which hang from the bar down the left edge.
	_message_area.add_theme_constant_override("margin_left", int(PlayerStatusCard.WIDTH + MARGIN))
	_message_area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_message_area.add_child(_messages)
	add_child(_message_area)


func bind(event_player: EventPlayer, seat_names: SeatNames) -> void:
	_player = event_player
	_names = seat_names
	_player.committed.connect(_queue_refresh)
	_player.event_started.connect(_on_event_started)
	_refresh()


func show_names(seat_names: SeatNames) -> void:
	_names = seat_names
	_queue_refresh()


## The build kind the 2D HUD armed (an action variant), null when none.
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
	return _turn.text


## The texts of the messages that are not on their way out, oldest first.
func message_texts() -> Array[String]:
	var texts: Array[String] = []
	for message in _messages.get_children():
		if not message.is_queued_for_deletion():
			texts.append((message.get_child(0) as Label).text)
	return texts


func _on_event_started(event: SiEvent) -> void:
	var text := HudText.event_message(event, _player.shown_view, _names)
	if not text.is_empty():
		_push(text, &"info")


func _queue_refresh() -> void:
	if _refresh_queued:
		return
	_refresh_queued = true
	_refresh.call_deferred()


func _refresh() -> void:
	_refresh_queued = false
	var view := _player.shown_view
	var finished := _player.is_finished()
	_chip.seat = view.current
	_chip.visible = not finished
	if finished:
		_turn.text = "Game over"
	else:
		var who := "your turn" if _player.is_my_turn() else _names.name_of(view.current)
		_turn.text = "%s - %s" % [who, HudText.phase_name(view.phase)]
	_prompt.text = HudText.prompt_line(_player, _names, _armed)
	var edged := _bar.get_theme_stylebox("panel").duplicate() as StyleBoxFlat
	if edged == null:
		return
	edged.border_width_bottom = 4
	edged.border_color = Palette.TABLE_PANEL_BORDER if finished else Palette.seat_color(view.current)
	_bar.add_theme_stylebox_override("panel", edged)


func _push(text: String, kind: StringName) -> void:
	var message := _build(text, kind)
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
	var message := HudUi.panel(&"SeatPanel")
	message.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var edged := message.get_theme_stylebox("panel").duplicate() as StyleBoxFlat
	if edged != null:
		edged.border_width_left = 6
		edged.border_color = EDGE_COLORS.get(kind, EDGE_COLORS[&"info"])
		message.add_theme_stylebox_override("panel", edged)
	var label := HudUi.label(text)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size = Vector2(MESSAGE_WIDTH, 0.0)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	message.add_child(label)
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
