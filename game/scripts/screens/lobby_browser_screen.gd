class_name LobbyBrowserScreen
extends Control
## The lobby table (refreshed every few seconds, the server does not push the list) with a New lobby button that
## swaps the table for the create form until Cancel or Create. The server's `LobbyState` reply moves on to the
## lobby room.

## The seat choice a new form starts on: servers keep `max_seats` at 4 unless configured, and ask for more is refused.
const DEFAULT_SEATS := 4

var _table := LobbyTable.new()
var _refresh_button := HudUi.button("Refresh", _refresh, &"SecondaryButton")
var _new_lobby_button := HudUi.button("New lobby", _show_form.bind(true), &"PrimaryButton")
var _lobby_name_edit := LineEdit.new()
var _ruleset_option := OptionButton.new()
var _ruleset_hint := HudUi.label("", &"WellNote")
var _scenario_option := OptionButton.new()
var _scenario_hint := HudUi.label("", &"WellNote")
var _seats_option := OptionButton.new()
var _points_spin := SpinBox.new()
var _difficulty_option := OptionButton.new()
var _away_option := OptionButton.new()
var _turn_time_option := OptionButton.new()
var _create_password_edit := LineEdit.new()
var _rule_switches: Dictionary = {}
var _rules_toggle := HudUi.button("", _toggle_rules, &"SecondaryButton")
var _rules_box := HudUi.vbox(UiSpacing.SPACE_S)
var _cancel_button := HudUi.button("Cancel", _show_form.bind(false), &"SecondaryButton")
var _create_button := HudUi.button("Create", _on_create, &"PrimaryButton")
## The last join request and its lobby, to put a refusal under that row.
var _join_request := -1
var _join_lobby := -1
var _create_request := -1
## Under the form's buttons: why the server refused the new lobby, in the words of `ErrorText`.
var _create_problem := HudUi.label("", &"DangerNote")
var _refresh_timer := Timer.new()
var _menu := MenuColumn.new()
var _list_frame := UiFrame.create("Lobbies")
var _create_frame := UiFrame.create("New lobby")

## Largest first.
var _seat_choices: Array[int] = []


func _ready() -> void:
	_build()
	_lobby_name_edit.max_length = SiLimits.MAX_LOBBY_NAME_CHARS
	_points_spin.min_value = SiLimits.MIN_POINTS_TO_WIN
	_points_spin.max_value = SiLimits.MAX_POINTS_TO_WIN
	_points_spin.value = SiLimits.DEFAULT_POINTS_TO_WIN
	for ruleset: String in SiRuleset.VALUES:
		_ruleset_option.add_item(TideText.ruleset_name(ruleset))
	_ruleset_option.item_selected.connect(func(_index: int) -> void: _on_ruleset_chosen())
	_ruleset_hint.text = TideText.RULESET_HINTS[SiRuleset.CLASSIC]
	for scenario: String in SiScenario.VALUES:
		_scenario_option.add_item(ScenarioText.name_of(scenario))
	_scenario_option.item_selected.connect(func(_index: int) -> void: _on_scenario_chosen())
	_fill_seats(SiLimits.MAX_SEATS)
	_seats_option.select(_seat_choices.find(DEFAULT_SEATS))
	_scenario_hint.text = ScenarioText.HINTS[SiScenario.CLASSIC]
	for difficulty in SiDifficulty.VALUES:
		_difficulty_option.add_item(difficulty)
	_difficulty_option.select(SiDifficulty.VALUES.find(SiLimits.DEFAULT_BOT_DIFFICULTY))
	for policy in SiAwayPolicy.VALUES:
		_away_option.add_item(AwayPolicyText.choice(policy))
	_away_option.select(SiAwayPolicy.VALUES.find(SiLimits.DEFAULT_AWAY_POLICY))
	for seconds in SiLimits.TURN_SECONDS_CHOICES:
		_turn_time_option.add_item(TurnTimeText.choice(seconds))
	_turn_time_option.select(SiLimits.TURN_SECONDS_CHOICES.find(SiLimits.DEFAULT_TURN_SECONDS))
	if Net.user != null:
		_list_frame.note("Playing as [b]%s[/b]" % Net.user.name)
		_lobby_name_edit.text = "%s's table" % Net.user.name
	_refresh_timer.timeout.connect(_refresh)
	_refresh_timer.start()
	_table.join_requested.connect(_on_join_requested)
	Net.client.error_received.connect(_on_error)
	Net.client.lobbies_received.connect(_on_lobbies)
	_refresh()


