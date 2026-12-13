class_name PlayerStatusCard
extends UiCard
## One player on the left of the 3D table, as in other games: seat mark and name, victory points as a number, a rank badge,
## cards in hand, development cards, knights, pieces left, the two awards and what the seat is doing now.
## Built once per seat; `show_player` only sets texts.

const HAND_WARNING := 7
const WIDTH := 232.0
## The height of the card at 5 and 6 seats, so six of them and the turn card fit a 720 px window.
const COMPACT_HEIGHT := 65.0
## The slim card keeps the shared left and right edge and trims the height, so six of them fit a 720 px window.
const COMPACT_PADDING := Vector4(UiCard.CARD_PADDING.x, UiSpacing.SPACE_XS / 2.0, UiCard.CARD_PADDING.z, UiSpacing.SPACE_XS)
const POPUP_GAP := 8.0
const LEVELS_WIDTH := 70.0
const TIDE_ROW_HEIGHT := 20.0
const ANSWER_TEXTS := {"waiting": "Waiting", "accepted": "Accepted", "declined": "Declined"}
const ANSWER_PILLS := {"waiting": &"AnswerPillWaiting", "accepted": &"AnswerPillAccepted", "declined": &"AnswerPillDeclined"}

var seat := 0
## The slim card of 5 and 6 seats: the status shares the row of the counts and the awards show only when held.
var compact := false
var _chip: HudSeatChip
var _name_label := HudUi.label("", &"CardName")
var _points_label := HudUi.label("", &"CardPoints")
var _rank := HudUi.label("", &"SmallLabel")
var _rank_badge := PanelContainer.new()
var _hand := HudStatIcon.new("cards")
var _dev := HudStatIcon.new("dev")
var _knights := HudStatIcon.new("knight")
var _road_pieces := HudStatIcon.new("road")
var _town_pieces := HudStatIcon.new("town")
var _city_pieces := HudStatIcon.new("city")
var _ship_pieces := HudStatIcon.new("ship")
var _landfalls := HudStatIcon.new("landfall")
var _army := HudStatIcon.new("knight", false, true)
var _road_award := HudStatIcon.new("roads", false, true)
var _harbour_award := HudStatIcon.new("harbour", false, true)
## The row of the Tide and Watchfires mode: commodities, progress cards, the three track levels, the lit watchfire
## rank, walls and landmarks. Shown only in the mode, in place of the development cards, knights and largest army.
var _tide_row := HudUi.hbox(UiSpacing.SPACE_S)
var _commodities := HudStatIcon.new("bale")
var _progress := HudStatIcon.new("pcard")
var _levels := [0, 0, 0]
var _levels_canvas := TideCanvas.new(Vector2(LEVELS_WIDTH, 18.0), _paint_levels)
var _watch := HudStatIcon.new("flame_solid")
var _walls := HudStatIcon.new("wall")
var _landmarks := HudStatIcon.new("star")
var _status_label := HudUi.label("", &"MutedLabel")
var _hourglass := HudHourglass.new()
## The status text and the clock share one row, so they share one font size and one baseline.
var _clock_label := HudUi.label("", &"CountLabel")
var _clock_bar := HudClockBar.new()
var _clocks: TurnClocks = null
## Only the compact card has one: the tag appears only at 5 and 6 seats.
var _builds_next: BuildsNextTag = null
## Only compact cards get the tab; a node made for a full card would never enter the tree and leak.
var _edge_tab: BrassEdgeTab = null
var _answer_badge := PanelContainer.new()
var _answer_label := HudUi.label("", &"SmallLabel")
## The pieces left, shown beside the card only while the mouse is over it (an always-visible row was noise).
var _pieces_popup := UiCard.new()


