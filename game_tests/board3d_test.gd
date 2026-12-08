extends SceneTree
## Runs inside a copy of the game project (game): feeds `Board3D` the `GameStarted` fixtures written by
## godot.rs and checks that every legal target type can be picked at its own screen point (at both slot sizes and
## three pitches), that the island fits the slot at both resolutions, that the filter narrows the targets, that a
## second commit builds no node twice and that a camera drag sends no action.
## Projection is the rig's own camera formula, so everything runs headless; one check compares it with
## `Camera3D.unproject_position`.
## The table controls: picking by projected disc (nearest wins, resting pose only), the trade token on the hand tray enabled exactly when
## a trade may start, `clickables()` listing only shown enabled controls
## plus the board targets, build targets winning over a control only while a kind is armed, and the plate.
## Usage: godot --headless --path <copy of game> -s board3d_test.gd -- <fixtures.json>

## The board slot at 1600x900 and 1280x720.
const SLOT_SIZES: Array[Vector2] = [Vector2(1260.0, 676.0), Vector2(1008.0, 541.0)]
## The island has to fill at least this share of the limiting slot dimension at the default camera.
const MIN_ISLAND_SHARE := 0.75
## Window shapes the table has to cover: 16:9, 16:10, 4:3 and 21:9.
const ASPECT_SLOTS: Array[Vector2] = [Vector2(1260.0, 676.0), Vector2(1080.0, 676.0), Vector2(900.0, 676.0), Vector2(1920.0, 820.0)]
## Piers, flags and stands keep this far from the table edge.
const RIM_MARGIN := 0.3
## The planks stay this far above the highest wave.
const PIER_CLEARANCE := 0.01
const PITCHES: Array[float] = [30.0, 55.0, 80.0]
## A port sign's ratio stands at least this many pixels tall in the 1280x720 slot, the far side of the board included,
## at the default pitch and at the lowest (the far side recedes most there).
const MIN_SIGN_TEXT_PIXELS := {55.0: 9.0, 30.0: 7.0}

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


## The checks run one after the other; the table checks wait a frame for the deferred refresh of the table HUD.
func _run() -> void:
	var failure := _pick_failure()
	for check: Callable in [_framing_failure, _marker_shape_failure, _tile_rim_failure, _edge_pick_failure, _tray_failure, _tight_windows_failure, _filter_failure, _sync_failure, _flat_tiles_failure, _stands_failure, _drag_failure, _table_rim_failure, _pier_above_water_failure, _port_sign_failure, _table_controls_failure, _table_clickables_failure, _table_bank_failure, _bank_hover_failure, _dice_failure, _table_trade_failure, _table_picks_failure, _table_plate_failure, _window_sizes_failure, _game_screen_failure, _render_size_failure]:
		if failure.is_empty():
			failure = await check.call()
	_finish(failure)


func _finish(failure: String) -> bool:
	for board in _boards:
		board.player.release()
		board.free()
	for client in _clients:
		client.free()
	if failure.is_empty():
		SiTestSupport.finish(self, 0, "BOARD3D_OK")
	else:
		SiTestSupport.finish(self, 1, "BOARD3D_FAILED %s" % failure)
	return true


## Every kind of target at once, in the pitches and slot sizes the camera allows.
func _pick_failure() -> String:
	for message in [_fixtures["setup"], _fixtures["middle"], _every_target_message()]:
		for slot in SLOT_SIZES:
			var board := _bound_board(message, slot)[0] as Board3D
			for pitch in PITCHES:
				board.camera_rig.tilt_by(pitch - board.camera_rig.pitch)
				var failure := _round_trip_failure(board)
				if not failure.is_empty():
					return "pitch %d slot %s: %s" % [pitch, slot, failure]
	return ""


func _round_trip_failure(board: Board3D) -> String:
	if board.targets().is_empty():
		return "no targets"
	for target in board.targets():
		var picked := board.target_at(board.camera_rig.project(Picking.surface_point(target.point)))
		if picked != target:
			return "target %s picked %s" % [target.action.to_dict(), "nothing" if picked == null else picked.action.to_dict()]
	return ""


## The middle fixture with every legal board action kind at distinct spots: all targets are legal at once.
func _every_target_message() -> Dictionary:
	var message: Dictionary = (_fixtures["middle"] as Dictionary).duplicate(true)
	var board: Dictionary = message["view"]["board"]
	var actions: Array = []
	for edge in board["edges"].size():
		actions.append({"type": "BuildRoad" if edge % 2 == 0 else "PlaceRoad", "edge": edge})
	for corner in board["buildings"].size():
		var building: Variant = board["buildings"][corner]
		if building == null:
			actions.append({"type": "BuildSettlement" if corner % 2 == 0 else "PlaceSettlement", "corner": corner})
		elif building["kind"] == "Settlement":
			actions.append({"type": "BuildCity", "corner": corner})
	for tile in board["tiles"].size():
		actions.append({"type": "MoveRobber", "tile": tile})
	message["legal_actions"] = actions
	return message


func _framing_failure() -> String:
	for slot in SLOT_SIZES:
		var board := _bound_board(_fixtures["middle"], slot)[0] as Board3D
		var rig := board.camera_rig
		if not rig.is_fitted():
			return "the island does not fit the slot %s" % slot
		var window := Rect2(Vector2.ZERO, slot)
		for corner in board.geometry.corner_points:
			for height in [0.0, BoardArt.PIECE_HEIGHT]:
				var pixel := rig.project(Vector3(corner.x, height, corner.y))
				if not window.has_point(pixel):
					return "corner %s at height %s is at %s outside slot %s" % [corner, height, pixel, slot]
		var share := _island_share(board, slot)
		if share < MIN_ISLAND_SHARE:
			return "the island fills %.2f of the limiting dimension of slot %s, wanted %.2f" % [share, slot, MIN_ISLAND_SHARE]
		var failure := _projection_failure(board)
		if not failure.is_empty():
			return failure
	return ""


## The share of the slot width or height (the larger) that the projected island corners span.
func _island_share(board: Board3D, slot: Vector2) -> float:
	var box := Rect2(board.camera_rig.project(Vector3(board.geometry.corner_points[0].x, 0.0, board.geometry.corner_points[0].y)), Vector2.ZERO)
	for corner in board.geometry.corner_points:
		for height in [0.0, BoardArt.PIECE_HEIGHT]:
			box = box.expand(board.camera_rig.project(Vector3(corner.x, height, corner.y)))
	return maxf(box.size.x / slot.x, box.size.y / slot.y)


