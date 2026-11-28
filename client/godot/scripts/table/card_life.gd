class_name CardLife
extends RefCounted
## What makes the cards on the 3D table feel alive: a slight sway of every card, the top cards of a hovered stack
## rising and fanning toward the camera, a spring wobble when a count changes, cards easing in from an offset
## (`enter`) and a pulsing glow under stacks that can be used now. It moves the existing card nodes with transforms
## only and remembers each node's resting pose, so nodes are never rebuilt and the resting poses (which flights,
## anchors and picking use) stay exactly where the owners put them. `rate` is the animation clock: the player's speed
## factor while animations run and 0 when they are off or skipped, which puts every card back at rest at once.

const MAX_STEP := 0.05
const RAMP_SECONDS := 1.5
const SWAY_SPEED := 1.1
const HOVER_CARDS := 3
const HOVER_RATE := 12.0
const HOVER_RISE := 0.035
const HOVER_TOWARD := 0.03
const HOVER_SPREAD := 0.022
const HOVER_TILT := 0.14
const SPRING := 190.0
const DAMPING := 8.5
const KICK_SPEED := 7.0
const KICK_DIP := 0.006
const KICK_PITCH := 0.22
const POP_SCALE := 0.3
const ENTER_RATE := 9.0
const GLOW_BASE := 0.1
const GLOW_SWING := 0.14
const GLOW_MARGIN := 0.09
const REST := &"life_rest"
const APPLIED := &"life_applied"
const PHASE := &"life_phase"
const ENTER := &"life_enter"

## The animation clock rate: the speed factor, 0 for no motion at all.
var rate := 0.0

var _time := 0.0
var _groups: Array[Dictionary] = []
var _glows: Array[Dictionary] = []


## Lets the cards that are children of `holder` sway by up to `tilt` radians; with a `control` they also rise and
## fan while it is hovered and enabled.
func watch(holder: Node3D, tilt: float, control: TableControl = null) -> void:
	_groups.append({"holder": holder, "tilt": tilt, "control": control, "lively": 1.0, "amount": 0.0, "hover": 0.0, "kick": 0.0, "speed": 0.0, "chip": false})


## A count chip: its children pop in size when it is kicked.
func watch_chip(holder: Node3D) -> void:
	_groups.append({"holder": holder, "tilt": 0.0, "control": null, "lively": 1.0, "amount": 0.0, "hover": 0.0, "kick": 0.0, "speed": 0.0, "chip": true})


## Scales the sway of `holder`'s cards: above 1 for the seat on the move.
func set_lively(holder: Node3D, factor: float) -> void:
	for group in _groups:
		if group["holder"] == holder:
			group["lively"] = factor


## A spring wobble of `holder`'s top card (a pop of the chip), `strength` 1 for one card.
func kick(holder: Node3D, strength := 1.0) -> void:
	if rate <= 0.0:
		return
	for group in _groups:
		if group["holder"] == holder:
			group["speed"] = KICK_SPEED * strength


## Puts `node` at `offset` from its resting pose now and eases it back; the node must already stand at its rest.
func enter(node: Node3D, offset: Vector3) -> void:
	if rate <= 0.0 or offset == Vector3.ZERO:
		return
	node.set_meta(REST, node.transform)
	node.set_meta(PHASE, node.get_meta(PHASE, randf() * TAU))
	node.set_meta(ENTER, offset)
	node.position += offset
	node.set_meta(APPLIED, node.transform)


## The pose the owner gave `node`, whatever motion it shows now.
static func rest_of(node: Node3D) -> Transform3D:
	if node.has_meta(REST) and node.transform == node.get_meta(APPLIED):
		return node.get_meta(REST)
	return node.transform


## A flat lantern halo under `control`'s cards that pulses while the control is enabled, for what can be used now.
func glow(control: TableControl, half := CardArt.HALF) -> void:
	var quad := QuadMesh.new()
	quad.size = (half + Vector2.ONE * GLOW_MARGIN) * 2.0
	quad.orientation = PlaneMesh.FACE_Y
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Palette.LANTERN
	var halo := MeshInstance3D.new()
	halo.name = "Glow"
	halo.mesh = quad
	halo.material_override = material
	halo.position = Vector3(0.0, -0.002, 0.0)
	halo.visible = false
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	control.add_child(halo)
	_glows.append({"control": control, "halo": halo, "level": 0.0, "phase": randf() * TAU})


## Moves everything on by `delta` seconds of real time.
func advance(delta: float) -> void:
	var remaining := delta
	while remaining > 0.0:
		var step := minf(remaining, MAX_STEP)
		remaining -= step
		_step(step)


