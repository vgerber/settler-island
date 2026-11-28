class_name SeatAnchors
extends RefCounted
## World points of every seat station and of the award board: where the card backs, development backs, supply pieces
## and award plaques of a seat really stand. `SeatStations` builds from the same local layout, so a motion that flies
## to these points ends on the exact stack whose count changes. The own seat is in front (`BoardScene.own_seat`).

## Opponents get the own side's tray and rack at this scale.
const OPPONENT_SCALE := 0.55
const PLATE_SCALE := 2.0
## Distance of a side plate from the middle of its stand, along the table's z.
const SIDE_PLATE_GAP := 1.5
## Count chips and knight shields lie on the stand's island edge, in front of the tray.
const CHIP_Z := 0.26
const HAND_SLOTS := 5
## Later cards of a stack fan out to the side and toward the owner so every card shows.
const LAYER_FAN := 0.07
const LAYER_DEPTH := 0.012
const CARD_LEAN := deg_to_rad(80.0)
## The side seats turn their cards this far toward the camera, which would otherwise see them edge on.
const SIDE_CARD_TURN := deg_to_rad(40.0)
const CARD_BASE_HEIGHT := 0.3
const CARD_Z := -0.05
const DEV_X := OwnSideArt.HAND_DEV_SLOT - 0.15
## The back rack stands beside its stand (the table edge leaves room there), the side racks outside of theirs.
const BACK_RACK_OFFSET := Vector3(-2.2, 0.0, 0.0)
const SIDE_RACK_OFFSET := Vector3(0.0, 0.0, -0.62)
const BACK_SLOT := 2
## The back plate stands beside its tray, on the side the rack does not use.
const BACK_PLATE_OFFSET := Vector3(2.5, 0.0, 0.35)
## Where the award board stands, as a share of the fit area of the default camera.
const AWARD_SHARE := Vector2(0.9, 0.17)
const AWARD_BOARD_SCALE := 1.9
## A held award is a plaque right of its holder's plate, or on the own stand.
const AWARD_SCALE := 1.4
const AWARD_PLATE_GAP := 0.45
const AWARD_PITCH := 0.8
const OWN_AWARD_X := 0.45
## Fixtures stand this far above the sea hexes, clear of the swell of their surface.
const SEA_LIFT := 0.012

var geometry: BoardGeometry = null
var _scene: BoardScene
var _rig: CameraRig


func _init(scene: BoardScene, rig: CameraRig) -> void:
	_scene = scene
	_rig = rig


## The side of the table of `seat`: 0 is the own seat in front.
func slot_of(seat: int) -> int:
	return BoardArt.stand_slot(seat, _scene.own_seat, _scene.seat_count)


## The stand's frame, raised like the stand (the seat on the move, a pending seat, the winner): the stand's origin,
## turned so that its z axis looks at the island.
func frame(seat: int) -> Transform3D:
	var lifted := ground_frame(seat)
	var node := _scene.stand_node(seat)
	lifted.origin.y = node.position.y if node != null else 0.0
	return lifted


## The stand's frame on the table top.
func ground_frame(seat: int) -> Transform3D:
	var placement := _scene.stand_placement(seat, geometry)
	var basis := Basis(Vector3.UP, _station_yaw(slot_of(seat)))
	return Transform3D(basis, placement["position"])


## The opponent's tray on the stand, turned to face its owner at the table edge.
func tray(seat: int) -> Transform3D:
	return frame(seat) * tray_local()


static func tray_local() -> Transform3D:
	var basis := Basis(Vector3.UP, PI).scaled(Vector3.ONE * OPPONENT_SCALE)
	return Transform3D(basis, Vector3(0.0, SeatStationArt.STAND_TOP, 0.0))


## The card back `index` of an opponent's hand (the next card to arrive has index `resource_count`): in the tray's
## space, standing nearly upright with its back toward the island. Cards deal over the five slots in turn.
func hand_card_local(seat: int, index: int) -> Transform3D:
	var slot := index % HAND_SLOTS
	var layer := index / HAND_SLOTS
	return _held_card(OwnSideArt.HAND_FIRST_SLOT + OwnSideArt.HAND_SLOT_PITCH * slot, layer, _card_turn(seat))


