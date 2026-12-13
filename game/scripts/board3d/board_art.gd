class_name BoardArt
extends RefCounted
## Nodes of the table built from the clay kit (`scripts/board3d/art/`). Every builder takes hex-unit positions
## (2D x, y become world x, z) and returns a node standing on the table.

## Height of the tile tops; markers, picking and the camera fit rely on it.
const SURFACE_HEIGHT := HexSlabArt.HEIGHT
## Height the camera fit keeps in view above the table (the tallest pieces).
const PIECE_HEIGHT := 0.5
const ROBBER_OFFSET := Vector2(-0.53, 0.05)
const ROAD_SHADOW_RADIUS := 0.26
const HOUSE_SHADOW_RADIUS := 0.2
const SHADOW_STRENGTH := 0.4
## Seat stands sit this far outside the island bounds.
## Piers and flags stand this far above the table so the planks clear the highest wave (`WaterArt.max_surface`).
const PIER_LIFT := 0.03
const STAND_GAP := 0.5
## From five seats the stations follow layout A: two on each long side, one at the far end at six seats. A side
## station stands this far outside the coast, this far from the island centre in depth, turned more toward the camera
## than straight at the island, and bigger so it reads from the farther camera.
const LARGE_SEATS := 5
const SIDE_CLEARANCE := 1.25
const SIDE_SPREAD := 2.6
const SIDE_TURN := deg_to_rad(15.0)
const SIDE_SCALE := 1.15
## The table top grows with the large island, which needs a wider sea and more table around it.
const LARGE_TABLE_SCALE := 1.25
## The corners and port markers within this depth of a side station decide how far out the coast is there.
const COAST_DEPTH := 1.2
const PORT_COAST_DEPTH := 1.0


static func table(scale := 1.0) -> Node3D:
	var node := _mesh(TableArt.table(), ClayMaterials.table(), Vector3.ZERO)
	node.scale = Vector3(scale, 1.0, scale)
	return node


## One MultiMesh of water hexes at `cells`, the sea of rectangle `half` (see `WaterArt.frame_half`); `sea_tiles` are
## the map's own sea tiles, water to the coast mask.
static func water(cells: Array[Vector2], half := Vector2(WaterArt.HALF_WIDTH, WaterArt.HALF_DEPTH), sea_tiles: Array[Vector2] = []) -> MultiMeshInstance3D:
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	# Colours are on too (all white): without them Compatibility feeds the custom data in place of the vertex colour.
	multi.use_colors = true
	multi.use_custom_data = true
	multi.mesh = WaterArt.hex()
	multi.instance_count = cells.size()
	var coast := WaterArt.coast(cells, half, sea_tiles)
	for index in cells.size():
		multi.set_instance_transform(index, Transform3D(Basis.IDENTITY, _world(cells[index], 0.0)))
		# Custom data: land-edge bitmask and shoal level, read by water.gdshader.
		multi.set_instance_color(index, Color.WHITE)
		multi.set_instance_custom_data(index, Color(coast[index].x, coast[index].y, 0.0, 0.0))
	var instance := MultiMeshInstance3D.new()
	instance.name = "Water"
	instance.multimesh = multi
	instance.material_override = ClayMaterials.water()
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return instance


## A flat tile has a slab and a printed icon in place of the relief and props; both keep the child "Props". `kind`
## (`SiTileKind`, null for land) picks the sea, uncharted and lode tiles of the scenario maps.
static func tile(coordinates: SiCubeCoordinates, center: Vector2, resource: Variant, number: Variant, flat := false, kind: Variant = null) -> Node3D:
	var variant := coordinates.q * 7 + coordinates.r * 3
	if kind == SiTileKind.SEA:
		return _mesh(SeaTileArt.sea(variant), ClayMaterials.terrain(), _world(center, 0.0))
	if kind == SiTileKind.UNCHARTED:
		return _mesh(SeaTileArt.mist(variant), ClayMaterials.terrain(), _world(center, 0.0))
	if kind == SiTileKind.LODE:
		return _lode(variant, center, number)
	var terrain := HexSlabArt.terrain_of(resource)
	var node := _mesh(HexSlabArt.slab(terrain, flat), ClayMaterials.terrain(), _world(center, 0.0))
	var top := Vector3(0.0, HexSlabArt.HEIGHT, 0.0)
	var decor := FlatTileArt.icon(terrain) if flat else TerrainPropsArt.props(terrain, coordinates.q, coordinates.r)
	var props := _mesh(decor, ClayMaterials.terrain(), top)
	props.name = "Props"
	node.add_child(props)
	if number != null:
		var chip := _mesh(ChipArt.chip(int(number)), ClayMaterials.stock(), top + Vector3(0.0, HexSlabArt.chip_lift(terrain, flat), 0.0))
		chip.name = "Chip"
		node.add_child(chip)
	return node


