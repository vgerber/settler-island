class_name TideText
extends RefCounted
## Names and plain sentences of the Tide and Watchfires mode: tracks, commodities, landmarks, the phases it adds and the
## log line of every event it adds. Index orders: tracks follow `SiTrack.VALUES` (Harbour, Lamplighters, Foundry), commodities
## follow `SiCommodity.VALUES` (resin, sailcloth, ironware); `commodity_of` joins them.

const TRACK_COMMODITY := {SiTrack.HARBOUR: SiCommodity.SAILCLOTH, SiTrack.LAMPLIGHTERS: SiCommodity.IRONWARE, SiTrack.FOUNDRY: SiCommodity.RESIN}
const LANDMARK_NAMES := {SiTrack.HARBOUR: "Tide Exchange", SiTrack.LAMPLIGHTERS: "Lighthouse", SiTrack.FOUNDRY: "Bell Foundry"}
## What reaching level 3 gives, per track.
const PERKS := {
	SiTrack.HARBOUR: "Commodities 2:1 with the bank",
	SiTrack.LAMPLIGHTERS: "Watchfires may reach rank 3",
	SiTrack.FOUNDRY: "An empty roll pays 1 resource",
}
const MAX_LEVEL := 5
const LANDMARK_LEVEL := 4
const PERK_LEVEL := 3
const MAX_CARDS_IN_HAND := 4
const GAUGE_PEAK := 7
const RULESET_NAMES := {SiRuleset.CLASSIC: "Classic", SiRuleset.TIDE_AND_WATCHFIRES: "Tide and Watchfires"}
const RULESET_HINTS := {
	SiRuleset.CLASSIC: "The standard game",
	SiRuleset.TIDE_AND_WATCHFIRES: "Cities yield commodities, a tide tests the towns, watchfires defend and progress cards replace development cards",
}
const TIDE_POINTS := 13


static func is_tide(view: SiPlayerView) -> bool:
	return view != null and view.tide != null


static func ruleset_name(ruleset: String) -> String:
	return str(RULESET_NAMES.get(ruleset, RULESET_NAMES[SiRuleset.CLASSIC]))


## "Mode: Tide and Watchfires", empty for the classic game and for lobbies that predate the mode (an empty value).
static func ruleset_summary(ruleset: String) -> String:
	return "Mode: " + ruleset_name(ruleset) if ruleset == SiRuleset.TIDE_AND_WATCHFIRES else ""


static func track_index(track: String) -> int:
	return SiTrack.VALUES.find(track)


## The index (in `SiCommodity.VALUES`) of the commodity that raises `track`.
static func commodity_of(track: String) -> int:
	return SiCommodity.VALUES.find(TRACK_COMMODITY[track])


## The track a commodity raises, by the commodity's index.
static func track_of_commodity(commodity_index: int) -> String:
	for track: String in TRACK_COMMODITY:
		if TRACK_COMMODITY[track] == SiCommodity.VALUES[commodity_index]:
			return track
	return ""


static func commodity_name(index: int) -> String:
	return SiCommodity.VALUES[index].to_lower()


static func own_commodities(view: SiPlayerView) -> Array[int]:
	var counts: Array[int] = [0, 0, 0]
	if view.own != null and view.own.commodities != null:
		counts.assign(view.own.commodities)
	return counts


static func own_commodity_rates(view: SiPlayerView) -> Array[int]:
	var rates: Array[int] = [4, 4, 4]
	if view.own != null and view.own.commodity_rates != null:
		rates.assign(view.own.commodity_rates)
	return rates


static func own_progress_cards(view: SiPlayerView) -> Array[String]:
	var cards: Array[String] = []
	if view.own != null and view.own.progress_cards != null:
		cards.assign(view.own.progress_cards)
	return cards


## "2 sailcloth, 1 resin" from counts in the order of `SiCommodity.VALUES`; empty for none.
static func commodity_counts(counts: Variant) -> String:
	var parts: PackedStringArray = []
	if counts == null:
		return ""
	for index in mini(counts.size(), SiCommodity.VALUES.size()):
		if counts[index] > 0:
			parts.append("%d %s" % [counts[index], commodity_name(index)])
	return ", ".join(parts)


