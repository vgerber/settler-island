extends SceneTree
## Runs inside a copy of the game project: the 3D table on the scenario maps (doc/plans/ships-and-islands.md wave 8).
## Every map renders its sea, uncharted and lode tiles, ships, corsair and landfall markers; the land fits the slot at
## 1280x720 and 1600x900 with ships long enough to read; build-ship, corsair and robber targets pick their own action;
## a movable ship is picked first and then its target edge sends the move; the supply rack grows a ship row; the
## classic island and its rack are drawn as before.
## Usage: godot --headless --path <copy of game> -s scenario_board_test.gd -- <fixtures.json>

## The board slot at 1600x900 and 1280x720.
const SLOT_SIZES: Array[Vector2] = [Vector2(1260.0, 676.0), Vector2(1008.0, 541.0)]
## Every ship spans at least this many pixels along its hull in the 1280x720 slot at the default camera, the ones on
## edges running into the view included; below about 18 a boat stops reading as a boat.
const MIN_SHIP_PIXELS := 20.0
## The hulls of ships on neighbouring edges stay at least this many pixels apart on the screen.
const MIN_SHIP_GAP_PIXELS := 3.0
## The windows of the game screen: the board fills the window and the island fits beside the status cards.
const WINDOW_SIZES: Array[Vector2] = [Vector2(1600.0, 900.0), Vector2(1280.0, 720.0)]
const VIEW_MARGIN := 4.0
const TOAST_GAP := 4.0
## `GameScreen.CARDS_MARGIN`, which the test cannot load (it needs the autoloads).
const CARDS_MARGIN := 12.0
const TOKEN_HALF := Vector2(0.4, 0.4)
const MAPS: Array[String] = ["outer_reefs", "misty_reach", "scattered_isles"]

var _fixtures: Dictionary = {}
var _started := false
var _boards: Array[Board3D] = []
var _clients: Array[SiRecordingClient] = []


func _init() -> void:
	var text := FileAccess.get_file_as_string(SiTestSupport.argument(0))
	_fixtures = JSON.parse_string(text) if not text.is_empty() else {}


func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	root.size = Vector2i(1600, 900)
	if _fixtures.is_empty():
		return _finish("missing fixtures")
	_run()
	return false


func _run() -> void:
	var failure := _maps_failure()
	for map in MAPS:
		if failure.is_empty():
			failure = await _stations_failure(_fixtures["maps"][map]["middle"])
			failure = "" if failure.is_empty() else "%s: %s" % [map, failure]
	if failure.is_empty():
		failure = await _rack_failure()
	_finish(failure)


func _maps_failure() -> String:
	var failure := _classic_failure()
	for map in MAPS:
		if not failure.is_empty():
			break
		var fixtures: Dictionary = _fixtures["maps"][map]
		failure = _scene_failure(fixtures["middle"]) + _fit_failure(fixtures["middle"]) + _build_failure(fixtures["build_ship"]) + _move_failure(fixtures["move_ship"])
		if fixtures["corsair"] != null:
			failure += _corsair_failure(fixtures["corsair"])
		elif map != "misty_reach":
			failure += "no corsair state"
		if not failure.is_empty():
			failure = "%s: %s" % [map, failure]
	return failure


func _finish(failure: String) -> bool:
	for board in _boards:
		board.player.release()
		board.free()
	for client in _clients:
		client.free()
	if failure.is_empty():
		SiTestSupport.finish(self, 0, "SCENARIO_BOARD_OK")
	else:
		SiTestSupport.finish(self, 1, "SCENARIO_BOARD_FAILED %s" % failure)
	return true


## The rack grows the ship dock with a ship row on a map with sea, and keeps its three rows on the classic island.
func _rack_failure() -> String:
	for key in ["classic", "outer_reefs"]:
		var message: Dictionary = _fixtures["classic"] if key == "classic" else _fixtures["maps"][key]["build_ship"]
		var board := _bound_board(message, SLOT_SIZES[1])[0] as Board3D
		board.table_hud.bind(board.player, SeatNames.new())
		for _frame in 3:
			await process_frame
		var supply := board.table_hud.supply
		var row := supply.row_control(OwnSupply.SHIP)
		var shown := row != null and row.is_visible_in_tree()
		if shown != (key != "classic"):
			return "%s: the ship row is shown %s" % [key, shown]
		if not shown:
			continue
		var left := board.player.shown_view.players[board.player.seat].ships_left
		if supply.piece_slots(OwnSupply.SHIP).size() != left or row.visual.get_child_count() != left:
			return "the ship row holds %d ships, %d left" % [row.visual.get_child_count(), left]
		if not row.enabled:
			return "the ship row cannot be armed while a ship can be built"
	return ""


