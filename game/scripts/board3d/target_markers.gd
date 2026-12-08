class_name TargetMarkers
extends Node3D
## The legal targets as translucent ghost pieces (road, settlement, city) in the seat colour that pulse gently, each
## with a flat rim along the exact outline it marks (`TargetShapes`); the hovered one turns more opaque and its rim
## brighter, never larger. Robber tiles get a gold rim inset inside the hex, clear of the roads and houses on its border
## (`TargetShapes.tile_rim`), and the ghost robber on hover; corsair tiles a lantern rim and the ghost corsair. Ship
## targets show a ghost ship; a ship that may move a lantern ring under its hull and a brass chevron ahead of its open
## bow. Rims are unshaded and drawn over everything so tall pieces never hide them.

const GOLD := Color("#F2C14E")
const OUTLINE := Color("#231C17")
const LIFT := 0.04
const GHOST_ALPHA := 0.6
const HOVER_ALPHA := 0.95

var outlines: Dictionary = {}
## Whether the tiles are flat, so the robber ghost stands at the right height.
var flat_tiles := false
var _gold := _overlay_material(GOLD, 11)
var _lantern := _overlay_material(Palette.LANTERN, 11)
## The open-end marks lie under the hull, so they keep the depth test.
var _lantern_ring := _flat_material(Palette.LANTERN, 9)
var _brass_chevron := _flat_material(Palette.BRASS_LIGHT, 10)
var _gold_hover := _overlay_material(GOLD.lerp(Color.WHITE, 0.55), 12)
var _rim := _overlay_material(Color.WHITE, 11)
var _rim_hover := _overlay_material(Color.WHITE, 12)
var _outline := _overlay_material(OUTLINE, 10)
var _ghost_material := _ghost_material_with(Color.WHITE, 9)
var _hover_material := _ghost_material_with(Color.WHITE, 12)
var _markers: Dictionary = {}
var _board: SiBoard = null
var _geometry: BoardGeometry = null
var _seat := 0
var _hover_ghost: Node3D = null
var _hovered: BoardTarget = null


## Shows a ghost for each target in the colour of `seat`; `set_pulse` animates them.
func show_targets(targets: Array[BoardTarget], board: SiBoard, geometry: BoardGeometry, seat: int) -> void:
	_board = board
	_geometry = geometry
	_seat = seat
	_hovered = null
	_clear_hover_ghost()
	for marker: Node3D in _markers.values():
		marker.queue_free()
		remove_child(marker)
	_markers.clear()
	outlines.clear()
	# Lightened so a ghost stands out against the pieces and the table in every seat colour.
	var color := Palette.SEAT_COLORS[seat].lerp(Color.WHITE, 0.45)
	_ghost_material.albedo_color = Color(color, GHOST_ALPHA)
	_hover_material.albedo_color = Color(color, HOVER_ALPHA)
	_rim.albedo_color = Color(color, 1.0)
	_rim_hover.albedo_color = Color(color.lerp(Color.WHITE, 0.6), 1.0)
	for target in targets:
		outlines[target] = TargetShapes.outline_of(target, board, geometry, seat)
		var marker := _marker_for(target, seat)
		_markers[target] = marker
		add_child(marker)


func set_pulse(pulse: float) -> void:
	_gold.albedo_color.a = pulse
	_lantern.albedo_color.a = pulse
	_lantern_ring.albedo_color.a = pulse
	_brass_chevron.albedo_color.a = pulse
	_rim.albedo_color.a = pulse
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
	var marker := _markers[target] as Node3D
	_rim_node(marker).material_override = _rim_material(target, true)
	if target.kind == BoardTarget.Kind.TILE:
		_hover_ghost = _ghost_for(target, seat)
		_make_translucent(_hover_ghost, _hover_material)
		add_child(_hover_ghost)
		return
	var ghost := marker.get_node_or_null("Ghost")
	if ghost != null:
		_make_translucent(ghost, _hover_material)


func marker_count() -> int:
	return _markers.size()


func _restore(target: BoardTarget) -> void:
	if target == null or not _markers.has(target):
		return
	var marker := _markers[target] as Node3D
	_rim_node(marker).material_override = _rim_material(target, false)
	var ghost := marker.get_node_or_null("Ghost")
	if ghost != null:
		_make_translucent(ghost, _ghost_material)


func _clear_hover_ghost() -> void:
	if _hover_ghost == null:
		return
	_hover_ghost.queue_free()
	remove_child(_hover_ghost)
	_hover_ghost = null


## A marker is the ghost piece (not for tiles and ships that may move) and the rim along the outline of the target.
func _marker_for(target: BoardTarget, seat: int) -> Node3D:
	var marker := Node3D.new()
	if target.kind == BoardTarget.Kind.SHIP:
		marker.add_child(_open_end_marks(target))
	elif target.kind != BoardTarget.Kind.TILE:
		var ghost := _ghost_for(target, seat)
		ghost.name = "Ghost"
		_make_translucent(ghost, _ghost_material)
		marker.add_child(ghost)
	marker.add_child(_rim_for(target))
	return marker


