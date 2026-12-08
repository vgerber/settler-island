class_name GameScreen
extends Control
## Owns the `GameState` of the running game and its `EventPlayer`, and hands the player to the 3D table and the `Hud`.
## The table fills the window and fits the island into the area below the status bar and right of the status cards; it
## carries the bell, the bank and the trade mat.

const CARDS_MARGIN := 12.0
const QUIT_WAIT_SECONDS := 1.5

@onready var _hud: Hud = %Hud

var state: GameState = null
var player := EventPlayer.new()
var _settings_popup: HudSettingsPopup = null
var _ledger_popup: HudLedgerPopup = null
var _dice_popup: HudDiceStatsPopup = null
## The turn card with the messages, the player status cards under it and the corner buttons; the island never sits
## under them. The result is a menu of the table.
var _corner := TableCornerButtons.new()
var _status_bar := TableStatusBar.new()
var _status_cards := PlayerStatusCards.new()
var _turn_button := TableTurnButton.new()
var _ship_buttons := TableShipButtons.new()
var _lode_panel := LodePanel.new()
## The Tide and Watchfires parts; every one stays hidden in the classic game.
var _tide_buttons := TideButtons.new()
var _tracks_popup := TracksPopup.new()
var _hand_popup := ProgressHandPopup.new()
var _target_panel := ProgressTargetPanel.new()
var _choice_panel := TideChoicePanel.new()
var _arrival_panel := TideArrivalPanel.new()
var _uncharted_chip := UnchartedChip.new()
var _deck_chip := DiceDeckChip.new()
var _board := Board3D.new()


func _ready() -> void:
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
	_dice_popup = HudDiceStatsPopup.new()
	add_child(_dice_popup)
	for part: Control in [_status_cards, _turn_button, _ship_buttons, _tide_buttons, _deck_chip, _uncharted_chip, _lode_panel, _choice_panel, _target_panel, _arrival_panel, _tracks_popup, _hand_popup, _status_bar, _corner]:
		add_child(part)
	_hud.attach_progress(_target_panel)
	_hud.armed_changed.connect(_tide_buttons.set_armed)
	_tide_buttons.arm_requested.connect(_hud.toggle_build)
	_tide_buttons.tracks_requested.connect(_tracks_popup.open_centered)
	_tide_buttons.cards_requested.connect(_hand_popup.open_centered)
	_hand_popup.play_requested.connect(_target_panel.begin)
	_choice_panel.tray_top = _board.tray_top
	_hud.target_filter_changed.connect(_board.set_target_filter)
	_hud.armed_changed.connect(_board.table_hud.set_armed)
	_hud.armed_changed.connect(_status_bar.set_armed)
	_hud.armed_changed.connect(_ship_buttons.set_armed)
	_ship_buttons.arm_requested.connect(_hud.toggle_build)
	_lode_panel.tray_top = _board.tray_top
	_board.corsair_victim_wanted.connect(_hud.choose_corsair_victim)
	_hud.progress_pick_requested.connect(_board.show_progress_options)
	_hud.progress_pick_ended.connect(_board.end_progress_pick)
	_board.progress_target_chosen.connect(_hud.choose_progress_target)
	_board.table_hud.hand.progress_requested.connect(_target_panel.begin)
	_hud.line_logged.connect(_ledger_popup.add_line)
	_hud.notified.connect(_status_bar.notify)
	_hud.pick_requested.connect(_board.table_hud.bank.begin_pick)
	_status_bar.turn_card.minimum_size_changed.connect(_fit_board)
	_status_bar.leave_requested.connect(_leave)
	_settings_popup.leave_requested.connect(_leave_from_settings)
	_corner.settings_requested.connect(func() -> void: _settings_popup.open_below(_corner.gear.get_global_rect()))
	_corner.dice_requested.connect(func() -> void: _dice_popup.open_below(_corner.chart.get_global_rect()))
	_corner.ledger_requested.connect(func() -> void: _ledger_popup.open_below(_corner.book.get_global_rect()))
	_board.table_hud.build_requested.connect(_hud.toggle_build)
	_board.table_hud.play_requested.connect(_hud.play_card)
	resized.connect(_fit_board)
	Net.client.lobby_state_received.connect(_on_lobby_state)
	_fit_board()


func _process(_delta: float) -> void:
	var tray := _docking_pixel()
	_turn_button.dock(tray)
	_deck_chip.dock(tray)
	_uncharted_chip.dock(tray, _deck_chip.visible)
	_ship_buttons.dock(_turn_button)
	_tide_buttons.dock(tray, _board.fixture_pixels(_board.position))
	_tide_buttons.hide_under([_board.trade_panel, _board.discard_panel, _arrival_panel, _choice_panel, _lode_panel, _target_panel])


