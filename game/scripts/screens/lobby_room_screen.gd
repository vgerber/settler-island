class_name LobbyRoomScreen
extends Control
## One lobby before its game: the seats, and for the owner bot seats and the start button. `main.gd`
## passes every `LobbyState` to `show_lobby`. The backdrop shows the lobby's game.

signal backdrop_wanted(entry: Dictionary)

var _frame := UiFrame.create("Lobby")
var _menu := MenuColumn.new()
var _seat_rows := HudUi.vbox(UiSpacing.SPACE_S)
var _rules_label := HudUi.label("", &"MutedLabel")
var _bot_difficulty_option := OptionButton.new()
var _add_bot_button := HudUi.button("Add bot", _on_add_bot, &"SecondaryButton")
var _leave_button := HudUi.button("Leave", func() -> void: Net.client.send_leave_lobby(), &"DangerButton")
var _start_button := HudUi.button("Start game", func() -> void: Net.client.send_start_game(), &"PrimaryButton")


func _ready() -> void:
	add_child(_menu)
	for difficulty in SiDifficulty.VALUES:
		_bot_difficulty_option.add_item(difficulty)
	_build_frame()


func _build_frame() -> void:
	_menu.column.add_child(_frame)
	_frame.body.add_child(_rules_label)
	_frame.body.add_child(_seat_rows)
	var bots := HudUi.hbox(UiSpacing.SPACE_M)
	_bot_difficulty_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bots.add_child(_bot_difficulty_option)
	bots.add_child(_add_bot_button)
	_frame.body.add_child(bots)
	var buttons := HudUi.hbox(UiSpacing.SPACE_M)
	_leave_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_start_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(_leave_button)
	buttons.add_child(_start_button)
	_frame.body.add_child(buttons)
	_menu.add_quit_button()
	ScreenNodes.name_all(self, {
		"SeatRows": _seat_rows, "RulesLabel": _rules_label, "BotDifficultyOption": _bot_difficulty_option, "AddBotButton": _add_bot_button,
		"LeaveButton": _leave_button, "StartButton": _start_button,
	})


func show_lobby(lobby: SiLobbyDetails) -> void:
	var info := lobby.info
	var is_owner := Net.user != null and info.owner.id == Net.user.id
	var open_seats := lobby.seats.filter(func(occupant: SiSeatOccupant) -> bool: return occupant is SiSeatOccupantOpen)
	_frame.set_title(info.name)
	_frame.note("%d points to win  -  %s  -  %s%s" % [
		info.points_to_win, TurnTimeText.summary(info.turn_seconds), AwayPolicyText.summary(info.away_policy),
		"  -  password protected" if info.has_password else "",
	])
	var rule_lines: Array[String] = []
	for line in [GameChoice.summary(info.scenario, info.ruleset), RuleOptionsText.summary(info.rules)]:
		if not line.is_empty():
			rule_lines.append(line)
	_rules_label.text = "  -  ".join(rule_lines)
	_rules_label.visible = not _rules_label.text.is_empty()
	backdrop_wanted.emit({"scenario": info.scenario, "ruleset": info.ruleset})
	if _seat_rows.get_child_count() == 0:
		_bot_difficulty_option.select(SiDifficulty.VALUES.find(info.bot_difficulty))
	for row in _seat_rows.get_children():
		_seat_rows.remove_child(row)
		row.queue_free()
	for seat in lobby.seats.size():
		_seat_rows.add_child(_seat_row(seat, lobby.seats[seat], lobby, is_owner))
	_add_bot_button.disabled = not is_owner or open_seats.is_empty()
	_bot_difficulty_option.disabled = not is_owner
	_start_button.disabled = not is_owner or not open_seats.is_empty()
	_start_button.text = "Start game" if is_owner else "Waiting for %s to start" % info.owner.name


func _seat_row(seat: int, occupant: SiSeatOccupant, lobby: SiLobbyDetails, is_owner: bool) -> ChoiceTile:
	var is_open := occupant is SiSeatOccupantOpen
	var state := ChoiceTile.State.UNAVAILABLE if is_open else ChoiceTile.State.NORMAL
	var tile := HudUi.choice_tile(_describe(occupant, lobby), "Seat %d" % (seat + 1), Palette.seat_color(seat), state, func() -> void: pass)
	tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if is_owner and occupant is SiSeatOccupantBot:
		tile.add_trailing(HudUi.button("Remove bot", func() -> void: Net.client.send_remove_bot(seat), &"DangerButton"))
	return tile


func _describe(occupant: SiSeatOccupant, lobby: SiLobbyDetails) -> String:
	if occupant is SiSeatOccupantHuman:
		var user := (occupant as SiSeatOccupantHuman).user
		var marks := ""
		if user.id == lobby.info.owner.id:
			marks += "  (owner)"
		if Net.user != null and user.id == Net.user.id:
			marks += "  (you)"
		return user.name + marks
	if occupant is SiSeatOccupantBot:
		return "Bot (%s)" % (occupant as SiSeatOccupantBot).difficulty
	return "open"


func _on_add_bot() -> void:
	Net.client.send_add_bot(SiDifficulty.VALUES[_bot_difficulty_option.selected])