## The coloured rim hugs the outline (outside for a piece; inside the inset hex for a tile) and a dark line sits beyond it.
func _rim_for(target: BoardTarget) -> Node3D:
	var inward := target.kind == BoardTarget.Kind.TILE
	var outline: PackedVector2Array = TargetShapes.tile_rim(outlines[target]) if inward else outlines[target]
	var colored := TargetShapes.band(outline, -TargetShapes.RIM_WIDTH if inward else 0.0, 0.0 if inward else TargetShapes.RIM_WIDTH)
	var dark_start := 0.0 if inward else TargetShapes.RIM_WIDTH
	var rim := Node3D.new()
	rim.name = "RimLines"
	rim.position.y = BoardArt.SURFACE_HEIGHT + LIFT
	rim.add_child(_overlay(TargetShapes.band(outline, dark_start, dark_start + TargetShapes.DARK_WIDTH), _outline))
	var line := _overlay(colored, _rim_material(target, false))
	line.name = "Rim"
	rim.add_child(line)
	return rim


func _rim_node(marker: Node3D) -> MeshInstance3D:
	return marker.get_node("RimLines/Rim") as MeshInstance3D


func _rim_material(target: BoardTarget, hovered: bool) -> StandardMaterial3D:
	if target.action is SiActionMoveCorsair:
		return _gold_hover if hovered else _lantern
	if target.kind == BoardTarget.Kind.TILE:
		return _gold_hover if hovered else _gold
	return _rim_hover if hovered else _rim


func _ghost_for(target: BoardTarget, seat: int) -> Node3D:
	var ship_edge := TargetShapes.ship_edge_of(target)
	if ship_edge >= 0:
		return BoardArt.ship(seat, ShipPlacement.pose(_board, _geometry, ship_edge, seat), false)
	match target.kind:
		BoardTarget.Kind.TILE:
			if target.action is SiActionMoveCorsair:
				return BoardArt.corsair(ShipPlacement.corsair_pose(_geometry, int(target.action.get("tile"))), false)
			var terrain := HexSlabArt.terrain_of(_board.tiles[_tile_of(target)].resource)
			return BoardArt.robber(target.point, terrain, false, flat_tiles)
		BoardTarget.Kind.EDGE:
			var corners := _board.edges[target.action.get("edge")].corners
			return BoardArt.road(seat, _geometry.corner_points[corners[0]], _geometry.corner_points[corners[1]], false)
		_:
			if target.action is SiActionBuildCity:
				return BoardArt.city(seat, target.point, false)
			return BoardArt.settlement(seat, target.point, false)


## The tile of a tile target: the action's own (the robber's or the chase's), else the tile that stands at the target's point,
## as for a progress card's pick.
func _tile_of(target: BoardTarget) -> int:
	var named: Variant = target.action.get("tile")
	if named != null:
		return int(named)
	var nearest := 0
	for index in _geometry.tile_centers.size():
		if _geometry.tile_centers[index].distance_squared_to(target.point) < _geometry.tile_centers[nearest].distance_squared_to(target.point):
			nearest = index
	return nearest


## The lantern ring under a ship that may move and the brass chevron ahead of its open bow.
func _open_end_marks(target: BoardTarget) -> Node3D:
	var edge := TargetShapes.ship_edge_of(target)
	var pose := ShipPlacement.pose(_board, _geometry, edge, _seat)
	var marks := Node3D.new()
	marks.name = "OpenEnd"
	var flat := Transform3D(pose.basis, Vector3(pose.origin.x, SeaTileArt.HEIGHT + LIFT, pose.origin.z))
	marks.transform = flat
	marks.add_child(_overlay(ShipArt.ring(0.56, 0.3, 0.06), _lantern_ring))
	var chevron := _overlay(ShipArt.chevron(0.36, 0.26, 0.1), _brass_chevron)
	chevron.position.x = 0.52
	marks.add_child(chevron)
	return marks


func _make_translucent(node: Node, material: StandardMaterial3D) -> void:
	if node is MeshInstance3D:
		(node as MeshInstance3D).material_override = material
		(node as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for child in node.get_children():
		_make_translucent(child, material)


func _overlay(mesh: Mesh, material: StandardMaterial3D) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return instance


static func _overlay_material(color: Color, priority: int) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.no_depth_test = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.render_priority = priority
	return material


static func _flat_material(color: Color, priority: int) -> StandardMaterial3D:
	var material := _overlay_material(color, priority)
	material.no_depth_test = false
	return material


static func _ghost_material_with(color: Color, priority: int) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.render_priority = priority
	return material
