extends SceneTree
## Runs inside a copy of the game project: every flight of the 3D table lands on the right place. For each event of
## the motion table (doc/design/3d-motion.md) played once at normal speed with the holds of its beat, it checks that
## the flights start at the source anchors and end within 0.02 of the destination anchors, that the stack the card
## reaches shows the card on that very spot once it landed, and that no stack count rises before a flight landed.
## Usage: godot --headless --path <copy of game> -s motion_targets_test.gd -- <fixtures.json>

const TOLERANCE := 0.02
const KINDS: Array[String] = ["road", "settlement", "city"]
const MAX_SECONDS := 4.0
## The events that change a card count, and the cases here that play each; any other event of the protocol must be
## listed in `NO_CARDS`, so a new event type fails this test until it is sorted into one of the two.
const CARD_EVENTS := {
	"ResourcesProduced": ["produced own", "produced other"],
	"ResourcesPaid": ["paid own", "paid other"],
	"CardsDiscarded": ["discarded own"],
	"ResourceStolen": ["stolen by own", "stolen from own", "stolen between others"],
	"BankTraded": ["bank trade"],
	"TradeCompleted": ["trade completed"],
	"YearOfPlentyTaken": ["year of plenty"],
	"MonopolyTaken": ["monopoly by own", "monopoly by other"],
	"DevelopmentCardBought": ["dev bought own", "dev bought other"],
	"DevelopmentCardPlayed": ["dev played own", "dev played other"],
	"TurnEnded": ["dev cards ripen"],
}
const NO_CARDS: Array[String] = [
	"DiceRolled", "SettlementPlaced", "RoadPlaced", "CityBuilt", "RobberMoved", "LongestRoadChanged",
	"LargestArmyChanged", "HarbourMasterChanged", "TradeOffered", "TradeAnswered", "TradeCancelled", "TurnStarted",
	"PartnerTurnStarted", "PhaseChanged", "GameWon", "ShipBuilt", "ShipMoved", "LandfallEarned", "CorsairMoved",
	# No flight yet: the lode's cards and the charting harvest appear in the hand at once until the 3D client draws
	# lodes and the mist.
	"LodeChosen", "TileCharted", "ShipStranded",
	# No flight yet: commodities and track levels change at once until the 3D client draws them.
	"TrackRaised", "LandmarkChanged",
	# No flight yet: the tide, watchfires and walls change at once until the 3D client draws them.
	"EventDieRolled", "TideRose", "TideArrived", "KeepersMarkTaken", "WatchfiresDarkened", "CityFlooded",
	"WallBuilt", "WallLost", "WatchfireBuilt", "WatchfireRaised", "WatchfireLit", "WatchfireMoved",
	"WatchfireDisplaced", "RobberChased",
	# No flight yet: progress cards and the cards their effects move change at once until the 3D client draws them.
	"ProgressCardDrawn", "ProgressCardPlayed", "ProgressCardDiscarded", "CardsTaken", "PedlarMoved",
]

var _fixtures: Dictionary = {}
var _started := false
var _failures: PackedStringArray = []
var _board: Board3D = null
var _client := SiRecordingClient.new()
var _anchors: BankAnchors = null
var _seats: SeatAnchors = null
var _layout: TableLayout = null
var _own := 0
var _other := 1
var _third := 2


func _init() -> void:
	var text := FileAccess.get_file_as_string(SiTestSupport.argument(0))
	_fixtures = JSON.parse_string(text) if not text.is_empty() else {}


func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	root.size = Vector2i(1600, 900)
	_run()
	return false


func _run() -> void:
	if _fixtures.is_empty():
		SiTestSupport.finish(self, 1, "TARGETS_FAILED missing fixtures")
		return
	await _build_board()
	var cases := _cases()
	_check_every_event_is_swept(cases)
	for entry: Dictionary in cases:
		await _play(entry)
	_board.player.release()
	_board.free()
	_client.free()
	if _failures.is_empty():
		SiTestSupport.finish(self, 0, "TARGETS_OK")
		return
	SiTestSupport.finish(self, 1, "TARGETS_FAILED %s" % "; ".join(_failures))


