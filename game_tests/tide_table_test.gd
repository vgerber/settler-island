extends SceneTree
## Runs inside a copy of the game project (game): the Tide and Watchfires table from the fixtures godot.rs writes.
## Every piece of the mode renders (watchfires of each rank lit and dark in every seat colour, walls, landmarks, the
## Pedlar, the lying robber, the event die, the commodity and progress cards in the hand and the bank); the tide gauge
## stands in view and clear of the stations, the bank, the hand, the tray and the land at 3 to 6 seats; a watchfire
## reads at the six-seat zoom; every board-picked action of the mode is sent by mouse clicks on its targets; a
## classic table shows none of it.
## Usage: godot --headless --path <copy of game> -s tide_table_test.gd -- <fixtures.json>

## The board slot at 1600x900 and 1280x720.
const SLOT_SIZES: Array[Vector2] = [Vector2(1260.0, 676.0), Vector2(1008.0, 541.0)]
const VIEW_MARGIN := 4.0
## A torch, the smallest watchfire, stands at least this share of a settlement's height on screen at six seats.
const MIN_TORCH_SHARE := 0.85
const TOKEN_HALF := Vector2(0.45, 0.45)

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
	var failure := ""
	for check: Callable in [_pieces_failure, _gauge_failure, _buttons_clear_failure, _watchfire_size_failure, _motion_failure, _picks_failure, _empty_shelf_failure, _classic_failure]:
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
		SiTestSupport.finish(self, 0, "TIDE_TABLE_OK")
	else:
		SiTestSupport.finish(self, 1, "TIDE_TABLE_FAILED %s" % failure)
	return true


## The middle fixture of `seats` with a watchfire of every rank, lit and dark, for every seat on free corners, a wall
## and a landmark on cities, the Pedlar on a tile, a calm sea at gauge 4 and commodities and progress cards in hand.
static func dressed(fixture: Dictionary) -> Dictionary:
	var message: Dictionary = fixture.duplicate(true)
	var view: Dictionary = message["view"]
	var board: Dictionary = view["board"]
	var seats: int = view["players"].size()
	var free: Array[int] = []
	var cities: Array[int] = []
	for corner in board["buildings"].size():
		var building: Variant = board["buildings"][corner]
		if building == null:
			free.append(corner)
		elif cities.size() < 2:
			building["kind"] = "City"
			cities.append(corner)
	var watchfires: Array = []
	watchfires.resize(board["buildings"].size())
	var walls: Array = []
	walls.resize(board["buildings"].size())
	walls.fill(false)
	var index := 0
	for seat in seats:
		for rank in [1, 2, 3]:
			for lit in [true, false]:
				watchfires[free[index]] = {"seat": seat, "rank": rank, "lit": lit, "ready": lit}
				index += 1
	walls[cities[0]] = true
	board["watchfires"] = watchfires
	board["walls"] = walls
	var tide: Dictionary = view["tide"]
	tide["gauge"] = 4
	tide["calm"] = true
	tide["landmarks"] = [{"seat": board["buildings"][cities[1]]["seat"], "corner": cities[1]}, null, null]
	tide["pedlar"] = {"seat": 0, "tile": 3}
	view["own"]["commodities"] = [2, 1, 3]
	view["own"]["progress_cards"] = ["Muster", "DeepSeam", "Pedlar", "Pedlar"]
	return message


func _pieces_failure() -> String:
	for seats in ["3", "4", "5", "6"]:
		var message := dressed(_fixtures["middle"][seats])
		var board := await _board(message, SLOT_SIZES[1])
		var view: Dictionary = message["view"]
		var watchfires: Array = view["board"]["watchfires"]
		for corner in watchfires.size():
			if watchfires[corner] == null:
				continue
			var node := board.scene.node_of("f%d" % corner)
			if node == null or node.get_child_count() < 2:
				return "%s seats: no watchfire at corner %d" % [seats, corner]
			var seat_part := node.get_child(0) as MeshInstance3D
			if seat_part.material_override != ClayMaterials.piece(int(watchfires[corner]["seat"])):
				return "%s seats: the watchfire at %d is not in its seat's colour" % [seats, corner]
		var city: int = view["tide"]["landmarks"][0]["corner"]
		for key in ["w%d" % (view["board"]["walls"] as Array).find(true), "m0", "pedlar"]:
			if board.scene.node_of(key) == null:
				return "%s seats: no %s" % [seats, key]
		if board.scene.node_of("c%d" % city).position.y <= BoardArt.SURFACE_HEIGHT:
			return "%s seats: the landmark city does not stand on its plinth" % seats
		if board.scene.node_of("robber").get_node_or_null("Lying") == null:
			return "%s seats: the robber stands during a calm sea" % seats
		if board.motion.tide.shown_gauge() != 4:
			return "%s seats: the gauge shows %d" % [seats, board.motion.tide.shown_gauge()]
		var failure := _hand_failure(board)
		if not failure.is_empty():
			return "%s seats: %s" % [seats, failure]
	return ""


