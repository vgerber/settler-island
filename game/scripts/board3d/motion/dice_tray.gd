class_name DiceTray
extends MotionLayer
## The dice and their tray at the near table edge. A throw is scripted, not simulated: the spin term shrinks to the
## identity at the end, so the dice always land on the server's faces (doc/design/3d-motion.md).

const LIFT_MILLISECONDS := 120.0
const CONTACT_MILLISECONDS := 480.0
const REBOUND_MILLISECONDS := 620.0
const TOTAL_MILLISECONDS := 700.0
const LIFT_HEIGHT := 0.6
const APEX_BONUS := 0.2
const REBOUND_HEIGHT := 0.12
const REBOUND_SLIDE := 0.03
const WOBBLE_RADIANS := 0.035
const EXTRA_TURNS := 2.5
const SHADOW_RADIUS := 0.2
const GLOW_RADIUS := 0.62
const GLOW_TUBE := 0.05
const GLOW_HZ := 0.8
const STILL_GLOW := 0.75

var _tray := MeshInstance3D.new()
var _dice: Array[Node3D] = []
var _meshes: Array[MeshInstance3D] = []
var _shadows: Array[MeshInstance3D] = []
var _glow := MeshInstance3D.new()
var _glow_material := StandardMaterial3D.new()
var _glow_clock := 0.0
var _rolls := 0
var _last: Array[Dictionary] = []
## The event die of the Tide and Watchfires mode lies third in the tray, right of the two production dice.
var _event_die := Node3D.new()
var _event_mesh := MeshInstance3D.new()
var _event_shadow := BlobShadow.create(SHADOW_RADIUS)
var _event_plan: Dictionary = {}
## Dice in the tray: 3 while the game has a tide (the production dice move left to make room), else 2.
var _count := 2


func _init() -> void:
	name = "DiceTray"
	_tray.mesh = TableArt.dice_tray()
	_tray.material_override = ClayMaterials.terrain()
	add_child(_tray)
	_glow.mesh = _glow_ring()
	_glow.material_override = _glow_material
	_glow_material.albedo_color = Palette.LANTERN
	_glow_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_glow_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_glow.visible = false
	_glow.scale = Vector3(1.2, 0.5, 0.7)
	add_child(_glow)
	set_process(false)
	for index in 2:
		var die := Node3D.new()
		var mesh := MeshInstance3D.new()
		mesh.mesh = DieArt.die()
		mesh.material_override = ClayMaterials.stock()
		die.add_child(mesh)
		var shadow := BlobShadow.create(SHADOW_RADIUS)
		die.add_child(shadow)
		die.visible = false
		add_child(die)
		_dice.append(die)
		_meshes.append(mesh)
		_shadows.append(shadow)
	_event_mesh.mesh = TideArt.event_die()
	_event_mesh.material_override = ClayMaterials.stock()
	_event_die.name = "EventDie"
	_event_die.add_child(_event_mesh)
	_event_die.add_child(_event_shadow)
	_event_die.visible = false
	add_child(_event_die)


## Places the tray for a layout; the tray always stays, a new game takes the dice off it.
func place(new_layout: TableLayout, new_game: bool) -> void:
	layout = new_layout
	var moved := not _tray.position.is_equal_approx(layout.tray_center())
	_tray.position = layout.tray_center()
	_glow.position = layout.tray_center() + Vector3(0.0, TableArt.TRAY_FLOOR + 0.02, 0.0)
	if new_game:
		_last.clear()
		_event_plan.clear()
		_event_die.visible = false
	var count := 3 if player != null and player.shown_view != null and player.shown_view.tide != null else 2
	if count != _count:
		_count = count
		moved = true
	if moved and (not _last.is_empty() or not _event_plan.is_empty()):
		_rest_on_tray()


## The dice that lay on the tray follow it when the window makes it move.
func _rest_on_tray() -> void:
	finish_all()
	for index in _last.size():
		_last[index]["land"] = layout.dice_rest(index, _count)
	if not _event_plan.is_empty():
		_event_plan["land"] = layout.dice_rest(2, _count)
	_snap()


## Whether the lantern ring around the dice shows (a roll is due).
func glowing() -> bool:
	return _glow.visible