func _on_join_requested(lobby_id: int, password: Variant) -> void:
	_join_lobby = lobby_id
	_join_request = Net.client.send_join_lobby(lobby_id, password)


## True when the refusal of a join belongs to a row here, so the app shows no notice for it.
func answers_join(message: SiServerMessageError) -> bool:
	return message.request_id != null and message.request_id == _join_request and ErrorText.is_join_problem(message.code)


## True when the refusal of a new lobby is shown in the form, so the app shows no notice for it.
func answers_create(message: SiServerMessageError) -> bool:
	return message.request_id != null and message.request_id == _create_request and ErrorText.is_create_problem(message.code)


func _on_error(message: SiServerMessageError) -> void:
	if answers_create(message):
		_create_problem.text = ErrorText.sentence(message.code)
		_create_problem.visible = true
		return
	if answers_join(message):
		_table.show_join_problem(_join_lobby, ErrorText.sentence(message.code), message.code is SiErrorCodeWrongPassword)


func _build() -> void:
	add_child(_menu)
	# The table frame takes the column's height, so the list grows with the window and Quit stays at the bottom.
	_menu.column.size_flags_vertical = Control.SIZE_FILL
	_build_list()
	_build_create()
	_menu.add_quit_button()
	_refresh_timer.wait_time = 5.0
	add_child(_refresh_timer)
	ScreenNodes.name_all(self, {
		"LobbyTableFrame": _list_frame, "LobbyTable": _table, "RefreshButton": _refresh_button, "NewLobbyButton": _new_lobby_button,
		"CreateFrame": _create_frame, "LobbyNameEdit": _lobby_name_edit, "SeatsOption": _seats_option,
		"RulesetOption": _ruleset_option, "RulesetHint": _ruleset_hint, "ScenarioOption": _scenario_option, "ScenarioHint": _scenario_hint, "PointsSpin": _points_spin, "DifficultyOption": _difficulty_option, "AwayOption": _away_option, "TurnTimeOption": _turn_time_option,
		"CreatePasswordEdit": _create_password_edit, "CreateProblemLabel": _create_problem, "CancelButton": _cancel_button, "CreateButton": _create_button, "RefreshTimer": _refresh_timer,
	})


func _build_list() -> void:
	_list_frame.fill_height()
	_menu.column.add_child(_list_frame)
	var tools := HudUi.hbox(UiSpacing.SPACE_M)
	_new_lobby_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tools.add_child(_new_lobby_button)
	tools.add_child(_refresh_button)
	_list_frame.body.add_child(tools)
	_table.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list_frame.body.add_child(_table)