## The shelf carries the three commodity stacks, the progress cards are fanned and the bank keeps the tide rows.
func _hand_failure(board: Board3D) -> String:
	var hand := board.table_hud.hand
	var shelf := hand.get_node("CommodityShelf") as Node3D
	if not shelf.visible:
		return "the commodity shelf is hidden"
	var counts: Array[int] = []
	for stack in ["Sailcloth", "Ironware", "Resin"]:
		counts.append(shelf.get_node("Stack%s" % stack).get_child_count())
	if counts != [1, 3, 2]:
		return "the shelf shows %s commodity cards (sailcloth, ironware, resin)" % [counts]
	for card in ["Muster", "DeepSeam", "Pedlar"]:
		var control := hand.progress_control(card)
		if control == null or not control.visible:
			return "the progress card %s is not in the hand" % card
	if hand.held().size() != 8 or hand.held().slice(5) != [2, 1, 3]:
		return "the discard counts are %s, not the resources then the commodities" % [hand.held()]
	if hand.progress_control("Pedlar").visual.get_child_count() != 2:
		return "the pair of Pedlar cards is not stacked"
	var rack := board.table_hud.bank.rack
	for heap in rack.tide_heaps:
		if not heap.is_visible_in_tree() or heap.get_child_count() == 0:
			return "the bank's %s is empty or hidden" % heap.name
	return ""


## The gauge stands in view and clear of every station part, the bank, hand and supply, the tray and the land.
func _gauge_failure() -> String:
	for seats in ["3", "4", "5", "6"]:
		for slot in SLOT_SIZES:
			var board := await _board(_fixtures["middle"][seats], slot)
			var rect := board.motion.tide.footprint()
			if not rect.has_area():
				return "%s seats at %s: no gauge" % [seats, slot]
			var gauge := _rect_polygon(rect)
			var failure := _clear_failure(board, gauge, int(seats))
			if not failure.is_empty():
				return "%s seats at %s: the gauge %s" % [seats, slot, failure]
			# A fixture standing on the gauge's spot pushes it elsewhere.
			var fixtures: Array[Rect2] = [rect]
			board.motion.keep_tray_clear(fixtures, Rect2())
			if board.motion.tide.footprint().intersects(rect):
				return "%s seats at %s: the gauge stays on a fixture" % [seats, slot]
	return ""


## The Tracks, Cards and piece buttons, docked as the game docks them with every piece action legal, stay inside the window
## and clear of the bank, the hand, the supply and the turn button on the screen, at 3 to 6 seats and both window sizes.
func _buttons_clear_failure() -> String:
	var windows: Array[Vector2i] = [Vector2i(1600, 900), Vector2i(1280, 720)]
	for seats in ["3", "4", "5", "6"]:
		for index in SLOT_SIZES.size():
			# The board fills the window and its island fits the area the status bar and the cards leave free.
			var board := await _board(_fixtures["middle"][seats], Vector2(windows[index]))
			var covered := Vector2(12.0 * 2.0 + PlayerStatusCard.WIDTH, TableStatusBar.RESERVED_HEIGHT)
			board.set_fit_rect(Rect2(covered, Vector2(windows[index]) - covered))
			await process_frame
			await process_frame
			# A viewport of the window's size, as the root's own size does not follow in a headless run.
			var window := SubViewport.new()
			window.size = windows[index]
			root.add_child(window)
			var buttons := TideButtons.new()
			window.add_child(buttons)
			buttons.bind(board.player)
			for button in buttons._piece_buttons:
				button.visible = true
			buttons._pieces.visible = true
			buttons.reset_size()
			var tray := board.tray_front_pixel() + board.position
			buttons.dock(tray, board.fixture_pixels(board.position))
			await process_frame
			var failure := _buttons_failure(board, buttons, tray, buttons.get_viewport_rect())
			window.free()
			root.size = Vector2i(1600, 900)
			if not failure.is_empty():
				return "%s seats at %s: %s" % [seats, windows[index], failure]
	return ""


