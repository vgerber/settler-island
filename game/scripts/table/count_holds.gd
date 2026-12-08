class_name CountHolds
extends RefCounted
## What the table shows while cards and pieces are in the air: a count changes when its flight lands, not when the
## server's view commits. A flight holds its stack (`key`) by one card; `shown` gives the count the table displays
## and `projected` the count the stack will have once every flight of the beat has landed, which is where the next
## card lands. A hold is tied to the view that was shown when its event started: a late hold (a card arriving or
## leaving) applies from the commit of the next view on, an early one (a piece leaving the supply) until that commit.

## Something changed what the table must show; the 3D HUD redraws.
signal changed

const DECK_KEY := "deck"

var _holds: Array[Dictionary] = []
var _flying_awards: Array[String] = []


static func own_hand_key(resource: String) -> String:
	return "hand:%s" % resource


static func cards_key(seat: int) -> String:
	return "cards:%d" % seat


static func devs_key(seat: int) -> String:
	return "devs:%d" % seat


static func own_dev_key(card: String, fresh: bool) -> String:
	return "%s:%s" % ["fresh" if fresh else "dev", card]


static func supply_key(seat: int, kind: String) -> String:
	return "supply:%d:%s" % [seat, kind]


static func bank_key(resource: String) -> String:
	return "bank:%s" % resource


static func points_key(seat: int) -> String:
	return "points:%d" % seat


## Holds `key` for a flight that changes its count by `change` (+1 a card arrives, -1 one leaves), for the `view`
## shown now. The returned hold goes to `release` when the flight lands or leaves.
func add(key: String, change: int, view: SiPlayerView, early := false) -> Dictionary:
	var hold := {"key": key, "change": change, "view": view, "early": early}
	_holds.append(hold)
	changed.emit()
	return hold


func release(hold: Dictionary) -> void:
	if _holds.has(hold):
		_holds.erase(hold)
		changed.emit()


func has_holds() -> bool:
	return not _holds.is_empty() or not _flying_awards.is_empty()


## The count of `key` the table shows: `count` of `view` corrected by the holds that apply to it.
func shown(key: String, count: int, view: SiPlayerView) -> int:
	var total := count
	for hold in _holds:
		if hold["key"] != key:
			continue
		var same_view: bool = hold["view"] == view
		if hold["early"] and same_view:
			total += int(hold["change"])
		elif not hold["early"] and not same_view:
			total -= int(hold["change"])
	return maxi(total, 0)


## The count of `key` after every flight started for `view` has landed.
func projected(key: String, count: int, view: SiPlayerView) -> int:
	var total := count
	for hold in _holds:
		if hold["key"] == key and hold["view"] == view:
			total += int(hold["change"])
	return maxi(total, 0)


## An award plaque is in the air: no holder and no socket shows it.
func fly_award(kind: String) -> void:
	_flying_awards.append(kind)
	changed.emit()


func land_award(kind: String) -> void:
	_flying_awards.erase(kind)
	changed.emit()


func award_flying(kind: String) -> bool:
	return _flying_awards.has(kind)


## A copy of `public` with the counts of the seat's stacks the table shows (points included).
func shown_public(public: SiPublicPlayerView, view: SiPlayerView) -> SiPublicPlayerView:
	if not has_holds():
		return public
	var seat := public.seat
	var copy := SiPublicPlayerView.from_dict(public.to_dict())
	copy.resource_count = shown(cards_key(seat), public.resource_count, view)
	copy.development_card_count = shown(devs_key(seat), public.development_card_count, view)
	copy.roads_left = shown(supply_key(seat, "road"), public.roads_left, view)
	copy.settlements_left = shown(supply_key(seat, "settlement"), public.settlements_left, view)
	copy.cities_left = shown(supply_key(seat, "city"), public.cities_left, view)
	copy.ships_left = shown(supply_key(seat, "ship"), public.ships_left, view)
	copy.points = shown(points_key(seat), public.points, view)
	return copy


## A copy of `own` with the hand and the development cards the tray shows.
func shown_own(own: SiOwnView, view: SiPlayerView) -> SiOwnView:
	if own == null or not has_holds():
		return own
	var copy := SiOwnView.from_dict(own.to_dict())
	for slot in SiResource.VALUES.size():
		copy.hand[slot] = shown(own_hand_key(SiResource.VALUES[slot]), own.hand[slot], view)
	copy.development_cards = _shown_cards(own.development_cards, false, view)
	copy.new_development_cards = _shown_cards(own.new_development_cards, true, view)
	return copy


func _shown_cards(cards: Array[String], fresh: bool, view: SiPlayerView) -> Array[String]:
	var shown_cards: Array[String] = []
	for card in SiDevelopmentCard.VALUES:
		var count := shown(own_dev_key(card, fresh), cards.count(card), view)
		for repeat in count:
			shown_cards.append(card)
	return shown_cards