## Resources and commodities in one phrase: "2 Wood, 1 sailcloth", "nothing" for none.
static func cards(resources: Array, commodities: Variant) -> String:
	var parts: PackedStringArray = []
	if HudText.total(resources) > 0:
		parts.append(HudText.counts(resources))
	var extra := commodity_counts(commodities)
	if not extra.is_empty():
		parts.append(extra)
	return "nothing" if parts.is_empty() else " and ".join(parts)


## The three levels of a seat, in track order, zeros without the mode.
static func levels_of(player: SiPublicPlayerView) -> Array[int]:
	var levels: Array[int] = [0, 0, 0]
	if player.city_works != null:
		levels.assign(player.city_works.levels)
	return levels


## The landmark of a track: the holder seat and corner, or null while it is free.
static func landmark_of(view: SiPlayerView, track: String) -> SiLandmark:
	var index := track_index(track)
	if not is_tide(view) or index >= view.tide.landmarks.size():
		return null
	return view.tide.landmarks[index]


## The seat that holds the Pedlar, -1 for nobody.
static func pedlar_holder(view: SiPlayerView) -> int:
	return view.tide.pedlar.seat if is_tide(view) and view.tide.pedlar != null else -1


## "wheat 8" for a land tile, the resource and its number.
static func tile_name(view: SiPlayerView, tile: int) -> String:
	var shown := view.board.tiles[tile]
	if shown.resource == null:
		return "desert"
	return "%s %s" % [str(shown.resource).to_lower(), "" if shown.number == null else str(int(shown.number))]


## A corner told by the land around it: "by wheat 8, ore 6".
static func corner_name(view: SiPlayerView, corner: int) -> String:
	var parts: PackedStringArray = []
	for tile: int in view.board.corners[corner].tiles:
		if view.board.tiles[tile].resource != null:
			parts.append(tile_name(view, tile).strip_edges())
	return "by " + ", ".join(parts) if not parts.is_empty() else "at the shore"


## Whether the city at `corner` carries a landmark, and which track's.
static func landmark_track_at(view: SiPlayerView, corner: int) -> String:
	for track in SiTrack.VALUES:
		var landmark := landmark_of(view, track)
		if landmark != null and landmark.corner != null and int(landmark.corner) == corner:
			return track
	return ""


static func walled(view: SiPlayerView, corner: int) -> bool:
	var walls: Variant = view.board.walls
	return walls != null and corner < walls.size() and bool(walls[corner])


static func watchfire_at(view: SiPlayerView, corner: int) -> SiWatchfire:
	var fires: Variant = view.board.watchfires
	return fires[corner] if fires != null and corner < fires.size() else null


## The sum of the strengths named in a tide arrival: lit watchfire ranks, all seats.
static func defence_total(defence: Array) -> int:
	var sum := 0
	for rank in defence:
		sum += int(rank)
	return sum


## Seats whose defence is the highest and above 0.
static func top_defence_seats(defence: Array) -> Array[int]:
	var seats: Array[int] = []
	var best := 0
	for seat in defence.size():
		best = maxi(best, int(defence[seat]))
	if best == 0:
		return seats
	for seat in defence.size():
		if int(defence[seat]) == best:
			seats.append(seat)
	return seats


## Seats with the lowest defence (several when tied).
static func lowest_defence_seats(defence: Array) -> Array[int]:
	var seats: Array[int] = []
	var least := 1 << 30
	for rank in defence:
		least = mini(least, int(rank))
	for seat in defence.size():
		if int(defence[seat]) == least:
			seats.append(seat)
	return seats


static func phase_text(phase: SiPhase) -> String:
	if phase is SiPhaseFlooding:
		return "The tide arrived: giving up cities"
	if phase is SiPhaseDisplaced:
		return "A watchfire was displaced"
	if phase is SiPhasePlaceLandmark:
		return "Choosing a city for a landmark"
	if phase is SiPhaseDiscardProgress:
		return "Giving back a progress card"
	if phase is SiPhaseChooseProgressDeck:
		return "Choosing a progress deck"
	return ""


static func phase_name(phase: SiPhase) -> String:
	if phase is SiPhaseFlooding:
		return "Flooding"
	if phase is SiPhaseDisplaced:
		return "Displaced"
	if phase is SiPhasePlaceLandmark:
		return "Landmark"
	if phase is SiPhaseDiscardProgress:
		return "Cards"
	if phase is SiPhaseChooseProgressDeck:
		return "Deck"
	return ""