func _init(card_seat: int, slim := false) -> void:
	super(COMPACT_PADDING if slim else CARD_PADDING)
	seat = card_seat
	compact = slim
	custom_minimum_size = Vector2(WIDTH, COMPACT_HEIGHT if compact else 0.0)
	_chip = HudSeatChip.new(seat, 20.0 if compact else 24.0)
	_build_rank_badge()
	var column := HudUi.vbox(UiSpacing.SPACE_XS)
	column.add_child(_title_row())
	column.add_child(_counts_row())
	_build_tide_row()
	column.add_child(_tide_row)
	if not compact:
		column.add_child(_status_row())
	column.add_child(_clock_bar)
	if compact:
		_clock_bar.custom_minimum_size.y = 4.0
	add_content(column)
	_build_pieces_popup()
	if compact:
		# A panel container stretches its direct children over the card, so the tab sits in a holder.
		_edge_tab = BrassEdgeTab.new()
		var holder := Control.new()
		holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_edge_tab.position = Vector2(-BrassEdgeTab.OVERHANG, (COMPACT_HEIGHT - BrassEdgeTab.HEIGHT) / 2.0)
		holder.add_child(_edge_tab)
		add_child(holder)
	_name_label.name = &"Name"
	_points_label.name = &"Points"
	_rank.name = &"Rank"
	if compact:
		_name_label.theme_type_variation = &"CardNameCompact"
		_points_label.theme_type_variation = &"CardNameCompact"
	_status_label.name = &"Status"
	_clock_label.name = &"Clock"
	_clock_label.mouse_filter = Control.MOUSE_FILTER_PASS
	for named: Array in [["Commodities", _commodities], ["Progress", _progress], ["Levels", _levels_canvas], ["Watch", _watch], ["Walls", _walls], ["Landmarks", _landmarks], ["TideRow", _tide_row], ["Hand", _hand], ["Dev", _dev], ["Knights", _knights], ["Roads", _road_pieces], ["Towns", _town_pieces], ["Cities", _city_pieces], ["Ships", _ship_pieces], ["Landfalls", _landfalls], ["AwardArmy", _army], ["AwardRoad", _road_award], ["AwardHarbour", _harbour_award]]:
		(named[1] as Node).name = named[0]
	for piece: HudStatIcon in [_road_pieces, _town_pieces, _city_pieces, _ship_pieces, _landfalls]:
		piece.set_tint(Palette.seat_color(seat))
	mouse_filter = Control.MOUSE_FILTER_PASS


## Follows the clock of this seat; the card counts it down every frame.
func bind_clocks(clocks: TurnClocks) -> void:
	_clocks = clocks
	_show_clock()


func _process(_delta: float) -> void:
	_show_clock()
	_pieces_popup_hover()


func _pieces_popup_hover() -> void:
	var hovered := is_visible_in_tree() and get_global_rect().has_point(get_global_mouse_position())
	if hovered == _pieces_popup.visible:
		return
	_pieces_popup.visible = hovered
	_pieces_popup.global_position = global_position + Vector2(size.x + POPUP_GAP, 0.0)


func show_player(player: SiPublicPlayerView, view: SiPlayerView, names: SeatNames, status: String) -> void:
	var bot := " (bot)" if names.is_bot(seat) else ""
	_name_label.text = names.name_of(seat) + bot
	_points_label.text = str(player.points)
	_describe(_points_label, "%d victory points, %d to win" % [player.points, view.points_to_win])
	_show_rank(_rank_of(view), view)
	_hand.show_count(player.resource_count, "Resource cards in hand: %d" % player.resource_count)
	_hand.warn(player.resource_count > HAND_WARNING)
	_dev.show_count(player.development_card_count, "Development cards: %d" % player.development_card_count)
	_knights.show_count(player.knights_played, "Knights played: %d" % player.knights_played)
	_road_pieces.show_count(player.roads_left, "Roads left: %d" % player.roads_left)
	_town_pieces.show_count(player.settlements_left, "Settlements left: %d" % player.settlements_left)
	_city_pieces.show_count(player.cities_left, "Cities left: %d" % player.cities_left)
	_show_award(_army, "Largest army", "3+ knights", view.largest_army)
	_show_tide(player, view)
	_show_pieces_of_the_sea(player, names)
	_road_award.show_kind("route" if names.seafaring else "roads")
	_show_award(_road_award, HudText.road_award_name(names.seafaring), "5+ roads and ships in a row" if names.seafaring else "5+ roads in a row", view.longest_road)
	_show_award(_harbour_award, "Harbour master", "3+ port points, +2 points", view.harbour_master)
	_harbour_award.visible = view.rules.harbour_master and (not compact or _harbour_award.held)
	var answer := HudText.answer_of(view, seat)
	# The badge already says what the seat is doing, and both together do not fit the card.
	_status_label.text = "" if not answer.is_empty() else _status_text(status, names)
	_status_label.visible = not _status_label.text.is_empty()
	_show_answer(answer)