## The classic island: no sea tiles, the fit and the water exactly as without the scenario code.
func _classic_failure() -> String:
	var board := _bound_board(_fixtures["classic"], SLOT_SIZES[0])[0] as Board3D
	var geometry := board.geometry
	if geometry.has_sea() or geometry.bounds != _corner_bounds(geometry) or geometry.fit_corners.size() != geometry.corner_points.size():
		return "classic: the board counts sea tiles or fits other corners"
	if WaterArt.frame_half(geometry) != WaterArt.half_extent(19) or WaterArt.cells(geometry.tile_centers, WaterArt.frame_half(geometry)) != WaterArt.cells(geometry.tile_centers):
		return "classic: the water changed"
	if board.scene.dealt_tiles().size() != 19 or board.scene.node_of("corsair") != null:
		return "classic: deals %d tiles or shows a corsair" % board.scene.dealt_tiles().size()
	return ""


func _corner_bounds(geometry: BoardGeometry) -> Rect2:
	var bounds := Rect2(geometry.corner_points[0], Vector2.ZERO)
	for point in geometry.corner_points:
		bounds = bounds.expand(point)
	return bounds.merge(geometry.bounds)


## Every tile, ship, the corsair and every landfall has its node.
func _scene_failure(message: Dictionary) -> String:
	var board := _bound_board(message, SLOT_SIZES[1])[0] as Board3D
	var view := board.player.shown_view
	var scene := board.scene
	for index in view.board.tiles.size():
		if scene.tile_node(index) == null:
			return "tile %d has no node" % index
	if not board.geometry.has_sea():
		return "the map has no sea tiles"
	var ships := ShipPlacement.ships_of(view.board)
	var shown := 0
	for edge in ships.size():
		if ships[edge] != null:
			shown += 1
			if scene.node_of("s%d" % edge) == null:
				return "the ship on edge %d is not drawn" % edge
	if shown == 0:
		return "no ship on the board half way through"
	if (view.board.corsair != null) != (scene.node_of("corsair") != null):
		return "the corsair is drawn %s" % (scene.node_of("corsair") != null)
	for player in view.players:
		for island in player.landfalls:
			if scene.node_of("l%d-%d" % [player.seat, island]) == null:
				return "the landfall of seat %d on island %d is not drawn" % [player.seat, island]
	var dealt := scene.dealt_tiles()
	for index in dealt:
		if view.board.tiles[index].kind == SiTileKind.SEA:
			return "the deal flies sea tile %d" % index
	return ""


## The land fits both slots, and a ship is long enough on screen at 1280x720.
func _fit_failure(message: Dictionary) -> String:
	for slot in SLOT_SIZES:
		var board := _bound_board(message, slot)[0] as Board3D
		var rig := board.camera_rig
		if not rig.is_fitted():
			return "the land does not fit the slot %s" % slot
		for corner in board.geometry.fit_corners:
			var point := board.geometry.corner_points[corner]
			if not Rect2(Vector2.ZERO, slot).has_point(rig.project(Vector3(point.x, 0.0, point.y))):
				return "land corner %s is outside the slot %s" % [point, slot]
		if slot != SLOT_SIZES[1]:
			continue
		var shortest := INF
		var hulls := {}
		var view_board := board.player.shown_view.board
		var ships := ShipPlacement.ships_of(view_board)
		for edge in ships.size():
			if ships[edge] == null:
				continue
			var pose := ShipPlacement.pose(view_board, board.geometry, edge, ships[edge])
			var along := pose.basis.x.normalized() * ShipArt.HULL_HALF_LENGTH
			var bow := rig.project(pose.origin + along)
			var stern := rig.project(pose.origin - along)
			hulls[edge] = [bow, stern]
			shortest = minf(shortest, bow.distance_to(stern))
		if shortest < MIN_SHIP_PIXELS:
			return "a ship is only %.1f pixels long at 1280x720" % shortest
		var crowded := _crowded_ships(view_board, hulls)
		if not crowded.is_empty():
			return "ships on edges %s are less than %.0f pixels apart at 1280x720" % [crowded, MIN_SHIP_GAP_PIXELS]
	return ""