## The dice glow in a soft lantern ring while a roll is due; `animated` makes it breathe.
func show_glow(on: bool, animated: bool) -> void:
	_glow.visible = on
	set_process(on and animated)
	_set_glow_alpha(STILL_GLOW)


func _process(delta: float) -> void:
	_glow_clock += delta
	_set_glow_alpha(0.75 + 0.25 * sin(_glow_clock * TAU * GLOW_HZ))


func _set_glow_alpha(alpha: float) -> void:
	_glow_material.albedo_color.a = alpha


static func _glow_ring() -> TorusMesh:
	var ring := TorusMesh.new()
	ring.inner_radius = GLOW_RADIUS
	ring.outer_radius = GLOW_RADIUS + GLOW_TUBE
	ring.rings = 40
	ring.ring_segments = 6
	return ring


## The value on the top face of die `index` (for tests).
func top_value(index: int) -> int:
	var up := _meshes[index].basis.inverse() * Vector3.UP
	for value: int in DieArt.FACE_NORMALS:
		if (DieArt.FACE_NORMALS[value] as Vector3).dot(up) > 0.999:
			return value
	return 0


## Rolls the dice for `event`; without `animated` they appear at rest on their faces and nothing moves.
func roll(event: SiEventDiceRolled, animated: bool) -> void:
	finish_all()
	_rolls += 1
	_last.clear()
	for index in 2:
		_last.append(_plan(index, event.first if index == 0 else event.second, event.seat))
	for die in _dice:
		die.visible = true
	if not animated:
		_snap()
		return
	var tween := _tween()
	tween.tween_callback(player.play_sound.bind(&"sfx_dice_shake"))
	tween.tween_method(_pose, 0.0, TOTAL_MILLISECONDS, TOTAL_MILLISECONDS / 1000.0)
	var contact := &"sfx_roll_seven" if event.first + event.second == 7 else &"sfx_dice_land"
	tween.parallel().tween_callback(player.play_sound.bind(contact)).set_delay(CONTACT_MILLISECONDS / 1000.0)
	tween.tween_callback(_snap)


func finish_all() -> void:
	super.finish_all()
	_snap()


## The face on top of the event die, "" before its first roll (for tests).
func event_face() -> String:
	if _event_plan.is_empty() or not _event_die.visible:
		return ""
	return TideArt.event_die_top(_event_mesh.basis)


## Throws the event die after the production dice; without `animated` it lies on its face at once.
func roll_event_die(event: SiEventEventDieRolled, animated: bool) -> void:
	_count = 3
	var salt := float(_rolls * 2 + 7)
	var yaw := fposmod(sin(salt * 12.9898) * 43758.5453, 1.0) * TAU
	var start := layout.seat_point(event.seat) + Vector3(0.2, DieArt.HALF, 0.0)
	_event_plan = {
		"start": start, "land": layout.dice_rest(2, _count), "axis": Vector3(sin(salt * 3.1), 0.6, cos(salt * 1.7)).normalized(),
		"final": TideArt.event_die_orientation(event.face, yaw),
	}
	_event_die.visible = true
	if not animated:
		_snap_event_die()
		return
	var tween := _tween()
	tween.tween_method(_pose_event_die, 0.0, TOTAL_MILLISECONDS, TOTAL_MILLISECONDS / 1000.0)
	tween.parallel().tween_callback(player.play_sound.bind(&"sfx_dice_land")).set_delay(CONTACT_MILLISECONDS / 1000.0)
	tween.tween_callback(_snap_event_die)


func _snap_event_die() -> void:
	if _event_plan.is_empty():
		return
	_place_event_die(_event_plan["land"], _event_plan["final"])
	_event_shadow.scale = Vector3(SHADOW_RADIUS * 2.0, 1.0, SHADOW_RADIUS * 2.0)


func _pose_event_die(milliseconds: float) -> void:
	var position := _position(_event_plan, milliseconds)
	var spin := Basis(_event_plan["axis"], TAU * EXTRA_TURNS * _spin_left(milliseconds))
	_place_event_die(position, Basis(Vector3.RIGHT, _wobble(milliseconds)) * spin * (_event_plan["final"] as Basis))


