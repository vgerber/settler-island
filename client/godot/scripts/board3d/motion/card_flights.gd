class_name CardFlights
extends MotionLayer
## Cards flying over the table: pooled `CardArt` tokens on a Bezier curve with a flip, between the exact stacks
## `FlightEnds` names. A flight holds the count of the stack it leaves until it departs and the count of the stack it
## reaches until it lands (`CountHolds`), so no count moves before its card arrives, and it ends on the pose of the
## card the stack then shows (doc/design/3d-motion.md, Cards).

const POOL_SIZE := 32
const FLIGHT_SECONDS := 0.37
const STAGGER_SECONDS := 0.05
const BANK_DELAY_SECONDS := 0.15
const MAX_PER_EVENT := 12
## Of a burst only every third card clicks (so at most four of `MAX_PER_EVENT`) and each a little softer: cards are
## frequent and a click per card sounds like a machine gun.
const LAND_SOUND_STRIDE := 3
const LAND_SOUND_FALLOFF_DB := 2.0
const APEX_FACTOR := 0.25
const FLIP_TURNS := 2.0
const FLIP_SHARE := 0.4
## A card of a hidden stack turns face up at this share of its first flight and back down at the last.
const REVEAL_SHARE := 0.2
const HIDE_SHARE := 0.8
## A played development card is shown above the table front for this long, between rising and dropping.
const SHOW_SECONDS := 0.3
const SHOW_OFFSET := Vector3(0.0, 1.3, 1.6)
const SHOW_TILT := deg_to_rad(55.0)
const SHOW_SCALE := 2.0
## A bought card is shown to its buyer for this long, smaller than a played one, on its way from the deck to the tray.
const BUY_SHOW_SECONDS := 0.5
const BUY_SHOW_SCALE := 3.0
const BUY_LEG_SECONDS := 0.5
## Cards of one tile leave a little further apart than other cards, so each one reads on its own.
const PRODUCE_STAGGER_SECONDS := 0.09

var _tokens: Array[CardToken3D] = []
var _flights: Array[Dictionary] = []
var _last_sum := 0
var _dice_msec := -1000000


func _init() -> void:
	name = "CardFlights"
	for index in POOL_SIZE:
		var token := CardToken3D.new()
		_tokens.append(token)
		add_child(token)


## Flights in the air now, for tests.
func flights_in_air() -> int:
	return _flights.size()


## Start and end pose origins of the flights in the air, for tests.
func flight_paths() -> Array[Dictionary]:
	var paths: Array[Dictionary] = []
	for flight in _flights:
		paths.append({"from": flight["stops"][0]["pose"].origin, "to": flight["stops"].back()["pose"].origin, "stops": flight["stops"].size()})
	return paths


## Pooled tokens in use now, for tests.
func tokens_in_use() -> int:
	return _tokens.filter(func(token: CardToken3D) -> bool: return token.in_use).size()


func finish_all() -> void:
	super.finish_all()
	for flight in _flights:
		_release_holds(flight)
		(flight["token"] as CardToken3D).release()
	_flights.clear()


func on_event(event: SiEvent) -> void:
	if event is SiEventDiceRolled:
		_last_sum = (event as SiEventDiceRolled).first + (event as SiEventDiceRolled).second
		_dice_msec = Time.get_ticks_msec()
	elif event is SiEventResourcesProduced:
		_produced(event as SiEventResourcesProduced)
	elif event is SiEventResourcesPaid:
		var paid := event as SiEventResourcesPaid
		_to_bank(paid.seat, paid.resources)
	elif event is SiEventCardsDiscarded:
		var discarded := event as SiEventCardsDiscarded
		_to_bank(discarded.seat, discarded.resources)
	elif event is SiEventResourceStolen:
		_stolen(event as SiEventResourceStolen)
	elif event is SiEventBankTraded:
		_bank_traded(event as SiEventBankTraded)
	elif event is SiEventTradeCompleted:
		_trade_completed(event as SiEventTradeCompleted)
	elif event is SiEventYearOfPlentyTaken:
		var plenty := event as SiEventYearOfPlentyTaken
		_send(plenty.resources, func(resource: int, _ordinal: int) -> Array[Dictionary]:
			return [ends.bank_pile(resource, false), ends.hand(plenty.seat, resource, true)], 0.0)
	elif event is SiEventDevelopmentCardPlayed:
		_played(event as SiEventDevelopmentCardPlayed)
	elif event is SiEventMonopolyTaken:
		_monopoly(event as SiEventMonopolyTaken)
	elif event is SiEventDevelopmentCardBought:
		_bought(event as SiEventDevelopmentCardBought)
	elif event is SiEventTurnEnded:
		_ripened(event as SiEventTurnEnded)


