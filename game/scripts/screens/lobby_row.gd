class_name LobbyRow
extends PanelContainer
## One lobby of the browser table: a summary line in the table's columns, and below it, while open, the details and
## Join (with a password field for a locked lobby). A click asks the table to open or close it; a double click or
## Enter joins at once unless a password is needed.

signal open_requested(open: bool)
signal join_requested(password: Variant)

## Widths of the fixed columns in pixels; the name takes the rest. The table header uses the same ones.
const LOCK_WIDTH := 18.0
const PLAYERS_WIDTH := 72.0
const STATUS_WIDTH := 64.0
const POINTS_WIDTH := 58.0
const TURN_WIDTH := 52.0
const CHEVRON_WIDTH := 14.0
const GAP := UiSpacing.SPACE_S

var lobby_id := -1
var _summary := HudUi.hbox(GAP)
var _lock := HudStatIcon.new("lock", false)
var _name := HudUi.label("", &"TileName")
var _map := HudUi.label("", &"WellNote")
var _players := HudUi.label("", &"RowNumber")
var _bots := HudStatIcon.new("bot")
var _status := HudUi.label("")
var _points := HudUi.label("", &"RowNumber")
var _turn := HudUi.label("", &"RowNumber")
var _chevron := TextureRect.new()
var _details := MarginContainer.new()
var _detail_rows := HudUi.vbox(UiSpacing.SPACE_S)
var _facts := GridContainer.new()
var _host := HudUi.label("", &"SmallLabel")
var _map_detail := HudUi.label("", &"SmallLabel")
var _mode_detail := HudUi.label("", &"SmallLabel")
var _bot_level := HudUi.label("", &"SmallLabel")
var _away := HudUi.label("", &"SmallLabel")
var _rules := HudUi.label("", &"SmallLabel")
var _running_note := HudUi.label("Already playing; only its players can rejoin", &"WellNote")
var _password := LineEdit.new()
var _problem := HudUi.label("", &"DangerNote")
## Holds Join at the right edge when no password field does.
var _join_spacer := Control.new()
var _join := HudUi.button("Join", _on_join, &"PrimaryButton")
var _open := false
var _hovered := false
var _alternate := false
var _locked := false


func _init() -> void:
	var rows := HudUi.vbox(UiSpacing.SPACE_S)
	add_child(rows)
	rows.add_child(_summary)
	_build_summary()
	_build_details(rows)
	for named: Array in [["Summary", _summary], ["LockIcon", _lock], ["NameLabel", _name], ["MapLabel", _map], ["MapDetail", _map_detail], ["ModeDetail", _mode_detail], ["PlayersLabel", _players], ["BotIcon", _bots],
			["StatusLabel", _status], ["PointsLabel", _points], ["TurnLabel", _turn], ["Details", _details],
			["JoinPasswordEdit", _password], ["JoinProblemLabel", _problem], ["JoinButton", _join]]:
		(named[1] as Node).name = named[0]
	_restyle()