func _buttons_failure(board: Board3D, buttons: TideButtons, tray: Vector2, window: Rect2) -> String:
	var column := Rect2(buttons.position, buttons.get_combined_minimum_size())
	if not window.encloses(column):
		return "the buttons %s leave the window" % column
	var turn := Rect2(tray + Vector2(-TableTurnButton.ROLL_SIZE.x / 2.0, TableTurnButton.GAP), TableTurnButton.ROLL_SIZE)
	if column.intersects(turn):
		return "the buttons %s cover the turn button %s" % [column, turn]
	var screen := _rect_polygon(column)
	for footprint in board._anchors.footprints():
		var corners := PackedVector2Array()
		for corner in _rect_polygon(footprint):
			corners.append(board.camera_rig.project(Vector3(corner.x, 0.0, corner.y)) + board.position)
		if _overlap(screen, Geometry2D.convex_hull(corners)):
			return "the buttons %s cover the bank, hand or supply (%s) tray %s window %s" % [column, corners, tray, window]
	return ""


func _clear_failure(board: Board3D, gauge: PackedVector2Array, seats: int) -> String:
	var view := Rect2(Vector2.ZERO, board.size).grow(-VIEW_MARGIN)
	for corner in gauge:
		if not view.has_point(board.camera_rig.project(Vector3(corner.x, 0.0, corner.y))):
			return "is out of view at %s" % corner
	var anchors := board.seat_anchors
	for seat in seats:
		if seat == board.scene.own_seat:
			continue
		var stand_half := Vector2(TableArt.STAND_HALF_WIDTH, TableArt.STAND_HALF_DEPTH)
		var rack_half := Vector2(OwnSideArt.RACK_HALF_WIDTH, OwnSideArt.RACK_HALF_DEPTH)
		var token := anchors.plate_origin(seat) + SeatStationArt.PLATE_OFFSET * SeatAnchors.PLATE_SCALE
		var parts := {
			"stand": _box(anchors.ground_frame(seat), stand_half), "rack": _box(anchors.rack(seat), rack_half),
			"token": _rect_polygon(Rect2(Vector2(token.x, token.z) - TOKEN_HALF, TOKEN_HALF * 2.0)),
		}
		for part: String in parts:
			if _overlap(gauge, parts[part]):
				return "overlaps the %s of seat %d" % [part, seat]
	for footprint in board._anchors.footprints():
		if _overlap(gauge, _rect_polygon(footprint)):
			return "overlaps the bank, hand or supply"
	var tray := board.motion._layout.tray_center()
	var tray_rect := TableLayout.tray_footprint(Vector2(tray.x, tray.z))
	if _overlap(gauge, _rect_polygon(Rect2(tray_rect.position, tray_rect.size + Vector2(0.0, TableLayout.BUTTON_DEPTH)))):
		return "overlaps the dice tray"
	for index in board.geometry.tile_centers.size():
		if not board.geometry.sea[index] and _overlap(gauge, _rect_polygon(Rect2(board.geometry.tile_centers[index] - TableLayout.HEX_HALF, TableLayout.HEX_HALF * 2.0))):
			return "stands on land tile %d" % index
	return ""


## The smallest watchfire, a torch, stands about as tall as a settlement on screen at the six-seat default zoom in
## 1280x720, so its silhouette reads where the pieces are smallest.
func _watchfire_size_failure() -> String:
	var message := dressed(_fixtures["middle"]["6"])
	var board := await _board(message, SLOT_SIZES[1])
	var smallest := INF
	var watchfires: Array = message["view"]["board"]["watchfires"]
	for corner in watchfires.size():
		if watchfires[corner] == null or int(watchfires[corner]["rank"]) != 1:
			continue
		var node := board.scene.node_of("f%d" % corner)
		var foot := board.camera_rig.project(node.global_position)
		var parts := TideArt.watchfire(1, watchfires[corner]["lit"])
		var height := maxf((parts["seat"] as Mesh).get_aabb().end.y, (parts["trim"] as Mesh).get_aabb().end.y)
		var top := board.camera_rig.project(node.global_transform * Vector3(0.0, height, 0.0))
		smallest = minf(smallest, foot.distance_to(top))
	var house := Vector3(board.geometry.corner_points[0].x, BoardArt.SURFACE_HEIGHT, board.geometry.corner_points[0].y)
	var settlement := board.camera_rig.project(house).distance_to(board.camera_rig.project(house + Vector3(0.0, PieceArt.settlement().get_aabb().end.y, 0.0)))
	print("six seats at 1280x720: torch %.1f px, settlement %.1f px" % [smallest, settlement])
	return "" if smallest >= settlement * MIN_TORCH_SHARE else "a torch stands %.1f px tall at six seats, a settlement %.1f px" % [smallest, settlement]


