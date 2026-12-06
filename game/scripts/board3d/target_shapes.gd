class_name TargetShapes
extends RefCounted
## The exact outlines of what a target marks, as polygons on the table plane (x, z as Vector2): a road is the
## rectangle it covers along its edge, a ship the hull on its edge (`ShipPlacement.outline`), a settlement or city the
## base rectangle of its piece, a tile the hex of its slab. Markers draw rings along them and `Picking` hit-tests them, so highlight and click region agree.

## Width of the coloured rim next to an outline, and of the dark line outside it, in hex units.
const RIM_WIDTH := 0.04
const DARK_WIDTH := 0.02
## How far a tile's rim sits inside its hex edge: past the road band and the widest house base (a city reaches 0.275
## into the tile from a corner), so the rim never paints over a road, settlement or city on the tile's border.
const TILE_RIM_INSET := 0.3
## A piece target is hit within its rim; a tile target exactly inside its hex.
const PIECE_PICK_MARGIN := RIM_WIDTH


## The outline a target marks. Edge targets hold only the midpoint, the edge runs between its two corners.
## `seat` turns a ship's bow toward its open end.
static func outline_of(target: BoardTarget, board: SiBoard, geometry: BoardGeometry, seat := 0) -> PackedVector2Array:
	var ship_edge := ship_edge_of(target)
	if ship_edge >= 0:
		return ShipPlacement.outline(ShipPlacement.pose(board, geometry, ship_edge, seat))
	match target.kind:
		BoardTarget.Kind.TILE:
			return tile(target.point)
		BoardTarget.Kind.EDGE:
			var corners := board.edges[target.action.get("edge")].corners
			return road(geometry.corner_points[corners[0]], geometry.corner_points[corners[1]])
		_:
			return house(target.point, PieceArt.city() if target.action is SiActionBuildCity else PieceArt.settlement())


## The edge a ship target stands on: the ship picked to move, or the edge a ship is built or moved to; -1 otherwise.
static func ship_edge_of(target: BoardTarget) -> int:
	if target.kind == BoardTarget.Kind.SHIP:
		return int(target.action.get("from"))
	if target.action is SiActionBuildShip:
		return int(target.action.get("edge"))
	if target.action is SiActionMoveShip:
		return int(target.action.get("to"))
	return -1


## The area a pointer hits for a target: the outline, grown by the rim for pieces.
static func pick_area(target: BoardTarget, outline: PackedVector2Array) -> PackedVector2Array:
	if target.kind == BoardTarget.Kind.TILE:
		return outline
	return offset(outline, PIECE_PICK_MARGIN)


## Where a tile's rim lies: the hex pulled in by `TILE_RIM_INSET`. Picking keeps the full hex.
static func tile_rim(outline: PackedVector2Array) -> PackedVector2Array:
	return offset(outline, -TILE_RIM_INSET)


## The footprint of a placed road between the corners `start` and `end`.
static func road(start: Vector2, end: Vector2) -> PackedVector2Array:
	var along := (end - start).normalized() * PieceArt.ROAD_LENGTH / 2.0
	var across := Vector2(-along.y, along.x).normalized() * PieceArt.ROAD_RADIUS
	var centre := (start + end) / 2.0
	return PackedVector2Array([centre - along - across, centre + along - across, centre + along + across, centre - along + across])


## The base rectangle of a house piece at `point`, read from its mesh (houses are never turned).
static func house(point: Vector2, mesh: Mesh) -> PackedVector2Array:
	var box := mesh.get_aabb()
	var low := point + Vector2(box.position.x, box.position.z)
	var high := low + Vector2(box.size.x, box.size.z)
	return PackedVector2Array([low, Vector2(high.x, low.y), high, Vector2(low.x, high.y)])


## The hex of a tile slab, corners at 30 degrees plus multiples of 60 like `HexSlabArt.hex_outline`.
static func tile(centre: Vector2) -> PackedVector2Array:
	var radius := HexSlabArt.APOTHEM / cos(PI / 6.0)
	var corners := PackedVector2Array()
	for corner in 6:
		corners.append(centre + Vector2.from_angle(PI / 6.0 + corner * PI / 3.0) * radius)
	return corners


## A convex polygon with every side moved outward by `distance` (inward when negative).
static func offset(points: PackedVector2Array, distance: float) -> PackedVector2Array:
	var centre := Vector2.ZERO
	for point in points:
		centre += point
	centre /= points.size()
	var moved := PackedVector2Array()
	for index in points.size():
		var before := _outward_normal(points[index - 1], points[index], centre)
		var after := _outward_normal(points[index], points[(index + 1) % points.size()], centre)
		moved.append(points[index] + (before + after) / (1.0 + before.dot(after)) * distance)
	return moved


## A flat band between the outline moved by `inner` and by `outer` (outward distances), at y = 0.
static func band(points: PackedVector2Array, inner: float, outer: float) -> ArrayMesh:
	var low := offset(points, inner)
	var high := offset(points, outer)
	var vertices := PackedVector3Array()
	for index in points.size():
		var next := (index + 1) % points.size()
		for corner: Vector2 in [low[index], high[index], high[next], low[index], high[next], low[next]]:
			vertices.append(Vector3(corner.x, 0.0, corner.y))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func _outward_normal(from: Vector2, to: Vector2, centre: Vector2) -> Vector2:
	var direction := (to - from).normalized()
	var normal := Vector2(direction.y, -direction.x)
	return normal if normal.dot((from + to) / 2.0 - centre) > 0.0 else -normal
