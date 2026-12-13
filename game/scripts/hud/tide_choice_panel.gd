class_name TideChoicePanel
extends Control
## The forced choices of the mode, as one docked panel of tiles over the hand tray: a city to give up to the tide
## (`Flooding`, a landmark city stands locked), a city for a landmark (`PlaceLandmark`), a corner for a watchfire pushed
## off its place (`Displaced`), a deck to draw from (`ChooseProgressDeck`) and a progress card to give back above the
## hand limit (`DiscardProgress`). Every tile sends one of the legal actions; the panel shows nothing when none is legal.

const TILE_WIDTH := 190.0
const TILE_GAP := float(UiSpacing.GAP)
## Tiles per row: a relocation can offer a dozen corners, which a single row would push out of the window.
const TILES_PER_ROW := 4
## Rows shown at once; more tiles scroll, so a long list never pushes the panel's title out of the window.
const VISIBLE_ROWS := 3

var table_area := Rect2()
var tray_top := Callable()

var _player: EventPlayer = null
var _names := SeatNames.new()
var _frame := UiFrame.create("")
var _tiles := HFlowContainer.new()
var _scroll := ScrollContainer.new()
var _line := HudUi.label("", &"WellNote")
var _kind := ""


func _init() -> void:
	add_to_group(PanelDock.GROUP)
	name = "TideChoicePanel"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false
	_tiles.add_theme_constant_override("h_separation", int(TILE_GAP))
	_tiles.add_theme_constant_override("v_separation", int(TILE_GAP))
	_tiles.custom_minimum_size.x = TILES_PER_ROW * TILE_WIDTH + (TILES_PER_ROW - 1) * TILE_GAP
	_scroll.custom_minimum_size.x = _tiles.custom_minimum_size.x
	_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_line.custom_minimum_size.x = 420.0
	_frame.body.add_child(_line)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.add_child(_tiles)
	_frame.body.add_child(_scroll)
	_frame.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_frame)
	_frame.name = "Frame"
	_tiles.name = "Tiles"
	resized.connect(_place)


func bind(event_player: EventPlayer, seat_names: SeatNames) -> void:
	_player = event_player
	_names = seat_names
	_player.committed.connect(refresh)
	refresh()


func show_names(seat_names: SeatNames) -> void:
	_names = seat_names
	refresh()


func dock(area: Rect2) -> void:
	table_area = area
	_place()


## Which choice is open: "flood", "landmark", "displaced", "deck", "discard" or empty.
func kind() -> String:
	return _kind


func tiles() -> Array[ChoiceTile]:
	var found: Array[ChoiceTile] = []
	for tile in _tiles.get_children():
		found.append(tile as ChoiceTile)
	return found


func refresh() -> void:
	if _player == null or _player.shown_view == null:
		return
	_kind = _open_kind()
	visible = not _kind.is_empty()
	if not visible:
		return
	HudUi.clear(_tiles)
	var view := _player.shown_view
	match _kind:
		"flood":
			_show_flood(view)
		"landmark":
			_show_landmark(view)
		"displaced":
			_show_displaced(view)
		"deck":
			_show_decks(view)
		"discard":
			_show_discard(view)
	_fit_rows()
	_place()


## The scroll shows up to `VISIBLE_ROWS` rows of tiles and all of them when there are fewer.
func _fit_rows() -> void:
	var tiles := _tiles.get_children()
	var rows := ceili(tiles.size() / float(TILES_PER_ROW))
	var tile_height := 0.0 if tiles.is_empty() else (tiles[0] as Control).get_combined_minimum_size().y
	_scroll.custom_minimum_size.y = minf(rows, VISIBLE_ROWS) * tile_height + (minf(rows, VISIBLE_ROWS) - 1.0) * TILE_GAP


func _open_kind() -> String:
	var kinds := {"flood": SiActionFloodCity, "landmark": SiActionPlaceLandmark, "displaced": SiActionMoveWatchfire, "deck": SiActionChooseProgressDeck, "discard": SiActionDiscardProgress}
	for kind: String in kinds:
		if not _player.legal_of(kinds[kind]).is_empty():
			# A watchfire move in the Main phase is picked on the board; only a displaced one is chosen here.
			if kind == "displaced" and not _player.shown_view.phase is SiPhaseDisplaced:
				continue
			return kind
	return ""


