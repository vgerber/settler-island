class_name SeatStations
extends Node3D
## What every opponent keeps at their side of the table, built of meshes: a name plate in the seat colour with the
## points chip and the answer token of a trade, their hand as upright card backs (one per card), the development
## card backs, one knight shield per knight played, a supply rack with their remaining pieces, and the award
## plaques they hold. The award board stands on the sea and shows the plaques nobody holds. Everything on the stand
## lifts with it (the seat on the move). Positions come from `SeatAnchors`, the same points the motion layer uses.

## Chip digits are at least 0.19 tall: about 13 px on screen at 1280x720.
const COUNT_CHIP_SCALE := 2.3
const COUNT_CHIP_HEIGHT := 0.085
const POINTS_CHIP_HEIGHT := 0.1
const PLATE_NAME_HEIGHT := 0.1
const BOARD_LABEL_HEIGHT := 0.1
const KINDS: Array[String] = [SeatStationArt.ROAD, SeatStationArt.SETTLEMENT, SeatStationArt.CITY]

var anchors: SeatAnchors

var _view: SiPlayerView = null
var _names := SeatNames.new()
var _signature := ""
var _raised: Array[Node3D] = []
var _raised_seats: Array[int] = []
var _scene: BoardScene


func _init(board_scene: BoardScene, seat_anchors: SeatAnchors) -> void:
	name = "SeatStations"
	_scene = board_scene
	anchors = seat_anchors


## Shows `view`; builds again only when something visible changed.
func show_view(view: SiPlayerView, seat_names: SeatNames) -> void:
	_view = view
	_names = seat_names
	_rebuild()


## Builds again when the layout changed under the same view.
func refresh() -> void:
	_rebuild()


## The root node of `seat`'s station, null when it has none (the own seat, an unknown seat).
func station(seat: int) -> Node3D:
	return get_node_or_null("Seat%d" % seat) as Node3D


## How many card backs `seat` shows in its hand.
func hand_cards(seat: int) -> Array[Node]:
	return _children_of(seat, "Hand")


func development_cards(seat: int) -> Array[Node]:
	return _children_of(seat, "Development")


## The remaining pieces of `kind` standing in the rack of `seat`.
func supply_pieces(seat: int, kind: String) -> Array[Node]:
	return _children_of(seat, "Supply_" + kind)


func _process(_delta: float) -> void:
	for index in _raised.size():
		_raised[index].position.y = _stand_height(_raised_seats[index])


func _stand_height(seat: int) -> float:
	var node := _scene.stand_node(seat)
	return node.position.y if node != null else 0.0


func _children_of(seat: int, group: String) -> Array[Node]:
	var root := station(seat)
	var found: Array[Node] = []
	if root == null:
		return found
	var holder := root.find_child(group, true, false)
	if holder != null:
		found.assign(holder.get_children())
	return found


func _rebuild() -> void:
	if _view == null or anchors.geometry == null:
		return
	var signature := _signature_of()
	if signature == _signature:
		return
	_signature = signature
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_raised.clear()
	_raised_seats.clear()
	for seat in _view.players.size():
		if seat != _scene.own_seat:
			add_child(_build_station(seat))
	_build_award_board()
	_build_held_awards()
	_process(0.0)


## Everything that changes what the stations show; the heights follow the stands every frame instead.
func _signature_of() -> String:
	var parts: Array[String] = [str(_scene.own_seat), str(anchors.geometry.bounds), str(anchors.award_board()), str(_view.largest_army), str(_view.longest_road)]
	for player in _view.players:
		parts.append("%s %s %s %s %s %s %s %s %s" % [_names.name_of(player.seat), player.points, player.resource_count, player.development_card_count, player.roads_left, player.settlements_left, player.cities_left, player.knights_played, _token_of(player.seat)])
	return "|".join(parts)


func _build_station(seat: int) -> Node3D:
	var player := _view.players[seat]
	var root := Node3D.new()
	root.name = "Seat%d" % seat
	var stand := Node3D.new()
	stand.name = "Stand"
	stand.transform = anchors.ground_frame(seat)
	root.add_child(stand)
	_raise_with_stand(stand, seat)
	var tray := Node3D.new()
	tray.name = "Tray"
	tray.transform = SeatAnchors.tray_local()
	stand.add_child(tray)
	_add_mesh(tray, OwnSideArt.hand_tray(), ClayMaterials.terrain())
	_add_cards(tray, "Hand", player.resource_count, CardArt.card_back(), func(index: int) -> Transform3D: return anchors.hand_card_local(seat, index))
	_add_cards(tray, "Development", player.development_card_count, CardArt.dev_back(), func(index: int) -> Transform3D: return anchors.dev_card_local(seat, index))
	_add_shields(stand, seat, player.knights_played)
	_add_count_chips(root, seat, player)
	root.add_child(_build_supply(seat, player))
	if anchors.slot_of(seat) != 0:
		root.add_child(_build_plate(seat, player))
	return root