## The seats the tide phases wait for.
static func pending_seats(phase: SiPhase) -> Array[int]:
	var seats: Array[int] = []
	if phase is SiPhaseFlooding:
		seats.assign((phase as SiPhaseFlooding).owed)
	elif phase is SiPhaseChooseProgressDeck:
		seats.assign((phase as SiPhaseChooseProgressDeck).owed)
	elif phase is SiPhaseDisplaced:
		seats.append((phase as SiPhaseDisplaced).seat)
	elif phase is SiPhasePlaceLandmark:
		seats.append((phase as SiPhasePlaceLandmark).seat)
	return seats


## What a waiting seat is doing, for its status card; empty for a phase of the base game.
static func status_text(phase: SiPhase) -> String:
	if phase is SiPhaseFlooding:
		return "losing a city"
	if phase is SiPhaseDisplaced:
		return "moving a watchfire"
	if phase is SiPhasePlaceLandmark:
		return "placing a landmark"
	if phase is SiPhaseChooseProgressDeck:
		return "choosing a deck"
	return ""


## The prompt of a forced tide choice of the own seat, empty when none is open.
static func forced_prompt(state: EventPlayer) -> String:
	var phase := state.shown_view.phase
	if not state.legal_of(SiActionFloodCity).is_empty():
		return "The tide takes a city: choose one to give up (a landmark city is safe)"
	if not state.legal_of(SiActionPlaceLandmark).is_empty():
		return "Choose a city for the %s" % LANDMARK_NAMES.get((phase as SiPhasePlaceLandmark).track, "landmark")
	if phase is SiPhaseDisplaced and not state.legal_of(SiActionMoveWatchfire).is_empty():
		return "Your watchfire was pushed off: put it on a free corner"
	if not state.legal_of(SiActionDiscardProgress).is_empty():
		return "Give back a progress card: you may keep %d" % MAX_CARDS_IN_HAND
	if not state.legal_of(SiActionChooseProgressDeck).is_empty():
		return "Draw a progress card from the deck of your choice"
	return ""


## The prompt of the own Main phase in the mode, naming what the extra pieces can do.
static func main_prompt(partner_turn: bool) -> String:
	if partner_turn:
		return "Your build turn: cards, walls, watchfires, tracks and the bank. No roll, no player trades."
	return "Build, raise a track, play a card or trade, then end the turn"


## The sentence an armed tide build kind says while the board waits for a pick.
static func armed_prompt(armed: Script) -> String:
	if armed == SiActionBuildWall:
		return "Pick one of your cities for a wall (Esc to cancel)"
	if armed == SiActionBuildWatchfire:
		return "Pick a free corner next to one of your roads for a watchfire (Esc to cancel)"
	if armed == SiActionLightWatchfire:
		return "Pick one of your dark watchfires to light (Esc to cancel)"
	if armed == SiActionRaiseWatchfire:
		return "Pick one of your watchfires to promote (Esc to cancel)"
	return ""


## One log line of an event added by the mode; empty for every other event. The own seat reads as "You".
static func event_line(event: SiEvent, names: SeatNames) -> String:
	for part: Callable in [_tide_line, _piece_line, _track_line, _progress_line]:
		var line: String = part.call(event, names)
		if not line.is_empty():
			return line
	return ""


static func _tide_line(event: SiEvent, names: SeatNames) -> String:
	if event is SiEventEventDieRolled:
		var rolled := event as SiEventEventDieRolled
		return "%s rolled the event die: %s" % [names.subject(rolled.seat), "the tide" if rolled.face == SiDieFace.TIDE else rolled.face]
	if event is SiEventTideRose:
		return "The tide rose to %d of %d" % [(event as SiEventTideRose).gauge, GAUGE_PEAK]
	if event is SiEventTideArrived:
		return arrival_line(event as SiEventTideArrived, names)
	if event is SiEventKeepersMarkTaken:
		return "%s took the Keeper's mark: +1 point" % names.subject((event as SiEventKeepersMarkTaken).seat)
	if event is SiEventCityFlooded:
		var flooded := event as SiEventCityFlooded
		if flooded.removed:
			return "The sea took a city of %s; no settlement piece was left" % names.object(flooded.seat)
		return "The sea took a city of %s; it is a settlement again" % names.object(flooded.seat)
	if event is SiEventWatchfiresDarkened:
		return "Every watchfire went dark and the sea fell back to 0"
	return ""


