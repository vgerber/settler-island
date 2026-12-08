class_name DealMotion
extends MotionLayer
## The opening deal of a new game: the tiles lie face down as a shuffled stack beside the island, fly one by one
## onto their hexes in a spiral from the centre, turn over, and then the number chips drop in, the robber is set
## down and the piers rise. It moves the scene's own nodes and is a pure function of the clock (`_apply`), so a
## skip is one call at the end time. Client only: nothing here waits for the server.

## Seconds at normal speed.
const FLY_START := 1.7
const FLY_GAP := 0.1
const FLY_SECONDS := 0.55
const FLIP_START := 4.5
const FLIP_GAP := 0.09
const FLIP_SECONDS := 0.55
const CHIP_START := 6.7
const CHIP_GAP := 0.04
const CHIP_SECONDS := 0.25
const ROBBER_DELAY := 0.15
const PIER_SECONDS := 0.4
const PIER_GAP := 0.04
const DURATION := 8.5
## Tiles flip about 11 times and chips land 25 times a second; one soft cue per beat keeps the deal from rattling.
const CUE_BEAT := 0.3
const CUE_VOLUME_DB := -9.0
## The riffle: the stack halves part, then the tiles interleave.
const RIFFLE_START := 0.4
const RIFFLE_SPLIT_SECONDS := 0.25
const RIFFLE_MERGE_START := 0.7
const RIFFLE_MERGE_GAP := 0.045
const RIFFLE_MERGE_SECONDS := 0.2
const RIFFLE_SPREAD := 0.45
const RIFFLE_HOP := 0.25
const STACK_STEP := 0.05
const STACK_GAP := 0.6
const FLY_APEX := 0.9
const FLIP_LIFT := 0.45
const CHIP_DROP := 0.8
const ROBBER_DROP := 1.0
const PIER_SINK := 0.35
const SLAB_HALF := HexSlabArt.HEIGHT / 2.0
## The back plate hangs this far below the underside and is a little smaller than the slab, so neither fights.
const BACK_THICKNESS := 0.3
const BACK_INSET := 0.985
const BACK_OFFSET := 0.006

## Emitted when the deal starts and when it ends, however it ends.
signal changed

var scene: BoardScene = null
var _active := false
## Set while a skip jumps to the end, so the cues of everything passed over stay quiet.
var _silent := false
var _clock := 0.0
## When each cue last sounded, on the deal clock.
var _last_cue: Dictionary = {}
var _tiles: Array[Node3D] = []
## Per dealt tile its centre on the table; a map with sea deals only its land (`BoardScene.dealt_tiles`).
var _centres: Array[Vector2] = []
var _order: Array[int] = []
var _backs: Array[MeshInstance3D] = []
var _stack: Array[Vector3] = []
var _yaws: Array[float] = []
var _chips: Array[Node3D] = []
var _chip_rest: Array[float] = []
var _piers: Array[Node3D] = []
var _pier_rest: Array[float] = []
var _robber: Node3D = null
var _robber_rest := 0.0
var _landed: Dictionary = {}
var _flipped: Dictionary = {}
var _chipped: Dictionary = {}


func _init() -> void:
	name = "Deal"


## Whether `view` is the opening of a game: its first setup turn, no piece placed.
static func is_fresh_setup(view: SiPlayerView) -> bool:
	var phase := view.phase as SiPhaseSetupSettlement
	if phase == null or phase.round != SiSetupRound.FIRST:
		return false
	return view.board.buildings.all(func(building: Variant) -> bool: return building == null) and view.board.roads.all(func(road: Variant) -> bool: return road == null)


func is_playing() -> bool:
	return _active


## Time on the deal's clock, for tests.
func clock() -> float:
	return _clock


## Starts the deal on the scene's freshly built board when `view` is a fresh setup and animations are on.
func start_if_fresh(view: SiPlayerView) -> void:
	if _active or not player.animated() or not is_fresh_setup(view):
		return
	_begin()
	changed.emit()
	var tween := _tween()
	tween.tween_method(_apply, 0.0, DURATION, DURATION)
	tween.tween_callback(_end)