func _build_summary() -> void:
	_summary.mouse_filter = Control.MOUSE_FILTER_STOP
	_summary.focus_mode = Control.FOCUS_ALL
	_summary.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_summary.gui_input.connect(_on_summary_input)
	_summary.mouse_entered.connect(_set_hovered.bind(true))
	_summary.mouse_exited.connect(_set_hovered.bind(false))
	_summary.add_child(cell(_lock, LOCK_WIDTH))
	_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_name.custom_minimum_size.x = 40.0
	_name.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var title := HudUi.vbox(0)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_child(_name)
	_map.visible = false
	_map.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.add_child(_map)
	_summary.add_child(title)
	var players := HudUi.hbox(UiSpacing.SPACE_S)
	players.add_child(_players)
	players.add_child(_bots)
	_summary.add_child(cell(players, PLAYERS_WIDTH))
	_summary.add_child(cell(_status, STATUS_WIDTH))
	_summary.add_child(cell(_points, POINTS_WIDTH))
	_summary.add_child(cell(_turn, TURN_WIDTH))
	_chevron.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	_summary.add_child(cell(_chevron, CHEVRON_WIDTH))
	for child in _summary.find_children("*", "Control", true, false):
		(child as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE


## A fixed-width column that centres its content vertically, so icons and text share one middle line.
static func cell(content: Control, width: float) -> Control:
	var cell := HBoxContainer.new()
	cell.custom_minimum_size.x = width
	content.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	cell.add_child(content)
	return cell


## The facts as muted names over values, indented to the name column so they read as part of the row.
func _build_details(rows: VBoxContainer) -> void:
	_details.visible = false
	_details.add_theme_constant_override("margin_left", int(LOCK_WIDTH) + GAP)
	_details.add_child(_detail_rows)
	rows.add_child(_details)
	_facts.columns = 2
	_facts.add_theme_constant_override("h_separation", UiSpacing.SPACE_M)
	_facts.add_theme_constant_override("v_separation", UiSpacing.SPACE_XS)
	_detail_rows.add_child(_facts)
	for fact: Array in [["Host", _host], ["Mode", _mode_detail], ["Map", _map_detail], ["Bots", _bot_level], ["If a player leaves", _away], ["Rules", _rules]]:
		_facts.add_child(HudUi.label(fact[0], &"WellNote"))
		var value: Label = fact[1]
		value.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_facts.add_child(value)
	_detail_rows.add_child(_running_note)
	var join_row := HudUi.hbox(UiSpacing.SPACE_M)
	_password.placeholder_text = "Password"
	_password.secret = true
	_password.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_password.text_submitted.connect(func(_text: String) -> void: _on_join())
	_password.text_changed.connect(func(_text: String) -> void: clear_problem())
	join_row.add_child(_password)
	_join_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	join_row.add_child(_join_spacer)
	_join.custom_minimum_size.x = 120.0
	join_row.add_child(_join)
	_detail_rows.add_child(join_row)
	_problem.visible = false
	_problem.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_rows.add_child(_problem)


func show_lobby(lobby: SiLobbySummary, alternate: bool) -> void:
	var info := lobby.info
	lobby_id = info.id
	_alternate = alternate
	_locked = info.has_password
	_lock.visible = _locked
	_lock.tooltip_text = "Needs a password"
	_name.text = info.name
	_summary.tooltip_text = info.name
	var tide := info.ruleset == SiRuleset.TIDE_AND_WATCHFIRES
	_map.visible = ScenarioText.is_map(info.scenario) or tide
	_map.text = TideText.ruleset_name(info.ruleset) if tide else ScenarioText.name_of(info.scenario)
	_mode_detail.text = TideText.ruleset_name(info.ruleset)
	var is_map := ScenarioText.is_map(info.scenario)
	_map_detail.text = "%s: %s" % [ScenarioText.name_of(info.scenario), ScenarioText.HINTS[info.scenario]] if is_map else "Classic"
	_players.text = "%d / %d" % [lobby.seats - lobby.open_seats, lobby.seats]
	_bots.visible = lobby.bots > 0
	_bots.show_count(lobby.bots, "%d of the seats %s a bot" % [lobby.bots, "is" if lobby.bots == 1 else "are"])
	_status.text = "Playing" if info.started else "Waiting"
	_status.theme_type_variation = &"RowStatusBusy" if info.started else &"RowStatusOpen"
	_points.text = str(info.points_to_win)
	_turn.text = TurnTimeText.choice(info.turn_seconds)
	var rules := RuleOptionsText.summary(info.rules).trim_prefix("Rules: ")
	_host.text = info.owner.name
	_bot_level.text = info.bot_difficulty
	_away.text = AwayPolicyText.choice(info.away_policy)
	_rules.text = "Standard" if rules.is_empty() else rules
	_running_note.visible = info.started
	_password.visible = _locked
	_join_spacer.visible = not _locked
	var full := lobby.open_seats == 0 and not info.started
	_join.text = "Full" if full else ("Rejoin" if info.started else "Join")
	_join.disabled = full
	_restyle()


## Says under the join line why joining failed; a wrong password also outlines the password field.
func show_problem(text: String, wrong_password: bool) -> void:
	_problem.text = text
	_problem.visible = true
	_password.theme_type_variation = &"LineEditDanger" if wrong_password else &""
	if wrong_password:
		_password.select_all()
		_password.grab_focus.call_deferred()


func clear_problem() -> void:
	_problem.visible = false
	_password.theme_type_variation = &""


func is_open() -> bool:
	return _open


func set_open(open: bool) -> void:
	_open = open
	_details.visible = open
	_restyle()


## Opens the row for the password of a locked lobby; joins any other at once.
func activate() -> void:
	if _join.disabled:
		return
	if not _locked:
		join_requested.emit(null)
		return
	if not _open:
		open_requested.emit(true)
	_password.grab_focus.call_deferred()


func _on_summary_input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
		if click.double_click:
			activate()
		else:
			open_requested.emit(not _open)
		return
	if event.is_action_pressed("ui_accept"):
		activate()
		_summary.accept_event()


func _on_join() -> void:
	if _join.disabled:
		return
	var password := _password.text
	join_requested.emit(null if not _locked or password.is_empty() else password)


func _set_hovered(hovered: bool) -> void:
	_hovered = hovered
	_restyle()


func _restyle() -> void:
	_chevron.texture = HudGlyphs.chevron(_open)
	if _open:
		theme_type_variation = &"LobbyRowOpen"
	elif _hovered:
		theme_type_variation = &"LobbyRowHover"
	else:
		theme_type_variation = &"LobbyRowAlt" if _alternate else &"LobbyRow"