## Cards of every tile that gave the resource to the seat, leaving as the dice come to rest.
func _produced(event: SiEventResourcesProduced) -> void:
	var delay := _dice_settle_seconds() + BoardPulses.CARD_LEAD_SECONDS
	_send(event.resources, func(resource: int, ordinal: int) -> Array[Dictionary]:
		var tiles := _source_tiles(event.seat, resource)
		return [ends.tile(tiles[ordinal % tiles.size()]), ends.hand(event.seat, resource, true)], delay, PRODUCE_STAGGER_SECONDS)


## Nominal seconds the dice of this beat still roll; tweens run at the player's speed, so the wall clock is scaled.
func _dice_settle_seconds() -> float:
	var pace := maxf(player.speed_factor * player.current_pace(), MIN_SPEED)
	var elapsed := (Time.get_ticks_msec() - _dice_msec) / 1000.0 * pace
	return maxf(DiceTray.TOTAL_MILLISECONDS / 1000.0 - elapsed, 0.0)


## The tiles that gave `resource` to `seat` with the last roll (a city counts twice), else any tile of the resource.
func _source_tiles(seat: int, resource: int) -> Array[int]:
	var board := player.shown_view.board
	var given: Array[int] = []
	var any: Array[int] = []
	for index in board.tiles.size():
		var tile := board.tiles[index]
		if tile.resource != SiResource.VALUES[resource]:
			continue
		any.append(index)
		if tile.number == null or int(tile.number) != _last_sum or index == board.robber:
			continue
		for corner in tile.corners:
			var building := board.buildings[corner]
			if building != null and building.seat == seat:
				given.append(index)
				if building.kind == SiBuildingKind.CITY:
					given.append(index)
	if not given.is_empty():
		return given
	return any if not any.is_empty() else [0]


func _to_bank(seat: int, counts: Array[int]) -> void:
	_send(counts, func(resource: int, _ordinal: int) -> Array[Dictionary]:
		return [ends.hand(seat, resource, false), ends.bank_pile(resource, true)], 0.0)


func _bank_traded(event: SiEventBankTraded) -> void:
	_to_bank(event.seat, event.gave)
	_send(event.received, func(resource: int, _ordinal: int) -> Array[Dictionary]:
		return [ends.bank_pile(resource, false), ends.hand(event.seat, resource, true)], BANK_DELAY_SECONDS, STAGGER_SECONDS, _own_trade_cue(event.seat, event.seat, &"sfx_trade_bank"))


## Both sets cross the trade mat: the partner's cards to its side, the offerer's to the other, then each to its
## owner. The partner's cards go first so a stack the partner both loses and gains takes its card from the top.
func _trade_completed(event: SiEventTradeCompleted) -> void:
	_send(event.received, func(resource: int, _ordinal: int) -> Array[Dictionary]:
		return [ends.hand(event.with, resource, false), ends.mat_slot(-1, resource), ends.hand(event.seat, resource, true)], 0.0)
	_send(event.gave, func(resource: int, _ordinal: int) -> Array[Dictionary]:
		return [ends.hand(event.seat, resource, false), ends.mat_slot(1, resource), ends.hand(event.with, resource, true)], 0.0, STAGGER_SECONDS, _own_trade_cue(event.seat, event.with, &"sfx_trade_done"))


## Trades between others are only seen; the cue is for the seats that trade (bots trade often and the sound wears).
func _own_trade_cue(seat: int, partner: int, cue: StringName) -> StringName:
	return cue if player.seat == seat or player.seat == partner else &""


func _stolen(event: SiEventResourceStolen) -> void:
	var face := -1 if event.resource == null else SiResource.VALUES.find(event.resource)
	var resource := maxi(face, 0)
	var stops: Array[Dictionary] = [ends.hand(event.victim, resource, false), ends.hand(event.thief, resource, true)]
	_fly({"face": face, "development": null}, stops, 0.0, _steal_accent(event))


## The victim hears its loss and the thief its gain; the others only the card.
func _steal_accent(event: SiEventResourceStolen) -> StringName:
	if event.victim == player.seat:
		return &"sfx_stolen_from_me"
	return &"sfx_steal" if event.thief == player.seat else &""


## The bought card flies from the deck to the development stack of the buyer. The buyer sees it turn face up above
## the table before it lands in the tray; the others see a back fly to the stack.
func _bought(event: SiEventDevelopmentCardBought) -> void:
	var card: String = "" if event.card == null else str(event.card)
	var destination := ends.dev(event.seat, true, card)
	destination["seconds"] = BUY_LEG_SECONDS
	var stops: Array[Dictionary] = [ends.deck(false), destination]
	if card != "":
		stops.insert(1, _show_stop(BUY_SHOW_SCALE, BUY_SHOW_SECONDS, BUY_LEG_SECONDS, &"sfx_card_flip"))
	_fly({"face": -1, "development": card}, stops, 0.0, &"sfx_dev_buy")