## The form sits where the table was, top aligned, and grows only as far as its content, so Quit follows one gap below.
func _build_create() -> void:
	_create_frame.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_create_frame.visible = false
	_create_frame.add_header_button(HudGlyphs.cross(), "Close", _show_form.bind(false))
	_menu.column.add_child(_create_frame)
	_lobby_name_edit.placeholder_text = "Lobby name"
	_create_frame.body.add_child(_lobby_name_edit)
	var options := GridContainer.new()
	options.columns = 2
	options.add_theme_constant_override("h_separation", UiSpacing.SPACE_M)
	options.add_theme_constant_override("v_separation", UiSpacing.SPACE_S)
	_create_frame.body.add_child(options)
	for entry in [["Mode", _ruleset_option], ["Map", _scenario_option], ["Seats", _seats_option], ["Points to win", _points_spin], ["Bots", _difficulty_option], ["Turn time", _turn_time_option], ["If a player leaves", _away_option]]:
		options.add_child(HudUi.label(entry[0]))
		entry[1].size_flags_horizontal = Control.SIZE_EXPAND_FILL
		options.add_child(entry[1])
		if entry[1] == _ruleset_option:
			_add_hint(options, _ruleset_hint)
		if entry[1] == _scenario_option:
			_add_hint(options, _scenario_hint)
	_build_rule_switches()
	_create_password_edit.placeholder_text = "Password (optional)"
	_create_password_edit.secret = true
	_create_frame.body.add_child(_create_password_edit)
	var buttons := HudUi.hbox(UiSpacing.SPACE_M)
	for button: Button in [_cancel_button, _create_button]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		buttons.add_child(button)
	_create_frame.body.add_child(buttons)
	_create_problem.visible = false
	_create_problem.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_create_frame.body.add_child(_create_problem)


## A "More rules" row that opens the switches, one per rule option with its hint below; closed by default.
func _build_rule_switches() -> void:
	_rules_toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_rules_toggle.icon_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_rules_toggle.name = "MoreRulesButton"
	_rules_box.name = "RuleSwitches"
	_rules_box.visible = false
	_create_frame.body.add_child(_rules_toggle)
	var well := HudUi.panel(&"WellPanel")
	well.add_child(_rules_box)
	_create_frame.body.add_child(well)
	# The well shows and hides with the switches inside it.
	_rules_box.visibility_changed.connect(func() -> void: well.visible = _rules_box.visible)
	well.visible = false
	for key: String in RuleOptionsText.NAMES:
		var row := HudUi.hbox(UiSpacing.SPACE_M)
		var text := HudUi.vbox(0)
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text.add_child(HudUi.label(RuleOptionsText.NAMES[key], &"TileName"))
		var hint := HudUi.label(RuleOptionsText.HINTS[key], &"WellNote")
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		text.add_child(hint)
		row.add_child(text)
		var toggle := CheckButton.new()
		toggle.name = key.to_pascal_case() + "Switch"
		toggle.focus_mode = Control.FOCUS_NONE
		toggle.tooltip_text = RuleOptionsText.DETAILS[key]
		toggle.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		UiSounds.attach(toggle)
		toggle.toggled.connect(func(_pressed: bool) -> void: _update_rules_toggle())
		row.add_child(toggle)
		_rule_switches[key] = toggle
		_rules_box.add_child(row)
	_update_rules_toggle()


## A hint stands under its row, in the value column.
func _add_hint(options: GridContainer, hint: Label) -> void:
	options.add_child(Control.new())
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size.x = 260.0
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	options.add_child(hint)


## The seat choices from `most` down to the minimum, largest first.
func _fill_seats(most: int) -> void:
	_seat_choices.clear()
	_seats_option.clear()
	for seats in range(most, SiLimits.MIN_SEATS - 1, -1):
		_seat_choices.append(seats)
		_seats_option.add_item("%d players" % seats)


## A map takes 3 or 4 seats and sets its own points to win; the classic map takes the full range again.
func _on_scenario_chosen() -> void:
	var scenario := _chosen_scenario()
	var seats := _seat_choices[_seats_option.selected]
	_fill_seats(ScenarioText.MAX_MAP_SEATS if ScenarioText.is_map(scenario) else SiLimits.MAX_SEATS)
	_seats_option.select(maxi(_seat_choices.find(seats), 0))
	_points_spin.value = ScenarioText.POINTS[scenario]
	_scenario_hint.text = ScenarioText.HINTS[scenario]
	_keep_modes_apart()


