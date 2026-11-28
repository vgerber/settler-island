class_name TableAnchors
extends RefCounted
## World points of the table fixtures. Each is the sea under a screen anchor, given as a share of the fit area of the
## default camera (the layout map of doc/design/hud-drafts/crafted-table.md), so a fixture stands on the same part of
## the sea at any window size and does not follow the orbit.

## Fixtures stand this far above the sea hexes, clear of the swell of their surface.
const SEA_LIFT := 0.012
const SIGN_SHARE := Vector2(0.15, 0.22)
const BELL_SHARE := Vector2(0.915, 0.15)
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


func sign_point() -> Vector3:
	return _ground(SIGN_SHARE)


func bell_point() -> Vector3:
	return _ground(BELL_SHARE)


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


func _ground(share: Vector2) -> Vector3:
	var area := table_area()
	var point := _rig.default_ground_point(area.position + area.size * share)
	return Vector3(point.x, WaterArt.HEIGHT + SEA_LIFT, point.z)