func _place_event_die(position: Vector3, basis: Basis) -> void:
	_event_die.position = position
	_event_mesh.basis = basis
	var land: Vector3 = _event_plan["land"]
	_event_shadow.position = Vector3(0.0, land.y - position.y + BlobShadow.LIFT, 0.0)


## Start, landing, spin axis and final orientation of a die; yaw and axis come from the roll counter, so replays match.
func _plan(index: int, value: int, seat: int) -> Dictionary:
	var salt := float(_rolls * 2 + index)
	var yaw := fposmod(sin(salt * 12.9898) * 43758.5453, 1.0) * TAU
	var axis := Vector3(sin(salt * 3.1), 0.6, cos(salt * 1.7)).normalized()
	var land := layout.dice_rest(index, _count)
	var start := layout.seat_point(seat) + Vector3((index - 0.5) * 0.2, DieArt.HALF, 0.0)
	return {"start": start, "land": land, "axis": axis, "final": DieArt.orientation(value, yaw)}


func _snap() -> void:
	for index in _last.size():
		_set_die(index, _last[index]["land"], _last[index]["final"])
		_shadows[index].scale = Vector3(SHADOW_RADIUS * 2.0, 1.0, SHADOW_RADIUS * 2.0)
	_snap_event_die()


func _pose(milliseconds: float) -> void:
	for index in _last.size():
		var plan := _last[index]
		var position := _position(plan, milliseconds)
		var spin := Basis(plan["axis"], TAU * EXTRA_TURNS * _spin_left(milliseconds))
		var wobble := Basis(Vector3.RIGHT, _wobble(milliseconds))
		_set_die(index, position, wobble * spin * (plan["final"] as Basis))
		var height := position.y - (plan["land"] as Vector3).y
		var width := SHADOW_RADIUS * 2.0 * clampf(1.2 - height, 0.4, 1.0)
		_shadows[index].scale = Vector3(width, 1.0, width)


## 1 at the throw, 0 from first contact on.
func _spin_left(milliseconds: float) -> float:
	var progress := clampf(milliseconds / CONTACT_MILLISECONDS, 0.0, 1.0)
	return (1.0 - progress) * (1.0 - progress)


func _wobble(milliseconds: float) -> float:
	if milliseconds < REBOUND_MILLISECONDS:
		return 0.0
	var progress := (milliseconds - REBOUND_MILLISECONDS) / (TOTAL_MILLISECONDS - REBOUND_MILLISECONDS)
	return WOBBLE_RADIANS * (1.0 - progress) * sin(progress * TAU * 2.0)


func _position(plan: Dictionary, milliseconds: float) -> Vector3:
	var start: Vector3 = plan["start"]
	var land: Vector3 = plan["land"]
	if milliseconds < LIFT_MILLISECONDS:
		var lift := sin(milliseconds / LIFT_MILLISECONDS * PI / 2.0)
		return start + Vector3(0.0, LIFT_HEIGHT * lift, 0.0)
	if milliseconds < CONTACT_MILLISECONDS:
		var progress := (milliseconds - LIFT_MILLISECONDS) / (CONTACT_MILLISECONDS - LIFT_MILLISECONDS)
		var flat := start.lerp(land, smoothstep(0.0, 1.0, progress))
		var height := lerpf(start.y + LIFT_HEIGHT, land.y, progress * progress) + APEX_BONUS * sin(progress * PI)
		return Vector3(flat.x, height, flat.z)
	var rebound := clampf((milliseconds - CONTACT_MILLISECONDS) / (REBOUND_MILLISECONDS - CONTACT_MILLISECONDS), 0.0, 1.0)
	var arc := sin(rebound * PI)
	return land + Vector3(REBOUND_SLIDE * arc, REBOUND_HEIGHT * arc, 0.0)


func _set_die(index: int, position: Vector3, basis: Basis) -> void:
	_dice[index].position = position
	_meshes[index].basis = basis
	var land: Vector3 = _last[index]["land"]
	_shadows[index].position = Vector3(0.0, land.y - position.y + BlobShadow.LIFT, 0.0)
