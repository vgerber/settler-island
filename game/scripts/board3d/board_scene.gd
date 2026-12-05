class_name BoardScene
extends Node3D
## The 3D contents of the table: lighting, table, water hexes, tiles and ports built once per game, the seat stands,
## and the pieces, which `sync` makes equal to a board without ever duplicating one (a piece is keyed by its corner
## or edge).

## How far the stand of the seat on the move is raised, and how far a pending seat pulses up.
const STAND_RAISE := 0.14
const STAND_PULSE_RAISE := 0.07
## How far the stand of the winner stands out.
const WIN_RAISE := 0.5

var _island := Node3D.new()
var _pieces := Node3D.new()
var _stands := Node3D.new()
## The stands that pulse, by node; refreshed by `sync_stands`.
var _pending_stands: Array[Node3D] = []
var _stands_signature := ""
## Whose stand is in front and how many stand around the island, as of the last `sync_stands`.
var own_seat := 0
var seat_count := 4
## Key (`c<corner>`, `e<edge>`, `robber`) to `{node, signature}`.
var _shown: Dictionary = {}
var _built_corners := -1
var _tiles: Array[Node3D] = []
var _ports: Array[Node3D] = []
var _terrains: Array[String] = []
var _dimmed_tile := -1
## Whether the tiles are built flat (see `Settings.tile_style`).
var flat_tiles := false


func _ready() -> void:
	_island.name = "Island"
	_pieces.name = "Pieces"
	add_child(_island)
	add_child(_pieces)
	_stands.name = "Stands"
	add_child(_stands)
	TableLight.add_to(self)


## Builds the tiles and ports of a new game's board; the same layout in the same style is kept. A change of `flat`
## rebuilds the board in place. True when a new layout was built.
func build(board: SiBoard, geometry: BoardGeometry, flat := false) -> bool:
	var new_layout := board.corners.size() != _built_corners
	if not new_layout and flat == flat_tiles:
		return false
	flat_tiles = flat
	_built_corners = board.corners.size()
	for child in _island.get_children() + _pieces.get_children():
		child.get_parent().remove_child(child)
		child.queue_free()
	_shown.clear()
	_tiles.clear()
	_ports.clear()
	_terrains.clear()
	_dimmed_tile = -1
	var large := board.tiles.size() > WaterArt.SMALL_TILES
	_island.add_child(BoardArt.table(BoardArt.LARGE_TABLE_SCALE if large else 1.0))
	_island.add_child(BoardArt.water(WaterArt.cells(geometry.tile_centers), WaterArt.half_extent(board.tiles.size())))
	for index in board.tiles.size():
		var tile := board.tiles[index]
		var node := BoardArt.tile(tile.coordinates, geometry.tile_centers[index], tile.resource, tile.number, flat)
		_tiles.append(node)
		_terrains.append(HexSlabArt.terrain_of(tile.resource))
		_island.add_child(node)
	for port in geometry.ports:
		var corners: Array[Vector2] = []
		for corner: int in port["corners"]:
			corners.append(geometry.corner_points[corner])
		var pier := BoardArt.port(port["marker"], corners, port["port"])
		_ports.append(pier)
		_island.add_child(pier)
	_stands_signature = ""
	return new_layout


## Adds, replaces and removes pieces until they equal `board`.
func sync(board: SiBoard, geometry: BoardGeometry) -> void:
	_sync_buildings(board, geometry)
	_sync_roads(board, geometry)
	_dim_tile(board.robber)
	var center := geometry.tile_centers[board.robber]
	_show("robber", "tile %d" % board.robber, func() -> Node3D: return BoardArt.robber(center, _terrains[board.robber], true, flat_tiles))


## One stand per seat around the island; the seat on the move is raised and every pending seat lit, the winner of a
## finished game stands out.
func sync_stands(view: SiPlayerView, geometry: BoardGeometry) -> void:
	var pending := HudText.pending_seats(view)
	var winner := (view.phase as SiPhaseFinished).winner if view.phase is SiPhaseFinished else -1
	var viewer := view.own.seat if view.own != null else 0
	var signature := "%d %d %d %s %d" % [view.players.size(), viewer, view.current, pending, winner]
	if signature == _stands_signature:
		return
	_stands_signature = signature
	own_seat = viewer
	seat_count = view.players.size()
	for child in _stands.get_children():
		_stands.remove_child(child)
		child.queue_free()
	_pending_stands.clear()
	for seat in view.players.size():
		var placement := stand_placement(seat, geometry)
		var lit := pending.has(seat) or seat == view.current
		var node := BoardArt.stand(seat, placement["position"], placement["yaw"], lit, placement["scale"])
		if seat == winner:
			node.position.y = WIN_RAISE
		elif seat == view.current:
			node.position.y = STAND_RAISE
		elif lit:
			_pending_stands.append(node)
		# The own side stands on the hand tray and the supply rack, so its stand would be an empty bar.
		node.visible = seat != own_seat
		_stands.add_child(node)


