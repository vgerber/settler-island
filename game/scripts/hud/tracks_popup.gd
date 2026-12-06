class_name TracksPopup
extends HudCardPopup
## The three city-improvement tracks as ladders: levels 1 to 5 with their cost in commodities, the perk of level 3, the
## landmark of level 4 and 5, the holder of each landmark and the level every other seat has reached. Under each ladder
## the raise button sends `RaiseTrack` and says why it cannot when it cannot. Reads the shown view and the legal actions.

const COLUMN_WIDTH := 232.0
const HEADER_HEIGHT := 52.0
const LANDMARK_TOP := 58.0
const LADDER_TOP := 94.0
const RUNG_HEIGHT := 42.0
const RUNG_STEP := 46.0

var _player: EventPlayer = null
var _names := SeatNames.new()
var _columns: Array[TideCanvas] = []
var _raise_buttons: Array[Button] = []
var _reasons: Array[Label] = []


func _init() -> void:
	super("City tracks")
	name = "TracksPopup"
	note("You raise a track with its commodity; level 4 [b]claims a landmark city[/b]")
	var row := HudUi.hbox(UiSpacing.SPACE_M)
	body.add_child(row)
	for index in SiTrack.VALUES.size():
		row.add_child(_build_column(index))


func bind(event_player: EventPlayer, seat_names: SeatNames) -> void:
	_player = event_player
	_names = seat_names
	_player.committed.connect(refresh)
	refresh()


func show_names(seat_names: SeatNames) -> void:
	_names = seat_names
	refresh()


func raise_button(track: String) -> Button:
	return _raise_buttons[SiTrack.VALUES.find(track)]


func reason_text(track: String) -> String:
	return _reasons[SiTrack.VALUES.find(track)].text


func _build_column(index: int) -> VBoxContainer:
	var column := HudUi.vbox(UiSpacing.GAP)
	var ladder := TideCanvas.new(Vector2(COLUMN_WIDTH, LADDER_TOP + 5.0 * RUNG_STEP - 4.0), _paint_column.bind(index))
	_columns.append(ladder)
	column.add_child(ladder)
	var raise := HudUi.button("", _raise.bind(index), &"PrimaryButton")
	raise.name = "Raise%s" % SiTrack.VALUES[index]
	_raise_buttons.append(raise)
	column.add_child(raise)
	var reason := HudUi.label("", &"WellNote")
	reason.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	reason.custom_minimum_size.x = COLUMN_WIDTH
	reason.name = "Reason%s" % SiTrack.VALUES[index]
	_reasons.append(reason)
	column.add_child(reason)
	return column


func refresh() -> void:
	if _player == null or _player.shown_view == null:
		return
	var view := _player.shown_view
	for index in SiTrack.VALUES.size():
		_columns[index].queue_redraw()
		_show_raise(index, view)


func _own_level(view: SiPlayerView, index: int) -> int:
	return TideText.levels_of(view.players[_player.seat])[index]


func _show_raise(index: int, view: SiPlayerView) -> void:
	var track: String = SiTrack.VALUES[index]
	var level := _own_level(view, index)
	var button := _raise_buttons[index]
	var action := _raise_action(track)
	button.visible = level < TideText.MAX_LEVEL
	button.text = "Raise %s to %d" % [track, level + 1]
	button.disabled = action == null
	_reasons[index].text = "" if action != null else _why_not(index, view, level)


func _why_not(index: int, view: SiPlayerView, level: int) -> String:
	var commodity := TideText.commodity_of(SiTrack.VALUES[index])
	var cost := level + 1
	if level >= TideText.MAX_LEVEL:
		return "The top of the track."
	var held := TideText.own_commodities(view)[commodity]
	if held < cost:
		return "Level %d costs %d %s; you have %d." % [cost, cost, TideText.commodity_name(commodity), held]
	if not _player.is_my_turn():
		return "Tracks are raised in your own turn."
	return "Build a city first: a seat without one cannot raise a track."


func _raise_action(track: String) -> SiActionRaiseTrack:
	for action in _player.legal_of(SiActionRaiseTrack):
		if (action as SiActionRaiseTrack).track == track:
			return action as SiActionRaiseTrack
	return null


func _raise(index: int) -> void:
	var action := _raise_action(SiTrack.VALUES[index])
	if action != null:
		_player.act(action)


func _paint_column(item: TideCanvas, index: int) -> void:
	var view := _player.shown_view
	if view == null or view.own == null:
		return
	var track: String = SiTrack.VALUES[index]
	var colour := TideGlyphs.track_color(index)
	var level := _own_level(view, index)
	_paint_header(item, index, colour, TideText.own_commodities(view)[TideText.commodity_of(track)])
	_paint_landmark(item, track, view)
	for step in 5:
		_paint_rung(item, index, 5 - step, LADDER_TOP + step * RUNG_STEP, level, view)


