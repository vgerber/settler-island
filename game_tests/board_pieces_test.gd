extends SceneTree
## Runs inside a copy of the game project: the robber and the Pedlar stand cleanly on every terrain (base inside the slab,
## not sunk into the relief or the mountain, clear of the chip and of the tile's props) and a ship lies wholly on the water
## beside its coast edge and, on a port's edge, beside the pier.
## Usage: godot --headless --path <copy of game> -s board_pieces_test.gd

const TERRAINS: Array[String] = ["Wood", "Sheep", "Wheat", "Clay", "Ore", "Desert"]
const TILES: Array[Vector2i] = [Vector2i(0, 0), Vector2i(1, -1), Vector2i(-2, 1), Vector2i(2, 0), Vector2i(-1, -1), Vector2i(0, 2), Vector2i(3, -2), Vector2i(-3, 3)]
const BOARDS: Array[String] = ["MistyReach", "OuterReefs", "ScatteredIsles"]
const RING_POINTS := 16
## How deep a base may sink into the ground under its rim.
const SINK_TOLERANCE := 0.03
## How far a base may reach under the chip rim, which is only a plate thick.
const CHIP_TOLERANCE := 0.03
## A prop vertex this far above the ground inside a footprint is a prop in the piece's way.
const PROP_HEIGHT := 0.02
## The pier's narrow side, in its own frame (`PortArt.pier`): lateral reach on the side without the moored boat.
const PIER_CLEAR_SIDE := 0.2

var _started := false


func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	var failure := _robber_failure()
	if failure.is_empty():
		failure = _pedlar_failure()
	if failure.is_empty():
		failure = _ships_failure()
	SiTestSupport.finish(self, 0 if failure.is_empty() else 1, "BOARD_PIECES_OK" if failure.is_empty() else "BOARD_PIECES_FAILED " + failure)
	return true


func _robber_failure() -> String:
	for terrain in TERRAINS:
		var spot := RobberArt.spot_on(terrain)
		var radius := RobberArt.BASE_RADIUS * RobberArt.scale_on(terrain)
		var failure := _footprint_failure("robber on " + terrain, terrain, spot, radius, HexSlabArt.robber_lift(terrain))
		if not failure.is_empty():
			return failure
		if spot.length() - radius < ChipArt.RIM_RADIUS - CHIP_TOLERANCE:
			return "robber on %s stands %.3f over the chip" % [terrain, ChipArt.RIM_RADIUS - spot.length() + radius]
	return ""


func _pedlar_failure() -> String:
	for terrain in TERRAINS:
		var spot := TidePieces.pedlar_spot(terrain)
		var radius := TidePieces.PEDLAR_COIN_RADIUS * TidePieces.pedlar_scale(terrain)
		var failure := _footprint_failure("pedlar on " + terrain, terrain, spot, radius, TidePieces.pedlar_lift(terrain))
		if not failure.is_empty():
			return failure
		var robber := RobberArt.spot_on(terrain)
		if spot.distance_to(robber) < radius + RobberArt.BASE_RADIUS * RobberArt.scale_on(terrain):
			return "pedlar on %s overlaps the robber's spot" % terrain
	return ""


## A disc of `radius` at `spot` of a `terrain` tile, its bottom at `lift` over the slab top: inside the slab's flat top,
## not sunk into the ground, and with no prop of any sampled tile inside it.
func _footprint_failure(label: String, terrain: String, spot: Vector2, radius: float, lift: float) -> String:
	for step in RING_POINTS:
		var angle := TAU * step / RING_POINTS
		var point := spot + Vector2.from_angle(angle) * radius
		var reach := HexSlabArt.hex_outline(point.angle(), HexSlabArt.BEVEL * 0.5)
		if point.length() > reach:
			return "%s reaches %.3f, over the slab edge at %.3f" % [label, point.length(), reach]
		var sink := HexSlabArt.ground(terrain, point.x, point.y) - lift
		if sink > SINK_TOLERANCE:
			return "%s sinks %.3f into the ground at %s" % [label, sink, point.snapped(Vector2.ONE * 0.01)]
	for tile in TILES:
		var mesh := TerrainPropsArt.props(terrain, tile.x, tile.y)
		for vertex in _vertices(mesh):
			var flat := Vector2(vertex.x, vertex.z)
			var height := vertex.y - HexSlabArt.ground(terrain, flat.x, flat.y) + HexSlabArt.RELIEF_LIFT
			if flat.distance_to(spot) < radius and height > PROP_HEIGHT and vertex.y > lift + PROP_HEIGHT:
				return "%s: a prop of tile %s stands at %s, %.2f from its spot" % [label, tile, flat.snapped(Vector2.ONE * 0.01), flat.distance_to(spot)]
	return ""


func _vertices(mesh: ArrayMesh) -> PackedVector3Array:
	var result := PackedVector3Array()
	for surface in mesh.get_surface_count():
		result.append_array(mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX])
	return result


func _ships_failure() -> String:
	for key in BOARDS:
		var board := SiBoard.from_dict((load("res://assets/backdrops/%s.json" % key) as JSON).data)
		var geometry := BoardGeometry.new(board)
		for edge in board.edges.size():
			var normal := ShipPlacement.sea_normal(board, geometry, edge)
			if normal == Vector2.ZERO:
				continue
			var failure := _ship_failure(board, geometry, edge, normal, key, false)
			if not failure.is_empty():
				return failure
		# A lone ship keeps off a pier; one with a neighbour at the corner it would poke past stays on the pier.
		board.ships = []
		for edge in board.edges.size():
			var normal := ShipPlacement.sea_normal(board, geometry, edge)
			var failure := "" if normal == Vector2.ZERO else _ship_failure(board, geometry, edge, normal, key, true)
			if not failure.is_empty():
				return failure
	return ""


## The four corners of the ship's drawn rectangle (hull length by beam) in the edge's frame: `across`
## is the distance toward the sea from the edge line, `lateral` the distance along the pier's clear side.
func _ship_failure(board: SiBoard, geometry: BoardGeometry, edge: int, normal: Vector2, key: String, beside_pier: bool) -> String:
	var midpoint := geometry.edge_midpoints[edge]
	var clear_side := Vector2(normal.y, -normal.x)
	for seat in 2:
		var pose := ShipPlacement.pose(board, geometry, edge, seat)
		var along := Vector2(pose.basis.x.x, pose.basis.x.z).normalized()
		var beam := Vector2(pose.basis.z.x, pose.basis.z.z).normalized()
		var centre := Vector2(pose.origin.x, pose.origin.z)
		for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			var point: Vector2 = centre + along * corner.x * ShipArt.HULL_HALF_LENGTH + beam * corner.y * ShipArt.HULL_HALF_BEAM
			var across := (point - midpoint).dot(normal)
			if across < 0.0:
				return "%s edge %d seat %d: the ship reaches %.3f onto the land" % [key, edge, seat, -across]
			var lateral := (point - midpoint).dot(clear_side)
			if beside_pier and board.edges[edge].port != null and across < PortArt.PIER_LENGTH and lateral < PIER_CLEAR_SIDE:
				return "%s edge %d seat %d: the ship is %.3f from the pier's axis, over its planks" % [key, edge, seat, lateral]
	return ""
