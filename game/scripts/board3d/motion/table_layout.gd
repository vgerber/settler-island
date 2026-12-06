class_name TableLayout
extends RefCounted
## Where things happen on the table, in world units: the dice tray at the near edge, a stand point per seat around
## the island (the local seat nearest the camera) and the bank deck. Built from the scene and the board geometry.

const EDGE_MARGIN := 0.35
const TRAY_SIZE := Vector2(1.6, 0.95)
const DIE_SPACING := 0.5
## Free space the tray keeps around its footprint from piers (with their flags), land tiles and stands.
const PIER_CLEARANCE := 0.4
const STAND_CLEARANCE := 0.2
## The stations of five and six seats keep their rack and token beside the stand, so the tray stays this far from it.
const LARGE_STAND_CLEARANCE := 1.9
## The Roll dice button hangs below the tray; fixtures stay clear of it too, in hex units.
const BUTTON_DEPTH := 1.0
const TRAY_SEARCH_STEP := 0.25
## The tray is searched for near this point: the near right corner of the island, in hex units from its bounds end.
const TRAY_WISH := Vector2(-0.5, -1.0)
## Half size of a land hex (apothem along x, circumradius along z) plus a seam.
const HEX_HALF := Vector2(0.9, 1.05)
## The tide gauge rack's footprint with a margin, and the spot it is searched near: the far left corner of the island,
## in hex units from its bounds position (Tide and Watchfires only).
const GAUGE_SIZE := Vector2(2.8, 0.55)
const GAUGE_WISH := Vector2(0.4, 0.2)
## Stations stand out from their stand by their rack and token; the gauge keeps this far from every stand.
const GAUGE_STAND_CLEARANCE := 1.9

var geometry: BoardGeometry
## Ground (x and z) of the other table fixtures that the tray keeps clear of; they follow the window, the tray follows them.
var keep_clear: Array[Rect2] = []
## The ground the tray has to stand in to be on the screen; empty means no limit.
var keep_inside := Rect2()
var _scene: BoardScene
var _tray := Vector3.INF
var _gauge := Vector3.INF


func _init(scene: BoardScene, board_geometry: BoardGeometry) -> void:
	_scene = scene
	geometry = board_geometry


func corner(index: int) -> Vector3:
	return _scene.rest_point(geometry.corner_points[index])


func tile(index: int) -> Vector3:
	return _scene.rest_point(geometry.tile_centers[index])


func robber(tile_index: int) -> Vector3:
	return _scene.robber_point(tile_index, geometry.tile_centers[tile_index])


func center() -> Vector3:
	return _scene.rest_point(geometry.bounds.get_center())


## Where the stand of `seat` is, as the scene builds it.
func seat_point(seat: int) -> Vector3:
	var position: Vector3 = _scene.stand_placement(seat, geometry)["position"]
	return _scene.rest_point(Vector2(position.x, position.z))


## The dice tray centre: on the water hexes at the free spot nearest to the near right corner of the island, so
## the tray stays in view and covers no pier, flag, land tile or stand.
func tray_center() -> Vector3:
	if _tray == Vector3.INF:
		_tray = _find_tray()
	return _tray


## The ground footprint of a tray centred at `center`, in hex units.
static func tray_footprint(center: Vector2) -> Rect2:
	return Rect2(center - TRAY_SIZE / 2.0, TRAY_SIZE)


## Where die `index` of `count` rests inside the tray, on its floor; the event die makes three.
func dice_rest(index: int, count := 2) -> Vector3:
	return tray_center() + Vector3((index - (count - 1) / 2.0) * DIE_SPACING, TableArt.TRAY_FLOOR + DieArt.HALF, 0.0)


## The tide gauge's centre: on the water at the free spot nearest the island's far left corner, clear of the tray and
## its button, the other fixtures, piers, land and every station; INF when the table has no such spot.
func gauge_center() -> Vector3:
	if _gauge == Vector3.INF:
		_gauge = _find_gauge()
	return _gauge


## The ground footprint of the gauge centred at `center`, in hex units.
static func gauge_footprint(center: Vector2) -> Rect2:
	return Rect2(center - GAUGE_SIZE / 2.0, GAUGE_SIZE)


func _find_gauge() -> Vector3:
	var tray := tray_center()
	var fixtures := keep_clear.duplicate()
	if tray.is_finite():
		var footprint := tray_footprint(Vector2(tray.x, tray.z))
		fixtures.append(Rect2(footprint.position, footprint.size + Vector2(0.0, BUTTON_DEPTH)))
	var obstacles := _obstacles(fixtures, GAUGE_STAND_CLEARANCE)
	var wish := geometry.bounds.position + GAUGE_WISH
	var water := WaterArt.frame_half(geometry)
	var spot := _search(GAUGE_SIZE, wish, obstacles, keep_inside, water, false)
	if spot.is_finite() or not keep_inside.has_area():
		return spot
	return _search(GAUGE_SIZE, wish, obstacles, Rect2(), water, false)


