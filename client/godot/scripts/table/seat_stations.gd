class_name SeatStations
extends Node3D
## What every opponent keeps at their side of the table, built of meshes: the answer token of a trade (name, points,
## counts and knights are on the player status cards), their hand as upright card backs (one per card), the
## development card backs, a small supply rack with their remaining pieces, and the award plaques they hold.
## Everything on the stand lifts with it (the seat on the move). Positions come from `SeatAnchors`, the same points
## the motion layer uses.

const NO_HOLDER := -1
const IN_THE_AIR := -2
## Idle sway of an opponent's card backs in radians, and how much more the seat on the move sways.
const SWAY_TILT := 0.02
const ACTIVE_LIVELINESS := 1.8
const FANS: Array[String] = ["Hand", "Development"]
## A fan moved further than this (a new layout) is not eased.
const MAX_GLIDE := 0.4
const KINDS: Array[String] = [SeatStationArt.ROAD, SeatStationArt.SETTLEMENT, SeatStationArt.CITY]

var anchors: SeatAnchors
## What is in the air: the counts and awards the stations show wait for their flights.
var holds := CountHolds.new()
## Sways the card backs and eases a fan into its new spread; the table hud shares its one.
var life := CardLife.new()

var _view: SiPlayerView = null
var _signature := ""
var _raised: Array[Node3D] = []
var _raised_seats: Array[int] = []
var _scene: BoardScene


func _init(board_scene: BoardScene, seat_anchors: SeatAnchors) -> void:
	name = "SeatStations"
	_scene = board_scene
	anchors = seat_anchors


## Shows `view`; builds again only when something visible changed.
func show_view(view: SiPlayerView) -> void:
	_view = view
	_rebuild()
	_set_lively()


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


func _holder(seat: int, group: String) -> Node:
	var root := station(seat)
	return null if root == null else root.find_child(group, true, false)


func _children_of(seat: int, group: String) -> Array[Node]:
	var found: Array[Node] = []
	var holder := _holder(seat, group)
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
	var spread := _spread_now()
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_raised.clear()
	_raised_seats.clear()
	for seat in _view.players.size():
		if seat != _scene.own_seat:
			add_child(_build_station(seat))
	_build_held_awards()
	_process(0.0)
	_ease_into(spread)


## Everything that changes what the stations show; the heights follow the stands every frame instead.
func _signature_of() -> String:
	var parts: Array[String] = [str(_scene.own_seat), str(anchors.geometry.bounds), str(_view.largest_army), str(_view.longest_road)]
	for kind in [SeatStationArt.LONGEST_ROAD, SeatStationArt.LARGEST_ARMY]:
		parts.append(str(holds.award_flying(kind)))
	for seat in _view.players.size():
		var player := _player_of(seat)
		parts.append("%s %s %s %s %s %s %s" % [player.resource_count, player.development_card_count, player.roads_left, player.settlements_left, player.cities_left, player.knights_played, _token_of(player.seat)])
	return "|".join(parts)


func _build_station(seat: int) -> Node3D:
	var player := _player_of(seat)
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
	root.add_child(_build_supply(seat, player))
	if anchors.slot_of(seat) != 0:
		root.add_child(_build_token_spot(seat))
	return root


## The public state of `seat` as the table shows it: counts and points wait for the flights that change them.
func _player_of(seat: int) -> SiPublicPlayerView:
	return holds.shown_public(_view.players[seat], _view)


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
	life.watch(holder, SWAY_TILT)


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


func _build_token_spot(seat: int) -> Node3D:
	var spot := Node3D.new()
	spot.name = "Plate"
	spot.position = anchors.plate_origin(seat)
	spot.scale = Vector3.ONE * SeatAnchors.PLATE_SCALE
	var token := _token_of(seat)
	if token != "":
		_add_mesh(spot, SeatStationArt.token(token), ClayMaterials.stock(), Transform3D(Basis.IDENTITY, SeatStationArt.PLATE_OFFSET))
	return spot


## The token by the hand of `seat`: the offerer, and each addressed seat waiting, accepted or declined; the seats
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


## The plaques of the held awards lie beside their holder's token, or on the own stand.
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


## The seat that holds the award `kind`, `NO_HOLDER` when nobody does, `IN_THE_AIR` while its plaque flies.
func _holder_of(kind: String) -> int:
	if holds.award_flying(kind):
		return IN_THE_AIR
	var holder: Variant = _view.longest_road if kind == SeatStationArt.LONGEST_ROAD else _view.largest_army
	return NO_HOLDER if holder == null else int(holder)


func _add_mesh(parent: Node3D, mesh: Mesh, material: Material, transform := Transform3D.IDENTITY) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.transform = transform
	parent.add_child(instance)
	return instance


## The card backs of every shown fan by where they rest now, keyed by seat and group.
func _spread_now() -> Dictionary[String, Array]:
	var spread: Dictionary[String, Array] = {}
	for seat in _view.players.size():
		for group in FANS:
			var origins: Array[Vector3] = []
			for card in _children_of(seat, group):
				origins.append(CardLife.rest_of(card as Node3D).origin)
			spread["%d:%s" % [seat, group]] = origins
	return spread


## Each card back that stood in the fan before glides from its old place to the new one, so a fan re-spreads
## instead of snapping.
func _ease_into(spread: Dictionary[String, Array]) -> void:
	for seat in _view.players.size():
		for group in FANS:
			var before: Array = spread.get("%d:%s" % [seat, group], [])
			var cards := _children_of(seat, group)
			for index in mini(before.size(), cards.size()):
				var card := cards[index] as Node3D
				var offset: Vector3 = before[index] - card.position
				if offset.length() < MAX_GLIDE:
					life.enter(card, offset)


func _set_lively() -> void:
	for seat in _view.players.size():
		for group in FANS:
			var holder := _holder(seat, group)
			if holder != null:
				life.set_lively(holder, ACTIVE_LIVELINESS if seat == _view.current else 1.0)
