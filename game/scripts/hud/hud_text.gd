class_name HudText
extends RefCounted
## Names, colours and readable lines for the HUD: resources, cards, phases and every `SiEvent`.

static var build_names := {
	SiActionBuildRoad: "road",
	SiActionBuildSettlement: "settlement",
	SiActionBuildCity: "city",
	SiActionBuildShip: "ship",
}
const CORSAIR_BANNER := "Move the robber or the corsair"

## A player holding more cards than this must discard when a 7 is rolled (the rules engine's limit).
const DISCARD_ABOVE := 7
## From this many seats a turn has two players: the active seat and its partner's build turn.
const PAIRED_TURN_SEATS := 5
## Why a build turn offers no roll and no player trade.
const BUILD_TURN_REASON := "No roll, no player trades: bank, ports, build, cards."
const CARD_NAMES := {
	SiDevelopmentCard.KNIGHT: "Knight",
	SiDevelopmentCard.ROAD_BUILDING: "Road building",
	SiDevelopmentCard.YEAR_OF_PLENTY: "Year of plenty",
	SiDevelopmentCard.MONOPOLY: "Monopoly",
	SiDevelopmentCard.VICTORY_POINT: "Victory point",
}


## True when the game is played on a scenario map (sea, ships, a trade route instead of a road).
static func is_seafaring(view: SiPlayerView) -> bool:
	return ScenarioText.is_map(view.scenario)


## The name of the road award: a trade route on a scenario map.
static func road_award_name(seafaring: bool) -> String:
	return "Longest trade route" if seafaring else "Longest road"


static func card_name(card: String) -> String:
	return str(CARD_NAMES.get(card, card))


## "2 Wood, 1 Ore" from counts in the order of `SiResource.VALUES`.
static func counts(resources: Array) -> String:
	var parts: PackedStringArray = []
	for index in mini(resources.size(), SiResource.VALUES.size()):
		if resources[index] > 0:
			parts.append("%d %s" % [resources[index], SiResource.VALUES[index]])
	if parts.is_empty():
		return "nothing"
	return ", ".join(parts)


static func total(resources: Array[int]) -> int:
	var sum := 0
	for count in resources:
		sum += count
	return sum


static func setup_round_number(round: String) -> int:
	return 2 if round == SiSetupRound.SECOND else 1


static func phase_text(phase: SiPhase, names: SeatNames) -> String:
	if phase is SiPhaseSetupSettlement:
		return "Setup round %d: place a settlement" % setup_round_number((phase as SiPhaseSetupSettlement).round)
	if phase is SiPhaseSetupRoad:
		return "Setup round %d: place a road" % setup_round_number((phase as SiPhaseSetupRoad).round)
	if phase is SiPhaseRoll:
		return "Roll the dice"
	if phase is SiPhaseMain:
		return "Build, trade or end the turn"
	if phase is SiPhaseDiscard:
		return "Rolled a 7: discarding"
	if phase is SiPhaseMoveRobber:
		return "Move the robber"
	if phase is SiPhaseSteal:
		return "Choose whom to rob"
	if phase is SiPhaseChooseLode:
		return "Lode: choosing cards"
	if phase is SiPhaseRoadBuilding:
		return "Road building: %d free roads left" % (phase as SiPhaseRoadBuilding).roads_left
	if phase is SiPhaseTradeOffered:
		return "A trade is on the table"
	if phase is SiPhaseFinished:
		return "%s won" % names.subject((phase as SiPhaseFinished).winner)
	return "Waiting"


## The one or two words of the phase for the top bar.
static func phase_name(phase: SiPhase) -> String:
	if phase is SiPhaseSetupSettlement or phase is SiPhaseSetupRoad:
		return "Setup"
	if phase is SiPhaseRoll:
		return "Roll"
	if phase is SiPhaseMain:
		return "Main"
	if phase is SiPhaseDiscard:
		return "Discard"
	if phase is SiPhaseMoveRobber:
		return "Robber"
	if phase is SiPhaseChooseLode:
		return "Lode"
	if phase is SiPhaseSteal:
		return "Steal"
	if phase is SiPhaseRoadBuilding:
		return "Road building"
	if phase is SiPhaseTradeOffered:
		return "Trade"
	return "Game over"


