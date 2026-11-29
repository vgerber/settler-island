extends SceneTree
## Renders the sea of a small island at given `clock` values, to judge the wave: stills at clock 0 and 3, or with the
## argument `sequence` (close-up) or `wide_sequence` a numbered frame series (clock steps of 0.12). Writes
## `<output directory>/water_<renderer>_<name>.png` at 1280x720; needs a window, quits by itself.
## Usage: godot --path client/godot --position 200,200 --rendering-method gl_compatibility \
##   -s tools/water_preview.gd -- <output directory> [sequence|wide_sequence]

const SIZE := Vector2i(1280, 720)
const SEQUENCE_FRAMES := 40
const CLOCK_STEP := 0.12
const SETTLE_FRAMES := 6
const TILES := [[0, 0, "Desert"], [1, 0, "Clay"], [0, 1, "Wood"], [-1, 1, "Sheep"], [-1, 0, "Wheat"], [0, -1, "Ore"], [1, -1, "Wood"]]

var _viewport: SubViewport
var _camera: Camera3D
var _output_directory := ""
var _renderer := ""
var _shots: Array[Dictionary] = []
var _wait := SETTLE_FRAMES


func _initialize() -> void:
	var arguments := OS.get_cmdline_user_args()
	if arguments.is_empty():
		push_error("usage: -s tools/water_preview.gd -- <output directory> [sequence|wide_sequence]")
		quit(1)
		return
	_output_directory = arguments[0]
	DirAccess.make_dir_recursive_absolute(_output_directory)
	_renderer = "compatibility" if RenderingServer.get_current_rendering_method() == "gl_compatibility" else "forward_plus"
	_viewport = SubViewport.new()
	_viewport.size = SIZE
	_viewport.msaa_3d = Viewport.MSAA_4X
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_viewport)
	_camera = Camera3D.new()
	_camera.fov = 38.0
	_viewport.add_child(_camera)
	_build_scene()
	if arguments.size() > 1 and arguments[1] in ["sequence", "wide_sequence"]:
		var wide: bool = arguments[1] == "wide_sequence"
		var target := Vector3(0.0, 0.0, 0.5) if wide else Vector3(-3.5, 0.1, 1.0)
		for frame in SEQUENCE_FRAMES:
			_shots.append({"name": "seq_%02d" % frame, "clock": frame * CLOCK_STEP, "target": target, "distance": 11.0 if wide else 4.5})
		return
	for clock in [0.0, 3.0]:
		_shots.append({"name": "wide_%d" % int(clock), "clock": clock, "target": Vector3(0.0, 0.0, 0.5), "distance": 11.0})
		_shots.append({"name": "close_%d" % int(clock), "clock": clock, "target": Vector3(-3.5, 0.1, 1.0), "distance": 4.5})


func _build_scene() -> void:
	var world := Node3D.new()
	_viewport.add_child(world)
	TableLight.add_to(world)
	var table := MeshInstance3D.new()
	table.mesh = TableArt.table()
	table.material_override = ClayMaterials.table()
	world.add_child(table)
	var land: Array[Vector2] = []
	for tile: Array in TILES:
		var position := Vector3(1.7320508 * (tile[0] + tile[1] / 2.0), 0.0, 1.5 * tile[1])
		land.append(Vector2(position.x, position.z))
		var slab := MeshInstance3D.new()
		slab.mesh = HexSlabArt.slab(tile[2])
		slab.material_override = ClayMaterials.terrain()
		slab.position = position
		world.add_child(slab)
	world.add_child(BoardArt.water(WaterArt.cells(land)))


func _process(_delta: float) -> bool:
	if _shots.is_empty():
		quit(0)
		return true
	var shot: Dictionary = _shots[0]
	if _wait == SETTLE_FRAMES:
		var target: Vector3 = shot["target"]
		var pitch := deg_to_rad(52.0)
		_camera.position = target + Vector3(0.0, sin(pitch), cos(pitch)) * float(shot["distance"])
		_camera.look_at(target)
		ClayMaterials.water().set_shader_parameter("clock", shot["clock"])
	_wait -= 1
	if _wait > 0:
		return false
	var path := _output_directory.path_join("water_%s_%s.png" % [_renderer, shot["name"]])
	_viewport.get_texture().get_image().save_png(path)
	_shots.pop_front()
	_wait = SETTLE_FRAMES
	return false
