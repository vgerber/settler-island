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
var _board := Board3D.new()
## Stands over the table below the messages while the own seat owes a discard.
var _discard_prompt := DiscardPrompt.new()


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
	for part: Control in [_status_cards, _turn_button, _status_bar, _discard_prompt, _corner]:
		add_child(part)
	_hud.target_filter_changed.connect(_board.set_target_filter)
	_hud.armed_changed.connect(_board.table_hud.set_armed)
	_hud.armed_changed.connect(_status_bar.set_armed)
	_hud.line_logged.connect(_ledger_popup.add_line)
	_hud.notified.connect(_status_bar.notify)
	_hud.pick_requested.connect(_board.table_hud.bank.begin_pick)
	_status_bar.turn_card.minimum_size_changed.connect(_fit_board)
	_discard_prompt.resized.connect(_place_discard_prompt)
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
	_turn_button.dock(_board.tray_front_pixel() + _board.position)


func board_3d() -> Board3D:
	return _board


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
	_board.table_hud.bind(player, seat_names)
	_board.table_hud.menus.bind(player, seat_names)
	_status_cards.bind(player, seat_names)
	_turn_button.bind(player)
	player.turn_cue.connect(_on_turn_cue)
	_status_bar.bind(player, seat_names)
	_wire_discard_prompt(_board.table_hud.hand)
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
	_place_discard_prompt()
	_hud.dock_steal(Rect2(table_area.position + global_position, table_area.size), _steal_bottom)


func _wire_discard_prompt(hand: OwnHand) -> void:
	var show := func() -> void: _discard_prompt.show_choice(hand.required(), hand.chosen_cards(), hand.matching() != null)
	hand.choice_changed.connect(show)
	_discard_prompt.unchoose_requested.connect(hand.unchoose)
	_discard_prompt.put_all_back_requested.connect(hand.put_back_all)
	_discard_prompt.confirm_requested.connect(hand.confirm)
	show.call()


## Centred over the table area, right under the messages.
func _place_discard_prompt() -> void:
	var covered := CARDS_MARGIN * 2.0 + PlayerStatusCard.WIDTH
	var width := _discard_prompt.get_combined_minimum_size().x
	_discard_prompt.position = Vector2(covered + (size.x - covered - width) * 0.5, TableStatusBar.RESERVED_HEIGHT + 4.0)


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