## The first pair of ships on edges that share a corner whose hulls touch on the screen, empty when all are apart.
func _crowded_ships(board: SiBoard, hulls: Dictionary) -> Array:
	for first: int in hulls:
		for second: int in hulls:
			if second <= first or not _share_corner(board, first, second):
				continue
			var a: Array = hulls[first]
			var b: Array = hulls[second]
			var closest := Geometry3D.get_closest_points_between_segments(Vector3(a[0].x, a[0].y, 0.0), Vector3(a[1].x, a[1].y, 0.0), Vector3(b[0].x, b[0].y, 0.0), Vector3(b[1].x, b[1].y, 0.0))
			if closest[0].distance_to(closest[1]) < MIN_SHIP_GAP_PIXELS:
				return [first, second]
	return []


func _share_corner(board: SiBoard, first: int, second: int) -> bool:
	for corner in board.edges[first].corners:
		if board.edges[second].corners.has(corner):
			return true
	return false


## In a full window every opponent's stand, rack, token and name tag is on the screen, right of the status cards, under
## the toast strip, and clear of the dice tray, the bank, the hand and the supply.
func _stations_failure(message: Dictionary) -> String:
	for window in WINDOW_SIZES:
		var board := _bound_board(message, window)[0] as Board3D
		var covered := CARDS_MARGIN * 2.0 + PlayerStatusCard.WIDTH
		var top := TableStatusBar.RESERVED_HEIGHT
		board.set_fit_rect(Rect2(Vector2(covered, top), window - Vector2(covered, top)))
		board.table_hud.bind(board.player, SeatNames.new())
		for _frame in 3:
			await process_frame
		var visible_area := Rect2(Vector2(covered, top + TOAST_GAP), window - Vector2(covered, top + TOAST_GAP)).grow(-VIEW_MARGIN)
		var fixed: Array[PackedVector2Array] = []
		for rect in board._anchors.footprints():
			fixed.append(_rect_polygon(rect))
		var tray := board.motion._layout.tray_center()
		fixed.append(_rect_polygon(TableLayout.tray_footprint(Vector2(tray.x, tray.z))))
		var anchors := board.seat_anchors
		for seat in board.scene.seat_count:
			if seat == board.scene.own_seat:
				continue
			var failure := _station_failure(board, anchors, seat, visible_area, fixed)
			if not failure.is_empty():
				return "at %s: %s" % [window, failure]
	return ""


func _station_failure(board: Board3D, anchors: SeatAnchors, seat: int, visible_area: Rect2, fixed: Array[PackedVector2Array]) -> String:
	var stand := _box(anchors.ground_frame(seat), Vector2(TableArt.STAND_HALF_WIDTH, TableArt.STAND_HALF_DEPTH))
	var rack := _box(anchors.rack(seat), Vector2(OwnSideArt.RACK_HALF_WIDTH, OwnSideArt.RACK_HALF_DEPTH))
	var token := anchors.plate_origin(seat) + SeatStationArt.PLATE_OFFSET * SeatAnchors.PLATE_SCALE
	var token_box := _rect_polygon(Rect2(Vector2(token.x, token.z) - TOKEN_HALF, TOKEN_HALF * 2.0))
	var points: Array[Vector3] = []
	for polygon in [stand, rack, token_box]:
		for corner: Vector2 in polygon:
			points.append(Vector3(corner.x, 0.0, corner.y))
	var tag_root := board.table_hud.stations.station(seat).get_node_or_null("Tag") as Node3D
	var edge := SeatTag.PAPER_HEIGHT / 2.0 + SeatTag.BORDER * 1.5
	var tag_width := SeatTag.MAX_WIDTH / 2.0
	if tag_root != null:
		for corner in [Vector3(-tag_width, edge, 0.0), Vector3(tag_width, edge, 0.0), Vector3(-tag_width, -edge, 0.0), Vector3(tag_width, -edge, 0.0)]:
			points.append(tag_root.global_transform * corner)
	var start: Vector3 = board.motion._ends.supply(seat, "ship", false)["pose"].origin
	var local := anchors.rack(seat).affine_inverse() * start
	if absf(local.x) > OwnSideArt.RACK_HALF_WIDTH or absf(local.z) > OwnSideArt.RACK_HALF_DEPTH:
		return "the ships of seat %d start at %s, off its rack" % [seat, local]
	for point in points:
		var pixel := board.camera_rig.project(point)
		if not visible_area.has_point(pixel):
			return "a station of seat %d reaches %s, outside %s" % [seat, pixel, visible_area]
	for polygon in [stand, rack, token_box]:
		for other in fixed:
			if not Geometry2D.intersect_polygons(polygon, other).is_empty():
				return "a station of seat %d overlaps a table fixture" % seat
	return ""


func _box(transform: Transform3D, half: Vector2) -> PackedVector2Array:
	var corners := PackedVector2Array()
	for sign in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		var point := transform * Vector3(sign.x * half.x, 0.0, sign.y * half.y)
		corners.append(Vector2(point.x, point.z))
	return corners


