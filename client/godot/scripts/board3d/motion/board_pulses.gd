class_name BoardPulses
extends MotionLayer
## What the dice do to the board: after the throw lands, every tile that produces with the rolled number lights up
## (glow on the tile, a hop, the chip pulsing twice), then the cards leave it (`CardFlights`, `CARD_LEAD_SECONDS`
## later). The robber's tile of that number shows as blocked: dark glow and a shaking robber. A 7 lights nothing.

const CHIP_SCALE := 1.5
const CHIP_SECONDS := 0.14
const TILE_HOP := 0.08
const HOP_SECONDS := 0.16
const GLOW_IN_SECONDS := 0.15
const GLOW_HOLD_SECONDS := 0.55
const GLOW_OUT_SECONDS := 0.4
const GLOW_COLOR := Color(1.0, 0.85, 0.45)
const GLOW_ALPHA := 0.9
const BLOCKED_COLOR := Color(0.3, 0.05, 0.05)
const BLOCKED_ALPHA := 0.65
const SHAKE_RADIANS := 0.22
const SHAKE_SECONDS := 0.06
const SHAKES := 4
## The cards leave a lit tile this long after the dice settle, when the glow is at its brightest.
const CARD_LEAD_SECONDS := 0.4

var scene: BoardScene = null
## Tiles, chips, glows and the robber a pulse touched, reset by `finish_all` when a tween was cut short.
var _tiles: Array[Node3D] = []
var _chips: Array[Node3D] = []
var _glows: Array[MeshInstance3D] = []
var _shaken: Node3D = null


## Glows on the tiles now, for tests.
func glow_count() -> int:
	return _glows.size()


func finish_all() -> void:
	super.finish_all()
	for tile in _tiles:
		if is_instance_valid(tile):
			tile.position.y = 0.0
	for chip in _chips:
		if is_instance_valid(chip):
			chip.scale = Vector3.ONE
	for glow in _glows:
		if is_instance_valid(glow):
			_remove(glow)
	if is_instance_valid(_shaken):
		_shaken.rotation.z = 0.0
	_tiles.clear()
	_chips.clear()
	_glows.clear()
	_shaken = null


## Lights the producing tiles of a roll once the dice rest.
func dice(event: SiEventDiceRolled) -> void:
	var sum := event.first + event.second
	var board := player.shown_view.board
	for index in board.tiles.size():
		var number: Variant = board.tiles[index].number
		if number == null or int(number) != sum or not _is_settled(board, index):
			continue
		if index == board.robber:
			_block(index)
			continue
		_light(scene.tile_node(index))


## True when some building stands on a corner of the tile, so the tile gives something.
func _is_settled(board: SiBoard, index: int) -> bool:
	return board.tiles[index].corners.any(func(corner: int) -> bool: return board.buildings[corner] != null)


func _light(tile: Node3D) -> void:
	var delay := DiceTray.TOTAL_MILLISECONDS / 1000.0
	_tiles.append(tile)
	var hop := _tween()
	hop.tween_interval(delay)
	hop.tween_property(tile, "position:y", TILE_HOP, HOP_SECONDS).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	hop.tween_property(tile, "position:y", 0.0, HOP_SECONDS).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_glow(tile, GLOW_COLOR, true, GLOW_ALPHA, delay)
	var chip := tile.get_node_or_null("Chip") as Node3D
	if chip == null:
		return
	_chips.append(chip)
	var grow := _tween()
	grow.tween_interval(delay)
	for _pulse in 2:
		grow.tween_property(chip, "scale", Vector3.ONE * CHIP_SCALE, CHIP_SECONDS)
		grow.tween_property(chip, "scale", Vector3.ONE, CHIP_SECONDS)


## The robber's tile would have produced: it darkens and the robber shakes.
func _block(index: int) -> void:
	var delay := DiceTray.TOTAL_MILLISECONDS / 1000.0
	_glow(scene.tile_node(index), BLOCKED_COLOR, false, BLOCKED_ALPHA, delay)
	_shaken = scene.node_of("robber")
	if _shaken == null:
		return
	var shake := _tween()
	shake.tween_interval(delay)
	for step in SHAKES:
		var direction := 1.0 if step % 2 == 0 else -1.0
		shake.tween_property(_shaken, "rotation:z", SHAKE_RADIANS * direction, SHAKE_SECONDS)
	shake.tween_property(_shaken, "rotation:z", 0.0, SHAKE_SECONDS)


func _glow(tile: Node3D, color: Color, additive: bool, alpha: float, delay: float) -> void:
	var glow := MeshInstance3D.new()
	glow.mesh = TileGlowArt.glow()
	var material := TileGlowArt.material(color, additive)
	glow.material_override = material
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	tile.add_child(glow)
	_glows.append(glow)
	var fade := _tween()
	fade.tween_interval(delay)
	fade.tween_property(material, "albedo_color:a", alpha, GLOW_IN_SECONDS)
	fade.tween_interval(GLOW_HOLD_SECONDS)
	fade.tween_property(material, "albedo_color:a", 0.0, GLOW_OUT_SECONDS)
	fade.tween_callback(_drop_glow.bind(glow))


func _drop_glow(glow: MeshInstance3D) -> void:
	_glows.erase(glow)
	_remove(glow)


## Leaves the tile at once, so nothing sees a glow that is only waiting to be freed.
func _remove(glow: MeshInstance3D) -> void:
	glow.get_parent().remove_child(glow)
	glow.queue_free()