## Where the stand of `seat` is and how it is turned; the own seat is in front.
func stand_placement(seat: int, geometry: BoardGeometry) -> Dictionary:
	return BoardArt.stand_placement(seat, geometry.bounds, own_seat, seat_count, geometry)


## Pending stands that are not the current one breathe with the marker pulse (0.55 to 1).
func set_pulse(pulse: float) -> void:
	for node in _pending_stands:
		node.position.y = STAND_PULSE_RAISE * (pulse - 0.55) / 0.45


## Whether some stand moves with the pulse, so the board has to keep processing.
func has_pulsing_stands() -> bool:
	return not _pending_stands.is_empty()


## The stand node of `seat` (the motion layer raises the winner's), null when there is none.
func stand_node(seat: int) -> Node3D:
	return _stands.get_child(seat) as Node3D if seat < _stands.get_child_count() else null


## The tile node of tile `index` (it carries `Props` and, for numbered tiles, `Chip` children), null when unknown.
func tile_node(index: int) -> Node3D:
	return _tiles[index] if index >= 0 and index < _tiles.size() else null


## The pier nodes, for the opening deal.
func port_nodes() -> Array[Node3D]:
	return _ports


## The tile nodes in tile order, for the opening deal.
func tile_nodes() -> Array[Node3D]:
	return _tiles


## Height of the stand of `seat`, for tests.
func stand_height(seat: int) -> float:
	return (_stands.get_child(seat) as Node3D).position.y


## Where a piece stands for a table position in hex units; the motion layer starts and ends its ghosts here.
func rest_point(point: Vector2) -> Vector3:
	return Vector3(point.x, BoardArt.SURFACE_HEIGHT, point.y)


## Where the robber stands on tile `tile_index` (on the mountain ledge of an ore tile).
func robber_point(tile_index: int, tile_center: Vector2) -> Vector3:
	var point := rest_point(tile_center + BoardArt.ROBBER_OFFSET)
	return point + Vector3(0.0, HexSlabArt.robber_lift(_terrains[tile_index], flat_tiles), 0.0)


## The static piece node of a key (`c<corner>`, `e<edge>`, `robber`), or null.
func node_of(key: String) -> Node3D:
	var entry: Variant = _shown.get(key)
	return null if entry == null else entry["node"]


## Number of piece nodes, for tests.
func piece_count() -> int:
	return _pieces.get_child_count()


## Number of nodes under the island (tiles, ports, sea), for tests.
func island_count() -> int:
	return _island.get_child_count()


## Only the tile the robber stands on is dimmed; the chip and the props are dimmed with the slab.
func _dim_tile(index: int) -> void:
	if index == _dimmed_tile:
		return
	_set_dim(_dimmed_tile, false)
	_set_dim(index, true)
	_dimmed_tile = index


func _set_dim(index: int, dimmed: bool) -> void:
	var tile := tile_node(index)
	if tile == null:
		return
	var material: Material = ClayMaterials.dimmed_terrain() if dimmed else ClayMaterials.terrain()
	tile.material_override = material
	(tile.get_node("Props") as MeshInstance3D).material_override = material


func _sync_buildings(board: SiBoard, geometry: BoardGeometry) -> void:
	for corner in board.buildings.size():
		var building := board.buildings[corner]
		var point := geometry.corner_points[corner]
		var key := "c%d" % corner
		if building == null:
			_remove(key)
		elif building.kind == SiBuildingKind.CITY:
			_show(key, "city %d" % building.seat, func() -> Node3D: return BoardArt.city(building.seat, point))
		else:
			_show(key, "settlement %d" % building.seat, func() -> Node3D: return BoardArt.settlement(building.seat, point))


func _sync_roads(board: SiBoard, geometry: BoardGeometry) -> void:
	for edge in board.roads.size():
		var seat: Variant = board.roads[edge]
		var key := "e%d" % edge
		if seat == null:
			_remove(key)
			continue
		var corners := board.edges[edge].corners
		var start := geometry.corner_points[corners[0]]
		var end := geometry.corner_points[corners[1]]
		_show(key, "road %d" % seat, func() -> Node3D: return BoardArt.road(seat, start, end))


func _show(key: String, signature: String, make: Callable) -> void:
	var entry: Variant = _shown.get(key)
	if entry != null and entry["signature"] == signature:
		return
	_remove(key)
	var node: Node3D = make.call()
	_pieces.add_child(node)
	_shown[key] = {"node": node, "signature": signature}


func _remove(key: String) -> void:
	var entry: Variant = _shown.get(key)
	if entry == null:
		return
	_shown.erase(key)
	var node := entry["node"] as Node3D
	_pieces.remove_child(node)
	node.queue_free()
