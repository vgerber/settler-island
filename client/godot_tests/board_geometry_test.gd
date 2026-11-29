extends SceneTree
## Runs inside a copy of the game project: `BoardGeometry` puts a corner listed by several tiles on the same point from
## every tile, and the nine ports stand on separate spots of the sea.
## Usage: godot --headless --path <copy of client/godot> -s board_geometry_test.gd -- <fixtures.json>

const TOLERANCE := 0.001


func _init() -> void:
	var text := FileAccess.get_file_as_string(SiTestSupport.argument(0))
	var fixtures: Dictionary = JSON.parse_string(text) if not text.is_empty() else {}
	var failure := "missing fixtures" if fixtures.is_empty() else _failure(fixtures)
	SiTestSupport.finish(self, 0 if failure.is_empty() else 1, "BOARD_GEOMETRY_OK" if failure.is_empty() else "BOARD_GEOMETRY_FAILED " + failure)


func _failure(fixtures: Dictionary) -> String:
	for key: String in fixtures:
		var started := SiServerMessage.from_dict(fixtures[key]) as SiServerMessageGameStarted
		var board := started.view.board
		var geometry := BoardGeometry.new(board)
		var failure := _corner_failure(board, geometry) + _port_failure(geometry)
		if not failure.is_empty():
			return "%s: %s" % [key, failure]
	return ""


func _corner_failure(board: SiBoard, geometry: BoardGeometry) -> String:
	for tile_index in board.tiles.size():
		var tile := board.tiles[tile_index]
		for index in 6:
			var distance := BoardGeometry.tile_corner(tile.coordinates, index).distance_to(geometry.corner_points[tile.corners[index]])
			if distance > TOLERANCE:
				return "tile %d corner %d (id %d) is %.3f off; " % [tile_index, index, tile.corners[index], distance]
	return ""


func _port_failure(geometry: BoardGeometry) -> String:
	var ports := geometry.ports
	if ports.size() != 9:
		return "%d ports instead of 9; " % ports.size()
	for index in ports.size():
		for other in range(index + 1, ports.size()):
			var distance: float = (ports[index]["marker"] as Vector2).distance_to(ports[other]["marker"])
			if distance < BoardGeometry.PORT_RADIUS * 2.0:
				return "ports %d and %d overlap; " % [index, other]
	return ""