func _build_board() -> void:
	var started := SiServerMessage.from_dict(_fixtures["middle"]) as SiServerMessageGameStarted
	_board = Board3D.new()
	root.add_child(_board)
	_board.size = Vector2(1260.0, 676.0)
	var player := EventPlayer.new()
	_board.add_child(player)
	player.bind(GameState.new(_client, started))
	_board.bind(player)
	_board.table_hud.bind(player, SeatNames.new())
	player.speed_factor = 1.0
	_own = player.seat
	_other = (_own + 1) % player.shown_view.players.size()
	_third = (_own + 2) % player.shown_view.players.size()
	await _frames(2)
	_anchors = BankAnchors.new(_board.camera_rig)
	_anchors.own_seat = _own
	_seats = _board.seat_anchors
	_layout = TableLayout.new(_board.scene, _board.geometry)


func _frames(count: int) -> void:
	for _frame in count:
		await process_frame


## Every event the protocol has either changes cards and has its cases here, or is known to change none.
func _check_every_event_is_swept(cases: Array[Dictionary]) -> void:
	var names: Array[String] = []
	for entry in cases:
		names.append(entry["name"])
	for variant: String in CARD_EVENTS:
		for case_name: String in CARD_EVENTS[variant]:
			if not names.has(case_name):
				_fail("sweep: %s has no case '%s'" % [variant, case_name])
	var directory := DirAccess.open("res://settler_island_api")
	for file in directory.get_files():
		if not file.begins_with("SiEvent") or not file.ends_with(".gd") or file == "SiEvent.gd":
			continue
		var variant := file.trim_prefix("SiEvent").trim_suffix(".gd")
		if not CARD_EVENTS.has(variant) and not NO_CARDS.has(variant):
			_fail("sweep: event %s is in neither CARD_EVENTS nor NO_CARDS" % variant)


func _fail(message: String) -> void:
	_failures.append(message)


## Plays one case: the event starts, its beat holds, the next view commits, the flights land. `base` and `next` are
## the views before and after; `from`, `to` the anchors the flights must connect; `landed` the nodes that then show
## the arrived cards.
func _play(entry: Dictionary) -> void:
	var name: String = entry["name"]
	var player := _board.player
	var base := _base_view()
	if entry.has("prepare"):
		(entry["prepare"] as Callable).call(base)
	var next := SiPlayerView.from_dict(base.to_dict())
	(entry["change"] as Callable).call(next)
	player.shown_view = base
	player.committed.emit()
	await _frames(3)
	_board.motion.finish_all()
	var before := _displayed()
	var event: SiEvent = entry["event"]
	player.event_started.emit(event)
	var paths := _paths()
	_check_paths(name, paths, entry)
	_check_a_changed_count_has_a_flight(name, paths, base, next)
	if entry.has("stops"):
		_check_stops(name, paths, entry["stops"])
	var air := _in_air()
	var ledger := {"air": air, "shown": before, "early": ""}
	if entry.has("at_once"):
		await _frames(2)
		(entry["at_once"] as Callable).call(name)
	var hold := EventCues.hold_milliseconds(event) / 1000.0
	await _watch(name, hold, ledger, air)
	player.shown_view = next
	player.committed.emit()
	await _watch(name, MAX_SECONDS, ledger, air, true)
	await _frames(2)
	if _in_air() > 0:
		_fail("%s: flights still in the air after %.0f s" % [name, MAX_SECONDS])
	var after := _displayed()
	var expected := _counts_of(next)
	for key: String in expected:
		if after[key] != expected[key]:
			_fail("%s: %s shows %d, the view says %d" % [name, key, after[key], expected[key]])
	if entry.has("landed"):
		_check_landed(name, (entry["landed"] as Callable).call(), entry.get("to", []))


