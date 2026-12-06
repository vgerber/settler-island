class_name TableHud
extends Node3D
## The 3D counterpart of `Hud`, built of meshes standing on the table: the own hand
## tray holds the cards and the supply rack builds (Roll and End turn are on the own status card). It follows the
## `EventPlayer` and reads only it, never `Net`; `HudLegal` decides what is enabled, as in `Hud`. `Hud` arms the build kinds, so it tells the armed kind here.

## A row of the supply rack was clicked: arm or disarm that build kind; `Hud` owns the armed kind.
signal build_requested(kind: Script)
## A development card of the hand was clicked.
signal play_requested(card: String)

var hand: OwnHand = null
var supply: OwnSupply = null

var stations: SeatStations = null
var bank: TableBank
var menus: TableMenus
## What is in the air; the hand, the rack and the stations show their counts after the flights.
var holds := CountHolds.new()
## Moves the cards of every part of the table: sway, hover, wobbles and glows.
var life := CardLife.new()

var _player: EventPlayer = null
var _legal: HudLegal = null
var _armed: Script = null
var _refresh_queued := false


func _init(controls: TableControls, seat_stations: SeatStations, trade_panel: TradePanel) -> void:
	stations = seat_stations
	stations.life = life
	name = "TableHud"
	add_child(stations)
	hand = OwnHand.new(controls, life)
	hand.play_requested.connect(play_requested.emit)
	hand.discard_chosen.connect(_player_act)
	add_child(hand)
	supply = OwnSupply.new(controls, life)
	supply.build_requested.connect(build_requested.emit)
	add_child(supply)
	bank = TableBank.new(controls, hand.trade_control, trade_panel, life)
	add_child(bank)
	menus = TableMenus.new(controls)
	add_child(menus)
	hand.give_requested.connect(trade_panel.add_give)
	trade_panel.refreshed.connect(_offer_giving)


## Stands the fixtures on the sea at the anchors; called again whenever the layout changes.
func place(anchors: BankAnchors, board_bounds: Rect2) -> void:
	hand.position = anchors.hand_point()
	supply.position = anchors.rack_point()
	stations.refresh()
	bank.place(anchors, stations.anchors, board_bounds)
	menus.place(anchors)


## Shows the counts `count_holds` lets through and redraws whenever it changes.
func use_holds(count_holds: CountHolds) -> void:
	holds = count_holds
	stations.holds = count_holds
	bank.holds = count_holds
	count_holds.changed.connect(bank.refresh)
	count_holds.changed.connect(_queue_refresh)


## Follows `event_player`; `seat_names` are the names the bank says.
func bind(event_player: EventPlayer, seat_names: SeatNames) -> void:
	_player = event_player
	_legal = HudLegal.new(_player)
	_player.committed.connect(_queue_refresh)
	_player.clocks().ran_out.connect(_on_time_ran_out)
	bank.bind(_player, seat_names)
	stations.show_names(seat_names)
	_queue_refresh()


func show_names(seat_names: SeatNames) -> void:
	bank.show_names(seat_names)
	stations.show_names(seat_names)
	_queue_refresh()


## The build kind the `Hud` armed (an action variant), null when none.
func set_armed(script: Script) -> void:
	_armed = script
	_queue_refresh()


func _process(delta: float) -> void:
	life.rate = _player.speed_factor if _player != null and _player.animated() else 0.0
	life.advance(delta)


func _queue_refresh() -> void:
	if _player == null or _refresh_queued:
		return
	_refresh_queued = true
	_refresh.call_deferred()


func _refresh() -> void:
	_refresh_queued = false
	stations.show_view(_player.shown_view)
	_refresh_own_side()


func _refresh_own_side() -> void:
	var view := _player.shown_view
	hand.set_active(view.current == _player.seat)
	supply.set_active(view.current == _player.seat)
	var playable: Dictionary[String, bool] = {}
	for card: String in HudLegal.play_actions:
		playable[card] = _legal.has(HudLegal.play_actions[card])
	for action in _player.legal_of(SiActionPlayProgress):
		playable[(action as SiActionPlayProgress).card] = true
	var own := holds.shown_own(view.own, view)
	hand.show_hand(own, _player.legal_of(SiActionDiscard), playable)
	var buildable: Dictionary[String, bool] = {}
	for kind in OwnSupply.KINDS + [OwnSupply.SHIP]:
		buildable[kind] = view.phase is SiPhaseMain and _legal.has(OwnSupply.build_actions[kind])
	var with_ships := view.scenario != SiScenario.CLASSIC
	supply.show_supply(holds.shown_public(view.players[_player.seat], view), own, buildable, _armed, with_ships)


## The own clock ran out: the trade, a pick on the bank piles and the cards lifted for a discard go.
func _on_time_ran_out(seat: int, _kind: String) -> void:
	if seat != _player.seat:
		return
	bank.panel.drop_for_timeout()
	bank.cancel_pick()
	hand.put_back_all()


func _offer_giving() -> void:
	hand.set_giving(bank.panel.giving_rooms())


func _player_act(action: SiAction) -> void:
	_player.act(action)