func finish_all() -> void:
	super.finish_all()
	if not _active:
		return
	_silent = true
	_apply(DURATION)
	_silent = false
	_end()


func _begin() -> void:
	_active = true
	_clock = 0.0
	_last_cue.clear()
	_landed.clear()
	_flipped.clear()
	_chipped.clear()
	_tiles.clear()
	_centres.clear()
	for index in scene.dealt_tiles():
		_tiles.append(scene.tile_node(index))
		_centres.append(layout.geometry.tile_centers[index])
	_collect_parts()
	_plan_stack()
	_apply(0.0)


func _collect_parts() -> void:
	_backs.clear()
	_chips.clear()
	_chip_rest.clear()
	_piers = scene.port_nodes().duplicate()
	_pier_rest.clear()
	for pier in _piers:
		_pier_rest.append(pier.position.y)
	for tile in _tiles:
		var back := MeshInstance3D.new()
		back.mesh = TileBackArt.back()
		back.material_override = ClayMaterials.terrain()
		back.basis = Basis(Vector3.RIGHT, PI).scaled(Vector3(BACK_INSET, BACK_THICKNESS, BACK_INSET))
		back.position = Vector3(0.0, HexSlabArt.HEIGHT * BACK_THICKNESS - BACK_OFFSET, 0.0)
		tile.add_child(back)
		_backs.append(back)
		var chip := tile.get_node_or_null("Chip") as Node3D
		_chips.append(chip)
		_chip_rest.append(0.0 if chip == null else chip.position.y)
	_robber = scene.node_of("robber")
	_robber_rest = 0.0 if _robber == null else _robber.position.y


## Spiral order from the centre, the stack pose of every tile (the last of the order lies on top and flies first).
func _plan_stack() -> void:
	var geometry := layout.geometry
	var middle := geometry.bounds.get_center()
	_order.clear()
	for index in _tiles.size():
		_order.append(index)
	_order.sort_custom(func(first: int, second: int) -> bool:
		return _spiral_key(_centres[first] - middle) < _spiral_key(_centres[second] - middle))
	var middle_point := layout.center()
	var base := Vector3(middle_point.x - geometry.bounds.size.x / 2.0 - STACK_GAP, 0.0, middle_point.z)
	_stack.resize(_tiles.size())
	_yaws.resize(_tiles.size())
	var shuffle := RandomNumberGenerator.new()
	shuffle.seed = _tiles.size()
	for slot in _order.size():
		var height := (_order.size() - 1 - slot) * STACK_STEP
		_stack[_order[slot]] = base + Vector3(shuffle.randf_range(-0.04, 0.04), SLAB_HALF + height, shuffle.randf_range(-0.04, 0.04))
		_yaws[_order[slot]] = shuffle.randf_range(-0.08, 0.08)


## Rings by distance, then by angle, so the deal winds outwards.
static func _spiral_key(offset: Vector2) -> float:
	var ring := roundf(offset.length() / 1.6)
	return ring * 10.0 + fposmod(offset.angle(), TAU)


func _end() -> void:
	_active = false
	for back in _backs:
		if is_instance_valid(back):
			back.get_parent().remove_child(back)
			back.queue_free()
	_backs.clear()
	_tiles.clear()
	changed.emit()


## Puts every part where the deal is at `time` (seconds at normal speed).
func _apply(time: float) -> void:
	_clock = time
	for slot in _order.size():
		var index := _order[slot]
		_place_tile(index, slot, time)
		_place_chip(index, slot, time)
	_place_robber(time)
	for pier in _piers.size():
		_place_pier(pier, time)