## The lode: umber slab with the nugget heap as its "Props" and the chip off centre.
static func _lode(variant: int, center: Vector2, number: Variant) -> Node3D:
	var node := _mesh(SeaTileArt.lode(variant), ClayMaterials.terrain(), _world(center, 0.0))
	var top := Vector3(0.0, HexSlabArt.HEIGHT, 0.0)
	var props := _mesh(SeaTileArt.lode_props(), ClayMaterials.terrain(), top)
	props.name = "Props"
	node.add_child(props)
	if number != null:
		var offset := SeaTileArt.LODE_CHIP_OFFSET
		var chip := _mesh(ChipArt.chip(int(number)), ClayMaterials.stock(), top + Vector3(offset.x, 0.0, offset.y))
		chip.name = "Chip"
		node.add_child(chip)
	return node


## A ship of `seat` at `pose` (see `ShipPlacement.pose`): seat-tinted hull and sails, neutral mast.
static func ship(seat: int, pose: Transform3D, grounded := true) -> Node3D:
	var node := Node3D.new()
	node.transform = pose
	var hull := _mesh(ShipArt.ship_tinted(), ClayMaterials.piece(seat), Vector3.ZERO)
	hull.name = "Hull"
	node.add_child(hull)
	node.add_child(_mesh(ShipArt.ship_neutral(), ClayMaterials.terrain(), Vector3.ZERO))
	if grounded:
		node.add_child(BlobShadow.create(0.3, 0.3))
	return node


static func corsair(pose: Transform3D, grounded := true) -> Node3D:
	var node := Node3D.new()
	node.transform = pose
	node.add_child(_mesh(ShipArt.corsair(), ClayMaterials.robber(), Vector3.ZERO))
	if grounded:
		node.add_child(BlobShadow.create(0.4, 0.4))
	return node


## The red dashes along the six edges of the corsair's tile: no ship is built, moved from or moved along there.
static func blocked_edges(center: Vector2) -> Node3D:
	return _mesh(ShipArt.blocked_dashes(), ClayMaterials.terrain(), _world(center, SeaTileArt.HEIGHT + 0.004))


## The landfall marker of `seat` at `point`: post, pennant and the gold "+2" chip tilted toward the camera.
static func landfall(seat: int, point: Vector2) -> Node3D:
	var node := Node3D.new()
	node.position = _world(point, SURFACE_HEIGHT)
	node.add_child(_mesh(LandfallArt.pennant(), ClayMaterials.piece(seat), Vector3.ZERO))
	node.add_child(_mesh(LandfallArt.post(), ClayMaterials.terrain(), Vector3.ZERO))
	node.add_child(BlobShadow.create(0.16, 0.35))
	var chip := _mesh(LandfallArt.points_chip(), ClayMaterials.terrain(), LandfallArt.CHIP_POSITION)
	chip.rotation.x = LandfallArt.CHIP_TILT
	chip.scale = Vector3.ONE * LandfallArt.CHIP_SCALE
	chip.add_child(LandfallArt.points_label())
	node.add_child(chip)
	return node


