class_name TableAnchors
extends RefCounted
## World points of the table fixtures. Each is the sea under a screen anchor, given as a share of the fit area of the
## default camera (the layout map of doc/design/hud-drafts/crafted-table.md), so a fixture stands on the same part of
## the sea at any window size and does not follow the orbit.

## Fixtures stand this far above the sea hexes, clear of the swell of their surface.
const SEA_LIFT := 0.012
## The own side stands in a strip along the bottom of the table area; the island is fitted above it.
const OWN_STRIP_SHARE := 0.15
## The back seat stands in a strip along the top.
const TOP_STRIP_SHARE := 0.06
const HAND_SHARE := Vector2(0.3, 0.93)
const RACK_SHARE := Vector2(0.72, 0.94)
## The tray and the rack are the art's models drawn this much larger so cards and pieces read from the camera.
const HAND_SCALE := 1.5
const RACK_SCALE := 1.45

## The seat the own side belongs to.
var own_seat := 0

var _rig: CameraRig
var _table := Rect2()


func _init(rig: CameraRig) -> void:
	_rig = rig


## The whole area the table fixtures stand in (control-local pixels); the island is fitted into `island_area()`.
func set_table_area(area: Rect2) -> void:
	_table = area


## The table area without the strip of the own side and the strip of the back seat.
func island_area() -> Rect2:
	var area := table_area()
	var top := area.size.y * TOP_STRIP_SHARE
	return Rect2(area.position + Vector2(0.0, top), Vector2(area.size.x, area.size.y * (1.0 - OWN_STRIP_SHARE - TOP_STRIP_SHARE)))


func table_area() -> Rect2:
	return _table if _table.has_area() else _rig.fit_area()


## Where the hand tray stands.
func hand_point() -> Vector3:
	return _ground(HAND_SHARE)


## Where the supply rack stands.
func rack_point() -> Vector3:
	return _ground(RACK_SHARE)


## Where card number `index` (0 the lowest) of the stack of `resource` lies in the own hand.
func hand_card(resource: String, index: int) -> Vector3:
	var slot := SiResource.VALUES.find(resource)
	return hand_point() + OwnHand.slot_pose(slot, index).origin * HAND_SCALE


## Where the development cards of the seat lie: the first card of the dev section. Only the own seat has one here.
func seat_dev(seat: int) -> Vector3:
	if seat != own_seat:
		return Vector3.INF
	return hand_point() + OwnSideArt.hand_slot(OwnHand.DEV_SLOT).origin * HAND_SCALE


## Where the piece number `index` of `kind` ("road", "settlement", "city") of the seat rests in its supply rack. Only
## the own seat has a rack here; the seat stations place the others.
func supply_slot(seat: int, kind: String, index: int) -> Vector3:
	if seat != own_seat:
		return Vector3.INF
	return rack_point() + OwnSideArt.supply_slot(kind, index) * RACK_SCALE


## The ground the hand tray and the supply rack cover (x and z of the world, hex units), for pieces that must keep
## clear of them.
func tray_footprints() -> Array[Rect2]:
	var hand := hand_point()
	var rack := rack_point()
	var hand_half := Vector2(OwnSideArt.HAND_HALF_WIDTH, maxf(OwnSideArt.HAND_FRONT_Z, -OwnSideArt.HAND_BACK_Z)) * HAND_SCALE
	var rack_half := Vector2(OwnSideArt.RACK_HALF_WIDTH, OwnSideArt.RACK_HALF_DEPTH) * RACK_SCALE
	return [Rect2(Vector2(hand.x, hand.z) - hand_half, hand_half * 2.0), Rect2(Vector2(rack.x, rack.z) - rack_half, rack_half * 2.0)]


## The ground (x and z of the world) that shows on the screen at the default camera inside `inset` pixels of the table
## area: the part of the sea where a piece and its button stay in view. The sea narrows toward the near edge, so the
## narrower of the near and far rows bounds it.
func visible_ground(inset: Vector2) -> Rect2:
	var area := table_area().grow_individual(-inset.x, -inset.y, -inset.x, -inset.y)
	var top_left := _rig.default_ground_point(area.position)
	var top_right := _rig.default_ground_point(Vector2(area.end.x, area.position.y))
	var bottom_left := _rig.default_ground_point(Vector2(area.position.x, area.end.y))
	var bottom_right := _rig.default_ground_point(area.end)
	var left := maxf(top_left.x, bottom_left.x)
	var top := minf(top_left.z, top_right.z)
	return Rect2(left, top, minf(top_right.x, bottom_right.x) - left, maxf(bottom_left.z, bottom_right.z) - top)


func _ground(share: Vector2) -> Vector3:
	var area := table_area()
	var point := _rig.default_ground_point(area.position + area.size * share)
	return Vector3(point.x, WaterArt.HEIGHT + SEA_LIFT, point.z)