## Piers, port flags and every seat stand lie inside the table top, and the table covers every corner of the view at
## the default camera, in every window shape, so the room behind never shows at the edge of the picture.
func _table_rim_failure() -> String:
	var top := Rect2(-TableArt.TABLE_HALF_WIDTH, -TableArt.TABLE_HALF_DEPTH, TableArt.TABLE_HALF_WIDTH * 2.0, TableArt.TABLE_HALF_DEPTH * 2.0).grow(-RIM_MARGIN)
	for slot in ASPECT_SLOTS:
		var board := _bound_board(_fixtures["middle"], slot)[0] as Board3D
		var failure := _footprints_failure(board, top)
		if not failure.is_empty():
			return failure
		for corner in [Vector2.ZERO, Vector2(slot.x, 0.0), Vector2(0.0, slot.y), slot]:
			var ground := board.camera_rig.default_ground_point(corner)
			if not top.has_point(Vector2(ground.x, ground.z)):
				return "view corner %s of slot %s shows the table at %s, outside %s" % [corner, slot, ground, top]
	return ""


## The highest the sea ever rises (wave, shoal lift) stays under the pier deck, so the planks never go under.
func _pier_above_water_failure() -> String:
	var deck := BoardArt.PIER_LIFT + PortArt.DECK_HEIGHT
	if WaterArt.max_surface() + PIER_CLEARANCE > deck:
		return "the sea reaches %.3f, the pier deck is at %.3f" % [WaterArt.max_surface(), deck]
	return ""


## Every port sign reads at 1280x720 from the default and the lowest pitch and never stands in front of a settlement
## or city on its port's corners. At the default pitch no such piece covers the plate either; at the lowest pitch a
## city in front of a far-side sign may (the view ray grazes the board there).
func _port_sign_failure() -> String:
	var board := _bound_board(_fixtures["middle"], SLOT_SIZES[1])[0] as Board3D
	for pitch: float in MIN_SIGN_TEXT_PIXELS:
		board.camera_rig.tilt_by(pitch - board.camera_rig.pitch)
		for port in board.geometry.ports:
			var failure := _sign_failure(board, port, MIN_SIGN_TEXT_PIXELS[pitch], pitch == CameraRig.DEFAULT_PITCH)
			if not failure.is_empty():
				return "pitch %d: %s" % [pitch, failure]
	return ""


func _sign_failure(board: Board3D, port: Dictionary, min_text_pixels: float, default_pitch: bool) -> String:
	var rig := board.camera_rig
	var corners: Array[Vector2] = [board.geometry.corner_points[port["corners"][0]], board.geometry.corner_points[port["corners"][1]]]
	var edge := (corners[0] + corners[1]) / 2.0
	var foot_2d := edge + ((port["marker"] as Vector2) - edge).normalized() * PortArt.SIGN_DISTANCE
	var foot := Vector3(foot_2d.x, BoardArt.PIER_LIFT + PortArt.DECK_HEIGHT, foot_2d.y)
	var plate := PortArt.plate_frame()
	var text_top := rig.project(foot + plate * Vector3(0.0, 0.0, -PortArt.TEXT_HEIGHT * 0.5))
	var text_bottom := rig.project(foot + plate * Vector3(0.0, 0.0, PortArt.TEXT_HEIGHT * 0.5))
	if text_top.distance_to(text_bottom) < min_text_pixels:
		return "the sign at %s shows its ratio %.1f px tall, wanted %.1f" % [foot_2d, text_top.distance_to(text_bottom), min_text_pixels]
	# The widest sign; a roof inside its plate either hides behind the plate or hides the ratio.
	var half_width := PortArt.flag(2, SiResource.VALUES[0]).get_aabb().size.x * 0.5
	var sign_rect := Rect2(text_top, Vector2.ZERO)
	for x in [-half_width, half_width]:
		for z in [-PortArt.PLATE_DEPTH * 0.5, PortArt.PLATE_DEPTH * 0.5]:
			sign_rect = sign_rect.expand(rig.project(foot + plate * Vector3(x, 0.0, z)))
	for corner in corners:
		# The rig looks toward -z, so a sign with the larger z stands in front.
		if not default_pitch and foot.z < corner.y:
			continue
		for piece in [PieceArt.settlement(), PieceArt.city()]:
			var top := (piece as Mesh).get_aabb().get_center() + Vector3(0.0, (piece as Mesh).get_aabb().size.y * 0.5, 0.0)
			var pixel := rig.project(Vector3(corner.x, BoardArt.SURFACE_HEIGHT, corner.y) + top)
			if sign_rect.has_point(pixel):
				return "the plate of the sign at %s overlaps the roof of a piece on corner %s" % [foot_2d, corner]
	return ""


func _footprints_failure(board: Board3D, top: Rect2) -> String:
	var geometry := board.geometry
	var footprints: Array = []
	for port in geometry.ports:
		var corners: Array[Vector2] = [geometry.corner_points[port["corners"][0]], geometry.corner_points[port["corners"][1]]]
		var edge := (corners[0] + corners[1]) / 2.0
		var outward := ((port["marker"] as Vector2) - edge).normalized()
		var turn := Basis(Vector3.UP, atan2(-outward.y, outward.x))
		footprints.append(["pier at %s" % edge, _projected_box(PortArt.pier("").get_aabb(), turn, edge)])
		footprints.append(["flag at %s" % edge, _projected_box(PortArt.flag(3, "").get_aabb(), Basis.IDENTITY, edge + outward * PortArt.SIGN_DISTANCE)])
	for seat in 4:
		var placement := BoardArt.stand_placement(seat, geometry.bounds, 0, 4)
		var position: Vector3 = placement["position"]
		footprints.append(["stand %d" % seat, _projected_box(TableArt.seat_stand_base().get_aabb(), Basis(Vector3.UP, placement["yaw"]), Vector2(position.x, position.z))])
	for entry in footprints:
		var box: Rect2 = entry[1]
		if not top.encloses(box):
			return "%s spans %s, outside the table top %s" % [entry[0], box, top]
	return ""


## The x/z box of `box` turned by `turn` and moved to `origin`.
func _projected_box(box: AABB, turn: Basis, origin: Vector2) -> Rect2:
	var result := Rect2(origin, Vector2.ZERO)
	for index in 8:
		var point := turn * box.get_endpoint(index)
		result = result.expand(origin + Vector2(point.x, point.z))
	return result


