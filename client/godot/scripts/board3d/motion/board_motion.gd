class_name BoardMotion
extends Node3D
## The motion of the 3D table: dice on their tray, pieces dropping in, cards flying over the table. `Board3D`
## creates one, binds it to its `EventPlayer` and calls `commit` after each redraw; the layers listen to the
## player's events themselves. With animations off nothing moves, the dice only appear on their faces.

## A player holding more cards than this must discard when a 7 is rolled (the rules engine's limit).
const DISCARD_ABOVE := 7

var dice := DiceTray.new()
var pieces := PieceMotion.new()
var cards := CardFlights.new()
var pulses := BoardPulses.new()
var awards := AwardBadges.new()
var seat_pulses := SeatPulses.new()
var celebration := WinCelebration.new()
var banner := TableBanner.new()

var _player: EventPlayer = null
var _scene: BoardScene = null
var _layout: TableLayout = null
var _ends: FlightEnds = null
var _layers: Array[MotionLayer] = [dice, pieces, cards, pulses, awards, seat_pulses, celebration, banner]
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
	pulses.scene = board_scene
	celebration.scene = board_scene
	seat_pulses.scene = board_scene
	for layer in _layers:
		layer.player = event_player
		layer.ends = flight_ends
	_player.event_started.connect(_on_event)
	_player.register_consumer(finish_all, [&"DiceRolled"])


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
	_ends.layout = _layout
	for layer in _layers:
		layer.layout = _layout
	dice.place(_layout, new_game)
	if view == _committed:
		return
	_committed = view
	pieces.finish_all()


func _on_event(event: SiEvent) -> void:
	if _layout == null:
		return
	if event is SiEventDiceRolled:
		dice.roll(event as SiEventDiceRolled, _player.animated())
	if not _player.animated():
		return
	if event is SiEventDiceRolled:
		pulses.dice(event as SiEventDiceRolled)
		_seven(event as SiEventDiceRolled)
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
		_award("Longest road!", (event as SiEventLongestRoadChanged).holder)
	elif event is SiEventLargestArmyChanged:
		awards.army(event as SiEventLargestArmyChanged)
		_award("Largest army!", (event as SiEventLargestArmyChanged).holder)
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
	cards.on_event(event)


## A 7 shows the banner with the seats that hold more than seven cards and so must discard.
func _seven(event: SiEventDiceRolled) -> void:
	if event.first + event.second != 7:
		return
	var discarding: Array[int] = []
	for public in _player.shown_view.players:
		if public.resource_count > DISCARD_ABOVE:
			discarding.append(public.seat)
	banner.seven(discarding)


## The banner of an award names its new holder; an award nobody holds any more has none.
func _award(title: String, holder: Variant) -> void:
	if holder != null:
		banner.award(title, int(holder))