## The one sentence for an arrival: held or breached, with the numbers.
static func arrival_line(arrival: SiEventTideArrived, names: SeatNames) -> String:
	var defence := defence_total(arrival.defence)
	if arrival.held:
		var leaders := top_defence_seats(arrival.defence)
		var outcome := "nobody has a lit watchfire"
		if leaders.size() == 1:
			outcome = "%s holds the sea and takes the Keeper's mark" % names.subject(leaders[0])
		elif leaders.size() > 1:
			outcome = "the best defenders each draw a progress card"
		return "The tide arrived and the towns held (defence %d, cities %d): %s" % [defence, arrival.strength, outcome]
	return "The tide arrived and broke through (defence %d, cities %d): the weakest defenders lose a city" % [defence, arrival.strength]


static func _piece_line(event: SiEvent, names: SeatNames) -> String:
	if event is SiEventWallBuilt:
		return "%s built a wall around a city" % names.subject((event as SiEventWallBuilt).seat)
	if event is SiEventWallLost:
		return "%s lost a wall" % names.subject((event as SiEventWallLost).seat)
	if event is SiEventWatchfireBuilt:
		return "%s built a torch (it is dark)" % names.subject((event as SiEventWatchfireBuilt).seat)
	if event is SiEventWatchfireRaised:
		var raised := event as SiEventWatchfireRaised
		return "%s promoted a watchfire to rank %d" % [names.subject(raised.seat), raised.rank]
	if event is SiEventWatchfireLit:
		return "%s lit a watchfire" % names.subject((event as SiEventWatchfireLit).seat)
	if event is SiEventWatchfireMoved:
		return "%s moved a watchfire" % names.subject((event as SiEventWatchfireMoved).seat)
	if event is SiEventWatchfireDisplaced:
		var displaced := event as SiEventWatchfireDisplaced
		return "%s's watchfire was pushed off its corner%s" % [names.subject(displaced.seat), " and lost" if displaced.to == null else ""]
	if event is SiEventRobberChased:
		return "%s chased the robber away with a watchfire" % names.subject((event as SiEventRobberChased).seat)
	return ""


static func _track_line(event: SiEvent, names: SeatNames) -> String:
	if event is SiEventTrackRaised:
		var raised := event as SiEventTrackRaised
		return "%s raised %s to level %d" % [names.subject(raised.seat), raised.track, raised.level]
	if event is SiEventLandmarkChanged:
		var landmark := event as SiEventLandmarkChanged
		return "%s holds the %s (%s)" % [names.subject(landmark.seat), LANDMARK_NAMES.get(landmark.track, "landmark"), landmark.track]
	if event is SiEventPedlarMoved:
		var moved := event as SiEventPedlarMoved
		return "%s set the Pedlar on a tile and takes its point" % names.subject(moved.seat)
	if event is SiEventCardsTaken:
		return _taken_line(event as SiEventCardsTaken, names)
	return ""


static func _taken_line(taken: SiEventCardsTaken, names: SeatNames) -> String:
	var what := cards(taken.resources, taken.commodities)
	if taken.from == null:
		return "%s took %s from the bank" % [names.subject(taken.seat), what]
	return "%s took %s from %s" % [names.subject(taken.seat), what, names.object(int(taken.from))]


static func _progress_line(event: SiEvent, names: SeatNames) -> String:
	if event is SiEventProgressCardDrawn:
		var drawn := event as SiEventProgressCardDrawn
		# Only the owner learns the card; the others see that a card of the deck was drawn.
		if drawn.card == null:
			return "%s drew a %s progress card" % [names.subject(drawn.seat), drawn.track]
		return "%s drew %s (%s)" % [names.subject(drawn.seat), ProgressCardText.title(str(drawn.card)), drawn.track]
	if event is SiEventProgressCardPlayed:
		var played := event as SiEventProgressCardPlayed
		return "%s played %s" % [names.subject(played.seat), ProgressCardText.title(played.card)]
	if event is SiEventProgressCardDiscarded:
		var gave := event as SiEventProgressCardDiscarded
		return "%s put a %s progress card back under its deck" % [names.subject(gave.seat), gave.track]
	return ""
