class_name LobbyBrowserScreen
extends Control
## Lists open lobbies (refreshed every few seconds, the server does not push the list), joins one or
## creates a new one. The server's `LobbyState` reply moves on to the lobby room.


const CREATE_WIDTH := 380.0
const SCREEN_MARGIN := 48
const LIST_HEIGHT := 520.0

var _lobby_list := ItemList.new()
var _refresh_button := HudUi.button("Refresh", _refresh, &"SecondaryButton")
var _join_password_edit := LineEdit.new()
var _join_button := HudUi.button("Join", _on_join, &"SecondaryButton")
var _lobby_name_edit := LineEdit.new()
var _seats_option := OptionButton.new()
var _points_spin := SpinBox.new()
var _difficulty_option := OptionButton.new()
var _away_option := OptionButton.new()
var _create_password_edit := LineEdit.new()
var _create_button := HudUi.button("Create", _on_create, &"PrimaryButton")
var _refresh_timer := Timer.new()
var _frames := HBoxContainer.new()
var _list_frame := UiFrame.create("Lobbies")
var _create_frame := UiFrame.create("New lobby")

var _lobbies: Array[SiLobbySummary] = []
## Largest first, so the default choice is a full table.
var _seat_choices: Array[int] = []


func _ready() -> void:
	_build()
	_lobby_name_edit.max_length = SiLimits.MAX_LOBBY_NAME_CHARS
	_points_spin.min_value = SiLimits.MIN_POINTS_TO_WIN
	_points_spin.max_value = SiLimits.MAX_POINTS_TO_WIN
	_points_spin.value = SiLimits.DEFAULT_POINTS_TO_WIN
	for seats in range(SiLimits.MAX_SEATS, SiLimits.MIN_SEATS - 1, -1):
		_seat_choices.append(seats)
		_seats_option.add_item("%d players" % seats)
	for difficulty in SiDifficulty.VALUES:
		_difficulty_option.add_item(difficulty)
	_difficulty_option.select(SiDifficulty.VALUES.find(SiLimits.DEFAULT_BOT_DIFFICULTY))
	for policy in SiAwayPolicy.VALUES:
		_away_option.add_item(AwayPolicyText.choice(policy))
	_away_option.select(SiAwayPolicy.VALUES.find(SiLimits.DEFAULT_AWAY_POLICY))
	if Net.user != null:
		_list_frame.note("Playing as [b]%s[/b]" % Net.user.name)
		_lobby_name_edit.text = "%s's table" % Net.user.name
	_refresh_timer.timeout.connect(_refresh)
	_refresh_timer.start()
	_lobby_list.item_selected.connect(func(_index: int) -> void: _update_join_button())
	_lobby_list.item_activated.connect(func(_index: int) -> void: _on_join())
	Net.client.lobbies_received.connect(_on_lobbies)
	_refresh()


func _build() -> void:
	add_child(WoodBackdrop.new())
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, SCREEN_MARGIN)
	add_child(margin)
	_frames.add_theme_constant_override("separation", 24)
	margin.add_child(_frames)
	_build_list()
	_build_create()
	_refresh_timer.wait_time = 5.0
	add_child(_refresh_timer)
	ScreenNodes.name_all(self, {
		"LobbyList": _lobby_list, "RefreshButton": _refresh_button, "JoinPasswordEdit": _join_password_edit,
		"JoinButton": _join_button, "LobbyNameEdit": _lobby_name_edit, "SeatsOption": _seats_option,
		"PointsSpin": _points_spin, "DifficultyOption": _difficulty_option, "AwayOption": _away_option,
		"CreatePasswordEdit": _create_password_edit, "CreateButton": _create_button, "RefreshTimer": _refresh_timer,
	})


func _build_list() -> void:
	_list_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_frame.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_frames.add_child(_list_frame)
	var well := HudUi.well("Open tables", "double click joins")
	_list_frame.body.add_child(well)
	_lobby_list.custom_minimum_size.y = LIST_HEIGHT
	well.content.add_child(_lobby_list)
	var join_row := HudUi.hbox(12)
	_join_password_edit.placeholder_text = "Password (if the lobby has one)"
	_join_password_edit.secret = true
	_join_password_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_join_button.disabled = true
	join_row.add_child(_refresh_button)
	join_row.add_child(_join_password_edit)
	join_row.add_child(_join_button)
	_list_frame.body.add_child(join_row)


func _build_create() -> void:
	_create_frame.custom_minimum_size.x = CREATE_WIDTH
	_create_frame.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_frames.add_child(_create_frame)
	_lobby_name_edit.placeholder_text = "Lobby name"
	_create_frame.body.add_child(_lobby_name_edit)
	var options := GridContainer.new()
	options.columns = 2
	options.add_theme_constant_override("h_separation", 12)
	options.add_theme_constant_override("v_separation", 10)
	_create_frame.body.add_child(options)
	for entry in [["Seats", _seats_option], ["Points to win", _points_spin], ["Bots", _difficulty_option], ["If a player leaves", _away_option]]:
		options.add_child(HudUi.label(entry[0]))
		entry[1].size_flags_horizontal = Control.SIZE_EXPAND_FILL
		options.add_child(entry[1])
	_create_password_edit.placeholder_text = "Password (optional)"
	_create_password_edit.secret = true
	_create_frame.body.add_child(_create_password_edit)
	_create_frame.body.add_child(_create_button)


func _refresh() -> void:
	Net.client.send_list_lobbies(0, SiLimits.MAX_LOBBIES_PER_PAGE)


func _on_lobbies(message: SiServerMessageLobbies) -> void:
	var selected_id := _selected_lobby_id()
	_lobbies = message.lobbies
	_lobby_list.clear()
	for lobby in _lobbies:
		var index := _lobby_list.add_item(_describe(lobby))
		if lobby.info.id == selected_id:
			_lobby_list.select(index)
	_update_join_button()


func _describe(lobby: SiLobbySummary) -> String:
	var info := lobby.info
	var state := "running" if info.started else "%d of %d seats open" % [lobby.open_seats, lobby.seats]
	var lock := "  [password]" if info.has_password else ""
	return "%s  -  %s  -  %s  -  %d points, %s bots, %s%s" % [
		info.name, info.owner.name, state, info.points_to_win, info.bot_difficulty,
		AwayPolicyText.summary(info.away_policy), lock,
	]


func _selected_lobby_id() -> int:
	var selected := _lobby_list.get_selected_items()
	if selected.is_empty() or selected[0] >= _lobbies.size():
		return -1
	return _lobbies[selected[0]].info.id


func _update_join_button() -> void:
	_join_button.disabled = _selected_lobby_id() < 0


func _on_join() -> void:
	var lobby_id := _selected_lobby_id()
	if lobby_id < 0:
		return
	var password := _join_password_edit.text
	Net.client.send_join_lobby(lobby_id, null if password.is_empty() else password)


func _on_create() -> void:
	var password := _create_password_edit.text
	Net.client.send_create_lobby(
		_lobby_name_edit.text.strip_edges(),
		_seat_choices[_seats_option.selected],
		SiAwayPolicy.VALUES[_away_option.selected],
		SiDifficulty.VALUES[_difficulty_option.selected],
		null if password.is_empty() else password,
		int(_points_spin.value),
	)
