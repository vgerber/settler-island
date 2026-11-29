class_name TableLight
extends RefCounted
## Lighting and Environment of the table, per renderer, in one place. The clay look is made for Compatibility
## (baked vertex AO, blob shadows); with Forward+ ("High" graphics quality) the same scene adds SSAO, glow and soft
## SSAO and glow on top; both renderers cast the lamp's shadows (props and pieces on the tiles). The energies are tuned so both renderers come out equally bright.

## Cool fill under a warm key: shadows tint toward blue, lit clay toward cream.
const AMBIENT_COLOR := Color("#D6E2F2")
const AMBIENT_ENERGY := 0.42
const LAMP_COLOR := Color("#FFE7C4")
const LAMP_ENERGY := 0.66
const LAMP_ROTATION := Vector3(-38.0, 38.0, 0.0)
const ROOM_TOP := Color("#7A5A48")
const ROOM_HORIZON := Color("#D9AE82")
const ROOM_FLOOR_HORIZON := Color("#A67C58")
const ROOM_FLOOR := Color("#4A3428")
const ROOM_ENERGY := 1.0
const SSAO_RADIUS := 0.4
const SSAO_INTENSITY := 1.2
const GLOW_INTENSITY := 0.3
const SHADOW_DISTANCE := 24.0
const SHADOW_BIAS := 0.04
const SHADOW_NORMAL_BIAS := 1.0
const SHADOW_OPACITY := 0.85


## Whether the running renderer is Forward+, which the High look needs.
static func is_high() -> bool:
	return RenderingServer.get_current_rendering_method() == "forward_plus"


## The room behind the table: a warm gradient from lamp-lit plaster at the horizon to a dim wood-brown ceiling and floor, so
## orbiting or zooming out never shows black. A procedural sky is a single cheap shader in both renderers.
static func _room_sky() -> Sky:
	var material := ProceduralSkyMaterial.new()
	material.sky_top_color = ROOM_TOP
	material.sky_horizon_color = ROOM_HORIZON
	material.sky_curve = 0.35
	material.ground_horizon_color = ROOM_FLOOR_HORIZON
	material.ground_bottom_color = ROOM_FLOOR
	material.ground_curve = 0.1
	material.sun_angle_max = 0.0
	material.energy_multiplier = ROOM_ENERGY
	var sky := Sky.new()
	sky.sky_material = material
	return sky


## Adds the world environment and the lamp to `parent`.
static func add_to(parent: Node3D) -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = _room_sky()
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = AMBIENT_COLOR
	environment.ambient_light_energy = AMBIENT_ENERGY
	if is_high():
		environment.ssao_enabled = true
		environment.ssao_radius = SSAO_RADIUS
		environment.ssao_intensity = SSAO_INTENSITY
		environment.glow_enabled = true
		environment.glow_intensity = GLOW_INTENSITY
	var world := WorldEnvironment.new()
	world.environment = environment
	parent.add_child(world)
	var lamp := DirectionalLight3D.new()
	lamp.rotation_degrees = LAMP_ROTATION
	lamp.light_color = LAMP_COLOR
	lamp.light_energy = LAMP_ENERGY
	lamp.shadow_enabled = true
	# One orthogonal split covers the small table; four splits would multiply the shadow passes for nothing.
	lamp.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	lamp.shadow_bias = SHADOW_BIAS
	lamp.shadow_normal_bias = SHADOW_NORMAL_BIAS
	lamp.shadow_opacity = SHADOW_OPACITY
	lamp.directional_shadow_max_distance = SHADOW_DISTANCE
	parent.add_child(lamp)