## Samples every frame for `seconds` (or until all flights landed): a count must not rise before a flight landed.
func _watch(name: String, seconds: float, ledger: Dictionary, air_at_start: int, until_landed := false) -> void:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		await process_frame
		var landed := air_at_start - _in_air()
		var risen := 0
		var shown := _displayed()
		for key: String in shown:
			risen += maxi(shown[key] - ledger["shown"][key], 0) if _is_arrival(key) else 0
		if risen > landed:
			_fail("%s: counts rose by %d with only %d flights landed" % [name, risen, landed])
			return
		if until_landed and _in_air() == 0:
			return


## Counts of stacks cards arrive at; supply and the hand of the owner also fall, which is no arrival.
func _is_arrival(key: String) -> bool:
	return not key.begins_with("supply")


func _in_air() -> int:
	return _board.motion.cards.flights_in_air() + _board.motion.awards.badges_in_air()


## Every flight the event started: the start and the end point of each.
func _paths() -> Array[Dictionary]:
	var paths: Array[Dictionary] = []
	paths.append_array(_board.motion.cards.flight_paths())
	paths.append_array(_board.motion.pieces.flown_paths())
	paths.append_array(_board.motion.awards.flown_paths())
	return paths


func _check_paths(name: String, paths: Array[Dictionary], entry: Dictionary) -> void:
	var expected_from: Array = entry.get("from", [])
	var expected_to: Array = entry.get("to", [])
	if paths.size() != entry.get("flights", expected_to.size()):
		_fail("%s: %d flights started, expected %d" % [name, paths.size(), entry.get("flights", expected_to.size())])
		return
	var starts: Array[Vector3] = []
	var finishes: Array[Vector3] = []
	for path in paths:
		starts.append(path["from"])
		finishes.append(path["to"])
	if entry.has("tiles"):
		expected_from = _tile_points(entry["tiles"])
	_match(name + " start", starts, expected_from, entry.get("from_tolerance", TOLERANCE))
	_match(name + " end", finishes, expected_to, TOLERANCE)


## A stack whose count differs between the views before and after the event must have a card in flight for it.
func _check_a_changed_count_has_a_flight(name: String, paths: Array[Dictionary], base: SiPlayerView, next: SiPlayerView) -> void:
	var before := _counts_of(base)
	var after := _counts_of(next)
	for key: String in before:
		if key.begins_with("supply") or key.begins_with("award") or before[key] == after[key]:
			continue
		if paths.is_empty():
			_fail("%s: %s changes from %d to %d and no card flies" % [name, key, before[key], after[key]])
			return


## Every flight of the case has this many stops (a bought card shows its face on the way).
func _check_stops(name: String, paths: Array[Dictionary], stops: int) -> void:
	for path in paths:
		if path["stops"] != stops:
			_fail("%s: a flight has %d stops, expected %d" % [name, path["stops"], stops])


## Where cards leave the tiles of `resource`.
func _tile_points(resource: String) -> Array:
	var points: Array = []
	var tiles := _board.player.shown_view.board.tiles
	for index in tiles.size():
		if tiles[index].resource == resource:
			points.append(_layout.tile(index) + Vector3(0.0, FlightEnds.TILE_LIFT, 0.0))
	return points


## Every point must lie within `tolerance` of its own, not yet used expected point.
func _match(label: String, points: Array[Vector3], expected: Array, tolerance: float) -> void:
	if expected.is_empty():
		return
	var free := expected.duplicate()
	for point in points:
		var best := -1
		for index in free.size():
			if best < 0 or point.distance_to(free[index]) < point.distance_to(free[best]):
				best = index
		if best < 0 or point.distance_to(free[best]) > tolerance:
			_fail("%s: %s is %.3f from the nearest anchor" % [label, point, point.distance_to(free[best]) if best >= 0 else -1.0])
			continue
		free.remove_at(best)


