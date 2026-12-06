class_name EventCues
extends RefCounted
## What one event means for feedback (doc/design/feedback.md): its sound hook, how long the HUD holds on it
## before the next event and whether a collapsed or unfocused stretch must still report it.

## Nominal HUD hold per event in milliseconds; events not listed take no time.
const HOLD_MILLISECONDS := {
	&"DiceRolled": 350,
	&"TurnStarted": 250,
	&"PartnerTurnStarted": 250,
	&"RobberMoved": 500,
	&"ResourceStolen": 250,
	&"TradeCompleted": 250,
	&"DevelopmentCardPlayed": 300,
	&"LongestRoadChanged": 250,
	&"LargestArmyChanged": 250,
	&"SettlementPlaced": 600,
	&"RoadPlaced": 500,
	&"CityBuilt": 650,
	&"ShipBuilt": 500,
	&"ShipMoved": 500,
	&"CorsairMoved": 500,
	&"TileCharted": 750,
}


## A 7 holds the beat while its banner stands (the dice rest after 700 ms, the banner stays 1.5 s) before the robber.
const SEVEN_HOLD_MILLISECONDS := 2200


static func hold_milliseconds(event: SiEvent) -> int:
	if event is SiEventDiceRolled and (event as SiEventDiceRolled).first + (event as SiEventDiceRolled).second == 7:
		return SEVEN_HOLD_MILLISECONDS
	return HOLD_MILLISECONDS.get(variant(event), 0)


## The sound hook of an event, or an empty name when it has none. `offer` is the trade open when the event starts
## (null when none): bots offer and answer all game long, so a trade is heard only by the seats it concerns.
static func hook(event: SiEvent, own_seat: int, offer: SiTradeOffer = null) -> StringName:
	if event is SiEventDiceRolled:
		var dice := event as SiEventDiceRolled
		return &"sfx_roll_seven" if dice.first + dice.second == 7 else &"sfx_dice_land"
	if event is SiEventResourceStolen:
		return _stolen_hook(event as SiEventResourceStolen, own_seat)
	if event is SiEventTradeOffered:
		return _offered_hook(event as SiEventTradeOffered, own_seat)
	if event is SiEventTradeAnswered:
		return _answered_hook(event as SiEventTradeAnswered, own_seat, offer)
	if event is SiEventTradeCompleted:
		var completed := event as SiEventTradeCompleted
		return &"sfx_trade_done" if own_seat in [completed.seat, completed.with] else &""
	if event is SiEventTradeCancelled:
		return _cancelled_hook(own_seat, offer)
	if event is SiEventBankTraded:
		return &"sfx_trade_bank" if (event as SiEventBankTraded).seat == own_seat else &""
	if event is SiEventDevelopmentCardPlayed:
		return StringName("sfx_dev_play_" + str((event as SiEventDevelopmentCardPlayed).card).to_snake_case())
	if event is SiEventGameWon:
		return &"sfx_victory" if (event as SiEventGameWon).seat == own_seat else &"sfx_game_over"
	return _plain_hook(event)


static func _offered_hook(offered: SiEventTradeOffered, own_seat: int) -> StringName:
	if offered.seat == own_seat:
		return &"sfx_trade_sent"
	return &"sfx_trade_offer" if addressed_to(offered, own_seat) else &""


## Only the offerer hears an answer: the first acceptance with the soft send cue, the first refusal with the refusal cue.
static func _answered_hook(answered: SiEventTradeAnswered, own_seat: int, offer: SiTradeOffer) -> StringName:
	if offer == null or offer.offerer != own_seat or answered.seat == own_seat:
		return &""
	var heard_before := offer.answers.any(func(answer: Array) -> bool: return bool(answer[1]) == answered.accepted)
	if heard_before:
		return &""
	return &"sfx_trade_sent" if answered.accepted else &"sfx_trade_reject"


## An addressee who has not answered hears the offer vanish; the offerer withdrew it and the others never saw it.
static func _cancelled_hook(own_seat: int, offer: SiTradeOffer) -> StringName:
	if offer == null or offer.offerer == own_seat:
		return &""
	if offer.addressed != null and int(offer.addressed) != own_seat:
		return &""
	var answered := offer.answers.any(func(answer: Array) -> bool: return answer[0] == own_seat)
	return &"" if answered else &"sfx_trade_cancel"


static func _stolen_hook(stolen: SiEventResourceStolen, own_seat: int) -> StringName:
	if stolen.victim == own_seat:
		return &"sfx_stolen_from_me"
	return &"sfx_steal" if stolen.thief == own_seat else &""


static func _plain_hook(event: SiEvent) -> StringName:
	match variant(event):
		&"SettlementPlaced": return &"sfx_place_settlement"
		&"RoadPlaced": return &"sfx_place_road"
		&"CityBuilt": return &"sfx_build_city"
		&"ResourcesProduced": return &"sfx_card_gain"
		&"ResourcesPaid": return &"sfx_pay"
		&"RobberMoved": return &"sfx_robber_move"
		&"CardsDiscarded": return &"sfx_discard"
		&"DevelopmentCardBought": return &"sfx_dev_buy"
		&"MonopolyTaken": return &"sfx_monopoly"
		&"YearOfPlentyTaken": return &"sfx_dev_gain"
		&"LongestRoadChanged": return &"sfx_award_road"
		&"LargestArmyChanged": return &"sfx_award_army"
	return &""


## The events a digest keeps (marked M in the table of the design), for the viewer on `own_seat`.
static func must_show(event: SiEvent, own_seat: int) -> bool:
	if event is SiEventCardsDiscarded:
		return (event as SiEventCardsDiscarded).seat == own_seat
	if event is SiEventResourceStolen:
		var stolen := event as SiEventResourceStolen
		return stolen.thief == own_seat or stolen.victim == own_seat
	if event is SiEventTradeOffered:
		return addressed_to(event as SiEventTradeOffered, own_seat)
	return variant(event) in [
		&"DiceRolled", &"RobberMoved", &"TradeCompleted", &"DevelopmentCardPlayed", &"MonopolyTaken",
		&"LongestRoadChanged", &"LargestArmyChanged", &"GameWon",
	]


## True when a seat other than the offerer is asked: the offer goes to everyone or to that seat.
static func addressed_to(offered: SiEventTradeOffered, own_seat: int) -> bool:
	return offered.seat != own_seat and (offered.to == null or int(offered.to) == own_seat)


## "DiceRolled" for a `SiEventDiceRolled`; unknown variants stay `SiEvent` and give an empty name.
static func variant(event: SiEvent) -> StringName:
	var path: String = event.get_script().resource_path.get_file().get_basename()
	return StringName(path.trim_prefix("SiEvent"))
