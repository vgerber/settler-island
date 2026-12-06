class_name TidePieces
extends RefCounted
## The board pieces of the Tide and Watchfires mode as `BoardScene` keys them: walls `w<corner>`, watchfires
## `f<corner>`, landmarks `m<track>` and the Pedlar `pedlar`; each with the signature that rebuilds it when it changes.

## The Pedlar stands on its tile's far side from the robber's spot, clear of the number chip.
const PEDLAR_OFFSET := Vector2(0.42, -0.3)
const PEDLAR_SCALE := 1.25
## The robber lies on its side this far from upright while the sea is calm.
const LYING_ANGLE := deg_to_rad(84.0)


static func is_tide_key(key: String) -> bool:
	return key == "pedlar" or ((key.begins_with("w") or key.begins_with("f") or key.begins_with("m")) and key.substr(1).is_valid_int())


## Corner to track of every landmark on the board.
static func landmark_corners(tide: SiTideView) -> Dictionary:
	var corners := {}
	if tide == null:
		return corners
	for index in tide.landmarks.size():
		var landmark := tide.landmarks[index]
		if landmark != null and landmark.corner != null:
			corners[int(landmark.corner)] = SiTrack.VALUES[index]
	return corners


## Key to {signature, make} of every tide piece `board` and `tide` call for.
static func wanted(board: SiBoard, geometry: BoardGeometry, tide: SiTideView) -> Dictionary:
	var result := {}
	if tide == null:
		return result
	var walls: Array = board.walls if board.walls != null else []
	for corner in walls.size():
		if walls[corner] and board.buildings[corner] != null:
			var point := geometry.corner_points[corner]
			result["w%d" % corner] = {"signature": "wall", "make": func() -> Node3D: return wall(point)}
	var watchfires: Array = board.watchfires if board.watchfires != null else []
	for corner in watchfires.size():
		var watchfire := watchfires[corner] as SiWatchfire
		if watchfire == null:
			continue
		var point := geometry.corner_points[corner]
		result["f%d" % corner] = {
			"signature": "%d %d %s" % [watchfire.seat, watchfire.rank, watchfire.lit],
			"make": func() -> Node3D: return watchfire_piece(watchfire.seat, watchfire.rank, watchfire.lit, point),
		}
	var landmarks := landmark_corners(tide)
	for corner: int in landmarks:
		var track: String = landmarks[corner]
		var point := geometry.corner_points[corner]
		result["m%d" % SiTrack.VALUES.find(track)] = {"signature": "%s %d" % [track, corner], "make": func() -> Node3D: return landmark(track, point)}
	if tide.pedlar != null:
		var spot := geometry.tile_centers[tide.pedlar.tile] + PEDLAR_OFFSET
		result["pedlar"] = {"signature": "tile %d" % tide.pedlar.tile, "make": func() -> Node3D: return pedlar(spot)}
	return result


## A watchfire on a corner: the seat-tinted body and the neutral brass and flame, scaled to read at six seats.
static func watchfire_piece(seat: int, rank: int, lit: bool, point: Vector2, grounded := true) -> Node3D:
	var node := Node3D.new()
	node.name = "Watchfire"
	node.position = Vector3(point.x, BoardArt.SURFACE_HEIGHT, point.y)
	node.scale = Vector3.ONE * TideArt.WATCHFIRE_SCALE
	var parts := TideArt.watchfire(rank, lit)
	node.add_child(_mesh(parts["seat"], ClayMaterials.piece(seat)))
	node.add_child(_mesh(parts["trim"], ClayMaterials.terrain()))
	if grounded:
		node.add_child(BlobShadow.create(0.16 + 0.02 * rank, 0.45))
	return node


static func wall(point: Vector2) -> Node3D:
	var node := _mesh(TideArt.wall(), ClayMaterials.terrain())
	node.name = "Wall"
	node.position = Vector3(point.x, BoardArt.SURFACE_HEIGHT, point.y)
	node.add_child(BlobShadow.create(0.5, 0.3))
	return node


static func landmark(track: String, point: Vector2) -> Node3D:
	var node := _mesh(TideArt.landmark(track), ClayMaterials.terrain())
	node.name = "Landmark"
	node.position = Vector3(point.x, BoardArt.SURFACE_HEIGHT, point.y)
	node.add_child(BlobShadow.create(0.5, 0.35))
	return node


## A city standing on a landmark's plinth.
static func raised_city(seat: int, point: Vector2) -> Node3D:
	var node := BoardArt.city(seat, point)
	node.position.y += TideArt.PLINTH_HEIGHT
	return node


static func pedlar(spot: Vector2) -> Node3D:
	var node := _mesh(TideArt.pedlar(), ClayMaterials.terrain())
	node.name = "Pedlar"
	node.position = Vector3(spot.x, BoardArt.SURFACE_HEIGHT, spot.y)
	node.rotation.y = 0.5
	node.scale = Vector3.ONE * PEDLAR_SCALE
	node.add_child(BlobShadow.create(0.16, 0.45))
	return node


## The robber on its tile; while the sea is calm it lies on its side, asleep.
static func robber(center: Vector2, terrain: String, flat: bool, calm: bool) -> Node3D:
	if not calm:
		return BoardArt.robber(center, terrain, true, flat)
	var holder := BoardArt.robber(center, terrain, false, flat)
	var lying := _mesh(holder.mesh, holder.material_override)
	lying.name = "Lying"
	var lift := RobberArt.robber().get_aabb().size.x * 0.5 - 0.01
	lying.transform = Transform3D(Basis(Vector3.BACK, LYING_ANGLE) * Basis(Vector3.UP, 0.6), Vector3(0.12, lift, 0.0))
	holder.mesh = null
	holder.add_child(lying)
	holder.add_child(BlobShadow.create(0.3, 0.45))
	return holder


static func _mesh(mesh: Mesh, material: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	return node