## The nodes that landed must lie on the anchors of their flights.
func _check_landed(name: String, nodes: Array[Vector3], expected: Array) -> void:
	_match(name + " landed card", nodes, expected, TOLERANCE)


func _base_view() -> SiPlayerView:
	var view := SiPlayerView.from_dict(_board.player.shown_view.to_dict())
	view.own.hand = [2, 2, 2, 2, 2]
	view.own.development_cards = []
	view.own.new_development_cards = []
	view.longest_road = null
	view.largest_army = null
	view.phase = SiPhaseMain.new()
	for public in view.players:
		public.resource_count = 3
		public.development_card_count = 1
		public.roads_left = 9
		public.settlements_left = 3
		public.cities_left = 2
	return view


## The counts the table shows: what a stack of the view would show, with the displayed caps.
func _counts_of(view: SiPlayerView) -> Dictionary:
	var counts := {}
	for slot in SiResource.VALUES.size():
		counts["hand:" + SiResource.VALUES[slot]] = mini(view.own.hand[slot], OwnHand.MAX_LAYERS)
	counts["fresh"] = view.own.new_development_cards.size()
	counts["dev"] = view.own.development_cards.size()
	for public in view.players:
		var seat := public.seat
		if seat == _own:
			counts["supply:own:road"] = public.roads_left
			counts["supply:own:settlement"] = public.settlements_left
			counts["supply:own:city"] = public.cities_left
			continue
		counts["cards:%d" % seat] = public.resource_count
		counts["devs:%d" % seat] = public.development_card_count
		counts["supply:%d:road" % seat] = public.roads_left
		counts["supply:%d:settlement" % seat] = public.settlements_left
		counts["supply:%d:city" % seat] = public.cities_left
	counts["award:" + SeatStationArt.LONGEST_ROAD] = 0 if view.longest_road == null else 1
	counts["award:" + SeatStationArt.LARGEST_ARMY] = 0 if view.largest_army == null else 1
	return counts


## The same counts read off the nodes the table is made of.
func _displayed() -> Dictionary:
	var hud := _board.table_hud
	var counts := {}
	for resource: String in SiResource.VALUES:
		counts["hand:" + resource] = hud.hand.stack_control(resource).visual.get_child_count()
	counts["fresh"] = hud.hand.find_child("FreshCards", true, false).get_child_count()
	var kept := 0
	for card: String in SiDevelopmentCard.VALUES:
		if hud.hand.dev_control(card).visible:
			kept += hud.hand.dev_control(card).visual.get_child_count()
	counts["dev"] = kept
	for kind in KINDS:
		counts["supply:own:" + kind] = hud.supply.piece_slots(kind).size()
	var stations := hud.stations
	for seat in _board.player.shown_view.players.size():
		if seat == _own:
			continue
		counts["cards:%d" % seat] = stations.hand_cards(seat).size()
		counts["devs:%d" % seat] = stations.development_cards(seat).size()
		for kind in KINDS:
			counts["supply:%d:%s" % [seat, kind]] = stations.supply_pieces(seat, kind).size()
	for kind in [SeatStationArt.LONGEST_ROAD, SeatStationArt.LARGEST_ARMY]:
		counts["award:" + kind] = stations.find_children("Award_" + kind, "MeshInstance3D", true, false).size()
	return counts


func _hand_card_node(resource: String, index: int) -> Vector3:
	return _board.table_hud.hand.stack_control(resource).visual.get_child(index).global_position


func _seat_card_node(seat: int, index: int) -> Vector3:
	return (_board.table_hud.stations.hand_cards(seat)[index] as Node3D).global_position


func _seat_dev_node(seat: int, index: int) -> Vector3:
	return (_board.table_hud.stations.development_cards(seat)[index] as Node3D).global_position


