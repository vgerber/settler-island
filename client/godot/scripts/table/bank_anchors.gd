class_name BankAnchors
extends TableAnchors
## World points of the bank rack, which stands on the sea at the right and the left of the island.
## They are the stacks' real positions: `TableBank` builds the rack at these origin and scale, so a card flight
## that ends here lands on the pile whose count it changes.

const BANK_SHARE := Vector2(0.9, 0.72)
## The fixtures are drawn larger than the art's units so cards and text read from the default camera.
const BANK_SCALE := 1.1
## The menu buttons stand at the bottom left; an open menu is held up at the middle.
const MENU_SHARE := Vector2(-0.06, 0.93)
const OVERLAY_SHARE := Vector2(0.5, 0.5)
## The cancel button of a pile pick stands in front of the rack, below the count chips, in rack units: at its left side it met the harbour
## ship and the right seat's rack.
const CANCEL_OFFSET := Vector3(0.0, 0.0, 1.45)


func bank_origin() -> Vector3:
	return _ground(BANK_SHARE)


func menu_point() -> Vector3:
	return _ground(MENU_SHARE)


func overlay_point() -> Vector3:
	return _ground(OVERLAY_SHARE)


## The foot of the pile of `resource` in the bank rack: the card that lies lowest.
func bank_pile(resource: String) -> Vector3:
	return bank_origin() + BankArt.pile_point(SiResource.VALUES.find(resource)) * BANK_SCALE


func dev_deck() -> Vector3:
	return bank_origin() + BankArt.pile_point(SiResource.VALUES.size()) * BANK_SCALE


func cancel_point() -> Vector3:
	return bank_origin() + CANCEL_OFFSET * BANK_SCALE

