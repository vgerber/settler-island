extends SceneTree
## Runs inside a copy of the game project: puts an ore mountain on every tile of the standard board in turn and
## checks, from the game camera at the default pitch and at the lowest one, that the line of sight to the top and the
## centre of a settlement and a city on every corner, and to the top and centre of a road on every edge, of that tile
## and of its neighbours is never blocked by the mountain. At the lowest pitch only the tops of settlements and
## cities have to be seen: the plateau and the mine shelf rise over a road behind them there, and a top shows a house.
## The second argument `strict` demands everything at the lowest pitch too (the known limitation, see the ignored
## Rust test).
## The second argument `flat` runs the same checks against a flat ore tile (slab, icon and chip as built for the
## "Flat" tile style) and is always strict: nothing may block a sight line at any pitch.
## Usage: godot --headless --path <copy of client/godot> -s ore_occlusion_test.gd -- <fixtures.json> [strict|flat]

## Neighbouring tile centres are 1.74 apart, their far corners reach 1 further.
const NEIGHBOURHOOD := 2.75
## The segment stops this short of the target so a mountain that touches the piece's own foot does not count.
const END_GAP := 0.012
const SLOT := Vector2(1260.0, 676.0)

var _started := false


func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	var text := FileAccess.get_file_as_string(SiTestSupport.argument(0))
	var fixtures: Dictionary = JSON.parse_string(text) if not text.is_empty() else {}
	if fixtures.is_empty():
		SiTestSupport.finish(self, 1, "ORE_OCCLUSION_FAILED missing fixtures")
		return true
	var failure := _failure(fixtures["setup"])
	if failure.is_empty():
		SiTestSupport.finish(self, 0, "ORE_OCCLUSION_OK")
	else:
		SiTestSupport.finish(self, 1, "ORE_OCCLUSION_FAILED %s" % failure)
	return true


func _failure(message: Dictionary) -> String:
	var started := SiServerMessage.from_dict(message) as SiServerMessageGameStarted
	var geometry := BoardGeometry.new(started.view.board)
	var rig := CameraRig.new()
	root.add_child(rig)
	rig.set_viewport_size(SLOT)
	rig.frame(geometry)
	var hidden := PackedStringArray()
	for pitch in [CameraRig.DEFAULT_PITCH, CameraRig.MIN_PITCH]:
		rig.tilt_by(pitch - rig.pitch)
		hidden.append_array(_hidden_pieces(rig.camera.global_position, geometry, pitch))
	rig.free()
	if hidden.is_empty():
		return ""
	return "%d pieces behind the ore mountain, first: %s" % [hidden.size(), "; ".join(hidden.slice(0, 6))]


## Lines of sight blocked by the mountain, for each ore tile position and each piece in its neighbourhood.
func _hidden_pieces(eye: Vector3, geometry: BoardGeometry, pitch: float) -> PackedStringArray:
	var mountain := _flat_ore_triangles() if SiTestSupport.argument(1) == "flat" else ModelLibrary.triangles(OreMountainArt.LIBRARY, OreMountainArt.MODEL)
	var settlement := PieceArt.settlement().get_aabb()
	var city := PieceArt.city().get_aabb()
	var road := PieceArt.road().get_aabb()
	var hidden := PackedStringArray()
	for tile in geometry.tile_centers:
		var origin := Vector3(tile.x, HexSlabArt.HEIGHT, tile.y)
		for corner in geometry.corner_points:
			if corner.distance_to(tile) > NEIGHBOURHOOD:
				continue
			_check_piece(hidden, eye, mountain, origin, corner, settlement, "settlement", pitch)
			_check_piece(hidden, eye, mountain, origin, corner, city, "city", pitch)
		for edge in geometry.edge_midpoints:
			if edge.distance_to(tile) <= NEIGHBOURHOOD:
				_check_piece(hidden, eye, mountain, origin, edge, road, "road", pitch)
	return hidden


func _check_piece(hidden: PackedStringArray, eye: Vector3, mountain: PackedVector3Array, origin: Vector3, spot: Vector2, box: AABB, kind: String, pitch: float) -> void:
	var base := Vector3(spot.x, HexSlabArt.HEIGHT, spot.y)
	var strict: bool = pitch == CameraRig.DEFAULT_PITCH or SiTestSupport.argument(1) in ["strict", "flat"]
	if not strict and kind == "road":
		return
	var heights := [box.end.y, box.get_center().y] if strict else [box.end.y]
	for height in heights:
		var target := base + Vector3(0.0, height, 0.0)
		var hit: Variant = _first_hit(eye, target, mountain, origin)
		if hit != null:
			hidden.append("%s at %s behind tile %s, pitch %d, hit at %s" % [kind, spot, Vector2(origin.x, origin.z), pitch, hit])
			return


## Where the line of sight meets the mountain, in tile coordinates, or null.
func _first_hit(eye: Vector3, target: Vector3, mountain: PackedVector3Array, origin: Vector3) -> Variant:
	var start := eye - origin
	var end := (target - origin).lerp(start, END_GAP / target.distance_to(eye))
	var box := AABB(Vector3(-1.0, 0.0, -1.0), Vector3(2.0, 1.2, 2.0))
	if not box.intersects_segment(start, end):
		return null
	for first in range(0, mountain.size(), 3):
		var hit: Variant = Geometry3D.segment_intersects_triangle(start, end, mountain[first], mountain[first + 1], mountain[first + 2])
		if hit != null:
			return hit
	return null


## Every triangle of a flat ore tile (slab, icon, chip) in tile coordinates with y = 0 on the slab top, like the mountain model.
func _flat_ore_triangles() -> PackedVector3Array:
	var coordinates := SiCubeCoordinates.new()
	var tile := BoardArt.tile(coordinates, Vector2.ZERO, SiResource.ORE, 8, true)
	var result := PackedVector3Array()
	var parts: Array[Node] = [tile]
	parts.append_array(tile.get_children())
	for part: MeshInstance3D in parts:
		for point in part.mesh.get_faces():
			result.append(part.transform * point - Vector3(0.0, HexSlabArt.HEIGHT, 0.0))
	tile.free()
	return result
