class_name PlayerStatusCard
extends PanelContainer
## One player on the left of the 3D table, as in other games: seat mark and name, points toward the win as a bar,
## cards in hand, development cards, knights, pieces left, the two awards and what the seat is doing now.
## Built once per seat; `show_player` only sets texts.

const HAND_WARNING := 7
const WIDTH := 232.0
const BUTTON_STATES: Array[StringName] = [&"normal", &"hover", &"pressed", &"focus"]

## The own card's Roll or End turn button was pressed; carries the action script.
signal turn_action_requested(script: Script)

var seat := 0
var _chip: HudSeatChip
var _name_label := HudUi.label("", &"SubheadingLabel")
var _points_label := HudUi.label("", &"CountLabel")
var _bar := HudProgressBar.new()
var _hand_label := HudUi.label("", &"CountLabel")
var _dev_label := HudUi.label("", &"SmallLabel")
var _knights_label := HudUi.label("", &"SmallLabel")
var _pieces_label := HudUi.label("", &"SmallLabel")
var _awards_label := HudUi.label("", &"SmallLabel")
var _status_label := HudUi.label("", &"MutedLabel")
var _hourglass := HudHourglass.new()
var turn_button := HudUi.button("End turn", _on_turn_pressed, &"AccentButton")
var _turn_script: Script = null


func _init(card_seat: int) -> void:
	seat = card_seat
	custom_minimum_size = Vector2(WIDTH, 0.0)
	_chip = HudSeatChip.new(seat, 24.0)
	_bar.seat = seat
	var column := HudUi.vbox(3)
	column.add_child(_title_row())
	column.add_child(_bar)
	column.add_child(_counts_row())
	column.add_child(_pieces_label)
	column.add_child(_status_row())
	_build_turn_button()
	column.add_child(turn_button)
	add_child(column)
	_name_label.name = &"Name"
	_points_label.name = &"Points"
	_hand_label.name = &"Hand"
	_dev_label.name = &"Dev"
	_knights_label.name = &"Knights"
	_pieces_label.name = &"Pieces"
	_awards_label.name = &"Awards"
	_status_label.name = &"Status"
	_describe(_points_label, "Victory points toward the win")
	_describe(_hand_label, "Resource cards in hand")
	_describe(_dev_label, "Development cards")
	_describe(_knights_label, "Knights played")
	_describe(_pieces_label, "Pieces left: roads / settlements / cities")
	mouse_filter = Control.MOUSE_FILTER_PASS


func show_player(player: SiPublicPlayerView, view: SiPlayerView, names: SeatNames, status: String) -> void:
	theme_type_variation = &"PlayerPanelCompactCurrent" if not status.is_empty() else &"PlayerPanelCompact"
	var bot := " (bot)" if names.is_bot(seat) else ""
	_name_label.text = names.name_of(seat) + bot
	_points_label.text = "%d / %d" % [player.points, view.points_to_win]
	_bar.fraction = float(player.points) / maxf(1.0, float(view.points_to_win))
	_hand_label.text = "%d cards" % player.resource_count
	_hand_label.theme_type_variation = &"DangerLabel" if player.resource_count > HAND_WARNING else &"CountLabel"
	_dev_label.text = "dev %d" % player.development_card_count
	_knights_label.text = "knights %d" % player.knights_played
	_pieces_label.text = "roads %d  towns %d  cities %d" % [player.roads_left, player.settlements_left, player.cities_left]
	_awards_label.text = _awards_text(view)
	_awards_label.visible = not _awards_label.text.is_empty()
	_status_label.text = _status_text(status, names)
	_status_label.visible = not _status_label.text.is_empty()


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


func _awards_text(view: SiPlayerView) -> String:
	var parts: PackedStringArray = []
	if view.longest_road != null and int(view.longest_road) == seat:
		parts.append("Longest road")
	if view.largest_army != null and int(view.largest_army) == seat:
		parts.append("Largest army")
	return "  ".join(parts)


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
	return row


func _counts_row() -> HBoxContainer:
	var row := HudUi.hbox(10)
	row.add_child(_hand_label)
	row.add_child(_dev_label)
	row.add_child(_knights_label)
	return row


func _status_row() -> HBoxContainer:
	var row := HudUi.hbox(8)
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_label.clip_text = true
	row.add_child(_awards_label)
	row.add_child(_status_label)
	row.add_child(_hourglass)
	return row