## The dice tray lies in view on free water: no pier, flag, land tile or stand under it, and the dice rest inside it.
func _tray_failure() -> String:
	for slot in SLOT_SIZES:
		var board := _bound_board(_fixtures["middle"], slot)[0] as Board3D
		var layout := TableLayout.new(board.scene, board.geometry)
		var center := Vector2(layout.tray_center().x, layout.tray_center().z)
		var footprint := Rect2(center - Vector2(TableArt.TRAY_HALF_WIDTH, TableArt.TRAY_HALF_DEPTH), Vector2(TableArt.TRAY_HALF_WIDTH, TableArt.TRAY_HALF_DEPTH) * 2.0)
		for index in 2:
			var rest := layout.dice_rest(index)
			if not footprint.grow(-TableArt.TRAY_RIM_WIDTH).has_point(Vector2(rest.x, rest.z)):
				return "die %d rests at %s outside the tray %s" % [index, rest, footprint]
		for seat in board.player.shown_view.players.size():
			var stand: Vector3 = board.scene.stand_placement(seat, board.geometry)["position"]
			var point := layout.seat_point(seat)
			if Vector2(point.x, point.z).distance_to(Vector2(stand.x, stand.z)) > 0.001:
				return "flights to seat %d aim at %s, its stand is at %s" % [seat, point, stand]
		var failure := _tray_overlap_failure(board, footprint)
		if not failure.is_empty():
			return "slot %s: %s" % [slot, failure]
		for corner in [footprint.position, footprint.end, Vector2(footprint.position.x, footprint.end.y), Vector2(footprint.end.x, footprint.position.y)]:
			var pixel := board.camera_rig.project(Vector3(corner.x, WaterArt.HEIGHT, corner.y))
			if not Rect2(Vector2.ZERO, slot).has_point(pixel):
				return "tray corner %s projects to %s outside slot %s" % [corner, pixel, slot]
	return ""


## At small and odd windows the dice tray (and the button under it) stands on no bank pile, no card of the hand tray, no
## supply rack and on the screen: the fixtures follow the window, so the tray has to make room for them.
func _tight_windows_failure() -> String:
	for slot in [Vector2(800.0, 600.0), Vector2(1024.0, 600.0), Vector2(900.0, 700.0), Vector2(1280.0, 720.0), Vector2(800.0, 1000.0), Vector2(1600.0, 900.0)]:
		var bound := _table_board(_fixtures["middle"])
		var board := bound[0] as Board3D
		board.size = slot
		board.set_fit_rect(Rect2(Vector2.ZERO, slot))
		await process_frame
		var failure := _fixtures_apart_failure(board, slot)
		if not failure.is_empty():
			return "window %s: %s" % [slot, failure]
	return ""


func _fixtures_apart_failure(board: Board3D, slot: Vector2) -> String:
	var center := board.motion.tray_center()
	var tray := TableLayout.tray_footprint(Vector2(center.x, center.z))
	var others := {}
	for pile in board.table_hud.bank.rack.piles:
		var half := Vector2(CardArt.HALF.x, CardArt.HALF.y + BankRack.CHIP_GAP) * BankAnchors.BANK_SCALE
		others["bank pile %s" % pile.label] = Rect2(Vector2(pile.global_position.x, pile.global_position.z) - half, half * 2.0)
	var hand := board.table_hud.hand.global_position
	var hand_half := Vector2(OwnSideArt.HAND_HALF_WIDTH, OwnSideArt.HAND_FRONT_Z) * TableAnchors.HAND_SCALE
	others["hand tray"] = Rect2(Vector2(hand.x, hand.z) - hand_half, hand_half * 2.0)
	var supply := board.table_hud.supply.global_position
	var supply_half := Vector2(OwnSideArt.RACK_HALF_WIDTH, OwnSideArt.RACK_HALF_DEPTH) * TableAnchors.RACK_SCALE
	others["supply rack"] = Rect2(Vector2(supply.x, supply.z) - supply_half, supply_half * 2.0)
	for name: String in others:
		if tray.intersects(others[name]):
			return "the dice tray %s overlaps the %s %s" % [tray, name, others[name]]
	var button := board.camera_rig.project(board.motion.tray_front()) + Vector2(0.0, TableTurnButton.GAP + TableTurnButton.ROLL_SIZE.y)
	for corner in [tray.position, tray.end, Vector2(tray.position.x, tray.end.y), Vector2(tray.end.x, tray.position.y)]:
		if not Rect2(Vector2.ZERO, slot).has_point(board.camera_rig.project(Vector3(corner.x, WaterArt.HEIGHT, corner.y))):
			return "the dice tray corner %s is off the screen" % corner
	if not Rect2(Vector2.ZERO, slot).has_point(button):
		return "the Roll dice button reaches %s, off the screen" % button
	return ""


func _tray_overlap_failure(board: Board3D, footprint: Rect2) -> String:
	var geometry := board.geometry
	for port in geometry.ports:
		var corners: Array = port["corners"]
		var edge := (geometry.corner_points[corners[0]] + geometry.corner_points[corners[1]]) / 2.0
		var tip: Vector2 = edge + ((port["marker"] as Vector2) - edge).normalized() * PortArt.PIER_LENGTH
		for step in 5:
			if footprint.has_point(edge.lerp(tip, step / 4.0)):
				return "the tray covers a pier at %s" % edge
	for center in geometry.tile_centers:
		var tile := Rect2(center - Vector2(BoardGeometry.SQUARE_ROOT_OF_THREE / 2.0, 1.0), Vector2(BoardGeometry.SQUARE_ROOT_OF_THREE, 2.0))
		if footprint.intersects(tile.grow(-0.05)):
			return "the tray touches the land tile at %s" % center
	for seat in 4:
		var placement := BoardArt.stand_placement(seat, geometry.bounds)
		var stand: Vector3 = placement["position"]
		var half := Vector2(TableArt.STAND_HALF_WIDTH, TableArt.STAND_HALF_DEPTH)
		half = half if is_zero_approx(placement["yaw"]) else Vector2(half.y, half.x)
		if footprint.intersects(Rect2(Vector2(stand.x, stand.z) - half, half * 2.0)):
			return "the tray touches the stand of seat %d" % seat
	return ""


## The rig's projection against the engine's.
func _projection_failure(board: Board3D) -> String:
	var point := Vector3(1.0, 0.0, 2.0)
	var expected := board.camera_rig.camera.unproject_position(point)
	var actual := board.camera_rig.project(point)
	if expected.distance_to(actual) > 1.5:
		return "rig projects %s but the camera %s" % [actual, expected]
	return ""


## Every marker outline is the exact shape it marks: the road footprint inside its edge, the piece base, the slab hex.
func _marker_shape_failure() -> String:
	var board := _bound_board(_every_target_message(), SLOT_SIZES[0])[0] as Board3D
	for target in board.targets():
		var outline: PackedVector2Array = board.markers.outlines[target]
		var failure := ""
		match target.kind:
			BoardTarget.Kind.EDGE:
				failure = _road_outline_failure(board, target, outline)
			BoardTarget.Kind.CORNER:
				failure = _house_outline_failure(target, outline)
			_:
				failure = _tile_outline_failure(target, outline)
		if not failure.is_empty():
			return failure
	return ""


