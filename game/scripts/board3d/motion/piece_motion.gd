class_name PieceMotion
extends MotionLayer
## Pieces arriving: settlement and city drops, roads growing, the robber hopping. The moving piece is a ghost under
## this node; the static pieces of `BoardScene` change only at commit, where `finish_all` frees every ghost in the
## same call, so there is never a double piece. Static pieces a ghost replaces are hidden while it plays.

## Pieces fly from their supply slot to the board; the arc is this long and this high above the straight line.
const FLY_SECONDS := 0.45
const FLY_APEX := 0.5
const FLY_APEX_PER_DISTANCE := 0.1
const SQUASH_SECONDS := 0.06
const FLASH_SECONDS := 0.2
const HOP_LIFT := 0.4
const HOP_APEX := 0.3
const LIFT_SECONDS := 0.12
const ARC_SECONDS := 0.3
const FLASH_SCALE := 1.08
const FLASH_ALPHA := 0.7
const PUFFS := 6
const PUFF_SECONDS := 0.3
const PUFF_RADIUS := 0.05
const PUFF_TRAVEL := 0.25

var scene: BoardScene = null
var _ghosts: Array[Node3D] = []
var _hidden: Array[Node3D] = []
var _held: Array[Dictionary] = []
var _paths: Array[Dictionary] = []
var _puff_mesh: SphereMesh = null
var _puff_material: StandardMaterial3D = null


func _init() -> void:
	name = "Ghosts"


## Ghosts alive now, for tests.
func ghost_count() -> int:
	return _ghosts.size()


## Start and end point of every piece that flew since the last `finish_all`, for tests.
func flown_paths() -> Array[Dictionary]:
	return _paths


func finish_all() -> void:
	super.finish_all()
	for ghost in _ghosts:
		ghost.queue_free()
		remove_child(ghost)
	_ghosts.clear()
	_paths.clear()
	for node in _hidden:
		if is_instance_valid(node):
			node.visible = true
	_hidden.clear()
	for hold in _held:
		ends.holds.release(hold)
	_held.clear()


func settlement(event: SiEventSettlementPlaced) -> void:
	var rest := layout.corner(event.corner)
	var node := _fly_from_supply(event.seat, "settlement", PieceArt.settlement(), rest)
	var tween := _tween()
	tween.tween_method(_arc.bind(node, node.transform, Transform3D(Basis.IDENTITY, rest)), 0.0, 1.0, FLY_SECONDS)
	tween.tween_callback(_dust.bind(rest))
	tween.tween_callback(player.play_sound.bind(&"sfx_place_settlement"))
	tween.tween_property(node, "scale", Vector3(1.0, 0.85, 1.0), SQUASH_SECONDS).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(node, "scale", Vector3.ONE, SQUASH_SECONDS)


## The road flies from the supply and lands along its edge.
func road(event: SiEventRoadPlaced) -> void:
	var edge := player.shown_view.board.edges[event.edge]
	var first: Vector3 = layout.corner(edge.corners[0])
	var second: Vector3 = layout.corner(edge.corners[1])
	var direction := layout.geometry.corner_points[edge.corners[1]] - layout.geometry.corner_points[edge.corners[0]]
	var rest := Basis(Vector3.UP, atan2(-direction.y, direction.x))
	var middle := (first + second) / 2.0
	var node := _fly_from_supply(event.seat, "road", PieceArt.road(), middle)
	var tween := _tween()
	tween.tween_method(_arc.bind(node, node.transform, Transform3D(rest, middle)), 0.0, 1.0, FLY_SECONDS)
	tween.tween_callback(_dust.bind(middle))
	tween.tween_callback(player.play_sound.bind(&"sfx_place_road"))


## The city flies up from the supply while the settlement it replaces goes back to the supply.
func city(event: SiEventCityBuilt) -> void:
	var rest := layout.corner(event.corner)
	_hide(scene.node_of("c%d" % event.corner))
	var back := ends.supply(event.seat, "settlement", true)
	var old := _ghost(PieceArt.settlement(), ClayMaterials.piece(event.seat), rest)
	_held.append(ends.holds.add(back["key"], 1, player.shown_view))
	_paths.append({"from": rest, "to": back["pose"].origin})
	var leave := _tween()
	leave.tween_method(_arc.bind(old, old.transform, back["pose"]), 0.0, 1.0, FLY_SECONDS)
	var tower := _fly_from_supply(event.seat, "city", PieceArt.city(), rest)
	var tween := _tween()
	tween.tween_method(_arc.bind(tower, tower.transform, Transform3D(Basis.IDENTITY, rest)), 0.0, 1.0, FLY_SECONDS)
	tween.tween_callback(_flash.bind(rest, event.seat))
	tween.tween_callback(player.play_sound.bind(&"sfx_build_city"))