## The seat that builds after the current one in a paired turn (5 and 6 seats), -1 on a build turn and in 3 or 4 seats.
static func builds_next(view: SiPlayerView) -> int:
	var seats := view.players.size()
	if seats < PAIRED_TURN_SEATS or view.partner_turn or view.phase is SiPhaseFinished:
		return -1
	return (view.current + 3) % seats


## The phase word of the turn card; a build turn says it in the title already.
static func turn_phase_name(view: SiPlayerView) -> String:
	if view.partner_turn and view.phase is SiPhaseMain:
		return ""
	return phase_name(view.phase)


## The seats the game waits for. Display only: the legal actions decide what anyone may do.
static func pending_seats(view: SiPlayerView) -> Array[int]:
	var pending: Array[int] = []
	if view.phase is SiPhaseFinished:
		return pending
	if view.phase is SiPhaseDiscard:
		for owed in (view.phase as SiPhaseDiscard).owed:
			if owed.cards > 0:
				pending.append(owed.seat)
		return pending
	if view.phase is SiPhaseChooseLode:
		for owed in (view.phase as SiPhaseChooseLode).owed:
			if owed.cards > 0:
				pending.append(owed.seat)
		return pending
	if view.phase is SiPhaseTradeOffered:
		return _unanswered(view.phase as SiPhaseTradeOffered, view.players.size())
	pending.append(view.current)
	return pending


## The answer of `seat` to the open offer: `waiting`, `accepted` or `declined`, empty when the seat is not asked or
## no offer is open.
static func answer_of(view: SiPlayerView, seat: int) -> String:
	if not view.phase is SiPhaseTradeOffered:
		return ""
	var offer := (view.phase as SiPhaseTradeOffered).offer
	if seat == offer.offerer or (offer.addressed != null and int(offer.addressed) != seat):
		return ""
	for answer: Array in offer.answers:
		if int(answer[0]) == seat:
			return "accepted" if answer[1] else "declined"
	return "waiting"


## The addressed seats that have not answered the open offer.
static func _unanswered(trade: SiPhaseTradeOffered, seat_count: int) -> Array[int]:
	var open: Array[int] = []
	var offer := trade.offer
	for seat in seat_count:
		var addressed := seat != offer.offerer and (offer.addressed == null or int(offer.addressed) == seat)
		var answered := offer.answers.any(func(answer: Array) -> bool: return int(answer[0]) == seat)
		if addressed and not answered:
			open.append(seat)
	return open


## What a seat is doing right now, for its panel: "" when it is not pending.
static func status_text(view: SiPlayerView, seat: int, names: SeatNames) -> String:
	if not pending_seats(view).has(seat):
		return ""
	if view.phase is SiPhaseDiscard:
		for owed in (view.phase as SiPhaseDiscard).owed:
			if owed.seat == seat:
				return "discarding %d" % owed.cards
	if view.phase is SiPhaseChooseLode:
		for owed in (view.phase as SiPhaseChooseLode).owed:
			if owed.seat == seat:
				return "choosing %d" % owed.cards
	if view.phase is SiPhaseTradeOffered:
		return "answering trade"
	if view.phase is SiPhaseRoll:
		return "rolling"
	if view.phase is SiPhaseSetupSettlement or view.phase is SiPhaseSetupRoad:
		return "placing"
	return "thinking" if names.is_bot(seat) else "playing"


