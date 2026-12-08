class_name TideButtons
extends VBoxContainer
## The buttons of the Tide and Watchfires mode beside the turn button: "Tracks" and "Cards" (with the hand count) always,
## and the four piece actions (watchfire, light, promote, wall) each only while its action is legal. The piece buttons only
## arm their kind (`arm_requested`); the `Hud` owns the armed kind and the board picks the corner, as for the rack rows.

signal tracks_requested
signal cards_requested
signal arm_requested(kind: Script)

const GAP := float(UiSpacing.GAP)
const BUTTON_SIZE := Vector2(104.0, 40.0)
static var _piece_kinds: Array = [
	[SiActionBuildWatchfire, "Watchfire", "Build a torch on a free corner next to your road: 1 sheep and 1 ore"],
	[SiActionLightWatchfire, "Light", "Light a watchfire for 1 wheat; a lit one defends and can act next turn"],
	[SiActionRaiseWatchfire, "Promote", "Raise a watchfire one rank: 1 sheep and 1 ore (rank 3 needs Lamplighters 3)"],
	[SiActionBuildWall, "Wall", "Wall one of your cities for 2 clay: +2 to your discard limit"],
]

var _player: EventPlayer = null
var _legal: HudLegal = null
var _armed: Script = null
## Whether the game is in the mode; the column also hides while a panel stands over it (`covered`).
var _in_mode := false
var covered := false:
	set(value):
		covered = value
		visible = _in_mode and not covered
var _tracks := HudUi.button("Tracks", tracks_requested.emit, &"SecondaryButton")
var _cards := HudUi.button("Cards", cards_requested.emit, &"SecondaryButton")
## Two columns under Tracks and Cards: four pieces in a row would run off the right edge of the window.
var _pieces := GridContainer.new()
var _piece_buttons: Array[Button] = []


func _init() -> void:
	name = &"TideButtons"
	add_theme_constant_override("separation", int(GAP))
	visible = false
	var top := HudUi.hbox(int(GAP))
	for button: Button in [_tracks, _cards]:
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = BUTTON_SIZE
		top.add_child(button)
	_tracks.name = "TracksButton"
	_cards.name = "CardsButton"
	_tracks.tooltip_text = "The three city tracks and their landmarks"
	_pieces.columns = 2
	_pieces.add_theme_constant_override("h_separation", int(GAP))
	_pieces.add_theme_constant_override("v_separation", int(GAP))
	for piece: Array in _piece_kinds:
		var button := HudUi.button(piece[1], _arm.bind(piece[0]), &"SecondaryButton")
		button.name = "%sButton" % piece[1]
		button.toggle_mode = true
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = BUTTON_SIZE
		button.tooltip_text = piece[2]
		button.set_meta(&"kind", piece[0])
		_piece_buttons.append(button)
		_pieces.add_child(button)
	add_child(top)
	add_child(_pieces)


func bind(event_player: EventPlayer) -> void:
	_player = event_player
	_legal = HudLegal.new(_player)
	_player.committed.connect(refresh)
	refresh()


## The kind the `Hud` armed (an action variant), null when none: its button shows pressed.
func set_armed(script: Script) -> void:
	_armed = script
	refresh()


func refresh() -> void:
	var view := _player.shown_view
	_in_mode = TideText.is_tide(view)
	visible = _in_mode and not covered
	if not _in_mode:
		return
	var count := TideText.own_progress_cards(view).size()
	_cards.text = "Cards %d" % count if count > 0 else "Cards"
	_cards.tooltip_text = "Your progress cards: %d of %d" % [count, TideText.MAX_CARDS_IN_HAND]
	var main := view.phase is SiPhaseMain
	var any := false
	for button in _piece_buttons:
		var kind: Script = button.get_meta(&"kind")
		button.visible = main and _legal.has(kind)
		button.set_pressed_no_signal(button.visible and kind == _armed)
		any = any or button.visible
	_pieces.visible = any
	reset_size()


## The rectangle the column takes when shown, also while it is hidden under a panel.
func column_rect() -> Rect2:
	return Rect2(global_position, get_combined_minimum_size())


## Hides the column while the frame of one of `panels` (a visible `UiFrame` child) stands within a gap of it.
func hide_under(panels: Array[Control]) -> void:
	var column := column_rect().grow(GAP)
	for panel in panels:
		if not panel.is_visible_in_tree():
			continue
		for child in panel.get_children():
			if child is UiFrame and (child as Control).visible and (child as Control).get_global_rect().intersects(column):
				covered = true
				return
	covered = false


func tracks_button() -> Button:
	return _tracks


func cards_button() -> Button:
	return _cards


func piece_button(kind: Script) -> Button:
	for button in _piece_buttons:
		if button.get_meta(&"kind") == kind:
			return button
	return null


## Stands the column beside the turn button, level with its middle: right of it, else left of it (at six seats the tray
## stands further right), else left of it and above, where the bank and the hand are not. `tray_pixel` is the tray's front
## edge and `avoid` the rectangles of the bank, hand and supply in the same pixels. The first place inside the window and
## clear of `avoid` wins; none clear keeps the last.
func dock(tray_pixel: Vector2, avoid: Array[Rect2] = []) -> void:
	if not _in_mode or not is_finite(tray_pixel.x) or not is_finite(tray_pixel.y):
		return
	var reach := TableTurnButton.ROLL_SIZE.x / 2.0 + GAP
	var window := get_viewport_rect()
	var column := get_combined_minimum_size()
	var level := tray_pixel.y + TableTurnButton.GAP
	var lowest := window.end.y - column.y - GAP
	var candidates: Array[Vector2] = [
		Vector2(tray_pixel.x + reach, minf(level, lowest)),
		Vector2(tray_pixel.x - reach - column.x, minf(level, lowest)),
		Vector2(tray_pixel.x - reach - column.x, minf(tray_pixel.y - column.y, lowest)),
	]
	for candidate in candidates:
		position = Vector2(maxf(candidate.x, 0.0), maxf(candidate.y, 0.0)).round()
		if _clear(avoid, window, column):
			return


func _clear(avoid: Array[Rect2], window: Rect2, column: Vector2) -> bool:
	var rect := Rect2(position, column)
	if not window.encloses(rect):
		return false
	for fixture in avoid:
		if fixture.intersects(rect):
			return false
	return true


func _arm(kind: Script) -> void:
	arm_requested.emit(kind)
	refresh.call_deferred()
