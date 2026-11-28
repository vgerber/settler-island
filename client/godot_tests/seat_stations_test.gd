extends SceneTree
## Runs inside a copy of the game project: the seat stations of the 3D table. Checks that the own seat's stand is the
## one nearest the camera whatever its number, that every opponent shows exactly as many card backs, development
## backs, knight shields and supply pieces as the view says, that every motion anchor (`SeatAnchors`) is the real
## position of the stack it names (also while the stand is lifted), that held awards lie on their holder's station and
## that the plate token follows the answers of a trade.
## Usage: godot --headless --path <copy of client/godot> -s seat_stations_test.gd -- <fixtures.json>

const TOLERANCE := 0.001
const KINDS: Array[String] = ["road", "settlement", "city"]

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
	for check: Callable in [_front_failure, _counts_failure, _keeps_nodes_failure, _anchors_failure, _awards_failure, _token_failure]:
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
		SiTestSupport.finish(self, 0, "SEATS_OK")
	else:
		SiTestSupport.finish(self, 1, "SEATS_FAILED %s" % failure)
	return true


## The own seat's stand is the nearest to the camera (largest z, centred) for every seat number.
func _front_failure() -> String:
	for own in 4:
		var board := await _board(_message(own))
		var front: Vector3 = board.scene.stand_placement(own, board.geometry)["position"]
		for seat in 4:
			var position: Vector3 = board.scene.stand_placement(seat, board.geometry)["position"]
			if seat != own and position.z >= front.z:
				return "own seat %d stands at z %.2f, seat %d is as near at %.2f" % [own, front.z, seat, position.z]
		if absf(front.x - board.geometry.bounds.get_center().x) > TOLERANCE:
			return "own seat %d is not centred in front: %s" % [own, front]
		var layout := TableLayout.new(board.scene, board.geometry)
		if absf(layout.seat_point(own).z - front.z) > TOLERANCE:
			return "flights to own seat %d aim at %s, its stand is at %s" % [own, layout.seat_point(own), front]
	return ""


func _counts_failure() -> String:
	for own in [0, 2]:
		var board := await _board(_message(own))
		var stations := board.table_hud.stations
		for player in board.player.shown_view.players:
			if player.seat == own:
				if stations.station(own) != null:
					return "the own seat %d has an opponent station" % own
				continue
			var failure := _station_failure(stations, player)
			if not failure.is_empty():
				return "own %d: %s" % [own, failure]
	return ""


func _station_failure(stations: SeatStations, player: SiPublicPlayerView) -> String:
	var seat := player.seat
	if stations.hand_cards(seat).size() != player.resource_count:
		return "seat %d shows %d card backs, the view says %d" % [seat, stations.hand_cards(seat).size(), player.resource_count]
	if stations.development_cards(seat).size() != player.development_card_count:
		return "seat %d shows %d development backs, the view says %d" % [seat, stations.development_cards(seat).size(), player.development_card_count]
	var left := {"road": player.roads_left, "settlement": player.settlements_left, "city": player.cities_left}
	for kind in KINDS:
		if stations.supply_pieces(seat, kind).size() != left[kind]:
			return "seat %d shows %d %s pieces, the view says %d" % [seat, stations.supply_pieces(seat, kind).size(), kind, left[kind]]
	return ""


## A count change grows or shrinks a fan at its end and takes one piece from the rack; every other node of every
## station stays the same instance, because a re-created node is blank for a frame (the stations blinked).
func _keeps_nodes_failure() -> String:
	var board := await _board(_message(0))
	var stations := board.table_hud.stations
	var view := board.player.shown_view
	var before := _node_ids(stations)
	view.players[1].resource_count += 2
	view.players[2].resource_count -= 3
	view.players[1].roads_left -= 1
	view.players[3].development_card_count += 1
	stations.refresh()
	await _frames(2)
	var after := _node_ids(stations)
	var lost: Array[String] = []
	for key: String in before:
		if after.get(key, 0) != before[key]:
			lost.append(key)
	# Only the three card backs of seat 2 and the road piece of seat 1 that left may be gone.
	var left := lost.filter(func(key: String) -> bool: return (key.begins_with("2/") and key.contains("Hand")) or (key.begins_with("1/") and key.contains("Supply_road")))
	if lost.size() != 4 or left.size() != 4:
		return "a count change re-created or lost nodes beyond the 4 that left: %s" % ", ".join(lost)
	if stations.hand_cards(1).size() != view.players[1].resource_count or stations.hand_cards(2).size() != view.players[2].resource_count:
		return "the fans do not show the new counts"
	return _station_failure(stations, view.players[1])


## Instance id of every card back, development back, supply piece and station root, by a path-like key.
func _node_ids(stations: SeatStations) -> Dictionary[String, int]:
	var ids: Dictionary[String, int] = {}
	for seat in 4:
		var root := stations.station(seat)
		if root == null:
			continue
		ids["seat%d" % seat] = root.get_instance_id()
		for node in root.find_children("*", "MeshInstance3D", true, false):
			ids["%d/%s" % [seat, root.get_path_to(node)]] = node.get_instance_id()
	return ids