## The top of the heap of `resource` in the bank: where a card lands (arriving) or leaves.
func _pile(resource: String, arriving: bool) -> Vector3:
	var count: int = _board.player.shown_view.bank[SiResource.VALUES.find(resource)]
	return _heap(_anchors.bank_pile(resource), count if arriving else count - 1)


func _deck(arriving: bool) -> Vector3:
	var count := _board.player.shown_view.development_cards_left
	return _heap(_anchors.dev_deck(), count if arriving else count - 1)


func _heap(foot: Vector3, index: int) -> Vector3:
	return foot + Vector3.UP * (index * CardArt.THICKNESS + FlightEnds.HEAP_CLEARANCE) * BankAnchors.BANK_SCALE


func _resource_event(script: GDScript, seat: int, counts: Array[int]) -> SiEvent:
	var event: SiEvent = script.new()
	event.seat = seat
	event.resources = counts
	return event


func _cases() -> Array[Dictionary]:
	var cases: Array[Dictionary] = []
	cases.append_array(_card_cases())
	cases.append_array(_dev_cases())
	cases.append_array(_piece_cases())
	cases.append_array(_award_cases())
	return cases


func _card_cases() -> Array[Dictionary]:
	var clay := "Clay"
	var wood := "Wood"
	var produced := _resource_event(SiEventResourcesProduced, _own, [1, 0, 0, 0, 0])
	var produced_other := _resource_event(SiEventResourcesProduced, _other, [0, 1, 0, 0, 0])
	var paid := _resource_event(SiEventResourcesPaid, _own, [0, 0, 1, 0, 0])
	var paid_other := _resource_event(SiEventResourcesPaid, _other, [0, 0, 1, 0, 0])
	var discarded := _resource_event(SiEventCardsDiscarded, _own, [1, 0, 0, 0, 1])
	var plenty := _resource_event(SiEventYearOfPlentyTaken, _own, [1, 1, 0, 0, 0])
	var steal_in := SiEventResourceStolen.new()
	steal_in.thief = _own
	steal_in.victim = _other
	steal_in.resource = wood
	var steal_out := SiEventResourceStolen.new()
	steal_out.thief = _other
	steal_out.victim = _own
	steal_out.resource = SiResource.VALUES[4]
	var steal_between := SiEventResourceStolen.new()
	steal_between.thief = _other
	steal_between.victim = _third
	var bank_trade := SiEventBankTraded.new()
	bank_trade.seat = _own
	bank_trade.gave = [0, 0, 0, 0, 2]
	bank_trade.received = [1, 0, 0, 0, 0]
	var trade := SiEventTradeCompleted.new()
	trade.seat = _own
	trade.with = _other
	trade.gave = [1, 0, 0, 0, 0]
	trade.received = [0, 1, 0, 0, 0]
	var monopoly := SiEventMonopolyTaken.new()
	monopoly.seat = _own
	monopoly.resource = SiResource.VALUES[4]
	monopoly.amount = 4
	var monopoly_other := SiEventMonopolyTaken.new()
	monopoly_other.seat = _other
	monopoly_other.resource = SiResource.VALUES[4]
	monopoly_other.amount = 3
	return [
		{"name": "produced own", "event": produced, "change": func(view: SiPlayerView) -> void: view.own.hand[0] += 1,
			"to": [_anchors.hand_card(clay, 2)], "tiles": clay,
			"landed": func() -> Array[Vector3]: return [_hand_card_node(clay, 2)]},
		{"name": "produced other", "event": produced_other, "change": func(view: SiPlayerView) -> void: view.players[_other].resource_count += 1,
			"to": [_seats.seat_cards(_other, 3)], "tiles": wood,
			"landed": func() -> Array[Vector3]: return [_seat_card_node(_other, 3)]},
		{"name": "paid own", "event": paid, "change": func(view: SiPlayerView) -> void: view.own.hand[2] -= 1,
			"from": [_anchors.hand_card("Sheep", 1)], "to": [_pile("Sheep", true)]},
		{"name": "paid other", "event": paid_other, "change": func(view: SiPlayerView) -> void: view.players[_other].resource_count -= 1,
			"from": [_seats.seat_cards(_other, 2)], "to": [_pile("Sheep", true)]},
		{"name": "discarded own", "event": discarded, "change": func(view: SiPlayerView) -> void:
				view.own.hand[0] -= 1
				view.own.hand[4] -= 1,
			"from": [_anchors.hand_card(clay, 1), _anchors.hand_card("Ore", 1)], "to": [_pile("Clay", true), _pile("Ore", true)]},
		{"name": "stolen by own", "event": steal_in, "change": func(view: SiPlayerView) -> void:
				view.players[_other].resource_count -= 1
				view.own.hand[1] += 1,
			"from": [_seats.seat_cards(_other, 2)], "to": [_anchors.hand_card(wood, 2)],
			"landed": func() -> Array[Vector3]: return [_hand_card_node(wood, 2)]},
		{"name": "stolen from own", "event": steal_out, "change": func(view: SiPlayerView) -> void:
				view.own.hand[4] -= 1
				view.players[_other].resource_count += 1,
			"from": [_anchors.hand_card("Ore", 1)], "to": [_seats.seat_cards(_other, 3)],
			"landed": func() -> Array[Vector3]: return [_seat_card_node(_other, 3)]},
		{"name": "stolen between others", "event": steal_between, "change": func(view: SiPlayerView) -> void:
				view.players[_third].resource_count -= 1
				view.players[_other].resource_count += 1,
			"from": [_seats.seat_cards(_third, 2)], "to": [_seats.seat_cards(_other, 3)],
			"landed": func() -> Array[Vector3]: return [_seat_card_node(_other, 3)]},
		{"name": "bank trade", "event": bank_trade, "change": func(view: SiPlayerView) -> void:
				view.own.hand[4] -= 2
				view.own.hand[0] += 1,
			"from": [_anchors.hand_card("Ore", 1), _anchors.hand_card("Ore", 0), _pile(clay, false)],
			"to": [_pile("Ore", true), _pile("Ore", true), _anchors.hand_card(clay, 2)],
			"landed": func() -> Array[Vector3]: return [_hand_card_node(clay, 2)]},
		{"name": "trade completed", "event": trade, "change": func(view: SiPlayerView) -> void:
				view.own.hand[0] -= 1
				view.own.hand[1] += 1,
			"from": [_seats.seat_cards(_other, 2), _anchors.hand_card(clay, 1)],
			"to": [_anchors.hand_card(wood, 2), _seats.seat_cards(_other, 2)],
			"landed": func() -> Array[Vector3]: return [_hand_card_node(wood, 2)]},
		{"name": "year of plenty", "event": plenty, "change": func(view: SiPlayerView) -> void:
				view.own.hand[0] += 1
				view.own.hand[1] += 1,
			"from": [_pile(clay, false), _pile(wood, false)], "to": [_anchors.hand_card(clay, 2), _anchors.hand_card(wood, 2)],
			"landed": func() -> Array[Vector3]: return [_hand_card_node(clay, 2), _hand_card_node(wood, 2)]},
		{"name": "monopoly by own", "event": monopoly, "change": func(view: SiPlayerView) -> void:
				view.own.hand[4] += 4
				view.players[_other].resource_count -= 2
				view.players[_third].resource_count -= 2,
			"from": [_seats.seat_cards(_other, 2), _seats.seat_cards(_third, 2), _seats.seat_cards((_own + 3) % 4, 2), _seats.seat_cards(_other, 2)],
			"to": [_anchors.hand_card("Ore", 2), _anchors.hand_card("Ore", 3), _anchors.hand_card("Ore", 4), _anchors.hand_card("Ore", 5)]},
		{"name": "monopoly by other", "event": monopoly_other, "change": func(view: SiPlayerView) -> void:
				view.own.hand[4] = 0
				view.players[_other].resource_count += 3,
			"from": [_anchors.hand_card("Ore", 1), _anchors.hand_card("Ore", 0), _seats.seat_cards(_third, 2)],
			"to": [_seats.seat_cards(_other, 3), _seats.seat_cards(_other, 4), _seats.seat_cards(_other, 5)]},
	]