## The node follows the height of the stand of `seat` every frame.
func _raise_with_stand(node: Node3D, seat: int) -> void:
	_raised.append(node)
	_raised_seats.append(seat)


func _add_cards(tray: Node3D, group: String, count: int, mesh: Mesh, place: Callable) -> void:
	var holder := Node3D.new()
	holder.name = group
	tray.add_child(holder)
	for index in count:
		_add_mesh(holder, mesh, ClayMaterials.stock(), place.call(index))


func _add_shields(stand: Node3D, seat: int, knights: int) -> void:
	for index in knights:
		var shield := SeatStationArt.shield_slot(index)
		shield.origin.z = SeatAnchors.CHIP_Z
		_add_mesh(stand, SeatStationArt.knight_shield(), ClayMaterials.piece(seat), shield)


## Count chips for the hand and the development cards, lying tilted toward the camera whatever side the seat is on.
func _add_count_chips(root: Node3D, seat: int, player: SiPublicPlayerView) -> void:
	var marks := Node3D.new()
	marks.name = "Counts"
	root.add_child(marks)
	_raise_with_stand(marks, seat)
	var frame := anchors.ground_frame(seat)
	var hand_local := Vector3(-OwnSideArt.HAND_HALF_WIDTH * SeatAnchors.OPPONENT_SCALE, SeatStationArt.STAND_TOP, SeatAnchors.CHIP_Z)
	_add_chip(marks, SeatStationArt.count_chip(), frame * hand_local, str(player.resource_count))
	if player.development_card_count > 0:
		var dev_local := Vector3(OwnSideArt.HAND_DEV_SLOT * SeatAnchors.OPPONENT_SCALE, SeatStationArt.STAND_TOP, SeatAnchors.CHIP_Z)
		_add_chip(marks, SeatStationArt.dev_count_chip(), frame * dev_local, str(player.development_card_count))


func _add_chip(parent: Node3D, mesh: Mesh, point: Vector3, text: String) -> void:
	var tilt := Basis(Vector3.RIGHT, SeatStationArt.PLATE_TILT)
	var chip := Transform3D(tilt.scaled(Vector3.ONE * COUNT_CHIP_SCALE), point)
	_add_mesh(parent, mesh, ClayMaterials.stock(), chip)
	parent.add_child(_chip_label(chip, text, COUNT_CHIP_HEIGHT))


func _chip_label(chip: Transform3D, text: String, height: float) -> Label3D:
	var transform := chip
	transform.origin += chip.basis.y * (SeatStationArt.CHIP_TOP + 0.003)
	transform.basis *= SeatStationArt.label_basis()
	return TableText.label(text, height, transform, Palette.INK)


func _build_supply(seat: int, player: SiPublicPlayerView) -> Node3D:
	var rack := Node3D.new()
	rack.name = "Rack"
	rack.transform = anchors.rack(seat)
	_add_mesh(rack, OwnSideArt.supply_rack(), ClayMaterials.terrain())
	var meshes := [PieceArt.road(), PieceArt.settlement(), PieceArt.city()]
	var left := [player.roads_left, player.settlements_left, player.cities_left]
	for kind_index in KINDS.size():
		var kind := KINDS[kind_index]
		var holder := Node3D.new()
		holder.name = "Supply_" + kind
		rack.add_child(holder)
		var count: int = OwnSideArt.RACK_ROWS[kind]["count"]
		for index in range(count - mini(left[kind_index], count), count):
			_add_mesh(holder, meshes[kind_index], ClayMaterials.piece(seat), OwnSideArt.supply_piece(kind, index))
	return rack