## Development card back `index` of `seat`, in the tray's space.
func dev_card_local(seat: int, index: int) -> Transform3D:
	return _held_card(DEV_X, index, _card_turn(seat))


## World point of the middle of hand card `index` of `seat` (not the own seat).
func seat_cards(seat: int, index: int) -> Vector3:
	return (tray(seat) * hand_card_local(seat, index)).origin


## World point of the middle of development card `index` of `seat`.
func seat_dev(seat: int, index := 0) -> Vector3:
	return (tray(seat) * dev_card_local(seat, index)).origin


## The rack of an opponent on the table top, at the opponent scale.
func rack(seat: int) -> Transform3D:
	var offset := BACK_RACK_OFFSET if slot_of(seat) == BACK_SLOT else SIDE_RACK_OFFSET
	var local := Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * OPPONENT_SCALE), offset + Vector3(0.0, WaterArt.HEIGHT + SEA_LIFT, 0.0))
	return ground_frame(seat) * local


## World point of supply piece `index` of `kind` in the rack of `seat`.
func seat_supply(seat: int, kind: String, index: int) -> Vector3:
	return (rack(seat) * OwnSideArt.supply_piece(kind, index)).origin


## Where the name plate of `seat` stands (the origin of its frame at `PLATE_SCALE`); the own seat has none.
func plate_origin(seat: int) -> Vector3:
	var position: Vector3 = _scene.stand_placement(seat, geometry)["position"]
	var plate_offset := SeatStationArt.PLATE_OFFSET * PLATE_SCALE
	if slot_of(seat) == BACK_SLOT:
		return position + BACK_PLATE_OFFSET - plate_offset
	return position + Vector3(0.0, 0.0, -SIDE_PLATE_GAP) - plate_offset


## Where the award `kind` lies once `seat` holds it: beside the plate, on the own stand for the own seat.
func seat_award(seat: int, kind: String) -> Vector3:
	var order := 0 if kind == SeatStationArt.LONGEST_ROAD else 1
	if slot_of(seat) == 0:
		var side := -1.0 if order == 0 else 1.0
		return (frame(seat) * Transform3D(Basis.IDENTITY, Vector3(side * OWN_AWARD_X, SeatStationArt.STAND_TOP, 0.0))).origin
	var plate := plate_origin(seat) + SeatStationArt.PLATE_OFFSET * PLATE_SCALE
	var reach := SeatStationArt.PLATE_HALF_WIDTH * PLATE_SCALE + AWARD_PLATE_GAP
	var point := Vector3(plate.x + reach, WaterArt.HEIGHT + SEA_LIFT, plate.z)
	# The back plate has room to its right; side plates stack their plaques toward the table edge.
	if slot_of(seat) == BACK_SLOT:
		point.x += AWARD_PITCH * order
	else:
		point.z -= AWARD_PITCH * order
	return point


## The award board's origin on the sea.
func award_board() -> Vector3:
	var area := _rig.fit_area()
	var point := _rig.default_ground_point(area.position + area.size * AWARD_SHARE)
	return Vector3(point.x, WaterArt.HEIGHT + SEA_LIFT, point.z)


## Where the award `kind` rests in its socket while nobody holds it.
func award_socket(kind: String) -> Vector3:
	return award_board() + SeatStationArt.award_socket(kind).origin * AWARD_BOARD_SCALE


## A card standing in a tray, face toward its owner at the table edge, back design toward the island.
static func _held_card(slot_x: float, layer: int, turn: float) -> Transform3D:
	var basis := Basis(Vector3.UP, turn) * Basis(Vector3.RIGHT, CARD_LEAN) * Basis(Vector3.BACK, PI)
	var rise := CardArt.HALF.y * sin(CARD_LEAN)
	return Transform3D(basis, Vector3(slot_x + LAYER_FAN * layer, CARD_BASE_HEIGHT + rise, CARD_Z + LAYER_DEPTH * layer))


## Left cards turn toward +z and right cards the other way, seen from the camera.
func _card_turn(seat: int) -> float:
	return {1: -SIDE_CARD_TURN, 3: SIDE_CARD_TURN}.get(slot_of(seat), 0.0)


## The stations face the island: left toward +x, right toward -x, back and front toward +z.
static func _station_yaw(slot: int) -> float:
	return [0.0, PI / 2.0, 0.0, -PI / 2.0][slot]
