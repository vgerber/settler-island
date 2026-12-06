extends SceneTree
## Runs inside a copy of the game project: the 3D table at five and six seats (the large island). Checks the 30 tile
## island with its larger table and sea, that the stations of layout A (own front, two on each long side, the far one at
## six seats) do not overlap each other, the bank, the hand and the supply, or the dice tray, that they stand in the
## camera's view at 1280x720 and 1600x900, that seats five and six have their own piece rims, and that the four-seat
## placements are the ones the table always had.
## Usage: godot --headless --path <copy of game> -s large_table_test.gd -- <fixtures.json>

## The board slot at 1600x900 and 1280x720.
const SLOT_SIZES: Array[Vector2] = [Vector2(1260.0, 676.0), Vector2(1008.0, 541.0)]
## What a station keeps to itself on the sea besides its stand: the token of a trade, in hex units.
const TOKEN_HALF := Vector2(0.4, 0.4)
const VIEW_MARGIN := 6.0
## The windows of the game screen, where the board fills the window and the island fits beside the status cards.
const WINDOW_SIZES: Array[Vector2] = [Vector2(1600.0, 900.0), Vector2(1280.0, 720.0)]
## A name tag keeps this far under the strip the toasts use at the top.
const TOAST_GAP := 4.0
## `GameScreen.CARDS_MARGIN`, which the test cannot load (it needs the autoloads).
const CARDS_MARGIN := 12.0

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
	var failure := _four_seat_failure() + _rim_failure()
	for key in ["five", "six"]:
		if not failure.is_empty():
			break
		failure = await _large_failure(key)
	if failure.is_empty():
		failure = await _toast_failure()
	_finish(failure)


func _finish(failure: String) -> bool:
	for board in _boards:
		board.player.release()
		board.free()
	for client in _clients:
		client.free()
	if failure.is_empty():
		SiTestSupport.finish(self, 0, "LARGE_TABLE_OK")
	else:
		SiTestSupport.finish(self, 1, "LARGE_TABLE_FAILED %s" % failure)
	return true


## Four seats stand where they always did: the stand's long side across the front and back, along the left and right.
func _four_seat_failure() -> String:
	var bounds := Rect2(-5.0, -4.0, 10.0, 8.0)
	var center := bounds.get_center()
	var expected := [
		[Vector3(center.x, 0.0, bounds.end.y + 0.5), 0.0, 0.0],
		[Vector3(bounds.position.x - 0.9, 0.0, center.y), PI / 2.0, PI / 2.0],
		[Vector3(center.x, 0.0, bounds.position.y - 0.5), 0.0, 0.0],
		[Vector3(bounds.end.x + 0.9, 0.0, center.y), PI / 2.0, -PI / 2.0],
	]
	for seat in 4:
		var placement := BoardArt.stand_placement(seat, bounds)
		var want: Array = expected[seat]
		if not (placement["position"] as Vector3).is_equal_approx(want[0]) or not is_equal_approx(placement["yaw"], want[1]) or not is_equal_approx(placement["facing"], want[2]) or placement["scale"] != 1.0:
			return "four-seat placement of seat %d changed: %s" % [seat, placement]
	return ""


func _rim_failure() -> String:
	for seat in 6:
		var dark := seat == 2 or seat == 5
		var rim: Color = ClayMaterials.piece(seat).get_shader_parameter("rim_color")
		if rim != (ClayMaterials.RIM_DARK if dark else ClayMaterials.RIM_LIGHT):
			return "seat %d has the wrong rim %s" % [seat, rim]
	return ""


func _large_failure(key: String) -> String:
	var seats := 5 if key == "five" else 6
	for slot_size in SLOT_SIZES:
		var board := await _board(_fixtures[key] as Dictionary, slot_size)
		var failure := _island_failure(board, seats) + _stations_failure(board, seats, key)
		if not failure.is_empty():
			return "%s seats at %s: %s" % [key, slot_size, failure]
	return ""


## At six seats the far station stands at the top: its name tag stays under the toast strip in a full window.
func _toast_failure() -> String:
	for window in WINDOW_SIZES:
		var board := await _board(_fixtures["six"] as Dictionary, window)
		var covered := CARDS_MARGIN * 2.0 + PlayerStatusCard.WIDTH
		var top := TableStatusBar.RESERVED_HEIGHT
		board.set_fit_rect(Rect2(Vector2(covered, top), window - Vector2(covered, top)))
		await process_frame
		for seat in 6:
			if seat == board.scene.own_seat:
				continue
			var tag := board.table_hud.stations.station(seat).get_node("Tag") as Node3D
			var edge := SeatTag.PAPER_HEIGHT / 2.0 + SeatTag.BORDER * 1.5
			var pixel := board.camera_rig.project(tag.global_transform * Vector3(0.0, edge, 0.0))
			if pixel.y < top + TOAST_GAP:
				return "the name tag of seat %d reaches y %.1f at %s, into the toast strip (%.1f)" % [seat, pixel.y, window, top]
	return ""


func _island_failure(board: Board3D, seats: int) -> String:
	if board.geometry.tile_centers.size() != 30:
		return "the island has %d tiles" % board.geometry.tile_centers.size()
	if not board.camera_rig.is_fitted():
		return "the island does not fit the camera"
	var table := board.scene.get_node("Island").get_child(0) as Node3D
	if not is_equal_approx(table.scale.x, BoardArt.LARGE_TABLE_SCALE):
		return "the table is not scaled for the large island"
	if board.scene.seat_count != seats:
		return "the scene has %d seats" % board.scene.seat_count
	return ""