func _paint_header(item: TideCanvas, index: int, colour: Color, have: int) -> void:
	var track: String = SiTrack.VALUES[index]
	var ink := TideGlyphs.on_color(colour)
	TideCanvas.rounded(item, Rect2(0, 0, COLUMN_WIDTH, HEADER_HEIGHT), colour, Palette.WALNUT_DARK, 1, 8)
	TideCanvas.disc(item, Vector2(28, 26), 19, TideGlyphs.pale(colour, 0.8), Palette.OUTLINE, 1.5)
	TideGlyphs.draw(item, TideGlyphs.TRACK_GLYPHS[index], Vector2(28, 26), 26, Palette.INK)
	TideCanvas.text(item, track, Vector2(54, 24), 18, ink, TideCanvas.SERIF)
	TideCanvas.text(item, "needs %s" % TideText.commodity_name(TideText.commodity_of(track)), Vector2(54, 42), 12, ink)
	TideCanvas.rounded(item, Rect2(COLUMN_WIDTH - 58, 12, 50, 28), TideGlyphs.pale(colour, 0.85), Palette.OUTLINE, 1, 14)
	TideGlyphs.draw(item, TideGlyphs.COMMODITY_GLYPHS[TideText.commodity_of(track)], Vector2(COLUMN_WIDTH - 42, 26), 17, Palette.INK)
	TideCanvas.text(item, str(have), Vector2(COLUMN_WIDTH - 32, 32), 15, Palette.INK, TideCanvas.SERIF)


func _paint_landmark(item: TideCanvas, track: String, view: SiPlayerView) -> void:
	var landmark := TideText.landmark_of(view, track)
	TideCanvas.rounded(item, Rect2(0, LANDMARK_TOP, COLUMN_WIDTH, 28), Palette.WELL, Palette.WELL_BORDER, 1, 6)
	TideGlyphs.draw(item, "star", Vector2(16, LANDMARK_TOP + 14), 15, Palette.BRASS_DARK)
	TideCanvas.text(item, TideText.LANDMARK_NAMES[track], Vector2(30, LANDMARK_TOP + 19), 13, Palette.INK, TideCanvas.SANS_BOLD)
	if landmark == null:
		TideCanvas.text(item, "free", Vector2(COLUMN_WIDTH - 54, LANDMARK_TOP + 19), 12, Palette.INK_MUTED)
		return
	TideCanvas.seat_dot(item, Vector2(COLUMN_WIDTH - 64, LANDMARK_TOP + 14), landmark.seat, 6.0)
	TideCanvas.text(item, _names.name_of(landmark.seat), Vector2(COLUMN_WIDTH - 54, LANDMARK_TOP + 19), 12, Palette.INK_MUTED, TideCanvas.SANS, 50.0)


func _paint_rung(item: TideCanvas, index: int, rung: int, top: float, level: int, view: SiPlayerView) -> void:
	var colour := TideGlyphs.track_color(index)
	var done := rung <= level
	var next := rung == level + 1
	var fill := Palette.PAPER_LIGHT if next else (TideGlyphs.pale(colour, 0.84) if done else Palette.WELL_FAINT)
	var edge := Palette.BRASS_DARK if next else (colour if done else Palette.WELL_BORDER)
	TideCanvas.rounded(item, Rect2(0, top, COLUMN_WIDTH, RUNG_HEIGHT), fill, edge, 3 if next else 1, 7)
	TideCanvas.disc(item, Vector2(22, top + 21), 13, colour if done else Palette.WELL, Palette.OUTLINE if done else Palette.WELL_BORDER, 1.5)
	if done:
		TideGlyphs.draw(item, "check", Vector2(22, top + 21), 15, TideGlyphs.on_color(colour))
	else:
		TideCanvas.text(item, str(rung), Vector2(9, top + 27), 15, Palette.INK_MUTED, TideCanvas.SERIF, 26.0, HORIZONTAL_ALIGNMENT_CENTER)
	for pip in rung:
		TideCanvas.rounded(item, Rect2(44 + pip * 12.0, top + 7, 10, 14), TideGlyphs.pale(colour, 0.45), Palette.OUTLINE, 1, 2)
	var perk := _perk(index, rung)
	if rung >= TideText.LANDMARK_LEVEL:
		TideGlyphs.draw(item, "star", Vector2(COLUMN_WIDTH - 18, top + 14), 14, Palette.BRASS_DARK)
	if not perk.is_empty():
		TideCanvas.text(item, perk, Vector2(44, top + 36), 11, Palette.INK_MUTED, TideCanvas.SANS, COLUMN_WIDTH - 70.0)
	_paint_others(item, rung, top, view)


func _perk(index: int, rung: int) -> String:
	if rung == TideText.PERK_LEVEL:
		return TideText.PERKS[SiTrack.VALUES[index]]
	if rung == TideText.LANDMARK_LEVEL:
		return "Landmark, +2 points"
	if rung == TideText.MAX_LEVEL:
		return "Takes the landmark"
	return ""


## A dot per other seat on the highest rung it has reached.
func _paint_others(item: TideCanvas, rung: int, top: float, view: SiPlayerView) -> void:
	var track_index := _columns.find(item)
	var x := COLUMN_WIDTH - 22.0
	for seat in view.players.size():
		if seat == _player.seat or TideText.levels_of(view.players[seat])[track_index] != rung:
			continue
		TideCanvas.seat_dot(item, Vector2(x, top + 28), seat, 5.5)
		x -= 14.0