func _rect_polygon(rect: Rect2) -> PackedVector2Array:
	return PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)])


## Every build-ship target picks its own action and draws a ghost ship.
func _build_failure(message: Dictionary) -> String:
	var board := _bound_board(message, SLOT_SIZES[1])[0] as Board3D
	board.set_target_filter([SiActionBuildShip])
	if board.targets().is_empty():
		return "no build-ship target"
	for target in board.targets():
		if not target.action is SiActionBuildShip:
			return "a %s target with the ship filter" % target.action.to_dict()["type"]
	return _round_trip_failure(board)


## A movable ship is picked first; then its target edges pick the move, and a click sends it.
func _move_failure(message: Dictionary) -> String:
	var bound := _bound_board(message, SLOT_SIZES[1])
	var board := bound[0] as Board3D
	var client := bound[1] as SiRecordingClient
	board.set_target_filter([])
	var ships := board.targets().filter(func(target: BoardTarget) -> bool: return target.kind == BoardTarget.Kind.SHIP)
	if ships.is_empty():
		return "no movable ship target"
	var failure := _round_trip_failure(board)
	if not failure.is_empty():
		return failure
	var ship: BoardTarget = ships[0]
	var from := int(ship.action.get("from"))
	board._click(board.camera_rig.project(Picking.surface_point(ship.point)))
	if board.picked_ship() != from:
		return "a click on the ship of edge %d picked %d" % [from, board.picked_ship()]
	var lifted := board.scene.node_of("s%d" % from).position.y - ShipPlacement.HEIGHT
	if not is_equal_approx(lifted, Board3D.PICKED_SHIP_LIFT):
		return "the picked ship rides %.2f above its edge" % lifted
	var moves := board.targets().filter(func(target: BoardTarget) -> bool: return target.action is SiActionMoveShip and target.kind == BoardTarget.Kind.EDGE)
	if moves.is_empty():
		return "the picked ship shows no target edge"
	for move: BoardTarget in moves:
		if int(move.action.get("from")) != from:
			return "a target edge moves the ship of edge %d" % move.action.get("from")
	failure = _round_trip_failure(board)
	if not failure.is_empty():
		return "after the pick: %s" % failure
	var chosen: BoardTarget = moves[0]
	board._click(board.camera_rig.project(Picking.surface_point(chosen.point)))
	var sent := _last_action(client)
	if sent != chosen.action.to_dict():
		return "the click sent %s, wanted %s" % [sent, chosen.action.to_dict()]
	return ""


## After a 7 the sea tiles beside the land tiles are corsair targets; each picks its own tile.
func _corsair_failure(message: Dictionary) -> String:
	var board := _bound_board(message, SLOT_SIZES[1])[0] as Board3D
	var corsair := board.targets().filter(func(target: BoardTarget) -> bool: return target.action is SiActionMoveCorsair)
	var robber := board.targets().filter(func(target: BoardTarget) -> bool: return target.action is SiActionMoveRobber)
	if corsair.is_empty() or robber.is_empty():
		return "%d corsair and %d robber targets" % [corsair.size(), robber.size()]
	var tiles := {}
	for target: BoardTarget in corsair:
		var tile := int(target.action.get("tile"))
		if tiles.has(tile):
			return "two targets on corsair tile %d" % tile
		tiles[tile] = true
		if board.player.shown_view.board.tiles[tile].kind != SiTileKind.SEA:
			return "corsair target on tile %d that is not sea" % tile
	return _round_trip_failure(board)


func _round_trip_failure(board: Board3D) -> String:
	for target in board.targets():
		var picked := board.target_at(board.camera_rig.project(Picking.surface_point(target.point)))
		if picked != target:
			return "target %s picked %s" % [target.action.to_dict(), "nothing" if picked == null else picked.action.to_dict()]
	return ""


func _last_action(client: SiRecordingClient) -> Dictionary:
	return {} if client.sent.is_empty() else client.sent[-1].to_dict()


func _bound_board(message: Dictionary, slot: Vector2) -> Array:
	var started := SiServerMessage.from_dict(message) as SiServerMessageGameStarted
	for previous in _boards:
		previous.visible = false
	var client := SiRecordingClient.new()
	var state := GameState.new(client, started)
	var board := Board3D.new()
	_boards.append(board)
	_clients.append(client)
	root.add_child(board)
	board.size = slot
	var player := EventPlayer.new()
	board.add_child(player)
	player.bind(state)
	board.bind(player)
	board.motion.deal.finish_all()
	return [board, client]
