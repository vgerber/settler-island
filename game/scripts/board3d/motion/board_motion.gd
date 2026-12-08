class_name BoardMotion
extends Node3D
## The motion of the 3D table: dice on their tray, pieces dropping in, cards flying over the table. `Board3D`
## creates one, binds it to its `EventPlayer` and calls `commit` after each redraw; the layers listen to the
## player's events themselves. With animations off nothing moves, the dice only appear on their faces.

var dice := DiceTray.new()
var pieces := PieceMotion.new()
var sea := SeaMotion.new()
var cards := CardFlights.new()
var pulses := BoardPulses.new()
var awards := AwardBadges.new()
var seat_pulses := SeatPulses.new()
var deal := DealMotion.new()
var celebration := WinCelebration.new()
var tide := TideGauge.new()
var tide_pieces := TideMotion.new()

## Events whose sound the layers time at the moment of contact, so `EventCues` stays silent for them.
const CLAIMED_SOUNDS: Array[StringName] = [
	&"DiceRolled", &"ResourcesProduced", &"ResourcesPaid", &"CardsDiscarded", &"ResourceStolen", &"BankTraded",
	&"TradeCompleted", &"YearOfPlentyTaken", &"MonopolyTaken", &"DevelopmentCardBought", &"DevelopmentCardPlayed",
	&"SettlementPlaced", &"RoadPlaced", &"CityBuilt", &"RobberMoved", &"LongestRoadChanged", &"LargestArmyChanged",
	&"TradeOffered", &"GameWon",
]

var _player: EventPlayer = null
var _scene: BoardScene = null
var _layout: TableLayout = null
var _ends: FlightEnds = null
var _layers: Array[MotionLayer] = [dice, pieces, sea, cards, pulses, awards, seat_pulses, celebration, deal, tide, tide_pieces]
var _keep_clear: Array[Rect2] = []
var _keep_inside := Rect2()
var _built_corners := -1
var _committed: SiPlayerView = null


func _init() -> void:
	name = "BoardMotion"
	for layer in _layers:
		add_child(layer)


func bind(event_player: EventPlayer, board_scene: BoardScene, flight_ends: FlightEnds) -> void:
	_player = event_player
	_scene = board_scene
	_ends = flight_ends
	pieces.scene = board_scene
	sea.scene = board_scene
	deal.scene = board_scene
	pulses.scene = board_scene
	celebration.scene = board_scene
	tide_pieces.scene = board_scene
	seat_pulses.scene = board_scene
	for layer in _layers:
		layer.player = event_player
		layer.ends = flight_ends
	_player.event_started.connect(_on_event)
	_player.register_consumer(finish_all, CLAIMED_SOUNDS)


func unbind() -> void:
	_player.unregister_consumer(finish_all)


## Ends everything in motion at its end state and frees the transient nodes; dice stay on their faces.
func finish_all() -> void:
	for layer in _layers:
		layer.finish_all()


## Called after the scene equals the shown view: the static pieces now show what the ghosts showed, so the ghosts
## go in the same call. Dice and card flights are not state and play on.
func commit(geometry: BoardGeometry) -> void:
	var view := _player.shown_view
	var new_game := view.board.corners.size() != _built_corners
	_built_corners = view.board.corners.size()
	_layout = TableLayout.new(_scene, geometry)
	_layout.keep_clear = _keep_clear
	_layout.keep_inside = _keep_inside
	_ends.layout = _layout
	for layer in _layers:
		layer.layout = _layout
	dice.place(_layout, new_game)
	tide.show_tide(view.tide)
	if view == _committed:
		return
	_committed = view
	pieces.finish_all()
	sea.finish_all()
	tide_pieces.finish_all()


## Stands the tray clear of the other fixtures and on the screen (see `TableLayout.keep_clear`); they move with the window size.
func keep_tray_clear(rects: Array[Rect2], inside: Rect2) -> void:
	_keep_clear = rects
	_keep_inside = inside
	if _layout == null:
		return
	_layout.set_keep_clear(rects, inside)
	dice.place(_layout, false)
	tide.show_tide(_player.shown_view.tide)


## The middle of the dice tray in world units, ZERO before the first commit.
func tray_center() -> Vector3:
	return Vector3.ZERO if _layout == null else _layout.tray_center()


## The middle of the dice tray's front edge in world units, INF before the first commit.
func tray_front() -> Vector3:
	if _layout == null:
		return Vector3.INF
	return _layout.tray_center() + Vector3(0.0, 0.0, TableLayout.TRAY_SIZE.y / 2.0)


## With animations off nothing lands, so a claimed event gets its plain cue at once (the dice play their own).
func _cue_without_motion(event: SiEvent) -> void:
	if CLAIMED_SOUNDS.has(EventCues.variant(event)) and not event is SiEventDiceRolled:
		_player.play_sound(EventCues.hook(event, _player.seat, _player.open_offer))


func _on_event(event: SiEvent) -> void:
	if _layout == null:
		return
	deal.finish_all()
	if event is SiEventDiceRolled:
		dice.roll(event as SiEventDiceRolled, _player.animated())
	elif event is SiEventEventDieRolled:
		dice.roll_event_die(event as SiEventEventDieRolled, _player.animated())
	if not _player.animated():
		_cue_without_motion(event)
		return
	if event is SiEventDiceRolled:
		pulses.dice(event as SiEventDiceRolled)
	if event is SiEventSettlementPlaced:
		pieces.settlement(event as SiEventSettlementPlaced)
	elif event is SiEventRoadPlaced:
		pieces.road(event as SiEventRoadPlaced)
	elif event is SiEventCityBuilt:
		pieces.city(event as SiEventCityBuilt)
	elif event is SiEventRobberMoved:
		pieces.robber(event as SiEventRobberMoved)
	elif event is SiEventLongestRoadChanged:
		awards.road(event as SiEventLongestRoadChanged)
	elif event is SiEventLargestArmyChanged:
		awards.army(event as SiEventLargestArmyChanged)
	elif event is SiEventTradeOffered:
		seat_pulses.offered(event as SiEventTradeOffered)
	elif event is SiEventTradeAnswered:
		seat_pulses.answered(event as SiEventTradeAnswered)
	elif event is SiEventTradeCancelled:
		seat_pulses.cancelled(event as SiEventTradeCancelled)
	elif event is SiEventTurnStarted:
		seat_pulses.turn_started(event as SiEventTurnStarted)
	elif event is SiEventGameWon:
		celebration.win(event as SiEventGameWon)
	sea.on_event(event)
	cards.on_event(event)
	tide.on_event(event)
	tide_pieces.on_event(event)

