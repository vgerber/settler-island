class_name GameScreen
extends Control
## Owns the `GameState` of the running game and its `EventPlayer`, and hands the player to its `BoardView` and `Hud`.
## The 2D board fills the HUD's free middle area, so the HUD decides the layout and the board follows it. The 3D
## board is in table mode: it fills the window, fits the island into that free area below the status bar, carries the
## bell, the bank and the trade mat, and the HUD drops the widgets they replace.

const CARDS_MARGIN := 12.0

@onready var _hud: Hud = %Hud

var state: GameState = null
var player := EventPlayer.new()
var _settings_popup: HudSettingsPopup = null
var _ledger_popup: HudLedgerPopup = null
var _dice_popup: HudDiceStatsPopup = null
## The turn card with the messages, the player status cards under it and the corner buttons, only in the 3D table; the
## island never sits under them. The result is a menu of the table.
var _corner: TableCornerButtons = null
var _status_bar: TableStatusBar = null
var _status_cards: PlayerStatusCards = null
var _turn_button: TableTurnButton = null
var _board: BoardView = null


func _ready() -> void:
	_board = _new_board()
	_board.name = "Board"
	_board.unique_name_in_owner = true
	_board.clip_contents = true
	add_child(_board)
	move_child(_board, 0)
	_board.owner = self
	player.name = "EventPlayer"
	add_child(player)
	player.sfx = Sfx
	_apply_settings()
	Settings.changed.connect(_apply_settings)
	player.auto_decline_changed.connect(func(value: bool) -> void: Settings.update("auto_decline_trades", value))
	_settings_popup = HudSettingsPopup.new()
	add_child(_settings_popup)
	_ledger_popup = HudLedgerPopup.new()
	add_child(_ledger_popup)
	_hud.leave_requested.connect(_leave)
	_hud.settings_requested.connect(_open_settings)
	_hud.target_filter_changed.connect(_board.set_target_filter)
	if _board is Board3D:
		var table := board_3d()
		_hud.set_table_mode(true)
		_status_cards = PlayerStatusCards.new()
		add_child(_status_cards)
		_turn_button = TableTurnButton.new()
		add_child(_turn_button)
		_status_bar = TableStatusBar.new()
		add_child(_status_bar)
		_hud.armed_changed.connect(table.table_hud.set_armed)
		_status_bar.turn_card.minimum_size_changed.connect(_fit_board)
		_corner = TableCornerButtons.new()
		add_child(_corner)
		_corner.settings_requested.connect(func() -> void: _settings_popup.open_below(_corner.gear.get_global_rect()))
		_dice_popup = HudDiceStatsPopup.new()
		add_child(_dice_popup)
		_corner.dice_requested.connect(func() -> void: _dice_popup.open_below(_corner.chart.get_global_rect()))
		_corner.ledger_requested.connect(func() -> void: _ledger_popup.open_below(_corner.book.get_global_rect()))
		_hud.armed_changed.connect(_status_bar.set_armed)
		_hud.line_logged.connect(_ledger_popup.add_line)
		_hud.notified.connect(_status_bar.notify)
		_status_bar.leave_requested.connect(_leave)
		table.table_hud.build_requested.connect(_hud.toggle_build)
		table.table_hud.play_requested.connect(_hud.play_card)
		_hud.pick_requested.connect(table.table_hud.bank.begin_pick)
		resized.connect(_fit_board)
	Net.client.lobby_state_received.connect(_on_lobby_state)
	_hud.board_slot.item_rect_changed.connect(_fit_board)
	_fit_board()


func _process(_delta: float) -> void:
	if _turn_button != null:
		_turn_button.dock(board_3d().tray_front_pixel() + board_3d().position)


func board_3d() -> Board3D:
	return _board as Board3D


func _exit_tree() -> void:
	if state != null:
		player.release()


func begin(started: SiServerMessageGameStarted) -> void:
	state = GameState.new(Net.client, started)
	state.refused.connect(_on_refused)
	player.bind(state)
	_board.bind(player)
	var seat_names := SeatNames.from_lobby(Net.lobby, started.seat)
	_hud.bind(player, seat_names)
	if _board is Board3D:
		(_board as Board3D).table_hud.bind(player, seat_names)
		(_board as Board3D).table_hud.menus.bind(player, seat_names)
		_status_cards.bind(player, seat_names)
		_turn_button.bind(player)
		player.turn_cue.connect(_on_turn_cue)
		_status_bar.bind(player, seat_names)
		_dice_popup.bind(player)


func _on_lobby_state(message: SiServerMessageLobbyState) -> void:
	if state != null:
		var seat_names := SeatNames.from_lobby(message.lobby, state.seat)
		_hud.show_names(seat_names)
		if _board is Board3D:
			(_board as Board3D).show_names(seat_names)
			(_board as Board3D).table_hud.menus.show_names(seat_names)
			_status_cards.show_names(seat_names)
			_status_bar.show_names(seat_names)


## The board view named by `Settings.board_view`; unknown names give the 2D board.
func _new_board() -> BoardView:
	if Settings.board_view == "3d":
		return Board3D.new()
	return Board.new()


## Places the 2D board over the HUD's board slot; the 3D board fills the window and fits its island into the slot.
func _fit_board() -> void:
	var slot := _hud.board_slot.get_global_rect()
	if _board is Board3D:
		_board.position = Vector2.ZERO
		_board.size = size
		var free := Rect2(slot.position - global_position, slot.size)
		_status_bar.position = free.position
		_status_bar.size = Vector2(free.size.x, TableStatusBar.RESERVED_HEIGHT)
		_status_cards.position = free.position + Vector2(CARDS_MARGIN, _status_bar.cards_top())
		_corner.position = free.position + Vector2(free.size.x - TableStatusBar.MARGIN - TableCornerButtons.WIDTH, TableStatusBar.MARGIN)
		var covered := CARDS_MARGIN * 2.0 + PlayerStatusCard.WIDTH
		var top := TableStatusBar.RESERVED_HEIGHT
		var table_area := Rect2(free.position + Vector2(covered, top), free.size - Vector2(covered, top))
		(_board as Board3D).set_fit_rect(table_area)
		_hud.dock_steal(Rect2(table_area.position + global_position, table_area.size), _steal_bottom)
		return
	_board.position = slot.position - global_position
	_board.size = slot.size


## The top of the own hand tray's count chips in global pixels.
func _steal_bottom() -> float:
	return _board.global_position.y + (_board as Board3D).tray_top()


func _apply_settings() -> void:
	player.speed_factor = Settings.speed_factor()
	player.skip_when_unfocused = Settings.skip_when_unfocused
	player.auto_decline = Settings.auto_decline_trades


func _leave() -> void:
	Net.client.send_leave_lobby()


func _open_settings() -> void:
	_settings_popup.open_below(_hud.settings_anchor())


## A refused action shows at once, never queued behind the events being played.
func _on_refused(message: String) -> void:
	_hud.notify(message, &"error")
	Sfx.play(&"sfx_error")


func _on_turn_cue(kind: StringName) -> void:
	if kind == &"turn" and player.animated():
		_status_cards.pulse_own()