## A pier from the coast edge between the two `coast_corners` out to the port `marker`, with its flag.
static func port(marker: Vector2, coast_corners: Array[Vector2], port_kind: SiPort) -> Node3D:
	var edge := (coast_corners[0] + coast_corners[1]) / 2.0
	var outward := (marker - edge).normalized()
	var node := Node3D.new()
	node.position = _world(edge, PIER_LIFT)
	var specific := port_kind as SiPortSpecific
	var resource := "" if specific == null else str(specific.value)
	var pier := _mesh(PortArt.pier(resource), ClayMaterials.terrain(), Vector3.ZERO)
	pier.rotation.y = atan2(-outward.y, outward.x)
	node.add_child(pier)
	var flag := PortArt.flag(3 if specific == null else 2, resource)
	var tip := outward * PortArt.SIGN_DISTANCE
	# The flag is never rotated, so its text reads for the camera.
	var sign_node := _mesh(flag, ClayMaterials.stock(), Vector3(tip.x, PortArt.DECK_HEIGHT, tip.y))
	sign_node.add_child(PortArt.label(3 if specific == null else 2, resource))
	node.add_child(sign_node)
	return node


static func road(seat: int, start: Vector2, end: Vector2, grounded := true) -> Node3D:
	var direction := end - start
	var node := _mesh(PieceArt.road(), ClayMaterials.piece(seat), _world((start + end) / 2.0, SURFACE_HEIGHT))
	node.rotation.y = atan2(-direction.y, direction.x)
	if grounded:
		node.add_child(BlobShadow.create(ROAD_SHADOW_RADIUS, SHADOW_STRENGTH))
	return node


static func settlement(seat: int, point: Vector2, grounded := true) -> Node3D:
	return _house(PieceArt.settlement(), seat, point, grounded)


static func city(seat: int, point: Vector2, grounded := true) -> Node3D:
	return _house(PieceArt.city(), seat, point, grounded)


## The robber stands beside the number chip of its tile, given the tile's centre and terrain.
static func robber(tile_center: Vector2, terrain: String, grounded := true, flat := false) -> Node3D:
	var node := _mesh(RobberArt.robber(), ClayMaterials.robber(), _world(tile_center + RobberArt.spot_on(terrain, flat), SURFACE_HEIGHT + HexSlabArt.robber_lift(terrain, flat)))
	node.scale = Vector3.ONE * RobberArt.scale_on(terrain, flat)
	if grounded:
		node.add_child(BlobShadow.create(0.3, 0.45))
	return node


## A seat stand at `position` (turned by `yaw`): wooden tray with the seat colour inlaid, lit or dimmed; the plum
## seat gets an ivory rim.
static func stand(seat: int, position: Vector3, yaw: float, lit: bool, scale := 1.0) -> Node3D:
	var node := _mesh(TableArt.seat_stand_base(), ClayMaterials.table(), position)
	node.rotation.y = yaw
	node.scale = Vector3.ONE * scale
	if seat % Palette.SEAT_COLORS.size() == Palette.DARK_SEAT:
		node.add_child(_mesh(TableArt.seat_stand_rim(), ClayMaterials.table(), Vector3.ZERO))
	node.add_child(_mesh(TableArt.seat_stand_inlay(), ClayMaterials.stand(seat, lit), Vector3.ZERO))
	return node


## Where the stand of `seat` sits around the island `bounds`: the own seat in front, the next seats clockwise at the
## left, back and right; the yaw turns the stand's long side. From five seats `geometry` places the stations of layout
## A. `facing` is the yaw of the station's own z axis (toward the island, on the sides a little more toward the
## camera); `scale` sizes the whole station.
static func stand_placement(seat: int, bounds: Rect2, own_seat := 0, seat_count := 4, geometry: BoardGeometry = null) -> Dictionary:
	var slot := stand_slot(seat, own_seat, seat_count)
	if seat_count >= LARGE_SEATS and geometry != null:
		return _large_placement(slot, seat_count, geometry)
	var center := bounds.get_center()
	var front := Vector3(center.x, 0.0, bounds.end.y + STAND_GAP)
	var back := Vector3(center.x, 0.0, bounds.position.y - STAND_GAP)
	var left := Vector3(bounds.position.x - STAND_GAP - 0.4, 0.0, center.y)
	var right := Vector3(bounds.end.x + STAND_GAP + 0.4, 0.0, center.y)
	var placements := [[front, 0.0], [left, PI / 2.0], [back, 0.0], [right, PI / 2.0]]
	var placement: Array = placements[slot]
	return {"position": placement[0], "yaw": placement[1], "facing": [0.0, PI / 2.0, 0.0, -PI / 2.0][slot], "scale": 1.0}


