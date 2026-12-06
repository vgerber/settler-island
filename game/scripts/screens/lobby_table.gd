class_name LobbyTable
extends PanelContainer
## The lobby browser's inset table: a column header over one `LobbyRow` per lobby, of which at most one is open. Rows
## are kept by lobby id across refreshes, so an open row and a half typed password survive the list's auto refresh.

signal join_requested(lobby_id: int, password: Variant)

const EMPTY_TEXT := "No tables yet. Start one with New lobby."

var _rows := HudUi.vbox(UiSpacing.SPACE_XS)
var _scroll := ScrollContainer.new()
var _empty := HudUi.label(EMPTY_TEXT, &"MutedLabel")
var _by_id: Dictionary = {}
var _open_id := -1


func _init() -> void:
	theme_type_variation = &"WellPanel"
	var column := HudUi.vbox(UiSpacing.SPACE_S)
	add_child(column)
	column.add_child(_header())
	column.add_child(HSeparator.new())
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.get_v_scroll_bar().theme_type_variation = &"WellScrollBar"
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_rows)
	column.add_child(_scroll)
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_empty.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(_empty)
	_rows.name = "LobbyRows"
	_empty.name = "EmptyLabel"


## The column titles, laid out like a row's summary line (same widths, same row padding).
func _header() -> Control:
	var margin := MarginContainer.new()
	for side: String in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, UiSpacing.SPACE_M)
	var line := HudUi.hbox(LobbyRow.GAP)
	margin.add_child(line)
	for column: Array in [["", LobbyRow.LOCK_WIDTH], ["Table", 0.0], ["Players", LobbyRow.PLAYERS_WIDTH], ["Status", LobbyRow.STATUS_WIDTH],
			["To win", LobbyRow.POINTS_WIDTH], ["Turn", LobbyRow.TURN_WIDTH], ["", LobbyRow.CHEVRON_WIDTH]]:
		var title := HudUi.label(column[0].to_upper(), &"WellLabel")
		if column[1] == 0.0:
			title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			line.add_child(title)
		else:
			line.add_child(LobbyRow.cell(title, column[1]))
	return margin


func show_lobbies(lobbies: Array[SiLobbySummary]) -> void:
	var listed: Dictionary = {}
	for index in lobbies.size():
		var lobby := lobbies[index]
		var row: LobbyRow = _by_id.get(lobby.info.id, null)
		if row == null:
			row = _new_row(lobby.info.id)
		row.show_lobby(lobby, index % 2 == 1)
		_rows.move_child(row, index)
		listed[lobby.info.id] = row
	for id: int in _by_id:
		if not listed.has(id):
			_rows.remove_child(_by_id[id])
			(_by_id[id] as Node).queue_free()
	_by_id = listed
	if not _by_id.has(_open_id):
		_open_id = -1
	_empty.visible = lobbies.is_empty()
	_scroll.visible = not lobbies.is_empty()


## Opens the row of `id` and tells there why joining failed; false when that lobby is no longer listed.
func show_join_problem(id: int, text: String, wrong_password: bool) -> bool:
	if not _by_id.has(id):
		return false
	_set_open(true, id)
	(_by_id[id] as LobbyRow).show_problem(text, wrong_password)
	return true


func _new_row(id: int) -> LobbyRow:
	var row := LobbyRow.new()
	row.name = "LobbyRow%d" % id
	row.open_requested.connect(_set_open.bind(id))
	row.join_requested.connect(func(password: Variant) -> void: join_requested.emit(id, password))
	_rows.add_child(row)
	return row


func _set_open(open: bool, id: int) -> void:
	_open_id = id if open else -1
	for row_id: int in _by_id:
		(_by_id[row_id] as LobbyRow).set_open(row_id == _open_id)