func _stations_failure(board: Board3D, seats: int, key: String) -> String:
	var anchors := board.seat_anchors
	var own := board.scene.own_seat
	var parts: Array[Dictionary] = []
	for seat in seats:
		if seat != own:
			parts.append_array(_station_parts(anchors, seat))
	var fixed: Array[Dictionary] = []
	for rect in board._anchors.footprints():
		fixed.append({"name": "bank, hand or supply", "polygon": _rect_polygon(rect)})
	var tray := board.motion._layout.tray_center()
	fixed.append({"name": "dice tray", "polygon": _rect_polygon(TableLayout.tray_footprint(Vector2(tray.x, tray.z)))})
	for first in parts.size():
		var failure := _view_failure(board, parts[first])
		if not failure.is_empty():
			return failure
		for second in range(first + 1, parts.size()):
			if parts[first]["seat"] != parts[second]["seat"] or parts[first]["name"] != parts[second]["name"]:
				if _overlap(parts[first]["polygon"], parts[second]["polygon"]):
					return "%s of seat %d overlaps %s of seat %d" % [parts[first]["name"], parts[first]["seat"], parts[second]["name"], parts[second]["seat"]]
		for other in fixed:
			if _overlap(parts[first]["polygon"], other["polygon"]):
				return "%s of seat %d overlaps the %s %s vs %s" % [parts[first]["name"], parts[first]["seat"], other["name"], parts[first]["polygon"], other["polygon"]]
	var failure := _marks_failure(board, seats)
	if not failure.is_empty():
		return failure
	var sides := {}
	for seat in seats:
		sides[anchors.side_of(seat)] = int(sides.get(anchors.side_of(seat), 0)) + 1
	var wanted := {"front": 1, "left": 2, "right": 2} if key == "five" else {"front": 1, "left": 2, "back": 1, "right": 2}
	return "" if sides == wanted else "stations stand on the sides %s" % sides


## Every opponent stands under a name tag; the brass frame stands only on the partner of the seat on the move.
func _marks_failure(board: Board3D, seats: int) -> String:
	var stations := board.table_hud.stations
	var current := board.player.shown_view.current
	var partner := (current + 3) % seats
	for seat in seats:
		if seat == board.scene.own_seat:
			continue
		var root := stations.station(seat)
		if root.get_node_or_null("Tag") == null:
			return "seat %d has no name tag" % seat
		if (root.get_node_or_null("Frame") != null) != (seat == partner):
			return "the frame of seat %d is wrong (partner %d, on the move %d)" % [seat, partner, current]
	return ""


## The ground a station covers: its stand, its rack and the token spot.
func _station_parts(anchors: SeatAnchors, seat: int) -> Array[Dictionary]:
	var stand_half := Vector2(TableArt.STAND_HALF_WIDTH, TableArt.STAND_HALF_DEPTH)
	var rack_half := Vector2(OwnSideArt.RACK_HALF_WIDTH, OwnSideArt.RACK_HALF_DEPTH)
	var token := anchors.plate_origin(seat) + SeatStationArt.PLATE_OFFSET * SeatAnchors.PLATE_SCALE
	return [
		{"seat": seat, "name": "stand", "polygon": _box(anchors.ground_frame(seat), stand_half), "point": anchors.ground_frame(seat).origin},
		{"seat": seat, "name": "rack", "polygon": _box(anchors.rack(seat), rack_half), "point": anchors.rack(seat).origin},
		{"seat": seat, "name": "token", "polygon": _rect_polygon(Rect2(Vector2(token.x, token.z) - TOKEN_HALF, TOKEN_HALF * 2.0)), "point": token},
	]


func _view_failure(board: Board3D, part: Dictionary) -> String:
	var view := Rect2(Vector2.ZERO, board.size).grow(-VIEW_MARGIN)
	for corner: Vector2 in part["polygon"]:
		var pixel := board.camera_rig.project(Vector3(corner.x, 0.0, corner.y))
		if not view.has_point(pixel):
			return "%s of seat %d is out of view at %s" % [part["name"], part["seat"], pixel]
	return ""


func _box(transform: Transform3D, half: Vector2) -> PackedVector2Array:
	var corners := PackedVector2Array()
	for sign in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		var point := transform * Vector3(sign.x * half.x, 0.0, sign.y * half.y)
		corners.append(Vector2(point.x, point.z))
	return corners


func _rect_polygon(rect: Rect2) -> PackedVector2Array:
	return PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)])


func _overlap(first: PackedVector2Array, second: PackedVector2Array) -> bool:
	return not Geometry2D.intersect_polygons(first, second).is_empty()


func _board(message: Dictionary, slot_size: Vector2) -> Board3D:
	var started := SiServerMessage.from_dict(message) as SiServerMessageGameStarted
	for previous in _boards:
		previous.visible = false
	var client := SiRecordingClient.new()
	_clients.append(client)
	var board := Board3D.new()
	_boards.append(board)
	root.add_child(board)
	board.size = slot_size
	var player := EventPlayer.new()
	board.add_child(player)
	player.bind(GameState.new(client, started))
	board.bind(player)
	board.table_hud.bind(player, SeatNames.new())
	for _frame in 3:
		await process_frame
	return board
