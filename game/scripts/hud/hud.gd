class_name Hud
extends Control
## The game's rules of play for the 3D table: build mode (keys 1 to 3, shift, escape), the shortcuts for rolling and
## ending the turn, the target filter of the board, the steal choice and the log lines of the ledger. The 3D table draws
## everything else. Reads only the player, never `Net`; legal actions decide what is enabled.

## The action variants whose board targets are shown: everything, or only the armed build kind in `Main`.
signal target_filter_changed(kinds: Array[Script])
## The build kind that board clicks place changed (null: none); the 3D table's status bar follows it.
signal armed_changed(kind: Script)
## The monopoly and year of plenty plays ask the 3D bank piles for their picks (the play action's class).
signal pick_requested(script: Script)
## A message for the player (a refused action, news from a while away); the 3D table shows it in its status bar.
signal notified(text: String, kind: StringName)
## A log line of an event that just started; the 3D table keeps them in its ledger.
signal line_logged(text: String, seat: int)
## A progress card asks for a target on the board (a tile, a corner or an edge): the card and the legal targets of that
## step. The 3D table marks them and answers a click with `choose_progress_target`; `progress_pick_ended` drops the marks.
signal progress_pick_requested(card: String, options: Array[SiProgressTarget])
signal progress_pick_ended

var player: EventPlayer = null
var _build_keys := {KEY_1: SiActionBuildRoad, KEY_2: SiActionBuildSettlement, KEY_3: SiActionBuildCity, KEY_4: SiActionBuildShip}
var names := SeatNames.new()
var _legal: HudLegal = null
var _progress: ProgressTargetPanel = null
var _steal_list := HudActionList.new()
## The build kind (an action variant) that board clicks place, or null.
var _armed: Script = null
var _shift_on_click := false
var _shown_filter: Array[Script] = []
var _filter_sent := false
var _refresh_queued := false
var _beat_events: Array[SiEvent] = []

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_steal_list)
	_steal_list.chosen.connect(_act)


## Starts showing `game_state`. `seat_names` falls back to "Seat N" when no lobby is known.
func bind(event_player: EventPlayer, seat_names: SeatNames = null) -> void:
	player = event_player
	names = seat_names if seat_names != null else SeatNames.new()
	names.own_seat = player.seat
	names.seafaring = names.seafaring or HudText.is_seafaring(player.shown_view)
	_legal = HudLegal.new(player)
	player.names = names
	player.beat_started.connect(_on_beat_started)
	player.event_started.connect(_on_event_started)
	player.committed.connect(_on_committed)
	player.toast_requested.connect(notify)
	player.clocks().ran_out.connect(_on_time_ran_out)
	_refresh()


## Takes the panel that plays progress cards; its board steps and its end are passed on through the signals above.
func attach_progress(panel: ProgressTargetPanel) -> void:
	_progress = panel
	panel.board_pick_requested.connect(progress_pick_requested.emit)
	panel.ended.connect(progress_pick_ended.emit)


## The board picked `target` for the progress card being played (a legal one; anything else is ignored).
func choose_progress_target(target: SiProgressTarget) -> void:
	if _progress != null:
		_progress.choose(target)


## Passes `text` to the table's status bar.
func notify(text: String, kind: StringName = &"info") -> void:
	notified.emit(text, kind)


## Takes the seats of a newer `LobbyState`, as players leave and rejoin during the game.
func show_names(seat_names: SeatNames) -> void:
	names = seat_names
	names.seafaring = names.seafaring or HudText.is_seafaring(player.shown_view)
	player.names = names
	_queue_refresh()


func _input(event: InputEvent) -> void:
	if player == null or not is_visible_in_tree():
		return
	var click := event as InputEventMouseButton
	if click != null and click.pressed:
		_shift_on_click = click.shift_pressed
		if click.button_index == MOUSE_BUTTON_RIGHT and _armed != null:
			_disarm()
		return
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.keycode == KEY_ESCAPE and _armed != null:
		_disarm()
	elif _build_keys.has(key.keycode):
		_arm(_build_keys[key.keycode])
	elif key.keycode == KEY_SPACE and _legal.has(SiActionRollDice):
		_act_first(SiActionRollDice)
	elif key.keycode in [KEY_ENTER, KEY_KP_ENTER] and _legal.has(SiActionEndTurn):
		_act_first(SiActionEndTurn)
	else:
		return
	get_viewport().set_input_as_handled()


func _on_beat_started(events: Array[SiEvent]) -> void:
	_beat_events = events


## The log line appears when the event starts, so the log never runs ahead of the shown state.
func _on_event_started(event: SiEvent) -> void:
	# Phase changes repeat what the status bar shows and would drown the ledger.
	if event is SiEventPhaseChanged:
		return
	line_logged.emit(HudText.event_line(event, names), HudEventLog.seat_of(event))


func _on_time_ran_out(seat: int, kind: String) -> void:
	line_logged.emit(HudText.time_ran_out_line(seat, names), seat)
	if seat != player.seat:
		return
	reset_local()
	notify("Time ran out - a bot %s" % ("finished your turn" if kind == SiClockKind.TURN else "answered for you"), &"info")