func _show_flood(view: SiPlayerView) -> void:
	_frame.set_title("Choose a city to give up")
	_frame.note("The tide is breaching: it turns back into a settlement")
	_line.text = "A city with a landmark can never be lost."
	for action in _player.legal_of(SiActionFloodCity):
		var corner := (action as SiActionFloodCity).corner
		var walled := TideText.walled(view, corner)
		_add_tile("City %s" % TideText.corner_name(view, corner), "lose it%s" % (", and its wall" if walled else ""), ChoiceTile.State.NORMAL, action)
	for corner in _protected_cities(view):
		var landmark: String = TideText.landmark_track_at(view, corner)
		_add_tile(TideText.LANDMARK_NAMES[landmark], "protected", ChoiceTile.State.UNAVAILABLE, null)


## The own cities that carry a landmark: shown locked next to the cities that can be lost.
func _protected_cities(view: SiPlayerView) -> Array[int]:
	var found: Array[int] = []
	for track in SiTrack.VALUES:
		var landmark := TideText.landmark_of(view, track)
		if landmark != null and landmark.seat == _player.seat and landmark.corner != null:
			found.append(int(landmark.corner))
	return found


func _show_landmark(view: SiPlayerView) -> void:
	var track := (view.phase as SiPhasePlaceLandmark).track
	_frame.set_title("Choose a city for the %s" % TideText.LANDMARK_NAMES.get(track, "landmark"))
	_frame.note("It is protected from the tide and earns +2 points")
	_line.text = ""
	for action in _player.legal_of(SiActionPlaceLandmark):
		var corner := (action as SiActionPlaceLandmark).corner
		_add_tile("City %s" % TideText.corner_name(view, corner), "gets the landmark", ChoiceTile.State.READY, action)


func _show_displaced(view: SiPlayerView) -> void:
	_frame.set_title("Your watchfire was pushed off")
	_frame.note("Put it on a free corner next to your roads")
	_line.text = ""
	for action in _player.legal_of(SiActionMoveWatchfire):
		var corner := (action as SiActionMoveWatchfire).to
		_add_tile("Corner %s" % TideText.corner_name(view, corner), "move it here", ChoiceTile.State.NORMAL, action)


func _show_decks(view: SiPlayerView) -> void:
	_frame.set_title("Draw a progress card")
	_frame.note("The tide was held and you share the best defence")
	_line.text = ""
	for action in _player.legal_of(SiActionChooseProgressDeck):
		var track := (action as SiActionChooseProgressDeck).track
		var index := TideText.track_index(track)
		var left: int = view.tide.progress_decks_left[index] if index < view.tide.progress_decks_left.size() else 0
		var tile := _add_tile(track, "%d cards left" % left, ChoiceTile.State.NORMAL, action)
		tile.avatar.disc_color = TideGlyphs.track_color(index)
		tile.avatar.queue_redraw()


func _show_discard(_view: SiPlayerView) -> void:
	_frame.set_title("Give back a progress card")
	_frame.note("You may keep %d; the card goes under its deck" % TideText.MAX_CARDS_IN_HAND)
	_line.text = ""
	for action in _player.legal_of(SiActionDiscardProgress):
		var card := (action as SiActionDiscardProgress).card
		var tile := _add_tile(ProgressCardText.title(card), "%s, %s" % [ProgressCardText.deck(card), ProgressCardText.timing(card).to_lower()], ChoiceTile.State.NORMAL, action)
		tile.avatar.disc_color = TideGlyphs.track_color(SiTrack.VALUES.find(ProgressCardText.deck(card)))
		tile.avatar.queue_redraw()


func _add_tile(title: String, line: String, state: ChoiceTile.State, action: SiAction) -> ChoiceTile:
	var tile := HudUi.choice_tile(title, line, Palette.seat_color(_player.seat), state, _send.bind(action))
	tile.custom_minimum_size.x = TILE_WIDTH
	tile.disabled = action == null
	_tiles.add_child(tile)
	return tile


func _send(action: SiAction) -> void:
	if action == null:
		return
	visible = false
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