## The tray's front pixel, moved just far enough that the buttons and chips docked to it stay inside the window when the camera is panned.
func _docking_pixel() -> Vector2:
	var tray := _board.tray_front_pixel() + _board.position
	if not is_finite(tray.x) or not is_finite(tray.y):
		return tray
	var margin := float(UiSpacing.SCREEN_MARGIN)
	var half := _turn_button.size.x / 2.0
	var left := half + (TableShipButtons.GAP + _ship_buttons.size.x if _ship_buttons.visible else 0.0)
	var right := half
	var bottom := TableTurnButton.GAP + _turn_button.size.y
	if _deck_chip.visible or _uncharted_chip.visible:
		right = maxf(right, DiceDeckChip.GAP.x + maxf(_deck_chip.size.x, _uncharted_chip.size.x))
		var rows := (1 if _deck_chip.visible else 0) + (1 if _uncharted_chip.visible else 0)
		bottom = maxf(bottom, DiceDeckChip.GAP.y + UnchartedChip.ROW * rows)
	var window := size
	return Vector2(
		clampf(tray.x, margin + left, maxf(window.x - margin - right, margin + left)),
		clampf(tray.y, margin, maxf(window.y - margin - bottom, margin)))


func board_3d() -> Board3D:
	return _board


func _exit_tree() -> void:
	if state != null:
		player.release()


func begin(started: SiServerMessageGameStarted) -> void:
	state = GameState.new(Net.client, started)
	state.refused.connect(_on_refused)
	state.clocks.take_lobby(Net.lobby)
	player.bind(state)
	# The server holds the clocks and the bots of a new game until its players see the board.
	_board.board_shown.connect(func() -> void: Net.client.send_game_ready(), CONNECT_ONE_SHOT)
	_board.bind(player)
	var seat_names := SeatNames.from_lobby(Net.lobby, started.seat)
	_hud.bind(player, seat_names)
	_board.table_hud.bind(player, seat_names)
	_board.table_hud.menus.bind(player, seat_names)
	_status_cards.bind(player, seat_names)
	_turn_button.bind(player)
	_deck_chip.bind(player)
	_uncharted_chip.bind(player)
	_ship_buttons.bind(player)
	_tide_buttons.bind(player)
	_tracks_popup.bind(player, seat_names)
	_hand_popup.bind(player)
	_target_panel.bind(player, seat_names)
	_choice_panel.bind(player, seat_names)
	_arrival_panel.bind(player, seat_names)
	_lode_panel.bind(player)
	player.turn_cue.connect(_on_turn_cue)
	_status_bar.bind(player, seat_names)
	_dice_popup.bind(player)


func _on_lobby_state(message: SiServerMessageLobbyState) -> void:
	if state == null:
		return
	var seat_names := SeatNames.from_lobby(message.lobby, state.seat)
	_hud.show_names(seat_names)
	_board.show_names(seat_names)
	_board.table_hud.menus.show_names(seat_names)
	_status_cards.show_names(seat_names)
	_status_bar.show_names(seat_names)
	_tracks_popup.show_names(seat_names)
	_target_panel.show_names(seat_names)
	_choice_panel.show_names(seat_names)
	_arrival_panel.show_names(seat_names)


## The board fills the window; its island fits the area the status bar and the status cards leave free.
func _fit_board() -> void:
	_board.position = Vector2.ZERO
	_board.size = size
	_status_bar.position = Vector2.ZERO
	_status_bar.size = Vector2(size.x, TableStatusBar.RESERVED_HEIGHT)
	_status_cards.position = Vector2(CARDS_MARGIN, _status_bar.cards_top())
	_corner.position = Vector2(size.x - TableStatusBar.MARGIN - TableCornerButtons.WIDTH, TableStatusBar.MARGIN)
	var covered := CARDS_MARGIN * 2.0 + PlayerStatusCard.WIDTH
	var top := TableStatusBar.RESERVED_HEIGHT
	var table_area := Rect2(Vector2(covered, top), size - Vector2(covered, top))
	_board.set_fit_rect(table_area)
	_lode_panel.dock(Rect2(table_area.position, table_area.size))
	_choice_panel.dock(Rect2(table_area.position, table_area.size))
	_arrival_panel.dock(Rect2(table_area.position, table_area.size))
	_target_panel.dock(Rect2(table_area.position, table_area.size))
	_hud.dock_steal(Rect2(table_area.position + global_position, table_area.size), _steal_bottom)


## Whether an open docked panel stands over `rect` (in this screen's pixels).

## The top of the own hand tray's count chips in global pixels.
func _steal_bottom() -> float:
	return _board.global_position.y + _board.tray_top()


func _apply_settings() -> void:
	player.speed_factor = Settings.speed_factor()
	player.skip_when_unfocused = Settings.skip_when_unfocused
	player.auto_decline = Settings.auto_decline_trades
	_board.flat_tiles = Settings.flat_tiles()


func _leave() -> void:
	Net.client.send_leave_lobby()


func _leave_from_settings(quit_afterwards: bool) -> void:
	_settings_popup.hide()
	_leave()
	if quit_afterwards:
		# The server's answer shows the leave went out; the timer covers a connection that is gone.
		Net.client.lobby_left_received.connect(func(_message: SiServerMessageLobbyLeft) -> void: get_tree().quit(), CONNECT_ONE_SHOT)
		get_tree().create_timer(QUIT_WAIT_SECONDS).timeout.connect(get_tree().quit)


## A refused action shows at once, never queued behind the events being played.
func _on_refused(message: String) -> void:
	_hud.notify(message, &"error")
	Sfx.play(&"sfx_error")


func _on_turn_cue(kind: StringName) -> void:
	if kind == &"turn" and player.animated():
		_status_cards.pulse_own()