## One line for the own seat: what to do now, or whom to wait for.
static func prompt(state: EventPlayer, names: SeatNames, armed: Script) -> String:
	var legal := HudLegal.new(state)
	var view := state.shown_view
	if state.is_finished():
		return "The game is over"
	if armed == SiActionMoveShip:
		return "Pick a ship at an open end, then where it sails (Esc to cancel)"
	if armed != null:
		return "Place a %s (Esc to cancel)" % build_names[armed]
	var forced := _forced_prompt(state, legal)
	if not forced.is_empty():
		return forced
	if legal.has(SiActionRollDice):
		return "Roll the dice"
	if legal.has(SiActionEndTurn):
		return BUILD_TURN_REASON if view.partner_turn else "Build or trade, then end the turn"
	return _waiting_prompt(view, names)


## The prompt with the note about what happened while the player was away.
static func prompt_line(state: EventPlayer, names: SeatNames, armed: Script) -> String:
	var line := prompt(state, names, armed)
	var away := names.away_note()
	if away.is_empty() or state.is_finished():
		return line
	return away if line.is_empty() else "%s  |  %s" % [line, away]


static func _forced_prompt(state: EventPlayer, legal: HudLegal) -> String:
	var phase := state.shown_view.phase
	if legal.has(SiActionPlaceSettlement):
		var second := phase is SiPhaseSetupSettlement and setup_round_number((phase as SiPhaseSetupSettlement).round) == 2
		return "Place your second settlement: it yields its neighbours' resources" if second else "Place your first settlement"
	if legal.has(SiActionPlaceRoad):
		return "Place a road next to your new settlement"
	if legal.has(SiActionMoveRobber):
		return CORSAIR_BANNER if legal.has(SiActionMoveCorsair) else "Move the robber"
	if legal.has(SiActionChooseLode):
		return "Choose %d %s from the lode" % [_lode_cards(state), "card" if _lode_cards(state) == 1 else "cards"]
	if phase is SiPhaseRoadBuilding and legal.has(SiActionBuildRoad):
		return "Free road: %d left" % (phase as SiPhaseRoadBuilding).roads_left
	if legal.has(SiActionDiscard):
		return "Discard %d cards" % HudText.total((state.legal_of(SiActionDiscard)[0] as SiActionDiscard).resources)
	if legal.has(SiActionSteal):
		return "Choose whom to rob"
	if legal.has(SiActionAcceptTrade) or legal.has(SiActionRejectTrade):
		return "Answer the trade offer"
	if legal.has(SiActionCancelTrade):
		return "Waiting for answers: confirm a trade or withdraw"
	return ""


## How many cards the own seat takes from the lode, read from any legal choice.
static func _lode_cards(state: EventPlayer) -> int:
	return total((state.legal_of(SiActionChooseLode)[0] as SiActionChooseLode).resources)


static func _waiting_prompt(view: SiPlayerView, names: SeatNames) -> String:
	if builds_next(view) == names.own_seat:
		return "You build next: plan with the bank and ports."
	var pending := pending_seats(view)
	if pending.size() == 1:
		return "Waiting for %s" % names.name_of(pending[0])
	return "Waiting for %d players" % pending.size()


## One readable log line per event; the own seat reads as "You".
static func event_line(event: SiEvent, names: SeatNames) -> String:
	var line := _turn_line(event, names)
	if line.is_empty():
		line = _building_line(event, names)
	if line.is_empty():
		line = _resource_line(event, names)
	if line.is_empty():
		line = _trade_line(event, names)
	if line.is_empty():
		line = _card_line(event, names)
	if line.is_empty():
		line = str(event.to_dict().get("type", "Something happened"))
	return line


## The log line for a seat whose clock ran out.
static func time_ran_out_line(seat: int, names: SeatNames) -> String:
	return "Time ran out for %s" % names.object(seat)