## A tile's rim stays off every road and house base on its border, and inside the hex.
func _tile_rim_failure() -> String:
	var board := _bound_board(_every_target_message(), SLOT_SIZES[0])[0] as Board3D
	for target in board.targets():
		if target.kind != BoardTarget.Kind.TILE:
			continue
		var outline: PackedVector2Array = board.markers.outlines[target]
		var covered: Array[PackedVector2Array] = []
		for corner in 6:
			covered.append(TargetShapes.house(outline[corner], PieceArt.city()))
			covered.append(TargetShapes.road(outline[corner], outline[(corner + 1) % 6]))
		for point in _rim_points(board.markers._markers[target]):
			if not Geometry2D.is_point_in_polygon(point, outline):
				return "tile rim point %s lies outside its hex" % point
			for area in covered:
				if Geometry2D.is_point_in_polygon(point, area):
					return "tile rim point %s lies over a road or house base on the tile border" % point
	return ""


func _rim_points(marker: Node3D) -> Array[Vector2]:
	var points: Array[Vector2] = []
	for line in marker.get_node("RimLines").get_children():
		var vertices: PackedVector3Array = ((line as MeshInstance3D).mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		for first in range(0, vertices.size(), 3):
			for weights: Vector3 in [Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1), Vector3(0.34, 0.33, 0.33)]:
				var point := vertices[first] * weights.x + vertices[first + 1] * weights.y + vertices[first + 2] * weights.z
				points.append(Vector2(point.x, point.z))
	return points


func _road_outline_failure(board: Board3D, target: BoardTarget, outline: PackedVector2Array) -> String:
	var corners: Array = board.player.shown_view.board.edges[target.action.get("edge")].corners
	var start := board.geometry.corner_points[corners[0]]
	var along := (board.geometry.corner_points[corners[1]] - start).normalized()
	var across := Vector2(-along.y, along.x)
	var low := Vector2(INF, INF)
	var high := -low
	for point in outline:
		var local := Vector2((point - target.point).dot(along), (point - target.point).dot(across))
		low = Vector2(minf(low.x, local.x), minf(low.y, local.y))
		high = Vector2(maxf(high.x, local.x), maxf(high.y, local.y))
	var box := PieceArt.road().get_aabb()
	var extent := high - low
	if absf(extent.x - box.size.x) > 0.01 or absf(extent.y - box.size.z) > 0.01 or absf(low.x + high.x) > 0.01 or absf(low.y + high.y) > 0.01:
		return "road marker spans %s around %s, the road piece is %s wide and long" % [extent, (low + high) / 2.0, Vector2(box.size.x, box.size.z)]
	return ""


func _house_outline_failure(target: BoardTarget, outline: PackedVector2Array) -> String:
	var mesh := PieceArt.city() if target.action is SiActionBuildCity else PieceArt.settlement()
	var box := mesh.get_aabb()
	var expected := Rect2(target.point + Vector2(box.position.x, box.position.z), Vector2(box.size.x, box.size.z))
	var found := Rect2(outline[0], Vector2.ZERO)
	for point in outline:
		found = found.expand(point)
	if not found.position.is_equal_approx(expected.position) or not found.size.is_equal_approx(expected.size):
		return "house marker covers %s, its piece base is %s" % [found, expected]
	return ""


func _tile_outline_failure(target: BoardTarget, outline: PackedVector2Array) -> String:
	if outline.size() != 6:
		return "tile marker has %d corners" % outline.size()
	for corner in 6:
		var offset := outline[corner] - target.point
		var angle := PI / 6.0 + corner * PI / 3.0
		if absf(offset.length() - HexSlabArt.hex_outline(angle, 0.0)) > 0.001 or absf(angle_difference(offset.angle(), angle)) > 0.001:
			return "tile marker corner %d at %s is not a slab hex corner" % [corner, offset]
	return ""


## An edge is hit inside its rectangle (and its rim) and not a hair beyond: along the road and across it.
func _edge_pick_failure() -> String:
	var board := _bound_board(_turn_message([{"type": "BuildRoad", "edge": 0}]), SLOT_SIZES[0])[0] as Board3D
	var target := board.targets()[0]
	var corners: Array = board.player.shown_view.board.edges[0].corners
	var along := (board.geometry.corner_points[corners[1]] - board.geometry.corner_points[corners[0]]).normalized()
	var across := Vector2(-along.y, along.x)
	var cases := [
		[along, PieceArt.ROAD_LENGTH / 2.0], [-along, PieceArt.ROAD_LENGTH / 2.0],
		[across, PieceArt.ROAD_RADIUS], [-across, PieceArt.ROAD_RADIUS],
	]
	for pair: Array in cases:
		var inside: Vector2 = target.point + (pair[0] as Vector2) * (pair[1] + TargetShapes.RIM_WIDTH * 0.5)
		var outside: Vector2 = target.point + (pair[0] as Vector2) * (pair[1] + TargetShapes.RIM_WIDTH + 0.02)
		if board.target_at(board.camera_rig.project(Picking.surface_point(inside))) != target:
			return "a point inside the road rectangle towards %s does not pick it" % pair[0]
		if board.target_at(board.camera_rig.project(Picking.surface_point(outside))) != null:
			return "a point beyond the road rectangle towards %s still picks it" % pair[0]
	return ""


func _filter_failure() -> String:
	var board := _bound_board(_every_target_message(), SLOT_SIZES[0])[0] as Board3D
	board.set_target_filter([SiActionBuildRoad])
	var expected := board.player.legal_of(SiActionBuildRoad).size()
	if expected == 0 or board.targets().size() != expected:
		return "road filter shows %d targets, %d legal roads" % [board.targets().size(), expected]
	for target in board.targets():
		if target.kind != BoardTarget.Kind.EDGE:
			return "road filter shows a target of kind %d" % target.kind
	if board.markers.marker_count() != expected:
		return "road filter draws %d rings for %d targets" % [board.markers.marker_count(), expected]
	return ""


func _sync_failure() -> String:
	var board := _bound_board(_fixtures["middle"], SLOT_SIZES[0])[0] as Board3D
	var view := board.player.shown_view.board
	var roads := view.roads.filter(func(seat: Variant) -> bool: return seat != null).size()
	var buildings := view.buildings.filter(func(building: SiBuilding) -> bool: return building != null).size()
	var expected := roads + buildings + 1
	if board.scene.piece_count() != expected:
		return "%d pieces for %d roads, buildings and the robber" % [board.scene.piece_count(), expected]
	var nodes := _count_nodes(board)
	board.player.committed.emit()
	board.player.committed.emit()
	if board.scene.piece_count() != expected or _count_nodes(board) != nodes:
		return "committing the same view again changed %d nodes to %d" % [nodes, _count_nodes(board)]
	return ""


