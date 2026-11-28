class_name BankAnchors
extends TableAnchors
## World points of the bank rack and the trade mat, which stand on the sea at the right and the left of the island.
## They are the stacks' real positions: `TableBank` builds the rack and the mat at these origins and scales, so a
## card flight that ends here lands on the pile or the mat slot whose count it changes.

const BANK_SHARE := Vector2(0.885, 0.55)
const MAT_SHARE := Vector2(0.06, 0.72)
## The fixtures are drawn larger than the art's units so cards and text read from the default camera.
const BANK_SCALE := 1.1
const MAT_SCALE := 1.5
## Cards on the mat are smaller than the bank's, five per half.
const SLOT_SCALE := 0.46
const SLOT_PITCH := 0.18
## The ticker stands at the top right, the menu buttons at the bottom left; an open menu is held up at the middle.
const TICKER_SHARE := Vector2(0.74, 0.05)
const MENU_SHARE := Vector2(-0.06, 0.93)
const OVERLAY_SHARE := Vector2(0.5, 0.5)
## The trade token stands in front of the rack, below the count chips, in rack units: at its left side it met the harbour
## ship and the right seat's rack.
const TOKEN_OFFSET := Vector3(0.0, 0.0, 1.45)


func bank_origin() -> Vector3:
	return _ground(BANK_SHARE)


func ticker_point() -> Vector3:
	return _ground(TICKER_SHARE)


func menu_point() -> Vector3:
	return _ground(MENU_SHARE)


func overlay_point() -> Vector3:
	return _ground(OVERLAY_SHARE)


func mat_origin() -> Vector3:
	return _ground(MAT_SHARE)


## The foot of the pile of `resource` in the bank rack: the card that lies lowest.
func bank_pile(resource: String) -> Vector3:
	return bank_origin() + BankArt.pile_point(SiResource.VALUES.find(resource)) * BANK_SCALE


func dev_deck() -> Vector3:
	return bank_origin() + BankArt.pile_point(SiResource.VALUES.size()) * BANK_SCALE


func trade_token_point() -> Vector3:
	return bank_origin() + TOKEN_OFFSET * BANK_SCALE


## The foot of the card stack of resource `index` in the mat half `side` (-1 left, +1 right).
func mat_slot(side: int, index: int) -> Vector3:
	return mat_origin() + mat_slot_local(side, index) * MAT_SCALE


## The same point in the mat's own space.
static func mat_slot_local(side: int, index: int) -> Vector3:
	return BankArt.mat_card_point(side) + Vector3((index - 2) * SLOT_PITCH, 0.0, 0.0)