## The brass tag of the seat that builds after the current one.
func show_builds_next(builds_next: bool) -> void:
	if _builds_next != null:
		_builds_next.visible = builds_next
		if _edge_tab != null:
			_edge_tab.visible = builds_next


func _show_clock() -> void:
	var remaining := _clocks.remaining_ms(seat) if _clocks != null else -1
	_clock_bar.show_time(remaining, _clocks.total_ms(seat) if remaining >= 0 else 1)
	_clock_label.visible = remaining >= 0
	# The compact row has no room for the status beside the clock.
	if compact:
		_status_label.visible = remaining < 0 and not _status_label.text.is_empty()
	if remaining < 0:
		return
	_clock_label.text = TurnClocks.format(remaining)
	_clock_label.theme_type_variation = &"DangerLabel" if _clocks.is_urgent(seat) else &"CountLabel"
	var what := "turn" if _clocks.kind_of(seat) == SiClockKind.TURN else "discard"
	_clock_label.tooltip_text = "Time left for the %s" % what


## The active-seat glow and the hourglass of a seat the game waits for.
func mark(active: bool, waiting: bool, bot: bool, breathing: bool) -> void:
	_hourglass.visible = waiting
	HudGlow.apply(self, seat, active, bot, breathing)


## Rank by visible points: ties share the best rank (1, 1, 3, 4).
func _rank_of(view: SiPlayerView) -> int:
	var rank := 1
	for other in view.players.size():
		if view.players[other].points > view.players[seat].points:
			rank += 1
	return rank


func _show_rank(rank: int, view: SiPlayerView) -> void:
	var names := ["1st", "2nd", "3rd", "4th"]
	_rank.text = names[mini(rank, 4) - 1]
	_rank_badge.theme_type_variation = &"RankPill%d" % mini(rank, 4)
	var tied := view.players.filter(func(other: SiPublicPlayerView) -> bool: return other.points == view.players[seat].points).size() > 1
	_rank_badge.tooltip_text = "Rank %d by victory points%s" % [rank, " (tied)" if tied else ""]


func _build_rank_badge() -> void:
	_rank_badge.add_child(_rank)
	_rank_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_rank_badge.mouse_filter = Control.MOUSE_FILTER_PASS
	_rank.mouse_filter = Control.MOUSE_FILTER_IGNORE


## Ships left and landfalls in the pieces popup, on scenario maps only.
func _show_pieces_of_the_sea(player: SiPublicPlayerView, names: SeatNames) -> void:
	_ship_pieces.visible = names.seafaring
	_landfalls.visible = names.seafaring
	_ship_pieces.show_count(player.ships_left, "Ships left: %d" % player.ships_left)
	_landfalls.show_count(player.landfalls.size(), "Landfalls: %d (2 points each)" % player.landfalls.size())


func _build_tide_row() -> void:
	_tide_row.visible = false
	_tide_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_landmarks.set_tint(Palette.BRASS_DARK)
	for part: Control in [_commodities, _progress, _levels_canvas, _watch, _walls, _landmarks]:
		_tide_row.add_child(part)
	_levels_canvas.mouse_filter = Control.MOUSE_FILTER_PASS
	_levels_canvas.size_flags_vertical = Control.SIZE_SHRINK_CENTER


## The tide row of one seat from its public view: counts only, never the cards themselves.
func _show_tide(player: SiPublicPlayerView, view: SiPlayerView) -> void:
	var tide := TideText.is_tide(view)
	_tide_row.visible = tide
	_dev.visible = not tide
	_knights.visible = not tide
	_army.visible = not tide and (_army.held or not compact)
	if compact:
		custom_minimum_size.y = COMPACT_HEIGHT + (TIDE_ROW_HEIGHT if tide else 0.0)
	if not tide or player.city_works == null:
		return
	var works := player.city_works
	_commodities.show_count(works.commodity_count, "Commodity cards: %d" % works.commodity_count)
	_progress.show_count(works.progress_card_count, "Progress cards: %d" % works.progress_card_count)
	_levels = works.levels.duplicate()
	_levels_canvas.tooltip_text = "Track levels: Harbour %d, Lamplighters %d, Foundry %d" % [_levels[0], _levels[1], _levels[2]]
	_levels_canvas.queue_redraw()
	var defence: int = view.tide.defence[seat] if seat < view.tide.defence.size() else 0
	_watch.show_count(defence, "Lit watchfire rank: %d" % defence)
	_walls.visible = works.walls > 0
	_walls.show_count(works.walls, "Walls: %d" % works.walls)
	var landmarks := _landmark_count(view)
	_landmarks.visible = landmarks > 0 or works.keepers_marks > 0
	_landmarks.show_count(landmarks + works.keepers_marks, "Landmarks: %d, Keeper's marks: %d" % [landmarks, works.keepers_marks])