func _dev_cases() -> Array[Dictionary]:
	var bought := SiEventDevelopmentCardBought.new()
	bought.seat = _own
	bought.card = SiDevelopmentCard.KNIGHT
	var bought_other := SiEventDevelopmentCardBought.new()
	bought_other.seat = _other
	var played := SiEventDevelopmentCardPlayed.new()
	played.seat = _own
	played.card = SiDevelopmentCard.KNIGHT
	var played_other := SiEventDevelopmentCardPlayed.new()
	played_other.seat = _other
	played_other.card = SiDevelopmentCard.KNIGHT
	var ended := SiEventTurnEnded.new()
	ended.seat = _own
	var fresh := _anchors.hand_point() + (OwnSideArt.hand_slot(OwnHand.DEV_SLOT) * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, OwnHand.FRESH_SETBACK))).origin * TableAnchors.HAND_SCALE
	var discard := _anchors.dev_deck() + FlightEnds.DISCARD_OFFSET
	var deck := _deck(false)
	return [
		{"name": "dev bought own", "event": bought, "stops": 3, "change": func(view: SiPlayerView) -> void: view.own.new_development_cards = ["Knight"],
			"from": [deck], "to": [_anchors.hand_point() + (OwnSideArt.hand_slot(OwnHand.DEV_SLOT) * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, OwnHand.FRESH_SETBACK))).origin * TableAnchors.HAND_SCALE],
			"landed": func() -> Array[Vector3]: return [_board.table_hud.hand.find_child("FreshCards", true, false).get_child(0).global_position]},
		{"name": "dev bought other", "event": bought_other, "stops": 2, "change": func(view: SiPlayerView) -> void: view.players[_other].development_card_count += 1,
			"from": [deck], "to": [_seats.seat_dev(_other, 1)],
			"landed": func() -> Array[Vector3]: return [_seat_dev_node(_other, 1)]},
		{"name": "dev cards ripen", "event": ended,
			"prepare": func(view: SiPlayerView) -> void: view.own.new_development_cards = ["Knight"],
			"change": func(view: SiPlayerView) -> void:
				view.own.new_development_cards = []
				view.own.development_cards = ["Knight"],
			"from": [fresh], "to": [_anchors.seat_dev(_own)],
			"landed": func() -> Array[Vector3]: return [_board.table_hud.hand.dev_control("Knight").visual.get_child(0).global_position]},
		{"name": "dev played own", "event": played, "prepare": func(view: SiPlayerView) -> void: view.own.development_cards = ["Knight"],
			"change": func(view: SiPlayerView) -> void: view.own.development_cards = [],
			"from": [_anchors.seat_dev(_own)], "to": [discard]},
		{"name": "dev played other", "event": played_other, "change": func(view: SiPlayerView) -> void: view.players[_other].development_card_count -= 1,
			"from": [_seats.seat_dev(_other, 0)], "to": [discard]},
	]


