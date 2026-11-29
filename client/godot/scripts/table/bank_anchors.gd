class_name BankAnchors
extends TableAnchors
## World points of the bank rack and the trade mat, which stand on the sea at the right and the left of the island.
## They are the stacks' real positions: `TableBank` builds the rack and the mat at these origins and scales, so a
## card flight that ends here lands on the pile or the mat slot whose count it changes.

const BANK_SHARE := Vector2(0.9, 0.72)
## The fixtures are drawn larger than the art's units so cards and text read from the default camera.
const BANK_SCALE := 1.1
## Cards on the mat are smaller than the bank's, five per half.
const SLOT_SCALE := 0.55
const SLOT_PITCH := 0.21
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


## The trade mat floats at the middle of the table area facing the camera: this wide (share of the area, capped by
## its height), tilted back a little so it stays a table object, at this share of the middle's distance.
const MAT_WIDTH_SHARE := 0.62
const MAT_HEIGHT_RATIO := 1.4
const MAT_TILT := deg_to_rad(14.0)
const MAT_DEPTH_SHARE := 0.75
## Its tab at the bottom edge: this wide in pixels, this far above the edge.
const TAB_WIDTH := 110.0
const TAB_GAP := 26.0
## The tab stands this many pixels right of the middle, in the gap between the hand tray and the supply rack.
const TAB_SHIFT := 40.0


## The mat's pose and size (in the basis) with `slide` 1 at the middle and 0 at its tab. It follows the live camera.
func mat_pose(slide := 1.0) -> Transform3D:
	var area := table_area()
	var depth := _mat_depth()
	var pixels := _pixels_per_unit(depth)
	var width := minf(area.size.x * MAT_WIDTH_SHARE, area.size.y * MAT_HEIGHT_RATIO)
	var full := width / (BankArt.MAT_HALF_WIDTH * 2.0 * pixels)
	var tab_scale := TAB_WIDTH / (BankArt.MAT_HALF_WIDTH * 2.0 * pixels)
	var eased := smoothstep(0.0, 1.0, slide)
	var pixel := _tab_pixel().lerp(area.get_center(), eased)
	return Transform3D(_facing().scaled(Vector3.ONE * lerpf(tab_scale, full, eased)), _rig.unproject(pixel, depth))


## The "Trade" tab that brings the mat back, a wood button of `TAB_WIDTH` pixels.
func tab_pose() -> Transform3D:
	var depth := _mat_depth()
	var size := TAB_WIDTH / (BankArt.BUTTON_HALF_WIDTH * 2.0 * _pixels_per_unit(depth))
	return Transform3D(_facing().scaled(Vector3.ONE * size), _rig.unproject(_tab_pixel(), depth))


func _tab_pixel() -> Vector2:
	var area := table_area()
	return Vector2(area.get_center().x + TAB_SHIFT, area.end.y - TAB_GAP)


func _mat_depth() -> float:
	return _rig.depth_of(overlay_point()) * MAT_DEPTH_SHARE


func _pixels_per_unit(depth: float) -> float:
	return 100.0 / _rig.unproject(Vector2(100.0, 0.0), depth).distance_to(_rig.unproject(Vector2.ZERO, depth))


## The mat's up (its -Z) is the screen's up and its top faces the camera, leaning back by `MAT_TILT`.
func _facing() -> Basis:
	var view := _rig.camera.transform.basis
	return Basis(view.x, -MAT_TILT) * Basis(view.x, view.z, -view.y)


## The foot of the pile of `resource` in the bank rack: the card that lies lowest.
func bank_pile(resource: String) -> Vector3:
	return bank_origin() + BankArt.pile_point(SiResource.VALUES.find(resource)) * BANK_SCALE


func dev_deck() -> Vector3:
	return bank_origin() + BankArt.pile_point(SiResource.VALUES.size()) * BANK_SCALE


func cancel_point() -> Vector3:
	return bank_origin() + CANCEL_OFFSET * BANK_SCALE


## The foot of the card stack of resource `index` in the mat half `side` (-1 left, +1 right).
func mat_slot(side: int, index: int) -> Vector3:
	return mat_pose() * mat_slot_local(side, index)


## The same point in the mat's own space.
static func mat_slot_local(side: int, index: int) -> Vector3:
	return BankArt.mat_card_point(side) + Vector3((index - 2) * SLOT_PITCH, 0.0, 0.0)
