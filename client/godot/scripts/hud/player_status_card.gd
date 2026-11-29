class_name PlayerStatusCard
extends PanelContainer
## One player on the left of the 3D table, as in other games: seat mark and name, victory points as a number, a rank badge,
## cards in hand, development cards, knights, pieces left, the two awards and what the seat is doing now.
## Built once per seat; `show_player` only sets texts.

const HAND_WARNING := 7
const WIDTH := 232.0
const ANSWER_TEXTS := {"waiting": "Waiting", "accepted": "Accepted", "declined": "Declined"}
const ANSWER_COLORS := {"waiting": Color("#B9BEC4"), "accepted": Color("#5BAA5B"), "declined": Color("#D2574B")}
const BUTTON_STATES: Array[StringName] = [&"normal", &"hover", &"pressed", &"focus"]

## The own card's Roll or End turn button was pressed; carries the action script.
signal turn_action_requested(script: Script)

var seat := 0
var _chip: HudSeatChip
var _name_label := HudUi.label("", &"SubheadingLabel")
var _points_label := HudUi.label("", &"CountLabel")
var _rank := HudUi.label("", &"SmallLabel")
var _rank_badge := PanelContainer.new()
var _hand := HudStatIcon.new("cards")
var _dev := HudStatIcon.new("dev")
var _knights := HudStatIcon.new("knight")
var _road_pieces := HudStatIcon.new("road")
var _town_pieces := HudStatIcon.new("town")
var _city_pieces := HudStatIcon.new("city")
var _army := HudStatIcon.new("knight", false, true)
var _road_award := HudStatIcon.new("roads", false, true)
var _status_label := HudUi.label("", &"MutedLabel")
var _hourglass := HudHourglass.new()
var _answer_badge := PanelContainer.new()
var _answer_label := HudUi.label("", &"SmallLabel")
var turn_button := HudUi.button("End turn", _on_turn_pressed, &"AccentButton")
var _turn_script: Script = null


func _init(card_seat: int) -> void:
	seat = card_seat
	custom_minimum_size = Vector2(WIDTH, 0.0)
	_chip = HudSeatChip.new(seat, 24.0)
	_build_rank_badge()
	var column := HudUi.vbox(3)
	column.add_child(_title_row())
	column.add_child(_counts_row())
	column.add_child(_pieces_row())
	column.add_child(_status_row())
	_build_turn_button()
	column.add_child(turn_button)
	add_child(column)
	_name_label.name = &"Name"
	_points_label.name = &"Points"
	_rank.name = &"Rank"
	_points_label.add_theme_font_size_override("font_size", 22)
	_status_label.name = &"Status"
	for named: Array in [["Hand", _hand], ["Dev", _dev], ["Knights", _knights], ["Roads", _road_pieces], ["Towns", _town_pieces], ["Cities", _city_pieces], ["AwardArmy", _army], ["AwardRoad", _road_award]]:
		(named[1] as Node).name = named[0]
	for piece: HudStatIcon in [_road_pieces, _town_pieces, _city_pieces]:
		piece.set_tint(Palette.seat_color(seat))
	mouse_filter = Control.MOUSE_FILTER_PASS


func show_player(player: SiPublicPlayerView, view: SiPlayerView, names: SeatNames, status: String) -> void:
	var variation: StringName = &"PlayerPanelCompactCurrent" if not status.is_empty() else &"PlayerPanelCompact"
	if theme_type_variation != variation:
		theme_type_variation = variation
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
	_show_award(_road_award, "Longest road", "5+ roads in a row", view.longest_road)
	var answer := HudText.answer_of(view, seat)
	# The badge already says what the seat is doing, and both together do not fit the card.
	_status_label.text = "" if not answer.is_empty() else _status_text(status, names)
	_status_label.visible = not _status_label.text.is_empty()
	_show_answer(answer)


## Shows Roll dice or End turn for `script` (`SiActionRollDice`, `SiActionEndTurn`) and hides the button for null.
func show_turn_action(script: Script) -> void:
	_turn_script = script
	turn_button.visible = script != null
	turn_button.text = "Roll dice" if script == SiActionRollDice else "End turn"
	turn_button.tooltip_text = "Space" if script == SiActionRollDice else "Enter"


## The active-seat glow and the hourglass of a seat the game waits for.
func mark(active: bool, waiting: bool, bot: bool, breathing: bool) -> void:
	_hourglass.visible = waiting
	HudGlow.apply(self, seat, active, bot, breathing)


func _on_turn_pressed() -> void:
	turn_action_requested.emit(_turn_script)