## Every tide event animates without an error, the gauge and the event die show its outcome, and `finish_all` leaves
## no ghost behind.
func _motion_failure() -> String:
	var message := dressed(_fixtures["middle"]["4"])
	var board := await _board(message, SLOT_SIZES[1])
	var view: Dictionary = message["view"]
	var watchfires: Array = view["board"]["watchfires"]
	var fire := watchfires.find_custom(func(entry: Variant) -> bool: return entry != null)
	var empty := watchfires.find_custom(func(entry: Variant) -> bool: return entry == null)
	var city: int = view["tide"]["landmarks"][0]["corner"]
	var events: Array[Dictionary] = [
		{"type": "WatchfireBuilt", "seat": 0, "corner": empty}, {"type": "WatchfireRaised", "seat": 0, "corner": fire, "rank": 2},
		{"type": "WatchfireLit", "seat": 0, "corner": fire}, {"type": "WatchfireMoved", "seat": 0, "from": fire, "to": empty},
		{"type": "WatchfireDisplaced", "seat": 0, "from": fire, "to": empty}, {"type": "WatchfireDisplaced", "seat": 0, "from": fire},
		{"type": "WatchfiresDarkened"}, {"type": "WallBuilt", "seat": 0, "corner": city},
		{"type": "LandmarkChanged", "track": "Foundry", "seat": 0, "corner": city}, {"type": "CityFlooded", "seat": 0, "corner": city, "removed": false},
		{"type": "PedlarMoved", "seat": 0, "tile": 5, "from": 3}, {"type": "TrackRaised", "seat": 1, "track": "Harbour", "level": 2},
		{"type": "ProgressCardDrawn", "seat": board.player.seat, "track": "Foundry", "card": "DeepSeam"},
		{"type": "ProgressCardDrawn", "seat": (board.player.seat + 1) % 4, "track": "Harbour"},
		{"type": "TideRose", "gauge": 5}, {"type": "EventDieRolled", "seat": 0, "face": "Lamplighters"},
	]
	for entry in events:
		var event := SiEvent.from_dict(entry)
		if event == null:
			return "the event %s does not decode" % entry
		board.motion.tide_pieces.on_event(event)
		board.motion.tide.on_event(event)
		if event is SiEventEventDieRolled:
			board.motion.dice.roll_event_die(event, true)
	if board.motion.tide_pieces.ghost_count() == 0:
		return "no tide event made a ghost"
	board.motion.finish_all()
	if board.motion.tide_pieces.ghost_count() != 0:
		return "%d ghosts stayed after finish_all" % board.motion.tide_pieces.ghost_count()
	if board.motion.tide.shown_gauge() != 5:
		return "the gauge shows %d after the tide rose to 5" % board.motion.tide.shown_gauge()
	if board.motion.dice.event_face() != SiDieFace.LAMPLIGHTERS:
		return "the event die shows %s" % board.motion.dice.event_face()
	return ""


## Every board-picked action of the mode goes out by clicks on its targets; the first legal one of each is taken.
func _picks_failure() -> String:
	var offers: Dictionary = _fixtures["offers"]
	var scripts := {
		"BuildWatchfire": SiActionBuildWatchfire, "RaiseWatchfire": SiActionRaiseWatchfire, "LightWatchfire": SiActionLightWatchfire,
		"MoveWatchfire": SiActionMoveWatchfire, "ChaseRobber": SiActionChaseRobber, "BuildWall": SiActionBuildWall,
		"PlaceLandmark": SiActionPlaceLandmark, "FloodCity": SiActionFloodCity, "PlayProgress": SiActionPlayProgress,
	}
	for kind: String in offers:
		var pair := await _bound(offers[kind], SLOT_SIZES[0])
		var board: Board3D = pair[0]
		var client: SiRecordingClient = pair[1]
		var script: Script = scripts[kind]
		var legal := board.player.legal_of(script)
		var filter: Array[Script] = [script]
		board.set_target_filter(filter if board.player.shown_view.phase is SiPhaseMain else BoardTarget.all_scripts)
		var failure := _progress_pick_failure(board, legal) if script == SiActionPlayProgress else _click_through(board, client, legal)
		if not failure.is_empty():
			return "%s: %s" % [kind, failure]
	return ""