## The ground and tag points the three opponent stations of a four-seat table need on the screen (stand, rack, token and
## name tag), around land of `bounds`; a sea map fits them with its land because its land fills the window's width.
static func station_fit_points(bounds: Rect2) -> PackedVector3Array:
	var points := PackedVector3Array()
	for slot in [1, 2, 3]:
		var position: Vector3 = stand_placement(slot, bounds)["position"]
		var reach := Vector2(3.7, 0.8) if slot == 2 else Vector2(2.1, 1.7)
		var tag_height := SeatTag.BACK_HEIGHT if slot == 2 else SeatTag.HEIGHT
		for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
			var offset: Vector2 = corner * reach
			points.append(position + Vector3(offset.x, 0.0, offset.y))
		points.append(position + Vector3(0.0, tag_height + SeatTag.PAPER_HEIGHT, 0.0))
	return points


## The side of the table of a slot: "front", "left", "back" or "right". Four seats have one station on each side; five
## and six have two on each long side and, at six, one at the far end.
static func side_of(slot: int, seat_count: int) -> String:
	if seat_count < LARGE_SEATS:
		return ["front", "left", "back", "right"][slot]
	var sides := ["front", "left", "left", "back", "right", "right"] if seat_count > LARGE_SEATS else ["front", "left", "left", "right", "right"]
	return sides[slot]


static func _large_placement(slot: int, seat_count: int, geometry: BoardGeometry) -> Dictionary:
	var bounds := geometry.bounds
	var center := bounds.get_center()
	var side := side_of(slot, seat_count)
	if side == "front" or side == "back":
		var depth := bounds.end.y + STAND_GAP if side == "front" else bounds.position.y - STAND_GAP
		return {"position": Vector3(center.x, 0.0, depth), "yaw": 0.0, "facing": 0.0, "scale": 1.0}
	var sign := -1.0 if side == "left" else 1.0
	# Slots run clockwise from the front: the left pair goes near then far, the right pair far then near.
	var near := slot == 1 or slot == seat_count - 1
	var depth := center.y + (SIDE_SPREAD if near else -SIDE_SPREAD)
	var position := Vector3(_coast_x(geometry, depth, sign) + sign * SIDE_CLEARANCE, 0.0, depth)
	var facing := atan2(center.x - position.x, center.y - position.z) + sign * SIDE_TURN
	return {"position": position, "yaw": facing, "facing": facing, "scale": SIDE_SCALE}


## The x of the coast (port markers included) at `depth`, on the side `sign` (-1 left, 1 right).
static func _coast_x(geometry: BoardGeometry, depth: float, sign: float) -> float:
	var edge := -INF
	for point in geometry.corner_points:
		if absf(point.y - depth) < COAST_DEPTH:
			edge = maxf(edge, point.x * sign)
	for port in geometry.ports:
		var marker: Vector2 = port["marker"]
		if absf(marker.y - depth) < PORT_COAST_DEPTH:
			edge = maxf(edge, marker.x * sign)
	return edge * sign


## The side of the table of `seat`: 0 front (the own seat), then left, back, right in seat order.
static func stand_slot(seat: int, own_seat: int, seat_count: int) -> int:
	return posmod(seat - own_seat, seat_count)


static func _house(mesh: Mesh, seat: int, point: Vector2, grounded: bool) -> Node3D:
	var node := _mesh(mesh, ClayMaterials.piece(seat), _world(point, SURFACE_HEIGHT))
	if grounded:
		node.add_child(BlobShadow.create(HOUSE_SHADOW_RADIUS, SHADOW_STRENGTH))
	return node


static func _mesh(mesh: Mesh, material: Material, position: Vector3) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.position = position
	return node


static func _world(point: Vector2, height: float) -> Vector3:
	return Vector3(point.x, height, point.y)