func _step(step: float) -> void:
	var scaled := step * rate
	_time += scaled
	_groups = _groups.filter(func(group: Dictionary) -> bool: return is_instance_valid(group["holder"]))
	for group in _groups:
		_step_group(group, scaled)
	_glows = _glows.filter(func(entry: Dictionary) -> bool: return is_instance_valid(entry["control"]))
	for entry in _glows:
		_step_glow(entry, scaled)


func _step_group(group: Dictionary, scaled: float) -> void:
	var live := rate > 0.0
	group["amount"] = move_toward(group["amount"], 1.0 if live else 0.0, scaled / RAMP_SECONDS if live else 1.0)
	var control: TableControl = group["control"]
	var wanted := 1.0 if live and control != null and control.is_hovered() and control.enabled else 0.0
	group["hover"] = _ease(group["hover"], wanted, scaled) if live else 0.0
	if live:
		group["speed"] += (-SPRING * group["kick"] - DAMPING * group["speed"]) * scaled
		group["kick"] += group["speed"] * scaled
	if not live:
		group["kick"] = 0.0
		group["speed"] = 0.0
	elif absf(group["kick"]) < 0.0005 and absf(group["speed"]) < 0.01:
		group["kick"] = 0.0
		group["speed"] = 0.0
	var cards: Array[Node3D] = []
	for child in (group["holder"] as Node3D).get_children():
		if child is Node3D:
			cards.append(child)
	for index in cards.size():
		_pose(group, cards[index], cards.size() - 1 - index, cards.size(), scaled)


static func _ease(value: float, target: float, scaled: float) -> float:
	var next := value + (target - value) * (1.0 - exp(-HOVER_RATE * scaled))
	return target if absf(next - target) < 0.002 else next


func _pose(group: Dictionary, card: Node3D, depth: int, count: int, scaled: float) -> void:
	var rest := rest_of(card)
	if not card.has_meta(PHASE):
		card.set_meta(PHASE, randf() * TAU)
	var phase: float = card.get_meta(PHASE)
	var enter: Vector3 = card.get_meta(ENTER, Vector3.ZERO)
	enter = enter * exp(-ENTER_RATE * scaled) if rate > 0.0 else Vector3.ZERO
	if enter.length() < 0.0005:
		enter = Vector3.ZERO
	card.set_meta(ENTER, enter)
	var sway: float = group["amount"] * group["tilt"] * group["lively"]
	var euler := Vector3(sway * 0.7 * sin(_time * 0.73 * SWAY_SPEED + phase * 1.9), 0.0, sway * sin(_time * SWAY_SPEED + phase))
	var shift := enter
	var scale := 1.0
	var kick: float = group["kick"]
	if group["chip"]:
		scale += POP_SCALE * kick
	else:
		var top := 1.0 if depth == 0 else 0.0
		euler.x += kick * KICK_PITCH * top
		shift.y -= kick * KICK_DIP * (1.0 - float(depth) / maxf(1.0, count))
		var hover: float = group["hover"]
		var near := clampf(1.0 - float(depth) / HOVER_CARDS, 0.0, 1.0)
		shift += Vector3(HOVER_SPREAD * depth, HOVER_RISE, HOVER_TOWARD) * hover * near if depth < HOVER_CARDS else Vector3.ZERO
		euler.x -= HOVER_TILT * hover * near
		euler.y -= 0.1 * hover * depth if depth < HOVER_CARDS else 0.0
	var basis := rest.basis * Basis.from_euler(euler)
	if scale != 1.0:
		basis = basis.scaled_local(Vector3.ONE * scale)
	var pose := Transform3D(basis, rest.origin + shift)
	card.transform = pose
	card.set_meta(REST, rest)
	card.set_meta(APPLIED, pose)


func _step_glow(entry: Dictionary, scaled: float) -> void:
	var control: TableControl = entry["control"]
	var lit := rate > 0.0 and control.enabled and control.is_visible_in_tree()
	entry["level"] = _ease(entry["level"], 1.0 if lit else 0.0, scaled) if rate > 0.0 else 0.0
	var level: float = entry["level"]
	var halo: MeshInstance3D = entry["halo"]
	halo.visible = level > 0.0
	var pulse := 0.5 + 0.5 * sin(_time * 2.4 + float(entry["phase"]))
	var color := Palette.LANTERN
	color.a = level * (GLOW_BASE + GLOW_SWING * pulse)
	(halo.material_override as StandardMaterial3D).albedo_color = color