## A progress card's board step as the HUD asks it: the first targets of the card's legal plays are marked, a click on
## one hands that target back, and the end of the pick drops the marks.
func _progress_pick_failure(board: Board3D, legal: Array[SiAction]) -> String:
	var card := ""
	var options: Array[SiProgressTarget] = []
	for action in legal:
		var play := action as SiActionPlayProgress
		if play.targets.is_empty() or SteppedPicks.step_of_target(play.targets[0]).is_empty() or (not card.is_empty() and play.card != card):
			continue
		card = play.card
		options.append(play.targets[0])
	if options.is_empty():
		return "no board target among %d plays" % legal.size()
	var chosen: Array[SiProgressTarget] = []
	board.progress_target_chosen.connect(func(target: SiProgressTarget) -> void: chosen.append(target))
	board.show_progress_options(card, options)
	if board.targets().size() != _distinct(options):
		return "%d targets marked for %d options" % [board.targets().size(), _distinct(options)]
	_hover_all(board)
	var target: BoardTarget = board.targets()[0]
	board._click(board.camera_rig.project(Picking.surface_point(target.point)))
	if chosen.size() != 1 or JSON.stringify(chosen[0].to_dict()) != JSON.stringify(target.progress_target.to_dict()):
		return "the click chose %s" % [chosen]
	board.end_progress_pick()
	return "" if board.targets().all(func(other: BoardTarget) -> bool: return other.progress_target == null) else "the marks stayed after the pick ended"


## Hovering a target draws its ghost; a tile target of the mode (chasing the robber, a card's tile) must have one too.
func _hover_all(board: Board3D) -> void:
	for target in board.targets():
		board.markers.show_hover(target, board.player.seat)
	board.markers.show_hover(null, board.player.seat)


static func _distinct(options: Array[SiProgressTarget]) -> int:
	var keys := {}
	for option in options:
		keys[JSON.stringify(option.to_dict())] = true
	return keys.size()


## Clicks the first target of each step until an action goes out; it has to be one of `legal`.
func _click_through(board: Board3D, client: SiRecordingClient, legal: Array[SiAction]) -> String:
	_hover_all(board)
	for click in 4:
		var targets := board.targets().filter(func(target: BoardTarget) -> bool: return board.picked_steps().is_empty() or target.step != board.picked_steps()[-1])
		if targets.is_empty():
			return "no target after %d clicks" % click
		var target: BoardTarget = targets[0]
		var pixel := board.camera_rig.project(Picking.surface_point(target.point))
		if board.target_at(pixel) != target:
			return "the target at %s does not pick itself" % target.point
		board._click(pixel)
		if client.sent.is_empty():
			continue
		var sent := JSON.stringify(client.sent[-1].to_dict())
		for action in legal:
			if JSON.stringify(action.to_dict()) == sent:
				return ""
		return "sent %s, which is not legal" % sent
	return "nothing sent after 4 clicks"


## With no commodity in hand the back shelf stays away instead of showing an empty dark ledge; the first commodity brings it.
func _empty_shelf_failure() -> String:
	var message := dressed(_fixtures["middle"]["4"])
	message["view"]["own"]["commodities"] = [0, 0, 0]
	var board := await _board(message, SLOT_SIZES[1])
	if (board.table_hud.hand.get_node("CommodityShelf") as Node3D).visible:
		return "the empty commodity shelf is shown"
	message["view"]["own"]["commodities"] = [0, 1, 0]
	board = await _board(message, SLOT_SIZES[1])
	if not (board.table_hud.hand.get_node("CommodityShelf") as Node3D).visible:
		return "a commodity in hand does not bring the shelf"
	return ""


## A classic table keeps its look: no tide piece, no gauge, two dice where they always lay, no shelf, no tide rows.
func _classic_failure() -> String:
	var board := await _board(_fixtures["classic"], SLOT_SIZES[1])
	for key: String in board.scene._shown.keys():
		if TidePieces.is_tide_key(key):
			return "classic shows the tide piece %s" % key
	if board.motion.tide.footprint().has_area():
		return "classic shows the tide gauge"
	if board.scene.node_of("robber").get_node_or_null("Lying") != null:
		return "the classic robber lies down"
	var layout := board.motion._layout
	if not layout.dice_rest(0).is_equal_approx(layout.tray_center() + Vector3(-0.5 * TableLayout.DIE_SPACING, TableArt.TRAY_FLOOR + DieArt.HALF, 0.0)):
		return "the classic dice moved"
	if board.motion.dice._count != 2:
		return "the classic tray holds %d dice" % board.motion.dice._count
	if (board.table_hud.hand.get_node("CommodityShelf") as Node3D).visible:
		return "classic shows the commodity shelf"
	if board.table_hud.bank.rack.tide_heaps[0].is_visible_in_tree():
		return "classic shows the tide rows of the bank"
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
	return (await _bound(message, slot_size))[0]


func _bound(message: Dictionary, slot_size: Vector2) -> Array:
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
	board.motion.deal.finish_all()
	for _frame in 3:
		await process_frame
	return [board, client]