## Drops what the player had half done when the own clock ran out: the armed build, the steal choice. The state
## update that follows decides the rest; whichever message comes first, the choices are the legal actions.
func reset_local() -> void:
	_shift_on_click = false
	_set_armed(null)
	_steal_list.hide()
	_queue_refresh()


func _on_committed() -> void:
	if _armed != null and not _shift_on_click and _built_by_own_seat(_beat_events):
		_set_armed(null)
	_beat_events = []
	_queue_refresh()


func _built_by_own_seat(events: Array[SiEvent]) -> bool:
	for event in events:
		var built := event is SiEventSettlementPlaced or event is SiEventRoadPlaced or event is SiEventCityBuilt
		built = built or event is SiEventShipBuilt or event is SiEventShipMoved
		built = built or event is SiEventWallBuilt or event is SiEventWatchfireBuilt or event is SiEventWatchfireLit or event is SiEventWatchfireRaised
		if built and int(event.get("seat")) == names.own_seat:
			return true
	return false


## Deferred so a button press that acts never sees its widgets change under it.
func _queue_refresh() -> void:
	if player == null or _refresh_queued:
		return
	_refresh_queued = true
	_refresh.call_deferred()


func _refresh() -> void:
	_refresh_queued = false
	_keep_armed_kind_valid()
	_refresh_steal()
	_refresh_target_filter()


## Build mode ends with the Main phase; a kind that stops being legal (cards spent) disarms too.
func _keep_armed_kind_valid() -> void:
	if _armed == null:
		return
	if not player.shown_view.phase is SiPhaseMain:
		_set_armed(null)
	# An empty list is the moment between an action and its answer, not a verdict.
	elif not player.shown_legal_actions.is_empty() and not _legal.has(_armed):
		_set_armed(null)


## The steal choice stands above the hand tray of the table.
func dock_steal(area: Rect2, bottom: Callable) -> void:
	_steal_list.dock(area, bottom)


func _refresh_target_filter() -> void:
	var kinds: Array[Script] = BoardTarget.all_scripts
	if player.shown_view.phase is SiPhaseMain:
		kinds = []
		if _armed != null:
			kinds.append(_armed)
	if not _filter_sent or kinds != _shown_filter:
		_filter_sent = true
		_shown_filter = kinds
		target_filter_changed.emit(kinds)


func _refresh_steal() -> void:
	# Between an action and its answer nothing is legal; the list stays until the answer says otherwise.
	if not player.shown_legal_actions.is_empty() and _steal_list.visible and not _legal.has(_steal_list.depends_on):
		_steal_list.hide()
	var steals := player.legal_of(SiActionSteal)
	if steals.size() == 1:
		_steal_from_only_victim(steals[0] as SiActionSteal)
	elif not steals.is_empty() and not _steal_list.visible:
		_open_steal(steals)


func _set_armed(script: Script) -> void:
	if script == _armed:
		return
	_armed = script
	armed_changed.emit(script)


func _arm(script: Script) -> void:
	if player.shown_view.phase is SiPhaseMain and _legal.has(script):
		_set_armed(script)
		_queue_refresh()


func _disarm() -> void:
	_set_armed(null)
	_queue_refresh()


## Arms the build kind (or the ship move, which the board picks in two clicks), or disarms it when it is the armed one.
func toggle_build(script: Script) -> void:
	if _armed == script:
		_disarm()
		return
	_arm(script)


func _act(action: SiAction) -> void:
	player.act(action)


func _act_first(script: Script) -> void:
	var matching := player.legal_of(script)
	if not matching.is_empty():
		player.act(matching[0])


## Plays the development card; the two that need a choice ask the bank piles.
func play_card(card: String) -> void:
	match card:
		SiDevelopmentCard.YEAR_OF_PLENTY:
			pick_requested.emit(SiActionPlayYearOfPlenty)
		SiDevelopmentCard.MONOPOLY:
			pick_requested.emit(SiActionPlayMonopoly)
		_:
			_act_first(HudLegal.play_actions[card])


## One possible victim is no choice: the card is taken at once and a message says from whom.
func _steal_from_only_victim(steal: SiActionSteal) -> void:
	notify("You rob %s" % names.name_of(steal.victim))
	_act(steal)


## The board found a corsair tile with several victims: the player picks whom to rob, and the choice sends the move.
func choose_corsair_victim(moves: Array[SiAction]) -> void:
	var entries: Array = []
	for action in moves:
		var victim := int((action as SiActionMoveCorsair).victim)
		var cards := player.shown_view.players[victim].resource_count
		entries.append([names.name_of(victim), "%d cards" % cards, action, victim])
	_steal_list.open("Whom to rob?", entries, SiActionMoveCorsair)


func _open_steal(steals: Array[SiAction]) -> void:
	var entries: Array = []
	for action in steals:
		var victim := (action as SiActionSteal).victim
		var cards := player.shown_view.players[victim].resource_count
		entries.append([names.name_of(victim), "%d cards" % cards, action, victim])
	_steal_list.open("Whom to rob?", entries, SiActionSteal)
