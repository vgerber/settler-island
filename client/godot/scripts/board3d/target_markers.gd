class_name TargetMarkers
extends Node3D
## The legal targets as translucent ghost pieces (road, settlement, city) in the seat colour that pulse gently; the
## hovered one turns more opaque. Robber tiles get a gold ring and the ghost robber on hover. Gold rings are unshaded
## and drawn over everything so tall pieces never hide them.

const GOLD := Color("#F2C14E")
const OUTLINE := Color("#231C17")
const LIFT := 0.04
const HOVER_SCALE := 1.15
## A road is thin and flat; its ghost is fatter so it reads from the camera distance.
const ROAD_GHOST_SCALE := Vector3(1.0, 1.8, 1.8)
const GHOST_ALPHA := 0.6
const HOVER_ALPHA := 0.95

var _gold := _overlay_material(GOLD, 11)
var _outline := _overlay_material(OUTLINE, 10)
var _ghost_material := _ghost_material_with(Color.WHITE, 9)
var _hover_material := _ghost_material_with(Color.WHITE, 12)
var _markers: Dictionary = {}
var _board: SiBoard = null
var _geometry: BoardGeometry = null
var _hover_ghost: Node3D = null
var _hovered: BoardTarget = null


## Shows a ghost for each target in the colour of `seat`; `set_pulse` animates them.
func show_targets(targets: Array[BoardTarget], board: SiBoard, geometry: BoardGeometry, seat: int) -> void:
	_board = board
	_geometry = geometry
	_hovered = null
	_clear_hover_ghost()
	for marker: Node3D in _markers.values():
		marker.queue_free()
		remove_child(marker)
	_markers.clear()
	# Lightened so a ghost stands out against the pieces and the table in every seat colour.
	var color := Palette.SEAT_COLORS[seat].lerp(Color.WHITE, 0.45)
	_ghost_material.albedo_color = Color(color, GHOST_ALPHA)
	_hover_material.albedo_color = Color(color, HOVER_ALPHA)
	for target in targets:
		var marker := _marker_for(target, seat)
		_markers[target] = marker
		add_child(marker)


func set_pulse(pulse: float) -> void:
	_gold.albedo_color.a = pulse
	_outline.albedo_color.a = pulse
	_ghost_material.albedo_color.a = GHOST_ALPHA * pulse


## Makes the marker of `target` more opaque (a robber tile also shows the ghost robber); null clears it.
func show_hover(target: BoardTarget, seat: int) -> void:
	_restore(_hovered)
	_clear_hover_ghost()
	_hovered = null
	if target == null or not _markers.has(target):
		return
	_hovered = target
	if target.kind == BoardTarget.Kind.TILE:
		_hover_ghost = _ghost_for(target, seat)
		_make_translucent(_hover_ghost, _hover_material)
		add_child(_hover_ghost)
		(_markers[target] as Node3D).scale = Vector3.ONE * 1.3
		return
	var marker := _markers[target] as Node3D
	_make_translucent(marker, _hover_material)
	marker.scale = _resting_scale(target) * HOVER_SCALE


func marker_count() -> int:
	return _markers.size()


func _restore(target: BoardTarget) -> void:
	if target == null or not _markers.has(target):
		return
	var marker := _markers[target] as Node3D
	marker.scale = _resting_scale(target)
	if target.kind != BoardTarget.Kind.TILE:
		_make_translucent(marker, _ghost_material)


func _clear_hover_ghost() -> void:
	if _hover_ghost == null:
		return
	_hover_ghost.queue_free()
	remove_child(_hover_ghost)
	_hover_ghost = null


func _marker_for(target: BoardTarget, seat: int) -> Node3D:
	if target.kind == BoardTarget.Kind.TILE:
		return _tile_ring(target)
	var ghost := _ghost_for(target, seat)
	_make_translucent(ghost, _ghost_material)
	ghost.scale = _resting_scale(target)
	return ghost


func _resting_scale(target: BoardTarget) -> Vector3:
	return ROAD_GHOST_SCALE if target.kind == BoardTarget.Kind.EDGE else Vector3.ONE


func _tile_ring(target: BoardTarget) -> Node3D:
	var ring := Node3D.new()
	ring.position = Picking.surface_point(target.point) + Vector3.UP * LIFT
	ring.add_child(_torus(0.7, 0.86, _outline))
	ring.add_child(_torus(0.74, 0.82, _gold))
	return ring

## Edge targets hold only the midpoint; the edge runs between the two corners of the action's edge.
func _edge_direction(target: BoardTarget) -> Vector2:
	var corners := _board.edges[target.action.get("edge")].corners
	return _geometry.corner_points[corners[1]] - _geometry.corner_points[corners[0]]


func _ghost_for(target: BoardTarget, seat: int) -> Node3D:
	match target.kind:
		BoardTarget.Kind.TILE:
			var terrain := HexSlabArt.terrain_of(_board.tiles[(target.action as SiActionMoveRobber).tile].resource)
			return BoardArt.robber(target.point, terrain, false)
		BoardTarget.Kind.EDGE:
			var direction := _edge_direction(target)
			return BoardArt.road(seat, target.point - direction / 2.0, target.point + direction / 2.0, false)
		_:
			if target.action is SiActionBuildCity:
				return BoardArt.city(seat, target.point, false)
			return BoardArt.settlement(seat, target.point, false)


func _make_translucent(node: Node, material: StandardMaterial3D) -> void:
	if node is MeshInstance3D:
		(node as MeshInstance3D).material_override = material
		(node as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for child in node.get_children():
		_make_translucent(child, material)


func _torus(inner: float, outer: float, material: StandardMaterial3D) -> MeshInstance3D:
	var mesh := TorusMesh.new()
	mesh.inner_radius = inner
	mesh.outer_radius = outer
	mesh.rings = 24
	mesh.ring_segments = 4
	return _instance(mesh, material, 0.5 * (outer - inner))


func _instance(mesh: Mesh, material: StandardMaterial3D, squash: float) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# A torus is as tall as its tube is thick; flatten it onto the table.
	if squash > 0.0:
		instance.scale.y = 0.05 / squash
	return instance


static func _overlay_material(color: Color, priority: int) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.no_depth_test = true
	material.render_priority = priority
	return material


static func _ghost_material_with(color: Color, priority: int) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.render_priority = priority
	return material
