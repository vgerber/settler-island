class_name BankAnchors
extends TableAnchors
## World points of the bank rack, which stands on the sea at the right and the left of the island.
## They are the stacks' real positions: `TableBank` builds the rack at these origin and scale, so a card flight
## that ends here lands on the pile whose count it changes.

const BANK_SHARE := Vector2(0.9, 0.72)
## At five and six seats the near right station stands where the bank would, so the rack moves outward and down.
const LARGE_BANK_SHARE := Vector2(0.95, 0.8)
## The fixtures are drawn larger than the art's units so cards and text read from the default camera.
const BANK_SCALE := 1.1
## Room around the rack for the cards that stand on it and the count chips above them, in world units.
const BANK_CLEAR_MARGIN := 0.35
## The tray and its button keep this far inside the table area (the button is wider than the tray).
const TRAY_INSET := Vector2(100.0, 66.0)
## The menu buttons stand at the bottom left; an open menu is held up at the middle.
const MENU_SHARE := Vector2(-0.06, 0.93)
const OVERLAY_SHARE := Vector2(0.5, 0.5)
## The cancel button of a pile pick stands in front of the rack, below the count chips, in rack units: at its left side it met the harbour
## ship and the right seat's rack.
const CANCEL_OFFSET := Vector3(0.0, 0.0, 1.45)


## Whether the island is the large one (five and six seats).
var large := false
## Whether the bank keeps the Tide and Watchfires rows behind its rack.
var tide := false


func bank_origin() -> Vector3:
	return _ground(LARGE_BANK_SHARE if large else BANK_SHARE)


func menu_point() -> Vector3:
	return _ground(MENU_SHARE)


func overlay_point() -> Vector3:
	return _ground(OVERLAY_SHARE)


## Every fixture's ground (x and z of the world): the bank rack with the count chips above it, the hand tray and the
## supply rack.
func footprints() -> Array[Rect2]:
	var origin := bank_origin()
	var half := Vector2(BankArt.RACK_HALF_WIDTH, BankArt.RACK_HALF_DEPTH) * BANK_SCALE + Vector2.ONE * BANK_CLEAR_MARGIN
	var found := tray_footprints()
	var rack := Rect2(Vector2(origin.x, origin.z) - half, half * 2.0)
	if tide:
		rack = rack.expand(Vector2(origin.x, origin.z - (BankArt.RACK_HALF_DEPTH + BankRack.tide_rows_depth()) * BANK_SCALE))
	found.append(rack)
	return found


## Where the dice tray may stand so that it and its button are on the screen.
func tray_ground() -> Rect2:
	return visible_ground(TRAY_INSET)


## The foot of the pile of `resource` in the bank rack: the card that lies lowest.
func bank_pile(resource: String) -> Vector3:
	return bank_origin() + BankArt.pile_point(SiResource.VALUES.find(resource)) * BANK_SCALE


func dev_deck() -> Vector3:
	return bank_origin() + BankArt.pile_point(SiResource.VALUES.size()) * BANK_SCALE


func cancel_point() -> Vector3:
	return bank_origin() + CANCEL_OFFSET * BANK_SCALE

