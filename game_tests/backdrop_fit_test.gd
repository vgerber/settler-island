extends SceneTree
## Runs inside a copy of the game project: on every backdrop board, at several window sizes and island angles (the island
## turns and can be dragged to any angle), the land, its ports and the tile tops project inside the area right of the
## menu column and inside the window's height.
## Usage: godot --headless --path <copy of game> -s backdrop_fit_test.gd

const BOARDS: Array[String] = ["Classic", "MistyReach", "OuterReefs", "ScatteredIsles", "TideAndWatchfires"]
const SIZES: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1000, 700)]
const BACKDROP_DIRECTORY := "res://assets/backdrops/"
const ANGLES := 12
## A mountain top above the table.
const TOP_HEIGHT := 1.0
## A city on a corner.
const CORNER_HEIGHT := 0.4


var _started := false


## Autoloads exist from the first frame on; the backdrop names them, so it is loaded then.
func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	_run()
	return false


func _run() -> void:
	var backdrop: Control = (load("res://scripts/screens/welcome_backdrop.gd") as GDScript).new()
	root.add_child(backdrop)
	await process_frame
	var failure := ""
	for window_size in SIZES:
		root.size = window_size
		await process_frame
		await process_frame
		for key in BOARDS:
			failure = _board_failure(backdrop, key)
			if not failure.is_empty():
				break
		if not failure.is_empty():
			break
	SiTestSupport.finish(self, 0 if failure.is_empty() else 1, "BACKDROP_FIT_OK" if failure.is_empty() else "BACKDROP_FIT_FAILED " + failure)


func _board_failure(backdrop: Control, key: String) -> String:
	backdrop.set("_wanted_key", key)
	backdrop.call("_swap")
	var board := SiBoard.from_dict((load(BACKDROP_DIRECTORY + key + ".json") as JSON).data)
	var geometry := BoardGeometry.new(board)
	var points := _extent_points(geometry)
	var camera: Camera3D = backdrop.get("_camera")
	var viewport: SubViewport = backdrop.get("_viewport")
	var left: float = (load("res://scripts/screens/menu_column.gd") as GDScript).call("free_left")
	for step in ANGLES:
		backdrop.set("yaw", TAU * step / ANGLES)
		backdrop.call("_place_camera")
		for point in points:
			var screen := camera.unproject_position(point) / Vector2(viewport.size) * backdrop.size
			if screen.x < left or screen.x > backdrop.size.x or screen.y < 0.0 or screen.y > backdrop.size.y:
				return "%s at %s, step %d: %s projects to %s, free area from x %s in %s" % [key, root.size, step, point, screen.round(), left, backdrop.size]
	return ""


## The land corners at the height of a city, the land tiles' middles at mountain height, and the ports' reach on the table.
func _extent_points(geometry: BoardGeometry) -> Array[Vector3]:
	var points: Array[Vector3] = []
	for corner in geometry.fit_corners:
		var point := geometry.corner_points[corner]
		points.append(Vector3(point.x, 0.0, point.y))
		points.append(Vector3(point.x, CORNER_HEIGHT, point.y))
	for index in geometry.tile_centers.size():
		if not geometry.sea[index]:
			points.append(Vector3(geometry.tile_centers[index].x, TOP_HEIGHT, geometry.tile_centers[index].y))
	for port in geometry.ports:
		var marker: Vector2 = port["marker"]
		for step in 8:
			var edge: Vector2 = marker + Vector2.from_angle(TAU * step / 8.0) * BoardGeometry.PORT_RADIUS
			points.append(Vector3(edge.x, 0.0, edge.y))
	return points
