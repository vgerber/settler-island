class_name ShipPlacement
extends RefCounted
## Where a ship stands on its edge: at the edge midpoint, on a coast edge pushed toward the sea, its bow toward the
## open end of its route (the corner with no own building and no other own ship), and on an edge that runs toward the
## camera turned a little toward the broadside so it never shows end-on. The scene, the target markers, picking and
## the motion all place ships through here, so a ghost lands exactly on the piece.

## A ship on a coast edge rides toward the sea tile until its hull clears the shore line by this much.
const SHORE_CLEARANCE := 0.01
## A port's pier runs out from the edge midpoint and a boat lies on one side of it; the ship stands off the other side, whose
## planks reach this far from the pier's axis, and still keeps `SHORE_CLEARANCE` from the shore.
const PIER_CLEAR_SIDE := 0.22
## Ships float a little into the sea tile top.
const HEIGHT := SeaTileArt.HEIGHT - 0.012
## An edge whose direction has at most this much x runs toward the camera and is turned by `SKEW`.
const SKEW_LIMIT := 0.25
const SKEW := deg_to_rad(28.0)
## Half beam of the area that picks a ship, a little wider than the hull so a thin target is easy to hit.
const PICK_HALF_BEAM := 0.17
## The corsair stands a little off its tile's centre, turned toward the camera's broadside.
const CORSAIR_OFFSET := Vector2(-0.12, 0.05)
const CORSAIR_YAW := deg_to_rad(-28.0)


## Whether a tile of `kind` (null is land) is water a ship can sail along: sea, or mist that is still uncharted.
static func carries_ships(kind: Variant) -> bool:
	return kind == SiTileKind.SEA or kind == SiTileKind.UNCHARTED


## The ship of `edge` as a world transform with its drawn scale; `seat` decides the open end.
static func pose(board: SiBoard, geometry: BoardGeometry, edge: int, seat: int) -> Transform3D:
	var direction := bow_direction(board, geometry, edge, seat)
	var yaw := atan2(-direction.y, direction.x)
	var middle := geometry.edge_midpoints[edge] + sea_shift(board, geometry, edge, direction) + port_slide(board, geometry, edge, direction)
	return Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * ShipArt.SHIP_SCALE), Vector3(middle.x, HEIGHT, middle.y))


## The direction the bow points in table units, after the skew.
static func bow_direction(board: SiBoard, geometry: BoardGeometry, edge: int, seat: int) -> Vector2:
	var corners := board.edges[edge].corners
	var direction := (geometry.corner_points[corners[1]] - geometry.corner_points[corners[0]]).normalized()
	if _is_closed(board, corners[1], edge, seat) and not _is_closed(board, corners[0], edge, seat):
		direction = -direction
	if absf(direction.x) > SKEW_LIMIT:
		return direction
	return direction.rotated(-signf(direction.y) * SKEW)


## The corner the bow points at: the open end of the route.
static func bow_corner(board: SiBoard, geometry: BoardGeometry, edge: int, seat: int) -> int:
	var corners := board.edges[edge].corners
	var direction := bow_direction(board, geometry, edge, seat)
	var toward_second := (geometry.corner_points[corners[1]] - geometry.corner_points[corners[0]]).dot(direction) > 0.0
	return corners[1] if toward_second else corners[0]


## On a coast edge (land on one side, water on the other) the way toward the sea tile, far enough that a ship pointing
## `direction` lies wholly on the water; zero elsewhere.
static func sea_shift(board: SiBoard, geometry: BoardGeometry, edge: int, direction: Vector2) -> Vector2:
	var normal := sea_normal(board, geometry, edge)
	if normal == Vector2.ZERO:
		return Vector2.ZERO
	var along := Vector2(-normal.y, normal.x)
	var reach := ShipArt.HULL_HALF_LENGTH * absf(direction.cross(along)) + ShipArt.HULL_HALF_BEAM * absf(direction.dot(along))
	return normal * (reach + SHORE_CLEARANCE)