func _piece_cases() -> Array[Dictionary]:
	var board := _board.player.shown_view.board
	var corner := board.buildings.find(null)
	var edge := board.roads.find(null)
	var settlement := SiEventSettlementPlaced.new()
	settlement.seat = _own
	settlement.corner = corner
	var settlement_other := SiEventSettlementPlaced.new()
	settlement_other.seat = _other
	settlement_other.corner = corner
	var road := SiEventRoadPlaced.new()
	road.seat = _own
	road.edge = edge
	var road_other := SiEventRoadPlaced.new()
	road_other.seat = _other
	road_other.edge = edge
	var city := SiEventCityBuilt.new()
	city.seat = _own
	city.corner = corner
	var middle := (_layout.corner(board.edges[edge].corners[0]) + _layout.corner(board.edges[edge].corners[1])) / 2.0
	var rest := _layout.corner(corner)
	return [
		{"name": "settlement own", "event": settlement, "change": _settle.bind(_own, corner, SiBuildingKind.SETTLEMENT),
			"from": [_anchors.supply_slot(_own, "settlement", 2)], "to": [rest],
			"at_once": func(name: String) -> void: _expect_supply(name, "settlement", 2)},
		{"name": "settlement other", "event": settlement_other, "change": _settle.bind(_other, corner, SiBuildingKind.SETTLEMENT),
			"from": [_seats.seat_supply(_other, "settlement", 2)], "to": [rest]},
		{"name": "road own", "event": road, "change": func(view: SiPlayerView) -> void:
				view.board.roads[edge] = _own
				view.players[_own].roads_left -= 1,
			"from": [_anchors.supply_slot(_own, "road", 6)], "to": [middle]},
		{"name": "road other", "event": road_other, "change": func(view: SiPlayerView) -> void:
				view.board.roads[edge] = _other
				view.players[_other].roads_left -= 1,
			"from": [_seats.seat_supply(_other, "road", 6)], "to": [middle]},
		{"name": "city own", "event": city, "prepare": func(view: SiPlayerView) -> void:
				_settle_building(view, _own, corner, SiBuildingKind.SETTLEMENT),
			"change": func(view: SiPlayerView) -> void:
				view.board.buildings[corner].kind = SiBuildingKind.CITY
				view.players[_own].cities_left -= 1
				view.players[_own].settlements_left += 1,
			"from": [rest, _anchors.supply_slot(_own, "city", 2)], "to": [_anchors.supply_slot(_own, "settlement", 1), rest]},
	]