## The short message of an event that is news at the table (a roll, the robber, an award, a steal, a trade), "" for the
## rest; a rolled 7 says who has to discard.
static func event_message(event: SiEvent, view: SiPlayerView, names: SeatNames) -> String:
	if event is SiEventDiceRolled and (event as SiEventDiceRolled).first + (event as SiEventDiceRolled).second == 7:
		return _seven_message(view, names)
	var news := event is SiEventDiceRolled or event is SiEventRobberMoved or event is SiEventLongestRoadChanged
	news = news or event is SiEventLargestArmyChanged or event is SiEventHarbourMasterChanged or event is SiEventResourceStolen or event is SiEventTradeCompleted
	news = news or event is SiEventBankTraded or event is SiEventDevelopmentCardPlayed
	news = news or event is SiEventCorsairMoved or event is SiEventLandfallEarned
	return event_line(event, names) if news else ""


static func _seven_message(view: SiPlayerView, names: SeatNames) -> String:
	var discarding: Array[String] = []
	for public in view.players:
		if public.resource_count > DISCARD_ABOVE:
			discarding.append(names.subject(public.seat))
	var mover := "The robber or the corsair moves" if view.board.corsair != null else "The robber moves"
	if discarding.is_empty():
		return "7! %s, nobody discards" % mover
	if discarding.size() > 2:
		return "7! %s, %d players discard" % [mover, discarding.size()]
	return "7! %s, %s discard" % [mover, " and ".join(discarding)]


static func _turn_line(event: SiEvent, names: SeatNames) -> String:
	if event is SiEventTurnStarted:
		var started := (event as SiEventTurnStarted).seat
		return "Your turn" if started == names.own_seat else "%s's turn" % names.subject(started)
	if event is SiEventPartnerTurnStarted:
		var partner := (event as SiEventPartnerTurnStarted).seat
		return "Your build turn" if partner == names.own_seat else "%s's build turn" % names.subject(partner)
	if event is SiEventTurnEnded:
		return "%s ended the turn" % names.subject((event as SiEventTurnEnded).seat)
	if event is SiEventDiceRolled:
		var dice := event as SiEventDiceRolled
		return "%s rolled %d + %d = %d" % [names.subject(dice.seat), dice.first, dice.second, dice.first + dice.second]
	if event is SiEventPhaseChanged:
		return "Phase: %s" % phase_text((event as SiEventPhaseChanged).phase, names)
	if event is SiEventGameWon:
		var won := event as SiEventGameWon
		return "%s won with %d points" % [names.subject(won.seat), won.points]
	if event is SiEventRobberMoved:
		return "%s moved the robber" % names.subject((event as SiEventRobberMoved).seat)
	if event is SiEventCorsairMoved:
		return "%s moved the corsair" % names.subject((event as SiEventCorsairMoved).seat)
	if event is SiEventLodeChosen:
		var lode := event as SiEventLodeChosen
		return "%s took %s from the lode" % [names.subject(lode.seat), counts(lode.resources)]
	return ""