func _build_plate(seat: int, player: SiPublicPlayerView) -> Node3D:
	var plate := Node3D.new()
	plate.name = "Plate"
	plate.position = anchors.plate_origin(seat)
	plate.scale = Vector3.ONE * SeatAnchors.PLATE_SCALE
	var base := Transform3D(Basis.IDENTITY, SeatStationArt.PLATE_OFFSET)
	_add_mesh(plate, SeatStationArt.name_plate(), ClayMaterials.terrain(), base)
	_add_mesh(plate, SeatStationArt.name_plate_stripe(), ClayMaterials.piece(seat), base)
	var label := SeatStationArt.plate_surface(SeatStationArt.PLATE_LABEL_X)
	label.origin += label.basis.y * 0.003
	label.basis *= SeatStationArt.label_basis()
	plate.add_child(TableText.label(_names.name_of(seat), PLATE_NAME_HEIGHT, label))
	var chip := SeatStationArt.plate_surface(SeatStationArt.PLATE_CHIP_X)
	_add_mesh(plate, SeatStationArt.points_chip(), ClayMaterials.stock(), chip)
	plate.add_child(_chip_label(chip, str(player.points), POINTS_CHIP_HEIGHT))
	var token := _token_of(seat)
	if token != "":
		var surface := SeatStationArt.plate_surface(SeatStationArt.PLATE_TOKEN_X)
		_add_mesh(plate, SeatStationArt.token(token), ClayMaterials.stock(), surface)
	return plate


## The token on the plate of `seat`: the offerer, and each addressed seat waiting, accepted or declined; the seats
## that owe a discard.
func _token_of(seat: int) -> String:
	var phase := _view.phase
	if phase is SiPhaseDiscard:
		for owed in (phase as SiPhaseDiscard).owed:
			if owed.seat == seat and owed.cards > 0:
				return SeatStationArt.DISCARD
		return ""
	if not phase is SiPhaseTradeOffered:
		return ""
	var offer := (phase as SiPhaseTradeOffered).offer
	if seat == offer.offerer:
		return SeatStationArt.OFFERING
	if offer.addressed != null and int(offer.addressed) != seat:
		return ""
	for answer: Array in offer.answers:
		if int(answer[0]) == seat:
			return SeatStationArt.ACCEPTED if answer[1] else SeatStationArt.DECLINED
	return SeatStationArt.WAITING


func _build_award_board() -> void:
	var board := Node3D.new()
	board.name = "AwardBoard"
	board.position = anchors.award_board()
	board.scale = Vector3.ONE * SeatAnchors.AWARD_BOARD_SCALE
	_add_mesh(board, SeatStationArt.award_board(), ClayMaterials.terrain())
	var shadow := BlobShadow.create(1.0, 0.4)
	shadow.scale = Vector3(SeatStationArt.BOARD_HALF.x * 2.4, 1.0, SeatStationArt.BOARD_HALF.z * 2.4)
	board.add_child(shadow)
	for kind in [SeatStationArt.LONGEST_ROAD, SeatStationArt.LARGEST_ARMY]:
		var text := "Longest road" if kind == SeatStationArt.LONGEST_ROAD else "Largest army"
		var label := SeatStationArt.award_label(kind)
		label.basis *= SeatStationArt.label_basis()
		board.add_child(TableText.label(text, BOARD_LABEL_HEIGHT, label, Palette.CREAM, false))
		if _holder_of(kind) < 0:
			_add_mesh(board, SeatStationArt.award_plaque(kind), ClayMaterials.terrain(), SeatStationArt.award_socket(kind))
	add_child(board)


## The plaques of the held awards lie beside their holder's plate, or on the own stand.
func _build_held_awards() -> void:
	for kind in [SeatStationArt.LONGEST_ROAD, SeatStationArt.LARGEST_ARMY]:
		var seat := _holder_of(kind)
		if seat < 0:
			continue
		var parent: Node3D = self
		var point := anchors.seat_award(seat, kind)
		if anchors.slot_of(seat) == 0:
			# On the own stand the plaque rides with the stand.
			parent = Node3D.new()
			add_child(parent)
			_raise_with_stand(parent, seat)
			point.y -= anchors.frame(seat).origin.y
		var plaque := _add_mesh(parent, SeatStationArt.award_plaque(kind), ClayMaterials.terrain())
		plaque.name = "Award_" + kind
		plaque.scale = Vector3.ONE * SeatAnchors.AWARD_SCALE
		plaque.position = point


## The seat that holds the award `kind`, -1 when nobody does.
func _holder_of(kind: String) -> int:
	var holder: Variant = _view.longest_road if kind == SeatStationArt.LONGEST_ROAD else _view.largest_army
	return -1 if holder == null else int(holder)


func _add_mesh(parent: Node3D, mesh: Mesh, material: Material, transform := Transform3D.IDENTITY) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.transform = transform
	parent.add_child(instance)
	return instance