## Setting `flat_tiles` rebuilds the tiles at once: flat slabs are low, the robber and its target ghost stand on
## them, and switching back restores the mountains. The pieces stay exactly as many.
func _flat_tiles_failure() -> String:
	var board := _bound_board(_fixtures["middle"], SLOT_SIZES[0])[0] as Board3D
	var pieces := board.scene.piece_count()
	var tall := _tallest_tile(board)
	board.flat_tiles = true
	var flat := _tallest_tile(board)
	var robber_height := board.scene.node_of("robber").position.y
	board.flat_tiles = false
	var detailed := _tallest_tile(board)
	var failure := ""
	if flat > HexSlabArt.HEIGHT + 0.03:
		failure = "a flat tile is %.3f high" % flat
	elif detailed < HexSlabArt.HEIGHT + 0.2 or tall != detailed:
		failure = "switching back did not restore the detailed tiles (%.3f, was %.3f)" % [detailed, tall]
	elif not is_equal_approx(robber_height, BoardArt.SURFACE_HEIGHT):
		failure = "the robber stands at %.3f on a flat tile" % robber_height
	elif board.scene.piece_count() != pieces:
		failure = "the style switch changed %d pieces to %d" % [pieces, board.scene.piece_count()]
	return failure


## The top of the highest tile node with its props.
func _tallest_tile(board: Board3D) -> float:
	var highest := 0.0
	for tile in board.scene.tile_nodes():
		for part: MeshInstance3D in [tile, tile.get_node("Props")]:
			highest = maxf(highest, part.position.y + part.mesh.get_aabb().end.y)
	return highest


## The stand of the seat on the move is raised above the others, and every seat has one.
func _stands_failure() -> String:
	var board := _bound_board(_fixtures["middle"], SLOT_SIZES[0])[0] as Board3D
	var view := board.player.shown_view
	for seat in view.players.size():
		var raised := is_equal_approx(board.scene.stand_height(seat), BoardScene.STAND_RAISE)
		if raised != (seat == view.current):
			return "stand of seat %d raised=%s with seat %d on the move" % [seat, raised, view.current]
	return ""


func _count_nodes(node: Node) -> int:
	var total := 1
	for child in node.get_children():
		total += _count_nodes(child)
	return total


func _drag_failure() -> String:
	var bound := _bound_board(_fixtures["setup"], SLOT_SIZES[0])
	var board := bound[0] as Board3D
	var client := bound[1] as SiRecordingClient
	var target := board.targets()[0]
	var point := board.camera_rig.project(Picking.surface_point(target.point))
	var before := board.camera_rig.yaw
	_mouse_button(board, MOUSE_BUTTON_RIGHT, true, point)
	_drag(board, Vector2(40.0, 0.0))
	_mouse_button(board, MOUSE_BUTTON_RIGHT, false, point)
	if is_equal_approx(board.camera_rig.yaw, before):
		return "a right drag did not orbit"
	if not client.sent.is_empty():
		return "a camera drag sent %s" % client.sent[0].to_dict()
	var moved := board.camera_rig.project(Picking.surface_point(target.point))
	_mouse_button(board, MOUSE_BUTTON_LEFT, true, moved)
	if client.sent.size() != 1 or client.sent[0] != target.action:
		return "a left click on the target sent %d actions" % client.sent.size()
	return ""