## Sets the fixtures to keep clear of and the ground to stay in, and lets the tray find its spot again.
func set_keep_clear(rects: Array[Rect2], inside: Rect2) -> void:
	keep_clear = rects
	keep_inside = inside
	_tray = Vector3.INF
	_gauge = Vector3.INF


func _find_tray() -> Vector3:
	var crowded := _obstacles(keep_clear)
	var water := WaterArt.frame_half(geometry)
	var spot := _search_tray(crowded, keep_inside, water)
	if spot.is_finite() or not keep_inside.has_area():
		return spot if spot.is_finite() else _search_tray(_obstacles([]), Rect2(), water)
	# A tight window leaves no free water in view: the tray may stand on the table beyond the sea.
	spot = _search_tray(crowded, keep_inside, keep_inside.size + keep_inside.position.abs())
	return spot if spot.is_finite() else _search_tray(_obstacles([]), Rect2(), water)


func _search_tray(obstacles: Dictionary, inside: Rect2, reach: Vector2) -> Vector3:
	return _search(TRAY_SIZE, geometry.bounds.end + TRAY_WISH, obstacles, inside, reach, true)


## The free spot for a footprint of `size` nearest `wish`, on a grid within `reach` of the centre; `button` keeps the
## Roll button's depth below it clear of the fixtures.
func _search(size: Vector2, wish: Vector2, obstacles: Dictionary, inside: Rect2, reach: Vector2, button: bool) -> Vector3:
	var best := Vector2(INF, INF)
	var limit := reach - size / 2.0
	var steps := Vector2i(ceili(limit.x / TRAY_SEARCH_STEP), ceili(limit.y / TRAY_SEARCH_STEP))
	for column in range(-steps.x, steps.x + 1):
		for row in range(-steps.y, steps.y + 1):
			var candidate := Vector2(column, row) * TRAY_SEARCH_STEP
			if candidate.distance_to(wish) >= best.distance_to(wish):
				continue
			if absf(candidate.x) > limit.x or absf(candidate.y) > limit.y:
				continue
			var footprint := Rect2(candidate - size / 2.0, size)
			if (inside.has_area() and not inside.encloses(footprint)) or not _is_free(footprint, obstacles, button):
				continue
			best = candidate
	return Vector3(best.x, WaterArt.HEIGHT, best.y) if best.is_finite() else Vector3.INF


## Everything on the water the tray must keep clear of: pier points with their clearance, land and stand rects, apart from the fixtures.
func _obstacles(fixtures: Array[Rect2], stand_clearance := -1.0) -> Dictionary:
	var pier_points: Array[Vector2] = []
	for port in geometry.ports:
		var corners: Array = port["corners"]
		var edge := (geometry.corner_points[corners[0]] + geometry.corner_points[corners[1]]) / 2.0
		var outward := ((port["marker"] as Vector2) - edge).normalized()
		for step in 9:
			pier_points.append(edge + outward * PortArt.PIER_LENGTH * step / 8.0)
	var blocked: Array[Rect2] = []
	# The sea tiles of a scenario map are water the tray may stand on, like the frame water.
	for index in geometry.tile_centers.size():
		if not geometry.sea[index]:
			blocked.append(Rect2(geometry.tile_centers[index] - HEX_HALF, HEX_HALF * 2.0))
	for seat in maxi(4, _scene.seat_count):
		var placement := _scene.stand_placement(seat, geometry) if _scene.seat_count > 4 else BoardArt.stand_placement(seat, geometry.bounds)
		var position: Vector3 = placement["position"]
		var half := _stand_reach(float(placement["yaw"]), float(placement["scale"]))
		var clearance := LARGE_STAND_CLEARANCE if _scene.seat_count > 4 else STAND_CLEARANCE
		clearance = maxf(clearance, stand_clearance)
		blocked.append(Rect2(Vector2(position.x, position.z) - half, half * 2.0).grow(clearance))
	return {"piers": pier_points, "rects": blocked, "fixtures": fixtures}


## Half size of the box around a stand turned by `yaw`.
static func _stand_reach(yaw: float, scale: float) -> Vector2:
	var along := absf(cos(yaw))
	var across := absf(sin(yaw))
	var width := TableArt.STAND_HALF_WIDTH
	var depth := TableArt.STAND_HALF_DEPTH
	return Vector2(width * along + depth * across, width * across + depth * along) * scale


static func _is_free(footprint: Rect2, obstacles: Dictionary, button := true) -> bool:
	var with_button := Rect2(footprint.position, footprint.size + Vector2(0.0, BUTTON_DEPTH if button else 0.0))
	for rect: Rect2 in obstacles["fixtures"]:
		if with_button.intersects(rect):
			return false
	var pier_zone := footprint.grow(PIER_CLEARANCE)
	for point: Vector2 in obstacles["piers"]:
		if pier_zone.has_point(point):
			return false
	for rect: Rect2 in obstacles["rects"]:
		if footprint.intersects(rect):
			return false
	return true


## The bank deck, at the far left corner of the table.
func deck_point() -> Vector3:
	return _scene.rest_point(geometry.bounds.position + Vector2(-EDGE_MARGIN, EDGE_MARGIN))
