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
## How high (in plate units) the accepted token hops.
const BOUNCE_HEIGHT := 0.25
const FANS: Array[String] = ["Hand", "Development"]
const KINDS: Array[String] = [SeatStationArt.ROAD, SeatStationArt.SETTLEMENT, SeatStationArt.CITY]

var anchors: SeatAnchors
## What is in the air: the counts and awards the stations show wait for their flights.
var holds := CountHolds.new()
## Sways the card backs; the table hud shares its one.
var life := CardLife.new()

var _view: SiPlayerView = null
var _names := SeatNames.new()
var _layout := ""
var _awards := ""
var _stations_raised := 0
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


## The names on the tags of the stations.
func show_names(seat_names: SeatNames) -> void:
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


func _holder(seat: int, group: String) -> Node:
	var root := station(seat)
	return null if root == null else root.find_child(group, true, false)


func _children_of(seat: int, group: String) -> Array[Node]:
	var found: Array[Node] = []
	var holder := _holder(seat, group)
	if holder != null:
		found.assign(holder.get_children())
	return found


## Builds the stations once per layout; every later change updates the nodes in place, because a re-created node is
## blank for a frame and the whole station blinked on every count change.
func _rebuild() -> void:
	if _view == null or anchors.geometry == null:
		return
	var layout := "%s %s %s" % [_scene.own_seat, anchors.geometry.bounds, _view.players.size()]
	if layout != _layout:
		_layout = layout
		_build_stations()
	for seat in _view.players.size():
		if seat != _scene.own_seat:
			_update_station(seat)
			_update_marks(seat)
	_update_awards()


func _build_stations() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_raised.clear()
	_raised_seats.clear()
	_awards = ""
	for seat in _view.players.size():
		if seat != _scene.own_seat:
			add_child(_build_station(seat))
	_stations_raised = _raised.size()
	_process(0.0)


func _build_station(seat: int) -> Node3D:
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
	_add_holder(tray, "Hand")
	_add_holder(tray, "Development")
	_add_holder(tray, "Commodities")
	root.add_child(_build_supply(seat))
	if anchors.slot_of(seat) != 0:
		root.add_child(_build_token_spot(seat))
	return root


## Brings the cards, pieces and token of `seat` to what the view shows, touching only what differs.
func _update_station(seat: int) -> void:
	var player := _player_of(seat)
	_fit_cards(_holder(seat, "Hand"), player.resource_count, CardArt.card_back(), func(index: int) -> Transform3D: return anchors.hand_card_local(seat, index))
	var works := player.city_works
	# In Tide and Watchfires the dev spots hold the progress cards and the commodities follow the resource cards.
	var cards := player.development_card_count if works == null else works.progress_card_count
	var back := CardArt.dev_back() if works == null else CardArt.progress_back("")
	_fit_cards(_holder(seat, "Development"), cards, back, func(index: int) -> Transform3D: return anchors.dev_card_local(seat, index))
	var resources := player.resource_count
	var commodities := _holder(seat, "Commodities")
	if commodities.get_meta(&"after", -1) != resources:
		commodities.set_meta(&"after", resources)
		_fit_cards(commodities, 0, null, Callable())
	_fit_cards(commodities, 0 if works == null else works.commodity_count, CardArt.commodity_back(), func(index: int) -> Transform3D: return anchors.hand_card_local(seat, resources + index))
	var left := [player.roads_left, player.settlements_left, player.cities_left]
	var meshes := [PieceArt.road(), PieceArt.settlement(), PieceArt.city()]
	for kind_index in KINDS.size():
		_fit_pieces(_holder(seat, "Supply_" + KINDS[kind_index]), KINDS[kind_index], left[kind_index], meshes[kind_index], seat)
	var spot := station(seat).get_node_or_null("Plate")
	if spot != null:
		_show_token(spot, _token_of(seat))


## The seat that builds next after the seat on the move: -1 when there is none (fewer than five seats, or it is the
## partner's own turn).
func _partner_seat() -> int:
	var seats := _view.players.size()
	if seats < BoardArt.LARGE_SEATS or _view.partner_turn:
		return -1
	return (_view.current + 3) % seats


## The name tag of `seat`, and the brass frame while it is on the move (strong) or builds next (thin); each is built
## again only when its look changes.
func _update_marks(seat: int) -> void:
	var active := seat == _view.current
	var root := station(seat)
	_fit_mark(root, "Tag", "%s %s" % [_names.name_of(seat), active], func() -> Node3D: return SeatTag.tag(seat, _names.name_of(seat), active), anchors.ground_frame(seat).origin + Vector3(0.0, SeatTag.BACK_HEIGHT if anchors.side_of(seat) == "back" else SeatTag.HEIGHT, 0.0))
	var framed := active or seat == _partner_seat()
	var frame_origin := anchors.ground_frame(seat)
	frame_origin.origin.y = WaterArt.HEIGHT + SeatAnchors.SEA_LIFT
	_fit_mark(root, "Frame", str(active) if framed else "", func() -> Node3D: return SeatTag.frame(active), frame_origin)


