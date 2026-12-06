class_name SeaMotion
extends MotionLayer
## The sea's motion on the scenario maps: a built ship sails in from its seat's supply, a moved ship lifts and glides
## to its new edge, the corsair hops to its tile, and a charted tile sheds its mist while the revealed tile grows in
## under a gold ring. Like `PieceMotion` the moving things are ghosts under this node; the scene's own nodes change
## only at commit, where `finish_all` frees the ghosts and shows every hidden node again.

const FLY_SECONDS := 0.45
const FLY_APEX := 0.5
const SAIL_LIFT := 0.22
const LIFT_SECONDS := 0.1
const SAIL_SECONDS := 0.35
const HOP_LIFT := 0.4
const HOP_SECONDS := 0.3
const MIST_SECONDS := 0.5
const GROW_SECONDS := 0.4
const GROW_START := 0.15
const MIST_RISE := 0.8
const RING_SECONDS := 0.35

var scene: BoardScene = null
var _ghosts: Array[Node3D] = []
var _hidden: Array[Node3D] = []
var _held: Array[Dictionary] = []


func _init() -> void:
	name = "Sea"


## Ghosts alive now, for tests.
func ghost_count() -> int:
	return _ghosts.size()


func finish_all() -> void:
	super.finish_all()
	for ghost in _ghosts:
		ghost.queue_free()
		remove_child(ghost)
	_ghosts.clear()
	for node in _hidden:
		if is_instance_valid(node):
			node.visible = true
	_hidden.clear()
	for hold in _held:
		ends.holds.release(hold)
	_held.clear()


func on_event(event: SiEvent) -> void:
	if event is SiEventShipBuilt:
		ship_built(event as SiEventShipBuilt)
	elif event is SiEventShipMoved:
		ship_moved(event as SiEventShipMoved)
	elif event is SiEventCorsairMoved:
		corsair_moved(event as SiEventCorsairMoved)
	elif event is SiEventTileCharted:
		tile_charted(event as SiEventTileCharted)


## The ship flies from its slot in the seat's ship dock (which empties at once) and settles on its edge.
func ship_built(event: SiEventShipBuilt) -> void:
	var rest := ShipPlacement.pose(player.shown_view.board, layout.geometry, event.edge, event.seat)
	var supply := ends.supply(event.seat, "ship", false)
	_held.append(ends.holds.add(supply["key"], -1, player.shown_view, true))
	var start: Transform3D = supply["pose"]
	var node := _adopt(BoardArt.ship(event.seat, Transform3D(rest.basis, start.origin), false))
	var tween := _tween()
	tween.tween_method(_arc.bind(node, node.transform, rest, FLY_APEX), 0.0, 1.0, FLY_SECONDS)
	tween.tween_callback(player.play_sound.bind(&"sfx_place_road"))


## The ship lifts off its old edge, glides to the new one and sets down.
func ship_moved(event: SiEventShipMoved) -> void:
	var board := player.shown_view.board
	var from := ShipPlacement.pose(board, layout.geometry, event.from, event.seat)
	var to := ShipPlacement.pose(board, layout.geometry, event.to, event.seat)
	_hide(scene.node_of("s%d" % event.from))
	var node := _adopt(BoardArt.ship(event.seat, from, false))
	var lifted := Transform3D(from.basis, from.origin + Vector3(0.0, SAIL_LIFT, 0.0))
	var tween := _tween()
	tween.tween_property(node, "position:y", lifted.origin.y, LIFT_SECONDS).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_method(_arc.bind(node, lifted, to, 0.0), 0.0, 1.0, SAIL_SECONDS)
	tween.tween_callback(player.play_sound.bind(&"sfx_place_road"))


func corsair_moved(event: SiEventCorsairMoved) -> void:
	var board := player.shown_view.board
	if board.corsair == null:
		return
	var from := ShipPlacement.corsair_pose(layout.geometry, int(board.corsair))
	var to := ShipPlacement.corsair_pose(layout.geometry, event.tile)
	_hide(scene.node_of("corsair"))
	_hide(scene.node_of("blocked"))
	var node := _adopt(BoardArt.corsair(from, false))
	var tween := _tween()
	tween.tween_callback(player.play_sound.bind(&"sfx_robber_lift"))
	tween.tween_method(_arc.bind(node, from, to, HOP_LIFT), 0.0, 1.0, HOP_SECONDS)
	tween.tween_callback(player.play_sound.bind(&"sfx_robber_move"))


## The mist rises and thins away while the revealed tile grows in from the table, then a gold ring flashes on it.
func tile_charted(event: SiEventTileCharted) -> void:
	var mist := scene.tile_node(event.tile)
	if mist == null:
		return
	var tile := player.shown_view.board.tiles[event.tile]
	var center := layout.geometry.tile_centers[event.tile]
	_hide(mist)
	var lifting := _adopt(BoardArt.tile(tile.coordinates, center, null, null, false, SiTileKind.UNCHARTED))
	var kind: Variant = null if event.kind == SiTileKind.LAND else event.kind
	var revealed := _adopt(BoardArt.tile(tile.coordinates, center, event.resource, event.number, scene.flat_tiles, kind))
	revealed.scale = Vector3(1.0, 0.05, 1.0)
	var tween := _tween()
	tween.set_parallel(true)
	tween.tween_property(lifting, "position:y", MIST_RISE, MIST_SECONDS).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_property(lifting, "scale", Vector3(1.25, 0.2, 1.25), MIST_SECONDS)
	tween.tween_property(revealed, "scale", Vector3.ONE, GROW_SECONDS).set_delay(GROW_START).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_callback(_flash_ring.bind(center)).set_delay(GROW_START + GROW_SECONDS)
	tween.tween_callback(player.play_sound.bind(&"sfx_card_flip")).set_delay(GROW_START)


func _flash_ring(center: Vector2) -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = Palette.TARGET
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var ring := MeshInstance3D.new()
	ring.mesh = ShipArt.ring(0.95, 0.88, 0.05, 36)
	ring.material_override = material
	ring.position = Vector3(center.x, HexSlabArt.HEIGHT + 0.04, center.y)
	_adopt(ring)
	_tween().tween_property(material, "albedo_color:a", 0.0, RING_SECONDS).set_trans(Tween.TRANS_QUAD)


## The ghost from `from` to `to` on an arc `apex` high; turn and size follow along the way.
func _arc(progress: float, node: Node3D, from: Transform3D, to: Transform3D, apex: float) -> void:
	var flat := from.origin.lerp(to.origin, smoothstep(0.0, 1.0, progress))
	var rotation := from.basis.get_rotation_quaternion().slerp(to.basis.get_rotation_quaternion(), progress)
	var size := lerpf(from.basis.get_scale().x, to.basis.get_scale().x, progress)
	node.transform = Transform3D(Basis(rotation).scaled(Vector3.ONE * size), Vector3(flat.x, flat.y + apex * sin(progress * PI), flat.z))


func _adopt(node: Node3D) -> Node3D:
	add_child(node)
	_ghosts.append(node)
	return node


func _hide(node: Node3D) -> void:
	if node == null:
		return
	node.visible = false
	_hidden.append(node)