## At the end of the own turn the cards bought in it become playable: each slides from the fresh row to the kept ones.
func _ripened(event: SiEventTurnEnded) -> void:
	if event.seat != player.seat:
		return
	var delay := 0.0
	for card in player.shown_view.own.new_development_cards:
		var stops: Array[Dictionary] = [ends.dev(event.seat, true, card), ends.dev(event.seat, false, card)]
		_fly({"face": -1, "development": card}, stops, delay)
		delay += STAGGER_SECONDS


## A pose above the table front where a development card shows its face for `pause` seconds.
## `sound` plays when the card reaches it (the flip or the card's own accent).
func _show_stop(scale: float, pause: float, seconds := FLIGHT_SECONDS, sound := &"") -> Dictionary:
	var basis := Basis(Vector3.RIGHT, SHOW_TILT).scaled(Vector3.ONE * scale)
	var pose := Transform3D(basis, layout.center() + SHOW_OFFSET)
	return {"pose": pose, "key": "", "hidden": false, "pause": pause, "seconds": seconds, "sound": sound}


## The card rises from the development stack of the player to above the table front, shows its face, then drops
## on the discard pile.
func _played(event: SiEventDevelopmentCardPlayed) -> void:
	var accent := EventCues.hook(event, player.seat)
	var stops: Array[Dictionary] = [ends.dev(event.seat, false, event.card), _show_stop(SHOW_SCALE, SHOW_SECONDS, FLIGHT_SECONDS, accent), ends.discard_pile()]
	_fly({"face": -1, "development": event.card}, stops, 0.0)


## The taker's cards arrive exactly (`amount`). The own seat loses exactly the cards it holds; the rest leave the
## other seats, whose own losses the protocol does not tell, so their counts change at the commit and no stack is
## held for them.
func _monopoly(event: SiEventMonopolyTaken) -> void:
	var resource := SiResource.VALUES.find(event.resource)
	var view := player.shown_view
	var own_loss := 0 if event.seat == player.seat else view.own.hand[resource]
	var others: Array[int] = []
	for seat in view.players.size():
		if seat != event.seat and seat != player.seat:
			others.append(seat)
	var counts: Array[int] = [0, 0, 0, 0, 0]
	counts[resource] = event.amount
	_send(counts, func(_resource: int, ordinal: int) -> Array[Dictionary]:
		var start := ends.hand(player.seat, resource, false)
		if ordinal >= own_loss and not others.is_empty():
			start = ends.hand(others[(ordinal - own_loss) % others.size()], resource, false)
			start["key"] = ""
		return [start, ends.hand(event.seat, resource, true)], 0.0, STAGGER_SECONDS, &"sfx_monopoly")


## One card per count, in `counts` order; `stops_of(resource, ordinal)` gives the stops of that card. Cards over the
## cap fly no token but hold their stacks like the others until the last flight lands.
## The last card of the burst also plays `accent` when it lands, the one sound of the whole event.
func _send(counts: Array[int], stops_of: Callable, delay: float, stagger := STAGGER_SECONDS, accent := &"") -> void:
	var ordinal := 0
	var last: Dictionary = {}
	var extra: Array[Dictionary] = []
	for resource in mini(counts.size(), SiResource.VALUES.size()):
		for card in counts[resource]:
			var stops: Array[Dictionary] = stops_of.call(resource, ordinal)
			if ordinal < MAX_PER_EVENT:
				last = _fly({"face": resource, "development": null}, stops, delay + ordinal * stagger)
				last["land_db"] = _burst_land_db(ordinal)
			else:
				extra.append_array(_hold(stops))
			ordinal += 1
	if not last.is_empty():
		last["accent"] = accent
		(last["holds"] as Array).append_array(extra)


## The landing volume offset of card `ordinal` in a burst; null when the card lands silently.
func _burst_land_db(ordinal: int) -> Variant:
	if ordinal % LAND_SOUND_STRIDE != 0:
		return null
	return -LAND_SOUND_FALLOFF_DB * (ordinal / LAND_SOUND_STRIDE)