func _place_tile(index: int, slot: int, time: float) -> void:
	var spot := _centres[index]
	var rest := Vector3(spot.x, SLAB_HALF, spot.y)
	var fly := _progress(time, FLY_START + slot * FLY_GAP, FLY_SECONDS)
	var flip := _progress(time, FLIP_START + slot * FLIP_GAP, FLIP_SECONDS)
	var start := _stack[index] + _riffle_offset(slot, time)
	var flat := start.lerp(rest, smoothstep(0.0, 1.0, fly))
	var lift := FLY_APEX * sin(fly * PI) + FLIP_LIFT * sin(flip * PI)
	var angle := PI * (1.0 - smoothstep(0.0, 1.0, flip))
	var turn := Basis(Vector3.UP, _yaws[index] * (1.0 - fly)) * Basis(Vector3.RIGHT, angle)
	var tile := _tiles[index]
	tile.transform = Transform3D(turn, flat + Vector3(0.0, lift, 0.0) - turn * Vector3(0.0, SLAB_HALF, 0.0))
	_note_landing(index, fly)
	var face_up := flip >= 0.5
	_backs[index].visible = not face_up
	(tile.get_node("Props") as Node3D).visible = face_up
	if _chips[index] != null:
		_chips[index].visible = time >= _chip_time(slot)
	if face_up and not _flipped.has(index):
		_flipped[index] = true
		_cue(&"sfx_card_flip")


func _note_landing(index: int, fly: float) -> void:
	if fly >= 1.0 and not _landed.has(index):
		_landed[index] = true
		_cue(&"sfx_card_land")


## The stack parts in two halves and the tiles hop back in turn, like a riffle shuffle.
func _riffle_offset(slot: int, time: float) -> Vector3:
	var side := 1.0 if slot % 2 == 0 else -1.0
	var parted := _progress(time, RIFFLE_START, RIFFLE_SPLIT_SECONDS)
	var merged := _progress(time, RIFFLE_MERGE_START + slot * RIFFLE_MERGE_GAP, RIFFLE_MERGE_SECONDS)
	var spread := side * RIFFLE_SPREAD * smoothstep(0.0, 1.0, parted) * (1.0 - smoothstep(0.0, 1.0, merged))
	var hop := RIFFLE_HOP * sin(merged * PI)
	return Vector3(spread, hop, 0.0)


func _place_chip(index: int, slot: int, time: float) -> void:
	var chip := _chips[index]
	if chip == null:
		return
	var drop := _progress(time, _chip_time(slot), CHIP_SECONDS)
	chip.position.y = _chip_rest[index] + CHIP_DROP * (1.0 - drop * drop)
	if drop >= 1.0 and not _chipped.has(index):
		_chipped[index] = true
		_cue(&"sfx_status_tick")


func _chip_time(slot: int) -> float:
	return CHIP_START + slot * CHIP_GAP


func _robber_time() -> float:
	return CHIP_START + _order.size() * CHIP_GAP + ROBBER_DELAY


func _place_robber(time: float) -> void:
	if _robber == null:
		return
	var drop := _progress(time, _robber_time(), CHIP_SECONDS)
	_robber.visible = time >= _robber_time()
	_robber.position.y = _robber_rest + ROBBER_DROP * (1.0 - drop * drop)
	if drop >= 1.0 and not _chipped.has(-1):
		_chipped[-1] = true
		_cue(&"sfx_robber_move")


func _place_pier(index: int, time: float) -> void:
	var rise := _progress(time, _robber_time() + index * PIER_GAP, PIER_SECONDS)
	var node := _piers[index]
	node.visible = rise > 0.0
	node.position.y = _pier_rest[index] - PIER_SINK * (1.0 - smoothstep(0.0, 1.0, rise))


func _progress(time: float, start: float, length: float) -> float:
	return clampf((time - start) / length, 0.0, 1.0)


func _cue(hook: StringName) -> void:
	if _silent or _clock - float(_last_cue.get(hook, -INF)) < CUE_BEAT:
		return
	_last_cue[hook] = _clock
	player.play_sound(hook, CUE_VOLUME_DB)