## Replaces the child `node_name` of `root` when `key` changes; an empty key removes it. `place` is a `Vector3` or a
## `Transform3D`.
func _fit_mark(root: Node3D, node_name: String, key: String, build: Callable, place: Variant) -> void:
	var current := root.get_node_or_null(node_name)
	if current != null and current.get_meta("key") == key:
		return
	if current != null:
		_drop(current)
	if key.is_empty():
		return
	var node: Node3D = build.call()
	node.set_meta("key", key)
	if place is Transform3D:
		node.transform = place
	else:
		node.position = place
	root.add_child(node)


## The public state of `seat` as the table shows it: counts and points wait for the flights that change them.
func _player_of(seat: int) -> SiPublicPlayerView:
	return holds.shown_public(_view.players[seat], _view)


## The node follows the height of the stand of `seat` every frame.
func _raise_with_stand(node: Node3D, seat: int) -> void:
	_raised.append(node)
	_raised_seats.append(seat)


func _add_holder(tray: Node3D, group: String) -> void:
	var holder := Node3D.new()
	holder.name = group
	tray.add_child(holder)
	life.watch(holder, SWAY_TILT)


## Card `index` is always at the same place, so a fan grows and shrinks at its end and keeps every other node.
func _fit_cards(holder: Node3D, count: int, mesh: Mesh, place: Callable) -> void:
	while holder.get_child_count() > count:
		_drop(holder.get_child(holder.get_child_count() - 1))
	for index in range(holder.get_child_count(), count):
		_add_mesh(holder, mesh, ClayMaterials.stock(), place.call(index))


## Pieces are named by their place in the rack; the ones used leave from the front, so the others stay.
func _fit_pieces(holder: Node3D, kind: String, left: int, mesh: Mesh, seat: int) -> void:
	var count: int = OwnSideArt.RACK_ROWS[kind]["count"]
	for index in count:
		var piece := holder.get_node_or_null(str(index))
		var wanted := index >= count - mini(left, count)
		if piece != null and not wanted:
			_drop(piece)
		if piece == null and wanted:
			_add_mesh(holder, mesh, ClayMaterials.piece(seat), OwnSideArt.supply_piece(kind, index)).name = str(index)


func _drop(node: Node) -> void:
	node.get_parent().remove_child(node)
	node.queue_free()


func _build_supply(seat: int) -> Node3D:
	var rack := Node3D.new()
	rack.name = "Rack"
	rack.transform = anchors.rack(seat)
	_add_mesh(rack, OwnSideArt.supply_rack(), ClayMaterials.terrain())
	for kind in KINDS:
		var holder := Node3D.new()
		holder.name = "Supply_" + kind
		rack.add_child(holder)
	return rack


func _build_token_spot(seat: int) -> Node3D:
	var spot := Node3D.new()
	spot.name = "Plate"
	spot.position = anchors.plate_origin(seat)
	spot.scale = Vector3.ONE * SeatAnchors.PLATE_SCALE
	return spot


## Shows `token` on the plate; the same token stays as it is.
func _show_token(spot: Node3D, token: String) -> void:
	if spot.get_meta("token", "") == token:
		return
	var before: String = spot.get_meta("token", "")
	spot.set_meta("token", token)
	for child in spot.get_children():
		_drop(child)
	if token == "":
		return
	var disc := _add_mesh(spot, SeatStationArt.token(token), ClayMaterials.stock(), Transform3D(Basis.IDENTITY, SeatStationArt.PLATE_OFFSET))
	if token == SeatStationArt.ACCEPTED and before == SeatStationArt.WAITING:
		_bounce(disc)


## The accepted token hops once on arrival; it ends exactly at its resting height.
func _bounce(disc: Node3D) -> void:
	if life.rate <= 0.0 or not is_inside_tree():
		return
	var rest := disc.position.y
	var tween := disc.create_tween()
	tween.tween_property(disc, "position:y", rest + BOUNCE_HEIGHT, 0.16 / life.rate).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tween.tween_property(disc, "position:y", rest, 0.3 / life.rate).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BOUNCE)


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


## The plaques of the held awards lie beside their holder's token, or on the own stand; they are built again only
## when an award changes hands or flies.
func _update_awards() -> void:
	var holders: Array[int] = []
	for kind in [SeatStationArt.LONGEST_ROAD, SeatStationArt.LARGEST_ARMY]:
		holders.append(_holder_of(kind))
	var held := str(holders)
	if held == _awards:
		return
	_awards = held
	for child in get_children():
		if child.name.begins_with("Award"):
			_drop(child)
	_raised.resize(_stations_raised)
	_raised_seats.resize(_stations_raised)
	_build_held_awards()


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
			parent.name = "Award_Stand_" + kind
			add_child(parent)
			_raise_with_stand(parent, seat)
			point.y -= anchors.frame(seat).origin.y
		var plaque := _add_mesh(parent, SeatStationArt.award_plaque(kind), ClayMaterials.terrain())
		plaque.name = "Award_" + kind
		plaque.scale = Vector3.ONE * SeatAnchors.AWARD_SCALE
		plaque.position = point
	_process(0.0)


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


func _set_lively() -> void:
	for seat in _view.players.size():
		for group in FANS:
			var holder := _holder(seat, group)
			if holder != null:
				life.set_lively(holder, ACTIVE_LIVELINESS if seat == _view.current else 1.0)