## The mode replaces whole subsystems and is played on the classic map only: a chosen map takes the mode's entry out of
## the choice, a chosen mode fixes the map to Classic, and the hints say why.
func _on_ruleset_chosen() -> void:
	var ruleset := _chosen_ruleset()
	if ruleset == SiRuleset.TIDE_AND_WATCHFIRES:
		_scenario_option.select(SiScenario.VALUES.find(SiScenario.CLASSIC))
		_on_scenario_chosen()
	_points_spin.value = TideText.TIDE_POINTS if ruleset == SiRuleset.TIDE_AND_WATCHFIRES else ScenarioText.POINTS[_chosen_scenario()]
	_keep_modes_apart()


func _keep_modes_apart() -> void:
	var tide := _chosen_ruleset() == SiRuleset.TIDE_AND_WATCHFIRES
	var map := ScenarioText.is_map(_chosen_scenario())
	_scenario_option.disabled = tide
	_ruleset_option.set_item_disabled(SiRuleset.VALUES.find(SiRuleset.TIDE_AND_WATCHFIRES), map)
	_ruleset_hint.text = TideText.RULESET_HINTS[_chosen_ruleset()]
	if tide:
		_scenario_hint.text = "Tide and Watchfires is played on the classic map"
	elif map:
		_ruleset_hint.text = "A scenario map is played in the classic mode: the two do not combine"


func _chosen_ruleset() -> String:
	return SiRuleset.VALUES[_ruleset_option.selected]


## Whether the form's choices can go together; the mode and a scenario map cannot.
func combination_allowed() -> bool:
	return not (_chosen_ruleset() == SiRuleset.TIDE_AND_WATCHFIRES and ScenarioText.is_map(_chosen_scenario()))


func _chosen_scenario() -> String:
	return SiScenario.VALUES[_scenario_option.selected]


func _toggle_rules() -> void:
	_rules_box.visible = not _rules_box.visible
	_update_rules_toggle()


func _update_rules_toggle() -> void:
	var summary := RuleOptionsText.summary(_chosen_rules()).trim_prefix("Rules: ")
	var open := _rules_box.visible
	_rules_toggle.icon = HudGlyphs.chevron(open)
	_rules_toggle.text = "More rules"
	if not open and not summary.is_empty():
		_rules_toggle.text += "  \u00b7  " + summary


func _chosen_rules() -> SiRuleOptions:
	var rules := SiRuleOptions.new()
	for key: String in _rule_switches:
		rules.set(key, (_rule_switches[key] as CheckButton).button_pressed)
	return rules


func _refresh() -> void:
	Net.client.send_list_lobbies(0, SiLimits.MAX_LOBBIES_PER_PAGE)


func _on_lobbies(message: SiServerMessageLobbies) -> void:
	_table.show_lobbies(message.lobbies)


## Shows the create form in place of the table, or the table again.
func _show_form(shown: bool) -> void:
	_create_frame.visible = shown
	_create_problem.visible = false
	_list_frame.visible = not shown
	if shown:
		_lobby_name_edit.grab_focus.call_deferred()


func _unhandled_input(event: InputEvent) -> void:
	if _create_frame.visible and event.is_action_pressed("ui_cancel"):
		_show_form(false)
		get_viewport().set_input_as_handled()


func _on_create() -> void:
	var password := _create_password_edit.text
	_create_problem.visible = false
	if not combination_allowed():
		_create_problem.text = "Tide and Watchfires is played on the classic map. Choose one of the two."
		_create_problem.visible = true
		return
	_create_request = Net.client.send_create_lobby(
		_lobby_name_edit.text.strip_edges(),
		_seat_choices[_seats_option.selected],
		SiAwayPolicy.VALUES[_away_option.selected],
		SiDifficulty.VALUES[_difficulty_option.selected],
		null if password.is_empty() else password,
		int(_points_spin.value),
		_chosen_rules(),
		_chosen_scenario() if ScenarioText.is_map(_chosen_scenario()) else null,
		SiLimits.TURN_SECONDS_CHOICES[_turn_time_option.selected],
		SiRuleset.TIDE_AND_WATCHFIRES if _chosen_ruleset() == SiRuleset.TIDE_AND_WATCHFIRES else null,
	)