func robber(event: SiEventRobberMoved) -> void:
	var from := layout.robber(player.shown_view.board.robber)
	var to := layout.robber(event.tile)
	_hide(scene.node_of("robber"))
	var node := _ghost(RobberArt.robber(), ClayMaterials.robber(), from)
	var shown := Vector3.ONE * scene.robber_scale(event.tile)
	node.scale = Vector3.ONE * scene.robber_scale(player.shown_view.board.robber)
	var tween := _tween()
	tween.tween_callback(player.play_sound.bind(&"sfx_robber_lift"))
	tween.tween_property(node, "position:y", from.y + HOP_LIFT, LIFT_SECONDS).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_method(_hop.bind(node, from + Vector3(0.0, HOP_LIFT, 0.0), to), 0.0, 1.0, ARC_SECONDS)
	tween.tween_callback(player.play_sound.bind(&"sfx_robber_move"))
	tween.tween_property(node, "scale", shown * Vector3(1.0, 0.9, 1.0), SQUASH_SECONDS).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(node, "scale", shown, SQUASH_SECONDS)


## A seat-coloured, light and see-through coat that fades out over the rising city.
func _flash_material(seat: int) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(ClayPalette.seat(seat).lightened(0.5), FLASH_ALPHA)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return material


func _hop(progress: float, node: Node3D, from: Vector3, to: Vector3) -> void:
	var flat := from.lerp(to, smoothstep(0.0, 1.0, progress))
	node.position = Vector3(flat.x, flat.y + HOP_APEX * sin(progress * PI), flat.z)


## A ghost of `mesh` standing in the supply slot of the next piece of `kind` of `seat`, which empties at once.
func _fly_from_supply(seat: int, kind: String, mesh: Mesh, rest: Vector3) -> MeshInstance3D:
	var start := ends.supply(seat, kind, false)
	_held.append(ends.holds.add(start["key"], -1, player.shown_view, true))
	_paths.append({"from": start["pose"].origin, "to": rest})
	var node := _ghost(mesh, ClayMaterials.piece(seat), start["pose"].origin)
	node.transform = start["pose"]
	return node


## A seat-coloured glow over the new city that fades out.
func _flash(point: Vector3, seat: int) -> void:
	var flash := _flash_material(seat)
	var glow := _ghost(PieceArt.city(), flash, point)
	glow.scale = Vector3.ONE * FLASH_SCALE
	_tween().tween_property(flash, "albedo_color:a", 0.0, FLASH_SECONDS).set_trans(Tween.TRANS_QUAD)


## The ghost on an arc from `from` to `to`: the pose and the size turn from one to the other on the way.
func _arc(progress: float, node: Node3D, from: Transform3D, to: Transform3D) -> void:
	var flat := from.origin.lerp(to.origin, smoothstep(0.0, 1.0, progress))
	var apex := FLY_APEX + from.origin.distance_to(to.origin) * FLY_APEX_PER_DISTANCE
	var rotation := from.basis.get_rotation_quaternion().slerp(to.basis.get_rotation_quaternion(), progress)
	var size := lerpf(from.basis.get_scale().x, to.basis.get_scale().x, progress)
	node.transform = Transform3D(Basis(rotation).scaled(Vector3.ONE * size), Vector3(flat.x, flat.y + apex * sin(progress * PI), flat.z))


func _ghost(mesh: Mesh, material: Material, position: Vector3) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.position = position
	_adopt(node)
	return node


func _adopt(node: Node3D) -> void:
	add_child(node)
	_ghosts.append(node)


func _hide(node: Node3D) -> void:
	if node == null:
		return
	node.visible = false
	_hidden.append(node)


## A ring of low poly puffs that drift outwards and shrink away.
func _dust(point: Vector3) -> void:
	var tween := _tween()
	tween.set_parallel(true)
	for index in PUFFS:
		var angle := TAU * index / PUFFS
		var puff := MeshInstance3D.new()
		puff.mesh = _puff_shape()
		puff.material_override = _puff_look()
		puff.position = point + Vector3(0.0, PUFF_RADIUS, 0.0)
		_adopt(puff)
		var end := puff.position + Vector3(cos(angle), 0.0, sin(angle)) * PUFF_TRAVEL
		tween.tween_property(puff, "position", end, PUFF_SECONDS)
		tween.tween_property(puff, "scale", Vector3.ONE * 0.05, PUFF_SECONDS)


func _puff_shape() -> SphereMesh:
	if _puff_mesh == null:
		_puff_mesh = SphereMesh.new()
		_puff_mesh.radius = PUFF_RADIUS
		_puff_mesh.height = PUFF_RADIUS * 2.0
		_puff_mesh.radial_segments = 5
		_puff_mesh.rings = 3
	return _puff_mesh


func _puff_look() -> StandardMaterial3D:
	if _puff_material == null:
		_puff_material = StandardMaterial3D.new()
		_puff_material.albedo_color = Palette.CREAM_MUTED
		_puff_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return _puff_material
