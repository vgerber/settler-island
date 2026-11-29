class_name LobbyRoomScreen
extends Control
## One lobby before its game: the seats, and for the owner bot seats and the start button. `main.gd`
## passes every `LobbyState` to `show_lobby`.

const FRAME_WIDTH := 640.0

## Built on the first `show_lobby`: the frame cannot change its title afterwards and a lobby keeps its name.
var _frame: UiFrame = null
var _center := CenterContainer.new()
var _seat_rows := HudUi.vbox(8)
var _bot_difficulty_option := OptionButton.new()
var _add_bot_button := HudUi.button("Add bot", _on_add_bot, &"SecondaryButton")
var _leave_button := HudUi.button("Leave", func() -> void: Net.client.send_leave_lobby(), &"DangerButton")
var _start_button := HudUi.button("Start game", func() -> void: Net.client.send_start_game(), &"PrimaryButton")


func _ready() -> void:
	add_child(WoodBackdrop.new())
	_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_center)
	for difficulty in SiDifficulty.VALUES:
		_bot_difficulty_option.add_item(difficulty)


func _build_frame(title: String) -> void:
	_frame = UiFrame.create(title)
	_frame.custom_minimum_size.x = FRAME_WIDTH
	_center.add_child(_frame)
	var seats := HudUi.well("Seats")
	seats.content.add_child(_seat_rows)
	_frame.body.add_child(seats)
	var bots := HudUi.hbox(12)
	_bot_difficulty_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bots.add_child(_bot_difficulty_option)
	bots.add_child(_add_bot_button)
	_frame.body.add_child(bots)
	var buttons := HudUi.hbox(12)
	_leave_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_start_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(_leave_button)
	buttons.add_child(_start_button)
	_frame.body.add_child(buttons)
	ScreenNodes.name_all(self, {
		"SeatRows": _seat_rows, "BotDifficultyOption": _bot_difficulty_option, "AddBotButton": _add_bot_button,
		"LeaveButton": _leave_button, "StartButton": _start_button,
	})


func show_lobby(lobby: SiLobbyDetails) -> void:
	var info := lobby.info
	var is_owner := Net.user != null and info.owner.id == Net.user.id
	var open_seats := lobby.seats.filter(func(occupant: SiSeatOccupant) -> bool: return occupant is SiSeatOccupantOpen)
	if _frame == null:
		_build_frame(info.name)
	_frame.note("%d points to win  -  %s%s" % [
		info.points_to_win, AwayPolicyText.summary(info.away_policy),
		"  -  password protected" if info.has_password else "",
	])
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


func _seat_row(seat: int, occupant: SiSeatOccupant, lobby: SiLobbyDetails, is_owner: bool) -> HBoxContainer:
	var row := HudUi.hbox(8)
	var is_open := occupant is SiSeatOccupantOpen
	var state := ChoiceTile.State.UNAVAILABLE if is_open else ChoiceTile.State.NORMAL
	var tile := HudUi.choice_tile(_describe(occupant, lobby), "Seat %d" % (seat + 1), Palette.seat_color(seat), state, func() -> void: pass)
	tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(tile)
	if is_owner and occupant is SiSeatOccupantBot:
		row.add_child(HudUi.button("Remove bot", func() -> void: Net.client.send_remove_bot(seat), &"DangerButton"))
	return row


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
