class_name FlightEnds
extends RefCounted
## Where a flight starts and ends: the exact stack, supply slot or award place whose count it changes. Every end is
## `{pose: Transform3D, key: String}` (`key` names the stack in `CountHolds`, empty for places without a count).
## Cards of a stack lie where `TableAnchors` and `SeatAnchors` say, so a landed card is the card the stack then shows.

const HEAP_CLEARANCE := 0.01
const DISCARD_OFFSET := Vector3(0.0, 0.0, 0.5)
## Cards leave a tile from this far above it.
const TILE_LIFT := 0.3
## An opponent's ship stands this far inside the end of its rack before it sails.
const SHIP_RACK_INSET := 0.25

var player: EventPlayer = null
var table: BankAnchors = null
var seats: SeatAnchors = null
var holds := CountHolds.new()
## Set by `BoardMotion` after every commit.
var layout: TableLayout = null


## The place of the next card (arriving) or the top card (leaving) of the hand stack of `resource` of `seat`: the own
## tray stack of that resource, or the opponent's one hand of backs.
func hand(seat: int, resource: int, arriving: bool) -> Dictionary:
	var view := player.shown_view
	if seat == player.seat:
		var name: String = SiResource.VALUES[resource]
		var key := CountHolds.own_hand_key(name)
		var index := _index(key, view.own.hand[resource], arriving)
		var local := OwnHand.slot_pose(resource, index)
		var pose := Transform3D(local.basis.scaled(Vector3.ONE * TableAnchors.HAND_SCALE), table.hand_card(name, index))
		return {"pose": pose, "key": key, "hidden": false}
	var key := CountHolds.cards_key(seat)
	var index := _index(key, view.players[seat].resource_count, arriving)
	return {"pose": seats.tray(seat) * seats.hand_card_local(seat, index), "key": key, "hidden": true}


## The development card stack of `seat`: for the own seat the card `card` (a bought one lands as a fresh card, a
## played one leaves the kept ones); an opponent has one stack of backs.
func dev(seat: int, arriving: bool, card := "") -> Dictionary:
	var view := player.shown_view
	if seat == player.seat:
		return _own_dev(arriving, card)
	var key := CountHolds.devs_key(seat)
	var index := _index(key, view.players[seat].development_card_count, arriving)
	return {"pose": seats.tray(seat) * seats.dev_card_local(seat, index), "key": key, "hidden": true}


## A bought card lies a little behind the kept cards, as the tray shows fresh ones.
func _own_dev(fresh: bool, card: String) -> Dictionary:
	var slot := OwnSideArt.hand_slot(OwnHand.DEV_SLOT)
	var local := slot * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, OwnHand.FRESH_SETBACK if fresh else 0.0))
	var pose := Transform3D(local.basis.scaled(Vector3.ONE * TableAnchors.HAND_SCALE), table.hand_point() + local.origin * TableAnchors.HAND_SCALE)
	return {"pose": pose, "key": CountHolds.own_dev_key(card, fresh), "hidden": false}


## The piece of `kind` that leaves (the lowest filled slot) or comes back to (the next free slot) the supply of `seat`.
func supply(seat: int, kind: String, arriving: bool) -> Dictionary:
	var total: int = OwnSideArt.row_of(kind)["count"]
	var key := CountHolds.supply_key(seat, kind)
	var left := _projected(key, _supply_left(seat, kind))
	var index := clampi(total - left - (1 if arriving else 0), 0, total - 1)
	if seat == player.seat:
		var scale := Vector3.ONE * TableAnchors.RACK_SCALE * OwnSideArt.SUPPLY_PIECE_SCALE
		return {"pose": Transform3D(Basis.IDENTITY.scaled(scale), table.supply_slot(seat, kind, index)), "key": key}
	if kind == OwnSupply.SHIP:
		return {"pose": seats.rack(seat) * _rack_end_ship(), "key": key}
	return {"pose": seats.rack(seat) * OwnSideArt.supply_piece(kind, index), "key": key}


## An opponent's rack has no ship dock, so its ships set out from the end of the rack and glide on from there.
func _rack_end_ship() -> Transform3D:
	var slot := OwnSideArt.supply_slot("road", 0)
	var origin := Vector3(-OwnSideArt.RACK_HALF_WIDTH + SHIP_RACK_INSET, slot.y, slot.z)
	return Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * OwnSideArt.SUPPLY_PIECE_SCALE), origin)


## Where the award `kind` rests for `holder` (a seat, or null for where an unheld award waits).
func award(holder: Variant, kind: String) -> Dictionary:
	if holder == null:
		var scale := Vector3.ONE * SeatAnchors.AWARD_HOME_SCALE
		return {"pose": Transform3D(Basis.IDENTITY.scaled(scale), seats.award_socket(kind)), "key": ""}
	var scale := Vector3.ONE * SeatAnchors.AWARD_SCALE
	return {"pose": Transform3D(Basis.IDENTITY.scaled(scale), seats.seat_award(int(holder), kind)), "key": ""}


func tile(index: int) -> Dictionary:
	return {"pose": Transform3D(Basis.IDENTITY, layout.tile(index) + Vector3(0.0, TILE_LIFT, 0.0)), "key": ""}


## The top of the heap of `resource` in the bank rack, where a card lands (arriving) or from which one leaves.
func bank_pile(resource: int, arriving: bool) -> Dictionary:
	var name: String = SiResource.VALUES[resource]
	var key := CountHolds.bank_key(name)
	var index := _index(key, player.shown_view.bank[resource], arriving)
	return {"pose": _heap(table.bank_pile(name), index), "key": key, "hidden": false}


## The top of the development deck of the bank, shown as a back.
func deck(arriving: bool) -> Dictionary:
	var index := _index(CountHolds.DECK_KEY, player.shown_view.development_cards_left, arriving)
	return {"pose": _heap(table.dev_deck(), index), "key": CountHolds.DECK_KEY, "hidden": true}


## Where played development cards go: beside the foot of the deck.
func discard_pile() -> Dictionary:
	return {"pose": Transform3D(Basis.IDENTITY, table.dev_deck() + DISCARD_OFFSET), "key": "", "hidden": false}


## The card number `index` of a heap that starts at `foot`.
func _heap(foot: Vector3, index: int) -> Transform3D:
	var lift := Vector3.UP * (index * CardArt.THICKNESS + HEAP_CLEARANCE) * BankAnchors.BANK_SCALE
	return Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * BankAnchors.BANK_SCALE), foot + lift)


## Index of the next card (arriving) or of the top card of the stack `key` of `count` cards.
func _index(key: String, count: int, arriving: bool) -> int:
	var projected := _projected(key, count)
	return projected if arriving else maxi(projected - 1, 0)


func _projected(key: String, count: int) -> int:
	return holds.projected(key, count, player.shown_view)


func _supply_left(seat: int, kind: String) -> int:
	var public := player.shown_view.players[seat]
	return {"road": public.roads_left, "settlement": public.settlements_left, "city": public.cities_left, "ship": public.ships_left}[kind]
