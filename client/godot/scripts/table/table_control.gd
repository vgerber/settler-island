class_name TableControl
extends Node3D
## A clickable fixture of the 3D table (bell, rack piece, deck): `TableControls` picks it analytically at its resting
## pose, so the hover lift never moves the target. The meshes live under `visual`, which lifts and shows the lantern
## rim when hovered. A disabled control is never grey: it hides, or shows its `lid` when it has one.

signal activated

const HOVER_LIFT := 0.04
const PRESS_DROP := 0.02
const RIM_TUBE := 0.025

var label := ""
## False for a control whose click only selects or arms something and sends no action to the server.
var sends_action := true
## Held up like a hovered control (the armed build row, a chosen card), whether or not the cursor is on it.
var selected := false:
	set(value):
		selected = value
		_apply_pose()
var enabled := true:
	set(value):
		enabled = value
		_apply_enabled()
## World radius of the pick disc around `pick_point()`.
var pick_radius := 0.4
## Resting centre of the pick disc in this control's space.
var pick_offset := Vector3.ZERO
var visual := Node3D.new()

var _lid: Node3D = null
var _lid_replaces_visual := false
var _rim := MeshInstance3D.new()
var _hovered := false
var _pressed := false


func _init() -> void:
	visual.name = "Visual"
	add_child(visual)
	_rim.name = "Rim"
	_rim.visible = false
	_rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_rim)


## The lantern ring around the footprint of radius `radius`, lying on the table.
func set_rim_radius(radius: float) -> void:
	var torus := TorusMesh.new()
	torus.inner_radius = radius
	torus.outer_radius = radius + RIM_TUBE
	torus.rings = 24
	torus.ring_segments = 4
	_rim.mesh = torus
	_rim.scale.y = 0.4
	_rim.position.y = RIM_TUBE * 0.2
	var material := StandardMaterial3D.new()
	material.albedo_color = Palette.LANTERN
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_rim.material_override = material


## The node shown instead of the control while it is disabled (the bell's cover).
## `replaces_visual` hides the meshes behind the lid (a dimmed twin) instead of showing the lid on top of them.
func set_lid(lid: Node3D, replaces_visual := false) -> void:
	_lid = lid
	_lid_replaces_visual = replaces_visual
	add_child(lid)
	_apply_enabled()


## World point the picking disc is centred on, at the resting pose.
func pick_point() -> Vector3:
	return to_global(pick_offset)


## Whether a player could click it now: shown (not hidden by a parent either) and enabled.
func is_clickable() -> bool:
	return enabled and is_visible_in_tree()


## True for a disabled control that stays on the table under its lid (a hidden one cannot be clicked).
func shows_disabled() -> bool:
	return not enabled and _lid != null and is_visible_in_tree()


func set_hovered(hovered: bool) -> void:
	_hovered = hovered
	_apply_pose()


func is_hovered() -> bool:
	return _hovered


func set_pressed(pressed: bool) -> void:
	_pressed = pressed
	_apply_pose()


func _apply_enabled() -> void:
	if _lid == null:
		visual.visible = enabled
	else:
		visual.visible = enabled or not _lid_replaces_visual
		_lid.visible = not enabled
	if not enabled:
		_hovered = false
		_pressed = false
	_apply_pose()


func _apply_pose() -> void:
	var lifted := (_hovered or selected) and enabled
	visual.position.y = HOVER_LIFT if lifted else 0.0
	visual.position.y -= PRESS_DROP if _pressed and enabled else 0.0
	_rim.visible = lifted and _rim.mesh != null