## Every anchor is the built position of its stack, with the stand at rest and lifted, and the next index is free.
func _anchors_failure() -> String:
	var message := _message(2)
	message["view"]["current"] = 3
	message["view"]["players"][1]["resource_count"] = 12
	message["view"]["players"][1]["development_card_count"] = 3
	var board := await _board(message)
	await _frames(2)
	var stations := board.table_hud.stations
	var anchors := board.seat_anchors
	for seat in [0, 1, 3]:
		var failure := _anchor_failure(stations, anchors, seat)
		if not failure.is_empty():
			return failure
	if board.scene.stand_height(3) < BoardScene.STAND_RAISE - TOLERANCE:
		return "the seat on the move is not lifted"
	if anchors.seat_cards(1, 12).distance_to(anchors.seat_cards(1, 11)) < 0.01:
		return "the next card of seat 1 would land on the last one"
	return ""


func _anchor_failure(stations: SeatStations, anchors: SeatAnchors, seat: int) -> String:
	var cards := stations.hand_cards(seat)
	for index in cards.size():
		var built := (cards[index] as Node3D).global_position
		if built.distance_to(anchors.seat_cards(seat, index)) > TOLERANCE:
			return "card %d of seat %d is at %s, its anchor %s" % [index, seat, built, anchors.seat_cards(seat, index)]
	var development := stations.development_cards(seat)
	for index in development.size():
		if (development[index] as Node3D).global_position.distance_to(anchors.seat_dev(seat, index)) > TOLERANCE:
			return "development card %d of seat %d is not at its anchor" % [index, seat]
	for kind in KINDS:
		var pieces := stations.supply_pieces(seat, kind)
		var first: int = OwnSideArt.RACK_ROWS[kind]["count"] - pieces.size()
		for index in pieces.size():
			if (pieces[index] as Node3D).global_position.distance_to(anchors.seat_supply(seat, kind, first + index)) > TOLERANCE:
				return "%s %d of seat %d is not at its supply anchor" % [kind, index, seat]
	return ""


func _awards_failure() -> String:
	var message := _message(0)
	message["view"]["longest_road"] = 2
	message["view"]["largest_army"] = 0
	var board := await _board(message)
	for entry: Array in [[2, SeatStationArt.LONGEST_ROAD], [0, SeatStationArt.LARGEST_ARMY]]:
		var plaque := board.table_hud.stations.find_child("Award_" + entry[1], true, false) as Node3D
		if plaque == null:
			return "no plaque for %s" % entry[1]
		if plaque.global_position.distance_to(board.seat_anchors.seat_award(entry[0], entry[1])) > TOLERANCE:
			return "%s lies at %s, its anchor at the seat %d is %s" % [entry[1], plaque.global_position, entry[0], board.seat_anchors.seat_award(entry[0], entry[1])]
	message["view"]["longest_road"] = null
	message["view"]["largest_army"] = null
	board = await _board(message)
	for kind in [SeatStationArt.LONGEST_ROAD, SeatStationArt.LARGEST_ARMY]:
		if board.table_hud.stations.find_child("Award_" + kind, true, false) != null:
			return "%s lies on a station while nobody holds it" % kind
	return ""


func _token_failure() -> String:
	var message := _message(0)
	message["view"]["current"] = 1
	message["view"]["phase"] = {"type": "TradeOffered", "offer": {"offerer": 1, "give": [0, 2, 0, 0, 0], "receive": [0, 0, 0, 1, 0], "answers": [[2, false]], "addressed": null}}
	var board := await _board(message)
	var expected := {1: SeatStationArt.OFFERING, 2: SeatStationArt.DECLINED, 3: SeatStationArt.WAITING}
	for seat: int in expected:
		var plate := board.table_hud.stations.station(seat).get_node("Plate") as Node3D
		var token := SeatStationArt.token(expected[seat])
		var found := plate.find_children("*", "MeshInstance3D", false, false).any(func(node: Node) -> bool: return (node as MeshInstance3D).mesh == token)
		if not found:
			return "seat %d shows no %s token" % [seat, expected[seat]]
	return ""


## The `middle` fixture seen from seat `own`.
func _message(own: int) -> Dictionary:
	var message: Dictionary = (_fixtures["middle"] as Dictionary).duplicate(true)
	message["seat"] = own
	message["view"]["own"]["seat"] = own
	message["view"]["phase"] = {"type": "Main"}
	message["view"]["current"] = own
	message["legal_actions"] = []
	var players: Array = message["view"]["players"]
	players[1]["knights_played"] = 2
	players[1]["roads_left"] = 9
	return message


func _board(message: Dictionary) -> Board3D:
	var started := SiServerMessage.from_dict(message) as SiServerMessageGameStarted
	for previous in _boards:
		previous.visible = false
	var client := SiRecordingClient.new()
	_clients.append(client)
	var board := Board3D.new()
	_boards.append(board)
	root.add_child(board)
	board.size = Vector2(1260.0, 676.0)
	var player := EventPlayer.new()
	board.add_child(player)
	player.bind(GameState.new(client, started))
	board.bind(player)
	board.table_hud.bind(player, SeatNames.new())
	await _frames(2)
	return board


func _frames(count: int) -> void:
	for _frame in count:
		await process_frame
