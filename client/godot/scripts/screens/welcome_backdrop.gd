class_name WelcomeBackdrop
extends Control
## The animated island behind the connect, lobby browser and lobby room screens: a demo board (a fixed mid-game
## position) on the real 3D table, the moving sea, a slow camera orbit, warm light and a soft vignette. `main.gd`
## builds it once, keeps it across the three screens and frees it when a game starts. Animations Off freezes orbit
## and sea; on the web the backdrop renders at half resolution unless High graphics are chosen.

## Seconds for one turn of the camera around the island.
const ORBIT_SECONDS := 90.0
const CAMERA_PITCH := 36.0
## At the base distance and a 900 px high window the island spans this many pixels across; the distance grows
## until it fits the free area beside the menu column with a margin.
const BASE_DISTANCE := 14.5
const BASE_ISLAND_WIDTH := 1020.0
const BASE_HEIGHT := 900.0
const FIT_FILL := 0.82
const MIN_DISTANCE := 15.0
const FIELD_OF_VIEW := 32.0
## Where the camera looks, slightly above the table so the island sits low in the window.
const LOOK_HEIGHT := 0.0
const HALF_RESOLUTION := 0.5
const VIGNETTE_EDGE := Color(0.08, 0.05, 0.03, 0.7)
## How far the shade reaches past the menu column.
const VIGNETTE_FADE := 120.0
const VIGNETTE_CLEAR := Color(0.08, 0.05, 0.03, 0.0)
const BOARD_PATH := "res://assets/welcome_board.json"
## A start angle that shows the island with its ports to the sides.
const START_YAW := 0.35

var _container := SubViewportContainer.new()
var _viewport := SubViewport.new()
var _scene := BoardScene.new()
var _camera := Camera3D.new()
var _center := Vector3.ZERO
## Radians the camera stands around the island.
var yaw := START_YAW
var _sea_clock := 0.0
var _animated := true


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_container.stretch = false
	_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_container)
	_viewport.own_world_3d = true
	_viewport.msaa_3d = Viewport.MSAA_2X
	_container.add_child(_viewport)
	_viewport.add_child(_scene)
	_build_board()
	_camera.fov = FIELD_OF_VIEW
	_camera.keep_aspect = Camera3D.KEEP_HEIGHT
	_viewport.add_child(_camera)
	add_child(_vignette())
	resized.connect(_match_render_size)
	# A resize at the design aspect keeps this control's size but changes the stretch factor, so the pixels must follow.
	get_viewport().size_changed.connect(_match_render_size)
	Settings.changed.connect(_apply_settings)
	_apply_settings()
	_match_render_size()


func _process(delta: float) -> void:
	yaw += delta * TAU / ORBIT_SECONDS
	_sea_clock += delta
	ClayMaterials.water().set_shader_parameter("clock", _sea_clock)
	_place_camera()


func _build_board() -> void:
	var board := SiBoard.from_dict((load(BOARD_PATH) as JSON).data)
	var geometry := BoardGeometry.new(board)
	_scene.build(board, geometry)
	_scene.sync(board, geometry)
	var middle := geometry.bounds.get_center()
	_center = Vector3(middle.x, LOOK_HEIGHT, middle.y)


## Centres the island in the area right of the menu column and fits its width there.
func _place_camera() -> void:
	var free_width := maxf(size.x - MenuColumn.free_left(), 1.0)
	var distance := maxf(MIN_DISTANCE, BASE_DISTANCE * BASE_ISLAND_WIDTH * size.y / (BASE_HEIGHT * free_width * FIT_FILL))
	var pitch := deg_to_rad(CAMERA_PITCH)
	var offset := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * distance
	# Looking left of the island moves it right on screen; one pixel is this many table units at the island.
	var shift_pixels := MenuColumn.free_left() + free_width / 2.0 - size.x / 2.0
	var units_per_pixel := 2.0 * distance * tan(deg_to_rad(FIELD_OF_VIEW) / 2.0) / maxf(size.y, 1.0)
	var right := Vector3(cos(yaw), 0.0, -sin(yaw))
	var target := _center - right * shift_pixels * units_per_pixel
	_camera.look_at_from_position(target + offset, target)


## Darkens the menu column's side only, fading out before the island.
func _vignette() -> TextureRect:
	var gradient := Gradient.new()
	gradient.set_color(0, VIGNETTE_EDGE)
	gradient.set_color(1, VIGNETTE_CLEAR)
	gradient.set_offset(0, 0.55)
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill_from = Vector2(0.0, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	var rect := TextureRect.new()
	rect.texture = texture
	rect.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	rect.offset_right = MenuColumn.free_left() + VIGNETTE_FADE
	rect.stretch_mode = TextureRect.STRETCH_SCALE
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rect


## Animations Off holds the orbit and the sea; the picture is then rendered once per size change only.
func _apply_settings() -> void:
	_animated = Settings.animation_speed != Settings.AnimationSpeed.OFF
	set_process(_animated)
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if _animated else SubViewport.UPDATE_ONCE
	_match_render_size()


func _match_render_size() -> void:
	var factor := (get_viewport().get_stretch_transform() * get_global_transform_with_canvas()).get_scale()
	var resolution := HALF_RESOLUTION if _half_resolution() else 1.0
	var physical := Vector2i((size * factor * resolution).round()).max(Vector2i.ONE)
	_container.scale = size / Vector2(physical)
	_container.size = Vector2(physical)
	_viewport.size = physical
	_place_camera()
	if not _animated:
		_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _half_resolution() -> bool:
	return OS.has_feature("web") and Settings.graphics_quality != "High"