static func _building_line(event: SiEvent, names: SeatNames) -> String:
	if event is SiEventSettlementPlaced:
		return "%s built a settlement" % names.subject((event as SiEventSettlementPlaced).seat)
	if event is SiEventRoadPlaced:
		return "%s built a road" % names.subject((event as SiEventRoadPlaced).seat)
	if event is SiEventCityBuilt:
		return "%s built a city" % names.subject((event as SiEventCityBuilt).seat)
	if event is SiEventShipBuilt:
		return "%s built a ship" % names.subject((event as SiEventShipBuilt).seat)
	if event is SiEventShipMoved:
		return "%s moved a ship" % names.subject((event as SiEventShipMoved).seat)
	if event is SiEventLandfallEarned:
		return "%s made landfall: +2 points" % names.subject((event as SiEventLandfallEarned).seat)
	if event is SiEventTileCharted:
		return _charted_line(event as SiEventTileCharted, names)
	if event is SiEventLongestRoadChanged:
		var road := event as SiEventLongestRoadChanged
		if road.holder == null:
			return "Nobody holds the %s" % road_award_name(names.seafaring).to_lower()
		return "%s (%d): %s" % [road_award_name(names.seafaring), road.length, names.subject(int(road.holder))]
	if event is SiEventLargestArmyChanged:
		var army := event as SiEventLargestArmyChanged
		if army.holder == null:
			return "Nobody holds the largest army"
		return "Largest army (%d knights): %s" % [army.knights, names.subject(int(army.holder))]
	if event is SiEventHarbourMasterChanged:
		var harbour := event as SiEventHarbourMasterChanged
		if harbour.seat == null:
			return "Nobody is harbour master"
		return "Harbour master: %s" % names.subject(int(harbour.seat))
	if event is SiEventTrackRaised: return "%s raised %s to level %d" % [names.subject((event as SiEventTrackRaised).seat), str((event as SiEventTrackRaised).track), (event as SiEventTrackRaised).level]
	if event is SiEventLandmarkChanged: return "%s holds the %s landmark" % [names.subject((event as SiEventLandmarkChanged).seat), str((event as SiEventLandmarkChanged).track)]
	if event is SiEventTideArrived: return "The tide arrived: %s" % ("held" if (event as SiEventTideArrived).held else "breached")
	if event is SiEventKeepersMarkTaken: return "%s took a Keeper's mark" % names.subject((event as SiEventKeepersMarkTaken).seat)
	if event is SiEventCityFlooded: return "%s lost a city to the tide" % names.subject((event as SiEventCityFlooded).seat)
	if event is SiEventWallBuilt: return "%s built a wall" % names.subject((event as SiEventWallBuilt).seat)
	if event is SiEventWatchfireBuilt: return "%s built a watchfire" % names.subject((event as SiEventWatchfireBuilt).seat)
	if event is SiEventRobberChased: return "%s chased the robber" % names.subject((event as SiEventRobberChased).seat)
	if event is SiEventEventDieRolled: return "Event die: %s" % str((event as SiEventEventDieRolled).face)
	if event is SiEventTideRose: return "The tide rose to %d" % (event as SiEventTideRose).gauge
	if event is SiEventWatchfiresDarkened: return "Every watchfire went dark"
	if event is SiEventWallLost: return "%s lost a wall" % names.subject((event as SiEventWallLost).seat)
	if event is SiEventWatchfireRaised: return "%s raised a watchfire to rank %d" % [names.subject((event as SiEventWatchfireRaised).seat), (event as SiEventWatchfireRaised).rank]
	if event is SiEventWatchfireLit: return "%s lit a watchfire" % names.subject((event as SiEventWatchfireLit).seat)
	if event is SiEventWatchfireMoved: return "%s moved a watchfire" % names.subject((event as SiEventWatchfireMoved).seat)
	if event is SiEventWatchfireDisplaced: return "%s's watchfire was displaced" % names.subject((event as SiEventWatchfireDisplaced).seat)
	if event is SiEventProgressCardDrawn: return "%s drew a %s progress card" % [names.subject((event as SiEventProgressCardDrawn).seat), str((event as SiEventProgressCardDrawn).track)]
	if event is SiEventProgressCardPlayed: return "%s played %s" % [names.subject((event as SiEventProgressCardPlayed).seat), str((event as SiEventProgressCardPlayed).card)]
	if event is SiEventProgressCardDiscarded: return "%s gave back a %s progress card" % [names.subject((event as SiEventProgressCardDiscarded).seat), str((event as SiEventProgressCardDiscarded).track)]
	if event is SiEventCardsTaken: return "%s took cards from %s" % [names.subject((event as SiEventCardsTaken).seat), "the bank" if (event as SiEventCardsTaken).from == null else names.subject(int((event as SiEventCardsTaken).from))]
	if event is SiEventPedlarMoved: return "%s moved the Pedlar" % names.subject((event as SiEventPedlarMoved).seat)
	return ""


static func _charted_line(charted: SiEventTileCharted, names: SeatNames) -> String:
	var finder := names.subject(charted.finder)
	if charted.kind == SiTileKind.SEA:
		return "%s charted open sea" % finder
	if charted.resource == null:
		return "%s charted a desert" % finder
	var found := "%s charted %s (%d)" % [finder, str(charted.resource).to_lower(), int(charted.number)]
	if charted.harvest == null:
		return found
	return "%s and took 1 %s" % [found, str(charted.harvest).to_lower()]