func _drag(board: Board3D, relative: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.relative = relative
	motion.position = board.size / 2.0
	board._gui_input(motion)


func _mouse_button(board: Board3D, index: MouseButton, pressed: bool, point: Vector2) -> void:
	var button := InputEventMouseButton.new()
	button.button_index = index
	button.pressed = pressed
	button.position = point
	board._gui_input(button)


## A board of `slot` size bound to a state fed from one `GameStarted` message; returns [board, client].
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
	# A fresh setup opens with the deal; these checks look at the finished board.
	board.motion.deal.finish_all()
	return [board, client]


## A Main turn of the middle fixture with exactly `legal` as the legal actions.
func _turn_message(legal: Array) -> Dictionary:
	var message: Dictionary = (_fixtures["middle"] as Dictionary).duplicate(true)
	message["view"]["phase"] = {"type": "Main"}
	message["view"]["current"] = message["seat"]
	message["legal_actions"] = legal
	return message


func _table_controls_failure() -> String:
	var rig := CameraRig.new()
	root.add_child(rig)
	rig.set_viewport_size(Vector2(800.0, 600.0))
	var registry := TableControls.new(rig)
	var near := _control(Vector3(0.0, 0.0, 0.0))
	var close := _control(Vector3(0.1, 0.0, 0.0))
	var far := _control(Vector3(3.0, 0.0, 0.0))
	for control in [near, close, far]:
		registry.add(control)
	var failure := _picking_failure(rig, registry, near, close, far)
	for control in [near, close, far]:
		control.free()
	rig.free()
	return failure


func _control(point: Vector3) -> TableControl:
	var control := TableControl.new()
	control.position = point
	control.pick_radius = 0.3
	root.add_child(control)
	return control


func _picking_failure(rig: CameraRig, registry: TableControls, near: TableControl, close: TableControl, far: TableControl) -> String:
	if registry.pick(rig.project(far.pick_point())) != far:
		return "a control is not picked at its own point"
	if registry.pick(rig.project(near.pick_point())) != near:
		return "the nearest control does not win where two discs overlap"
	if registry.pick(rig.project(close.pick_point())) != close:
		return "the nearer of two overlapping controls is not picked"
	if registry.pick(rig.project(Vector3(-3.0, 0.0, 3.0))) != null:
		return "empty table was picked"
	close.set_hovered(true)
	if registry.pick(rig.project(close.pick_point())) != close:
		return "the hover lift moved the pick point"
	close.enabled = false
	if registry.pick(rig.project(close.pick_point())) != near:
		return "a disabled control was picked"
	far.visible = false
	if registry.clickable().has(far) or registry.pick(rig.project(far.pick_point())) != null:
		return "a hidden control was clickable"
	return ""


## `_bound_board` with the table HUD following the player too, as the game screen binds it.
func _table_board(message: Dictionary) -> Array:
	var bound := _bound_board(message, SLOT_SIZES[0])
	var board := bound[0] as Board3D
	board.table_hud.bind(board.player, SeatNames.new())
	return bound


func _table_clickables_failure() -> String:
	var bound := _table_board(_turn_message([{"type": "EndTurn"}]))
	var board := bound[0] as Board3D
	var client := bound[1] as SiRecordingClient
	await _settle()
	var listed := _labels(board)
	if listed != ["Trade"]:
		return "an own Main turn lists %s, wanted only the trade token on the hand tray (End turn is the button by the dice tray)" % [listed]
	var token := board.table_hud.hand.trade_control
	var point: Vector2 = board.clickables()[0]["screen_point"]
	if not Rect2(Vector2.ZERO, board.size).has_point(point) or board.table_controls.pick(point) != token:
		return "the token's clickable point %s does not pick the token" % point
	if not client.sent.is_empty():
		return "listing the controls sent %d actions" % client.sent.size()
	return await _covered_and_priority_failure()


## A disabled control keeps its caption only together with its (dimmed) token: a visible `Label3D` under a control that
## shows no mesh is an orphan, and the waiting trade token must show a whole dimmed face.
func _orphan_caption(board: Board3D) -> String:
	var token := board.table_hud.hand.trade_control
	if not token.shows_disabled() or _visible_captions(token) != 1:
		return "the disabled trade token shows %d captions and shows_disabled %s, wanted its dimmed face with one caption" % [_visible_captions(token), token.shows_disabled()]
	for node in board.find_children("*", "TableControl", true, false):
		var control := node as TableControl
		if not control.enabled and not control.shows_disabled() and _visible_captions(control) > 0:
			return "disabled control '%s' leaves a caption on the table" % control.label
	return ""


func _visible_captions(control: TableControl) -> int:
	var count := 0
	for node in control.find_children("*", "Label3D", true, false):
		count += 1 if (node as Label3D).is_visible_in_tree() else 0
	return count


func _covered_and_priority_failure() -> String:
	var waiting := _table_board(_turn_message([]))[0] as Board3D
	await _settle()
	if not _labels(waiting).is_empty() or waiting.table_hud.hand.trade_control.enabled:
		return "the trade token on the hand tray is not covered while trading is illegal"
	var orphan := _orphan_caption(waiting)
	if not orphan.is_empty():
		return orphan
	var setup := _table_board(_fixtures["setup"])[0] as Board3D
	await _settle()
	var targets := setup.targets().size()
	if targets == 0 or _labels(setup).size() != targets:
		return "setup lists %d clickables for %d targets" % [_labels(setup).size(), targets]
	return await _armed_priority_failure()


## A discard of 7 with the trade token enabled, at the window shapes a real
## game has: every clickable control lies in the viewport and is the one picked at its own point.
func _window_sizes_failure() -> String:
	for size in [Vector2(1280.0, 720.0), Vector2(1600.0, 900.0), Vector2(1280.0, 1024.0), Vector2(1600.0, 1250.0)]:
		var failure := await _controls_on_screen_failure(size, true)
		if failure.is_empty():
			failure = await _controls_on_screen_failure(size, false)
		if not failure.is_empty():
			return "window %s: %s" % [size, failure]
	return ""


## The same discard in the real `GameScreen` (status cards, turn card, corner buttons, HUD slot) at the window shapes of
## a real game, at normal and instant animation speed: every clickable control lies in the window and is picked there.
func _game_screen_failure() -> String:
	for size in [Vector2(1280.0, 720.0), Vector2(1600.0, 900.0), Vector2(1920.0, 1080.0), Vector2(1280.0, 1024.0), Vector2(1600.0, 1250.0)]:
		for speed in [1.0, 0.0]:
			var failure := await _game_screen_discard_failure(size, speed)
			if not failure.is_empty():
				return "game screen %s speed %s: %s" % [size, speed, failure]
	return ""


## The 3D view renders at the window's physical pixels after any resize (also at the same aspect, where the UI's
## virtual size stays put), and the camera fit follows an aspect change.
## Every listed clickable must still pick itself after a resize.
func _clickables_pick_failure(board: Board3D) -> String:
	var to_local := board.get_global_transform_with_canvas().affine_inverse()
	var listed := board.clickables()
	if listed.is_empty():
		return "no clickables listed"
	for clickable in listed:
		var point: Vector2 = to_local * (clickable["screen_point"] as Vector2)
		if board.table_controls.pick(point) == null and board.target_at(point) == null:
			return "clickable '%s' at %s picks nothing" % [clickable["label"], point]
	return ""


func _render_size_failure() -> String:
	var message := _turn_message([{"type": "EndTurn"}])
	var screen = (load("res://scenes/game.tscn") as PackedScene).instantiate()
	root.size = Vector2i(1600, 900)
	await process_frame
	root.add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.begin(SiServerMessage.from_dict(message) as SiServerMessageGameStarted)
	var board := screen.board_3d() as Board3D
	var failure := ""
	var fit := Rect2()
	var changes := [0]
	var viewport := board.find_children("*", "SubViewport", true, false)[0] as SubViewport
	viewport.size_changed.connect(func() -> void: changes[0] += 1)
	# Fewer samples left stair steps on the hex rims and chips (the "pixelated" table).
	if viewport.msaa_3d < Viewport.MSAA_4X:
		failure = "msaa %d below 4x" % viewport.msaa_3d
	for window in [Vector2i(1600, 900), Vector2i(2560, 1440), Vector2i(1600, 1000), Vector2i(1280, 720), Vector2i(2560, 1440), Vector2i(1600, 900)]:
		if not failure.is_empty():
			break
		changes[0] = 0
		root.size = window
		for _frame in 10:
			await process_frame
		if changes[0] > 2:
			failure = "the render target changed size %d times for one resize to %s" % [changes[0], window]
			break
		failure = _clickables_pick_failure(board)
		if not failure.is_empty():
			failure += " in a window of %s" % window
			break
		if board.render_size() != window:
			failure = "render %s in a window of %s" % [board.render_size(), window]
			break
		if window == Vector2i(1600, 1000) and board.camera_rig.fit_rect == fit:
			failure = "fit rect %s unchanged after an aspect change" % fit
			break
		fit = board.camera_rig.fit_rect
	screen.free()
	root.size = Vector2i(1600, 900)
	return failure


func _game_screen_discard_failure(size: Vector2, speed: float) -> String:
	var message := _turn_message([])
	message["view"]["own"]["hand"] = [4, 3, 1, 2, 2]
	message["view"]["phase"] = {"type": "Discard", "owed": [{"seat": message["seat"], "cards": 7}]}
	message["legal_actions"] = [{"type": "Discard", "resources": [2, 2, 1, 1, 1]}]
	# Untyped: the autoloads the screen names exist only once the script is loaded at run time.
	var screen = (load("res://scenes/game.tscn") as PackedScene).instantiate()
	screen.player.speed_factor = speed
	root.size = Vector2i(size)
	await process_frame
	root.add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.begin(SiServerMessage.from_dict(message) as SiServerMessageGameStarted)
	for _frame in 30:
		await process_frame
	var board := screen.board_3d() as Board3D
	var hand := board.table_hud.hand
	for resource in [SiResource.CLAY, SiResource.CLAY, SiResource.WOOD, SiResource.WOOD, SiResource.SHEEP, SiResource.WHEAT, SiResource.ORE]:
		hand.stack_control(resource).activated.emit()
	for _frame in 5:
		await process_frame
	var failure := ""
	var clickables := board.clickables()
	for clickable in clickables:
		var point: Vector2 = clickable["screen_point"]
		if not failure.is_empty():
			break
		if not Rect2(Vector2.ZERO, screen.size).has_point(point):
			failure = "'%s' stands at %s outside the screen" % [clickable["label"], point]
		elif board.table_controls.pick(point) == null or board.table_controls.pick(point).label != clickable["label"]:
			failure = "'%s' at %s is not the control picked there" % [clickable["label"], point]
	screen.free()
	return failure


func _controls_on_screen_failure(size: Vector2, discarding: bool) -> String:
	var message := _turn_message([{"type": "EndTurn"}, {"type": "BankTrade", "give": [4, 0, 0, 0, 0], "receive": [0, 0, 0, 0, 1]}])
	message["view"]["own"]["hand"] = [4, 3, 1, 2, 2]
	if discarding:
		message["view"]["phase"] = {"type": "Discard", "owed": [{"seat": message["seat"], "cards": 7}]}
		message["legal_actions"] = [{"type": "Discard", "resources": [2, 2, 1, 1, 1]}]
	var bound := _bound_board(message, size)
	var board := bound[0] as Board3D
	board.table_hud.bind(board.player, SeatNames.new())
	# The game screen fits the table into the window right of the status cards and below the status bar.
	var covered := 24.0 + PlayerStatusCard.WIDTH
	board.set_fit_rect(Rect2(Vector2(covered, TableStatusBar.RESERVED_HEIGHT), size - Vector2(covered, TableStatusBar.RESERVED_HEIGHT)))
	await _settle()
	var hand := board.table_hud.hand
	if discarding:
		for resource in [SiResource.CLAY, SiResource.CLAY, SiResource.WOOD, SiResource.WOOD, SiResource.SHEEP, SiResource.WHEAT, SiResource.ORE]:
			hand.stack_control(resource).activated.emit()
		await _settle()
	# The trade token (the discard buttons are on the `DiscardPrompt`).
	var expected := 0 if discarding else 1
	var clickables := board.clickables()
	if clickables.size() < expected:
		return "%d clickables, wanted at least %d" % [clickables.size(), expected]
	for clickable in clickables:
		var point: Vector2 = clickable["screen_point"]
		if not Rect2(Vector2.ZERO, size).has_point(point):
			return "'%s' stands at %s outside the viewport" % [clickable["label"], point]
		var picked := board.table_controls.pick(point)
		if picked == null or picked.label != clickable["label"]:
			return "'%s' at %s is not the control picked there" % [clickable["label"], point]
	return ""


## With a road armed (Main phase, targets shown) a click on a target that lies over the trade token on the hand tray places the road.
func _armed_priority_failure() -> String:
	var message := _turn_message([{"type": "EndTurn"}, {"type": "BuildRoad", "edge": 0}])
	var bound := _bound_board(message, SLOT_SIZES[0])
	var board := bound[0] as Board3D
	var client := bound[1] as SiRecordingClient
	await _settle()
	board.set_target_filter([SiActionBuildRoad])
	var target := board.targets()[0]
	board.table_hud.hand.trade_control.global_position = Picking.surface_point(target.point)
	var point := board.camera_rig.project(Picking.surface_point(target.point))
	_mouse_button(board, MOUSE_BUTTON_LEFT, true, point)
	if client.sent.size() != 1 or not client.sent[0] is SiActionBuildRoad:
		return "an armed road lost the click to the token: %d actions" % client.sent.size()
	return ""


## A own Main turn with a hand of 4 clay and 2 wood, a bank of 3 to 7 cards and 9 development cards left.
func _bank_message(legal: Array) -> Dictionary:
	var message := _turn_message(legal)
	var view: Dictionary = message["view"]
	view["bank"] = [3, 4, 5, 6, 7]
	view["development_cards_left"] = 9
	view["own"]["hand"] = [4, 2, 0, 0, 0]
	view["own"]["bank_rates"] = [4, 4, 4, 4, 4]
	return message


## Clicks the control called `label` at the point `clickables()` lists for it; false when it is not shown.
func _click_label(board: Board3D, label: String) -> bool:
	for entry in board.clickables():
		if entry["label"] == label:
			_mouse_button(board, MOUSE_BUTTON_LEFT, true, entry["screen_point"])
			await _settle()
			return true
	return false


## The bank piles show no count until the mouse is over one, and only that one's.
func _bank_hover_failure() -> String:
	var bound := _table_board(_bank_message([{"type": "EndTurn"}]))
	var board := bound[0] as Board3D
	await _settle()
	var rack := board.table_hud.bank.rack
	for pile in rack.piles:
		if pile.chip.visible:
			return "the count of %s shows with the mouse away" % pile.label
	var target := rack.pile_of(SiResource.VALUES[1])
	board._hover_at(board.table_controls.screen_point(target))
	for pile in rack.piles:
		if pile.chip.visible != (pile == target):
			return "hovering %s shows the chip of %s: %s" % [target.label, pile.label, pile.chip.visible]
	board._hover_at(Vector2(-1.0, -1.0))
	if rack.piles.any(func(pile: BankRack.Pile) -> bool: return pile.chip.visible):
		return "a count stays visible after the mouse left the piles"
	return ""


## The dice tray is on the table in every phase, and while a roll is due the dice glow and a click on them rolls.
func _dice_failure() -> String:
	var waiting := _table_board(_turn_message([]))
	var idle := waiting[0] as Board3D
	await _settle()
	if not _tray_shown(idle):
		return "the dice tray is gone before the first roll"
	if idle.motion.dice.glowing() or _labels(idle).has("Roll dice"):
		return "the dice glow or take clicks while no roll is due"
	var bound := _table_board(_turn_message([{"type": "RollDice"}]))
	var board := bound[0] as Board3D
	var client := bound[1] as SiRecordingClient
	await _settle()
	if not _tray_shown(board) or not board.motion.dice.glowing():
		return "the tray or the glow is missing while a roll is due"
	if not await _click_label(board, "Roll dice") or client.sent.size() != 1 or not client.sent[0] is SiActionRollDice:
		return "clicking the dice did not roll: %s" % [client.sent]
	return ""


func _tray_shown(board: Board3D) -> bool:
	for child in board.motion.dice.get_children():
		if child is MeshInstance3D and (child as MeshInstance3D).mesh == TableArt.dice_tray():
			return (child as MeshInstance3D).is_visible_in_tree()
	return false


func _table_bank_failure() -> String:
	var bound := _table_board(_bank_message([{"type": "EndTurn"}, {"type": "BuyDevelopmentCard"}]))
	var board := bound[0] as Board3D
	var client := bound[1] as SiRecordingClient
	await _settle()
	var bank := board.table_hud.bank
	var anchors := BankAnchors.new(board.camera_rig)
	var counts: Array[int] = [3, 4, 5, 6, 7]
	for index in SiResource.VALUES.size():
		var pile := bank.rack.pile_of(SiResource.VALUES[index])
		if pile.cards.size() != counts[index] or pile.count_label.text != str(counts[index]):
			return "the %s pile holds %d cards, the bank has %d" % [SiResource.VALUES[index], pile.cards.size(), counts[index]]
		var foot := bank.rack.to_global(BankArt.pile_point(index))
		if foot.distance_to(anchors.bank_pile(SiResource.VALUES[index])) > 0.001:
			return "the anchor of the %s pile is not where the pile stands" % SiResource.VALUES[index]
	if bank.rack.pile_of("").cards.size() != 9:
		return "the dev deck holds %d cards, the view says 9" % bank.rack.pile_of("").cards.size()
	if bank.rack.to_global(BankArt.pile_point(5)).distance_to(anchors.dev_deck()) > 0.001:
		return "the dev deck anchor is not where the deck stands"
	if not await _click_label(board, "Development deck") or client.sent.size() != 1 or not client.sent[0] is SiActionBuyDevelopmentCard:
		return "clicking the dev deck did not buy a card"
	return ""


## The trade panel builds offers from clicks on the hand tray stacks and the bank piles, and its tile and button send exactly them.
func _table_trade_failure() -> String:
	var legal := [{"type": "EndTurn"}, {"type": "BankTrade", "give": [4, 0, 0, 0, 0], "receive": [0, 0, 0, 0, 1]}]
	var bound := _table_board(_bank_message(legal))
	var board := bound[0] as Board3D
	var client := bound[1] as SiRecordingClient
	await _settle()
	if not await _click_label(board, "Trade") or not board.trade_panel._frame.visible:
		return "the trade token on the hand tray did not open the trade panel"
	for click in 4:
		await _click_label(board, SiResource.CLAY)
	await _click_label(board, "Bank %s" % SiResource.ORE)
	if board.trade_panel.give != [4, 0, 0, 0, 0] or board.trade_panel.receive != [0, 0, 0, 0, 1]:
		return "the mat holds give %s, get %s" % [board.trade_panel.give, board.trade_panel.receive]
	board.trade_panel._bank_tile.pressed.emit()
	if client.sent.size() != 1 or not client.sent[0] is SiActionBankTrade:
		return "the bank tile's trade was not sent"
	var trade := client.sent[0] as SiActionBankTrade
	if trade.give != [4, 0, 0, 0, 0] or trade.receive != [0, 0, 0, 0, 1]:
		return "the bank trade is %s for %s" % [trade.give, trade.receive]
	return await _offer_failure()


func _offer_failure() -> String:
	var bound := _table_board(_bank_message([{"type": "EndTurn"}]))
	var board := bound[0] as Board3D
	var client := bound[1] as SiRecordingClient
	await _settle()
	await _click_label(board, "Trade")
	await _click_label(board, SiResource.CLAY)
	await _click_label(board, SiResource.CLAY)
	await _click_label(board, SiResource.WOOD)
	board.trade_panel._give_slots[1].removed.emit()
	await _click_label(board, "Bank %s" % SiResource.WHEAT)
	board.trade_panel._primary.pressed.emit()
	if client.sent.size() != 1 or not client.sent[0] is SiActionOfferTrade:
		return "the panel's offer was not sent"
	var offer := client.sent[0] as SiActionOfferTrade
	if offer.give != [2, 0, 0, 0, 0] or offer.receive != [0, 0, 0, 1, 0] or offer.to != null:
		return "the offer is give %s, get %s, to %s" % [offer.give, offer.receive, offer.to]
	return ""


## Monopoly and year of plenty are picked on the bank piles, a robbery by the button at the victim's seat.
func _table_picks_failure() -> String:
	var legal: Array = [{"type": "EndTurn"}]
	for resource in SiResource.VALUES:
		legal.append({"type": "PlayMonopoly", "resource": resource})
	legal.append({"type": "PlayYearOfPlenty", "first": SiResource.CLAY, "second": SiResource.ORE})
	legal.append({"type": "PlayYearOfPlenty", "first": SiResource.WOOD, "second": SiResource.WOOD})
	var bound := _table_board(_bank_message(legal))
	var board := bound[0] as Board3D
	var client := bound[1] as SiRecordingClient
	await _settle()
	board.table_hud.bank.begin_pick(SiActionPlayMonopoly)
	if not _acts(board, "Bank %s" % SiResource.WHEAT):
		return "the pile that completes a monopoly pick is listed as a local click"
	await _click_label(board, "Bank %s" % SiResource.WHEAT)
	if client.sent.size() != 1 or not client.sent[0] is SiActionPlayMonopoly or (client.sent[0] as SiActionPlayMonopoly).resource != SiResource.WHEAT:
		return "the monopoly pick on the wheat pile sent %s" % [client.sent]
	await _settle()
	var plenty := _table_board(_bank_message(legal))
	var plenty_board := plenty[0] as Board3D
	await _settle()
	plenty_board.table_hud.bank.begin_pick(SiActionPlayYearOfPlenty)
	var offered := _labels(plenty_board).filter(func(label: String) -> bool: return label.begins_with("Bank "))
	if offered != ["Bank %s" % SiResource.CLAY, "Bank %s" % SiResource.WOOD]:
		return "the first year of plenty pick offers %s, wanted clay and wood" % [offered]
	if _acts(plenty_board, "Bank %s" % SiResource.CLAY):
		return "the first year of plenty pick is listed as sending an action"
	await _click_label(plenty_board, "Bank %s" % SiResource.CLAY)
	if (plenty[1] as SiRecordingClient).sent.size() != 0 or _labels(plenty_board).filter(func(label: String) -> bool: return label.begins_with("Bank ")) != ["Bank %s" % SiResource.ORE]:
		return "the second year of plenty pick does not offer only ore after clay"
	await _click_label(plenty_board, "Bank %s" % SiResource.ORE)
	if (plenty[1] as SiRecordingClient).sent.size() != 1 or not (plenty[1] as SiRecordingClient).sent[0] is SiActionPlayYearOfPlenty:
		return "the two year of plenty picks sent nothing"
	return ""


func _acts(board: Board3D, label: String) -> bool:
	for entry in board.clickables():
		if entry["label"] == label:
			return entry["sends"]
	return false


func _labels(board: Board3D) -> Array[String]:
	var labels: Array[String] = []
	for entry in board.clickables():
		# The menu buttons are always there; table_menus_test.gd covers them.
		if not entry["label"] in ["Ledger", "Settings", "Results"]:
			labels.append(entry["label"])
	return labels


func _table_plate_failure() -> String:
	var plate := TableText.plate("Bank", 0.12)
	var label := plate.get_child(1) as Label3D
	var board := plate.get_child(0) as MeshInstance3D
	var triangles: int = (board.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
	var failure := ""
	if label == null or label.text != "Bank" or not is_equal_approx(label.pixel_size * TableText.FONT_SIZE, 0.12):
		failure = "the plate has no label of its text and size"
	elif triangles > 150:
		failure = "the plate has %d triangles, budget 150" % triangles
	plate.free()
	return failure


## Two frames: the first lets the deferred refresh of the table HUD run, the second shows its result.
func _settle() -> void:
	await process_frame
	await process_frame
