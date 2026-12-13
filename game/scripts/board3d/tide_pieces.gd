class_name TidePieces
extends RefCounted
## The board pieces of the Tide and Watchfires mode as `BoardScene` keys them: walls `w<corner>`, watchfires
## `f<corner>`, landmarks `m<track>` and the Pedlar `pedlar`; each with the signature that rebuilds it when it changes.

## The Pedlar stands on its tile's far side from the robber's spot, clear of the number chip; the tile's props keep this
## spot free (`TerrainPropsArt.builder`). An ore mountain has no room there (the mining shelf and the summits), so the
## smaller Pedlar stands on the plateau's front edge.
const PEDLAR_OFFSET := Vector2(0.42, -0.3)
const PEDLAR_SCALE := 1.25
## Radius of the gold coin under the Pedlar in its model.
const PEDLAR_COIN_RADIUS := 0.14
const PEDLAR_ORE_OFFSET := Vector2(0.0, 0.42)
const PEDLAR_ORE_SCALE := 0.75
## The Pedlar walks toward the camera's right (its model faces +x, the pack on its back), so the pack is behind it.
const PEDLAR_YAW := -PI / 4.0
## While the sea is calm the robber lies on its side, head toward the chip: tipped this far past upright so it rests
## on its base and on the staff beneath it, spun about its own axis so the face turns up toward the camera, and shrunk
## to lie between the number chip and the slab edge with its middle at `LYING_CENTRE` of the tile.
const LYING_ANGLE := deg_to_rad(-96.0)
const LYING_SPIN := -0.6
const LYING_SCALE := 0.7
const LYING_CENTRE := Vector2(-0.556, 0.05)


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
		var terrain := HexSlabArt.terrain_of(board.tiles[tide.pedlar.tile].resource)
		var spot := geometry.tile_centers[tide.pedlar.tile] + pedlar_spot(terrain)
		result["pedlar"] = {"signature": "tile %d" % tide.pedlar.tile, "make": func() -> Node3D: return pedlar(spot, terrain)}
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


## Where the Pedlar stands on a tile of `terrain`, relative to the tile's centre.
static func pedlar_spot(terrain: String) -> Vector2:
	return PEDLAR_ORE_OFFSET if terrain == SiResource.ORE else PEDLAR_OFFSET


static func pedlar_scale(terrain: String) -> float:
	return PEDLAR_ORE_SCALE if terrain == SiResource.ORE else PEDLAR_SCALE


## The Pedlar at the table position `spot` of a tile of `terrain` (no terrain: the slab).
static func pedlar(spot: Vector2, terrain := "") -> Node3D:
	var node := _mesh(TideArt.pedlar(), ClayMaterials.terrain())
	node.name = "Pedlar"
	node.position = Vector3(spot.x, BoardArt.SURFACE_HEIGHT + pedlar_lift(terrain), spot.y)
	node.rotation.y = PEDLAR_YAW
	node.scale = Vector3.ONE * pedlar_scale(terrain)
	node.add_child(BlobShadow.create(0.16, 0.45))
	return node


## How far the Pedlar stands above the slab top: on the highest ground under its coin.
static func pedlar_lift(terrain: String) -> float:
	if terrain.is_empty():
		return 0.0
	return HexSlabArt.standing_lift(terrain, pedlar_spot(terrain), PEDLAR_COIN_RADIUS * pedlar_scale(terrain))


## The robber on its tile; while the sea is calm it lies on its side, asleep.
static func robber(center: Vector2, terrain: String, flat: bool, calm: bool) -> Node3D:
	if not calm:
		return BoardArt.robber(center, terrain, true, flat)
	var holder := BoardArt.robber(center, terrain, false, flat)
	# The lying figure has its own scale and rests on the ground of the slab (the ledge on ore), not on a bump.
	holder.scale = Vector3.ONE
	holder.position.y = BoardArt.SURFACE_HEIGHT + (HexSlabArt.robber_lift(terrain, flat) if terrain == SiResource.ORE else 0.0)
	var lying := _mesh(holder.mesh, holder.material_override)
	lying.name = "Lying"
	lying.transform = lying_pose(RobberArt.spot_on(terrain, flat))
	holder.mesh = null
	holder.add_child(lying)
	holder.add_child(BlobShadow.create(0.3, 0.45))
	return holder


## The lying robber within its standing holder (at `standing_spot` on the ground): turned and shrunk, its
## lowest point on the ground and the middle of its outline at `LYING_CENTRE`.
static func lying_pose(standing_spot := BoardArt.ROBBER_OFFSET) -> Transform3D:
	var basis := (Basis(Vector3.BACK, LYING_ANGLE) * Basis(Vector3.UP, LYING_SPIN)).scaled(Vector3.ONE * LYING_SCALE)
	var low := Vector3.INF
	var high := -Vector3.INF
	for point in ModelLibrary.triangles(RobberArt.LIBRARY, "robber"):
		low = low.min(basis * point)
		high = high.max(basis * point)
	var middle := LYING_CENTRE - standing_spot
	return Transform3D(basis, Vector3(middle.x - (low.x + high.x) * 0.5, -low.y, middle.y - (low.z + high.z) * 0.5))


static func _mesh(mesh: Mesh, material: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	return node