static func _resource_line(event: SiEvent, names: SeatNames) -> String:
	if event is SiEventResourcesProduced:
		var produced := event as SiEventResourcesProduced
		return "%s received %s" % [names.subject(produced.seat), counts(produced.resources)]
	if event is SiEventResourcesPaid:
		var paid := event as SiEventResourcesPaid
		return "%s paid %s" % [names.subject(paid.seat), counts(paid.resources)]
	if event is SiEventCardsDiscarded:
		var discarded := event as SiEventCardsDiscarded
		return "%s discarded %s" % [names.subject(discarded.seat), counts(discarded.resources)]
	if event is SiEventResourceStolen:
		return _stolen_line(event as SiEventResourceStolen, names)
	if event is SiEventMonopolyTaken:
		var monopoly := event as SiEventMonopolyTaken
		return "%s took all %s (%d)" % [names.subject(monopoly.seat), monopoly.resource, monopoly.amount]
	if event is SiEventYearOfPlentyTaken:
		var plenty := event as SiEventYearOfPlentyTaken
		return "%s took %s from the bank" % [names.subject(plenty.seat), counts(plenty.resources)]
	return ""


static func _stolen_line(stolen: SiEventResourceStolen, names: SeatNames) -> String:
	var thief := names.subject(stolen.thief)
	var victim := names.object(stolen.victim)
	# Only thief and victim learn the resource; the others see a hidden card.
	if stolen.resource == null:
		return "%s stole a card from %s" % [thief, victim]
	return "%s stole 1 %s from %s" % [thief, str(stolen.resource), victim]


static func _trade_line(event: SiEvent, names: SeatNames) -> String:
	if event is SiEventBankTraded:
		var bank := event as SiEventBankTraded
		return "%s traded %s for %s with the bank" % [names.subject(bank.seat), counts(bank.gave), counts(bank.received)]
	if event is SiEventTradeOffered:
		var offered := event as SiEventTradeOffered
		var addressed := "everyone" if offered.to == null else names.object(int(offered.to))
		var verb := "offer" if offered.seat == names.own_seat else "offers"
		if total(offered.receive) == 0:
			return "%s %s %s as a gift to %s" % [names.subject(offered.seat), verb, counts(offered.give), addressed]
		return "%s %s %s for %s to %s" % [names.subject(offered.seat), verb, counts(offered.give), counts(offered.receive), addressed]
	if event is SiEventTradeAnswered:
		var answered := event as SiEventTradeAnswered
		return "%s %s the offer" % [names.subject(answered.seat), "accepted" if answered.accepted else "rejected"]
	if event is SiEventTradeCompleted:
		var completed := event as SiEventTradeCompleted
		if total(completed.received) == 0:
			return "%s gave %s to %s" % [names.subject(completed.seat), counts(completed.gave), names.object(completed.with)]
		return "%s traded %s for %s with %s" % [names.subject(completed.seat), counts(completed.gave), counts(completed.received), names.object(completed.with)]
	if event is SiEventTradeCancelled:
		return "%s withdrew the offer" % names.subject((event as SiEventTradeCancelled).seat)
	return ""


static func _card_line(event: SiEvent, names: SeatNames) -> String:
	if event is SiEventDevelopmentCardBought:
		var bought := event as SiEventDevelopmentCardBought
		# The card is only told to its buyer.
		if bought.card == null:
			return "%s bought a development card" % names.subject(bought.seat)
		return "%s bought a development card: %s" % [names.subject(bought.seat), card_name(str(bought.card))]
	if event is SiEventDevelopmentCardPlayed:
		var played := event as SiEventDevelopmentCardPlayed
		return "%s played %s" % [names.subject(played.seat), card_name(played.card)]
	return ""