## On a port's edge the way along the edge that leaves the pier free: the ship stands off its clear side, which pokes
## past the corner, so it stays on the pier when another ship waits at that corner.
static func port_slide(board: SiBoard, geometry: BoardGeometry, edge: int, direction: Vector2) -> Vector2:
	if board.edges[edge].port == null:
		return Vector2.ZERO
	var normal := sea_normal(board, geometry, edge)
	if normal == Vector2.ZERO:
		return Vector2.ZERO
	var clear_side := Vector2(normal.y, -normal.x)
	if _ship_at_corner(board, geometry, edge, clear_side):
		return Vector2.ZERO
	var along := Vector2(-normal.y, normal.x)
	var half_length := ShipArt.HULL_HALF_LENGTH * absf(direction.dot(along)) + ShipArt.HULL_HALF_BEAM * absf(direction.cross(along))
	return clear_side * (PIER_CLEAR_SIDE + half_length)


## Whether another ship lies on an edge at the corner of `edge` that lies toward `side`.
static func _ship_at_corner(board: SiBoard, geometry: BoardGeometry, edge: int, side: Vector2) -> bool:
	var ships := ships_of(board)
	var middle := geometry.edge_midpoints[edge]
	for corner in board.edges[edge].corners:
		if (geometry.corner_points[corner] - middle).dot(side) <= 0.0:
			continue
		for other in board.corners[corner].edges:
			if other != edge and other < ships.size() and ships[other] != null:
				return true
	return false


## The unit vector from a coast edge's midpoint toward its sea tile; zero when the edge is not between land and water.
static func sea_normal(board: SiBoard, geometry: BoardGeometry, edge: int) -> Vector2:
	var tiles := edge_tiles(board, edge)
	if tiles.size() != 2:
		return Vector2.ZERO
	var first_water := carries_ships(board.tiles[tiles[0]].kind)
	var second_water := carries_ships(board.tiles[tiles[1]].kind)
	if first_water == second_water:
		return Vector2.ZERO
	var sea_tile: int = tiles[0] if first_water else tiles[1]
	return (geometry.tile_centers[sea_tile] - geometry.edge_midpoints[edge]).normalized()


## The one or two tiles on either side of `edge`.
static func edge_tiles(board: SiBoard, edge: int) -> Array[int]:
	var corners := board.edges[edge].corners
	var second := board.corners[corners[1]].tiles
	var shared: Array[int] = []
	for tile in board.corners[corners[0]].tiles:
		if second.has(tile):
			shared.append(tile)
	return shared


## The area that picks the ship of `transform` on the table plane: its hull, a little wider.
static func outline(transform: Transform3D) -> PackedVector2Array:
	var along := transform.basis.x.normalized()
	var across := transform.basis.z.normalized()
	var length := ShipArt.HULL_HALF_LENGTH
	var points := PackedVector2Array()
	for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		var point: Vector3 = transform.origin + along * corner.x * length + across * corner.y * PICK_HALF_BEAM
		points.append(Vector2(point.x, point.z))
	return points


## The corsair on tile `tile`, with its drawn scale.
static func corsair_pose(geometry: BoardGeometry, tile: int) -> Transform3D:
	var spot := geometry.tile_centers[tile] + CORSAIR_OFFSET
	var turn := Basis(Vector3.UP, CORSAIR_YAW).scaled(Vector3.ONE * ShipArt.CORSAIR_SCALE)
	return Transform3D(turn, Vector3(spot.x, SeaTileArt.HEIGHT - 0.015, spot.y))


## The seat's ships, edge by edge (null where none); boards without ships have none.
static func ships_of(board: SiBoard) -> Array:
	return [] if board.ships == null else board.ships


static func _is_closed(board: SiBoard, corner: int, edge: int, seat: int) -> bool:
	var building := board.buildings[corner]
	if building != null and building.seat == seat:
		return true
	var ships := ships_of(board)
	for other in board.corners[corner].edges:
		if other != edge and other < ships.size() and ships[other] == seat:
			return true
	return false