func _settle(view: SiPlayerView, seat: int, corner: int, kind: String) -> void:
	_settle_building(view, seat, corner, kind)
	view.players[seat].settlements_left -= 1


func _settle_building(view: SiPlayerView, seat: int, corner: int, kind: String) -> void:
	var building := SiBuilding.new()
	building.seat = seat
	building.kind = kind
	view.board.buildings[corner] = building


## A piece that left the supply is gone from its slot at once.
func _expect_supply(name: String, kind: String, before: int) -> void:
	var left := _board.table_hud.supply.piece_slots(kind).size()
	if left != before:
		_fail("%s: the supply shows %d %s pieces at the departure, expected %d" % [name, left, kind, before])


func _award_cases() -> Array[Dictionary]:
	var road := SiEventLongestRoadChanged.new()
	road.length = 5
	road.holder = _other
	var army := SiEventLargestArmyChanged.new()
	army.knights = 3
	army.holder = _own
	var road_kind := SeatStationArt.LONGEST_ROAD
	var army_kind := SeatStationArt.LARGEST_ARMY
	return [
		{"name": "longest road to other", "event": road, "change": func(view: SiPlayerView) -> void: view.longest_road = _other,
			"from": [_seats.award_socket(road_kind)], "to": [_seats.seat_award(_other, road_kind)],
			"landed": func() -> Array[Vector3]: return [_plaque(road_kind)]},
		{"name": "largest army own from other", "event": army, "prepare": func(view: SiPlayerView) -> void: view.largest_army = _other,
			"change": func(view: SiPlayerView) -> void: view.largest_army = _own,
			"from": [_seats.seat_award(_other, army_kind)], "to": [_seats.seat_award(_own, army_kind)],
			"landed": func() -> Array[Vector3]: return [_plaque(army_kind)]},
	]


func _plaque(kind: String) -> Vector3:
	var found := _board.table_hud.stations.find_children("Award_" + kind, "MeshInstance3D", true, false)
	return (found[0] as Node3D).global_position if not found.is_empty() else Vector3.INF