## One card along `stops`; the first stop's stack is held until the card departs, the last one's until it lands.
func _fly(card: Dictionary, stops: Array[Dictionary], delay: float, accent := &"") -> Dictionary:
	var token := _free_token()
	token.in_use = true
	if card["development"] == null:
		token.set_resource(card["face"])
	else:
		token.set_development(card["development"])
	var flight := {"token": token, "stops": stops, "holds": _hold(stops), "start": [], "accent": accent, "land_db": 0.0}
	_split_start(flight)
	_flights.append(flight)
	var tween := _tween()
	flight["tween"] = tween
	if delay > 0.0:
		tween.tween_interval(delay)
	tween.tween_callback(_depart.bind(flight))
	for leg in stops.size() - 1:
		tween.tween_method(_move.bind(flight, leg), 0.0, 1.0, stops[leg + 1].get("seconds", FLIGHT_SECONDS))
		var pause: float = stops[leg + 1].get("pause", 0.0)
		if stops[leg + 1].get("sound", &"") != &"":
			tween.tween_callback(player.play_sound.bind(stops[leg + 1]["sound"]))
		if pause > 0.0:
			tween.tween_interval(pause)
	tween.tween_callback(_landed.bind(flight))
	tween.tween_callback(_land.bind(flight))
	return flight


## The holds of a card along `stops`: one leaving the first stack, one reaching the last.
func _hold(stops: Array[Dictionary]) -> Array[Dictionary]:
	var view := player.shown_view
	var holds: Array[Dictionary] = []
	if stops[0]["key"] != "":
		holds.append(ends.holds.add(stops[0]["key"], -1, view))
	if stops.back()["key"] != "":
		holds.append(ends.holds.add(stops.back()["key"], 1, view))
	return holds


## The hold on the stack the card leaves ends when it departs; the others when it lands.
func _split_start(flight: Dictionary) -> void:
	var stops: Array[Dictionary] = flight["stops"]
	var holds: Array = flight["holds"]
	if stops[0]["key"] != "":
		flight["start"] = [holds.pop_front()]


func _depart(flight: Dictionary) -> void:
	for hold: Dictionary in flight["start"]:
		ends.holds.release(hold)
	flight["start"] = []
	var token: CardToken3D = flight["token"]
	token.visible = true
	token.reveal(not flight["stops"][0].get("hidden", false))


## The card touches its stack; the event's one accent follows the last card.
func _landed(flight: Dictionary) -> void:
	if flight["land_db"] != null:
		player.play_sound(&"sfx_card_land", flight["land_db"])
	player.play_sound(flight["accent"])


func _land(flight: Dictionary) -> void:
	_release_holds(flight)
	(flight["token"] as CardToken3D).release()
	_flights.erase(flight)


func _release_holds(flight: Dictionary) -> void:
	for hold: Dictionary in flight["start"] + flight["holds"]:
		ends.holds.release(hold)
	flight["start"] = []
	flight["holds"] = []


## Quadratic Bezier with its apex a quarter of the distance up, a flip over the first part of the way and the pose
## of the start turning into the pose of the end; the card shows its face only while it leaves or reaches no hidden
## stack.
func _move(progress: float, flight: Dictionary, leg: int) -> void:
	var stops: Array[Dictionary] = flight["stops"]
	var from: Transform3D = stops[leg]["pose"]
	var to: Transform3D = stops[leg + 1]["pose"]
	var token: CardToken3D = flight["token"]
	var control := (from.origin + to.origin) / 2.0 + Vector3.UP * from.origin.distance_to(to.origin) * APEX_FACTOR * 2.0
	var origin := from.origin.lerp(control, progress).lerp(control.lerp(to.origin, progress), progress)
	var axis := Vector3.UP.cross(to.origin - from.origin)
	axis = Vector3.RIGHT if axis.length() < 0.001 else axis.normalized()
	var turned := smoothstep(0.0, 1.0, clampf(progress / FLIP_SHARE, 0.0, 1.0))
	var rotation := from.basis.get_rotation_quaternion().slerp(to.basis.get_rotation_quaternion(), smoothstep(0.0, 1.0, progress))
	var size := lerpf(from.basis.get_scale().x, to.basis.get_scale().x, progress)
	token.transform = Transform3D(Basis(axis, TAU * FLIP_TURNS * turned) * Basis(rotation).scaled(Vector3.ONE * size), origin)
	_show_side(token, stops, leg, progress)


func _show_side(token: CardToken3D, stops: Array[Dictionary], leg: int, progress: float) -> void:
	var shown := true
	if leg == 0 and stops[0].get("hidden", false):
		shown = progress >= REVEAL_SHARE
	if leg == stops.size() - 2 and stops.back().get("hidden", false) and progress >= HIDE_SHARE:
		shown = false
	token.reveal(shown)


## A token not in use; with none left the oldest flight ends at once and gives its token up.
func _free_token() -> CardToken3D:
	for token in _tokens:
		if not token.in_use:
			return token
	var oldest := _flights[0]
	(oldest["tween"] as Tween).kill()
	_live.erase(oldest["tween"])
	_land(oldest)
	return oldest["token"]