## Prominent and in the seat colour; the light seat gets dark letters.
func _build_turn_button() -> void:
	turn_button.name = &"TurnButton"
	turn_button.visible = false
	turn_button.focus_mode = Control.FOCUS_NONE
	turn_button.custom_minimum_size = Vector2(0.0, 40.0)
	var fill := Palette.seat_color(seat)
	var shades := {&"normal": fill, &"hover": fill.lightened(0.15), &"pressed": fill.darkened(0.2), &"focus": fill}
	var letters := Palette.INK if seat == Palette.LIGHT_SEAT else Color.WHITE
	for state in BUTTON_STATES:
		var box := StyleBoxFlat.new()
		box.bg_color = shades[state]
		box.set_corner_radius_all(6)
		box.set_border_width_all(2)
		box.border_color = Palette.seat_outline(seat)
		turn_button.add_theme_stylebox_override(state, box)
	for key in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		turn_button.add_theme_color_override(key, letters)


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
	var colors := [Color("#E8A93A"), Color("#B9BEC4"), Color("#B8794A"), Palette.CREAM_MUTED]
	var box := _rank_badge.get_theme_stylebox("panel") as StyleBoxFlat
	box.bg_color = colors[mini(rank, 4) - 1]
	var tied := view.players.filter(func(other: SiPublicPlayerView) -> bool: return other.points == view.players[seat].points).size() > 1
	_rank_badge.tooltip_text = "Rank %d by victory points%s" % [rank, " (tied)" if tied else ""]


func _build_rank_badge() -> void:
	var box := StyleBoxFlat.new()
	box.set_corner_radius_all(9)
	box.set_border_width_all(1)
	box.border_color = Palette.INK
	box.content_margin_left = 6.0
	box.content_margin_right = 6.0
	box.content_margin_top = 0.0
	box.content_margin_bottom = 0.0
	_rank_badge.add_theme_stylebox_override("panel", box)
	_rank.add_theme_color_override("font_color", Palette.INK)
	_rank_badge.add_child(_rank)
	_rank_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_rank_badge.mouse_filter = Control.MOUSE_FILTER_PASS
	_rank.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _show_award(icon: HudStatIcon, title: String, requirement: String, holder: Variant) -> void:
	icon.held = holder != null and int(holder) == seat
	icon.tooltip_text = "%s: %s\nNeeds %s" % [title, "held" if icon.held else "not held", requirement]


func _status_text(status: String, names: SeatNames) -> String:
	if names.is_away(seat):
		return "away"
	return status


func _describe(label: Label, text: String) -> void:
	label.tooltip_text = text
	label.mouse_filter = Control.MOUSE_FILTER_PASS


func _title_row() -> HBoxContainer:
	var row := HudUi.hbox(8)
	row.add_child(_chip)
	_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_label.clip_text = true
	row.add_child(_name_label)
	row.add_child(_points_label)
	row.add_child(_rank_badge)
	return row


func _counts_row() -> HBoxContainer:
	var row := HudUi.hbox(8)
	for icon: Control in [_hand, _dev, _knights]:
		row.add_child(icon)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(spacer)
	row.add_child(_army)
	row.add_child(_road_award)
	return row


func _pieces_row() -> HBoxContainer:
	var row := HudUi.hbox(10)
	for icon: Control in [_road_pieces, _town_pieces, _city_pieces]:
		row.add_child(icon)
	return row


## A small badge with the answer of this seat to the open trade offer; hidden when there is none. Only text and
## colour change, the badge is never rebuilt.
func _show_answer(answer: String) -> void:
	_answer_badge.visible = not answer.is_empty()
	if answer.is_empty():
		return
	_answer_label.text = ANSWER_TEXTS[answer]
	(_answer_badge.get_theme_stylebox("panel") as StyleBoxFlat).bg_color = ANSWER_COLORS[answer]
	_answer_badge.tooltip_text = "Trade offer: %s" % ANSWER_TEXTS[answer].to_lower()


func _build_answer_badge() -> void:
	var box := StyleBoxFlat.new()
	box.set_corner_radius_all(9)
	box.set_border_width_all(1)
	box.border_color = Palette.INK
	box.content_margin_left = 6.0
	box.content_margin_right = 6.0
	box.content_margin_top = 0.0
	box.content_margin_bottom = 0.0
	_answer_badge.add_theme_stylebox_override("panel", box)
	_answer_label.add_theme_color_override("font_color", Palette.INK)
	_answer_badge.add_child(_answer_label)
	_answer_badge.name = &"Answer"
	_answer_badge.visible = false
	_answer_badge.mouse_filter = Control.MOUSE_FILTER_PASS
	_answer_label.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _status_row() -> HBoxContainer:
	var row := HudUi.hbox(8)
	_build_answer_badge()
	row.add_child(_answer_badge)
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_label.clip_text = true
	row.add_child(_status_label)
	row.add_child(_hourglass)
	return row