func _landmark_count(view: SiPlayerView) -> int:
	var held := 0
	for landmark in view.tide.landmarks:
		if landmark != null and landmark.seat == seat:
			held += 1
	return held


func _paint_levels(item: TideCanvas) -> void:
	for index in _levels.size():
		var colour := TideGlyphs.track_color(index)
		var rect := Rect2(Vector2(index * 23.0, 0.0), Vector2(20.0, 18.0))
		TideCanvas.rounded(item, rect, colour, Palette.OUTLINE, 1, 4)
		TideCanvas.text(item, str(_levels[index]), Vector2(rect.position.x, 14.0), 12, TideGlyphs.on_color(colour), TideCanvas.SERIF, rect.size.x, HORIZONTAL_ALIGNMENT_CENTER)


func _show_award(icon: HudStatIcon, title: String, requirement: String, holder: Variant) -> void:
	icon.held = holder != null and int(holder) == seat
	icon.visible = icon.held or not compact
	icon.tooltip_text = "%s: %s\nNeeds %s" % [title, "held" if icon.held else "not held", requirement]


func _status_text(status: String, names: SeatNames) -> String:
	if names.is_away(seat):
		return "away"
	return status


func _describe(label: Label, text: String) -> void:
	label.tooltip_text = text
	label.mouse_filter = Control.MOUSE_FILTER_PASS


func _title_row() -> HBoxContainer:
	var row := HudUi.hbox(UiSpacing.SPACE_S)
	row.add_child(_chip)
	_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_label.clip_text = true
	row.add_child(_name_label)
	row.add_child(_points_label)
	row.add_child(_rank_badge)
	return row


func _counts_row() -> HBoxContainer:
	var row := HudUi.hbox(UiSpacing.SPACE_S)
	for icon: Control in [_hand, _dev, _knights]:
		row.add_child(icon)
	if compact:
		return _compact_row(row)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(spacer)
	row.add_child(_army)
	row.add_child(_road_award)
	row.add_child(_harbour_award)
	return row


func _build_pieces_popup() -> void:
	_pieces_popup.top_level = true
	_pieces_popup.visible = false
	_pieces_popup.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row := HudUi.hbox(UiSpacing.SPACE_S)
	for icon: Control in [_road_pieces, _town_pieces, _city_pieces, _ship_pieces, _landfalls]:
		row.add_child(icon)
	_pieces_popup.add_content(row)
	add_child(_pieces_popup)


## A small badge with the answer of this seat to the open trade offer; hidden when there is none. Only text and
## colour change, the badge is never rebuilt.
func _show_answer(answer: String) -> void:
	_answer_badge.visible = not answer.is_empty()
	if answer.is_empty():
		return
	_answer_label.text = ANSWER_TEXTS[answer]
	_answer_badge.theme_type_variation = ANSWER_PILLS[answer]
	_answer_badge.tooltip_text = "Trade offer: %s" % ANSWER_TEXTS[answer].to_lower()


func _build_answer_badge() -> void:
	_answer_badge.add_child(_answer_label)
	_answer_badge.name = &"Answer"
	_answer_badge.visible = false
	_answer_badge.mouse_filter = Control.MOUSE_FILTER_PASS
	_answer_label.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _status_row() -> HBoxContainer:
	var row := HudUi.hbox(UiSpacing.SPACE_S)
	_build_answer_badge()
	row.add_child(_answer_badge)
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_label.clip_text = true
	row.add_child(_status_label)
	row.add_child(_clock_label)
	row.add_child(_hourglass)
	return row


## The counts and the awards that are held, then the status, the answer, the tag and the clock in the same row.
func _compact_row(row: HBoxContainer) -> HBoxContainer:
	for icon: Control in [_army, _road_award, _harbour_award]:
		row.add_child(icon)
	_build_answer_badge()
	_builds_next = BuildsNextTag.new()
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status_label.clip_text = true
	for part: Control in [_status_label, _answer_badge, _builds_next, _clock_label, _hourglass]:
		row.add_child(part)
	return row
