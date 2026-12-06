class_name TideGauge
extends MotionLayer
## The tide gauge of the Tide and Watchfires mode: a walnut rack with seven brass sockets on the water at a free table
## corner (`TableLayout.gauge_center`). Blue water tokens fill the sockets up to the gauge and a wave crest stands on
## the current step. A rising tide drops its token in with a splash; an arrival floods the whole rack and drains it.

const DROP_HEIGHT := 0.5
const DROP_SECONDS := 0.35
const SURGE_SECONDS := 0.9
## The crest stands on the socket after the last filled one, or before the first while the gauge is at 0.
const CREST_LIFT := 0.004

var _rack := Node3D.new()
var _tokens: Array[MeshInstance3D] = []
var _crest := MeshInstance3D.new()
## The gauge shown, -1 while the game has no tide.
var _shown_gauge := -1


func _init() -> void:
	name = "TideGauge"
	_rack.name = "Rack"
	_rack.visible = false
	add_child(_rack)
	var parts := TideArt.rack()
	_rack.add_child(_mesh(parts["body"]))
	_rack.add_child(_mesh(parts["trim"]))
	_rack.add_child(BlobShadow.create(1.4, 0.3))
	for index in TideArt.RACK_SOCKETS:
		var token := _mesh(TideArt.water_token())
		token.position = TideArt.socket_position(index) + Vector3(0.0, TideArt.rack_top(), 0.0)
		token.visible = false
		_rack.add_child(token)
		_tokens.append(token)
	_crest.mesh = TideArt.crest()
	_crest.material_override = ClayMaterials.terrain()
	_rack.add_child(_crest)


static func _mesh(mesh: Mesh) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = ClayMaterials.terrain()
	return node


## Stands the rack at the layout's gauge spot and shows `tide`'s level; without a tide (or a free spot) it hides.
func show_tide(tide: SiTideView) -> void:
	var center := layout.gauge_center() if layout != null and tide != null else Vector3.INF
	_rack.visible = center.is_finite()
	if not _rack.visible:
		_shown_gauge = -1
		return
	_rack.position = Vector3(center.x, WaterArt.HEIGHT, center.z)
	_show_level(tide.gauge)


## The gauge the rack shows, -1 when it is hidden (for tests).
func shown_gauge() -> int:
	return _shown_gauge


## Whether the rack stands on the table, and its ground footprint in hex units (for tests).
func footprint() -> Rect2:
	if not _rack.visible:
		return Rect2()
	return TableLayout.gauge_footprint(Vector2(_rack.position.x, _rack.position.z))


func _show_level(gauge: int) -> void:
	_shown_gauge = gauge
	for index in _tokens.size():
		_tokens[index].visible = index < gauge
		_tokens[index].position.y = TideArt.rack_top()
		_tokens[index].scale = Vector3.ONE
	var step := clampi(gauge, 0, TideArt.RACK_SOCKETS - 1)
	_crest.position = TideArt.socket_position(step) + Vector3(0.0, TideArt.rack_top() + CREST_LIFT + (0.045 if gauge > step else 0.0), 0.0)
	_crest.visible = gauge < TideArt.RACK_SOCKETS


func finish_all() -> void:
	super.finish_all()
	if _shown_gauge >= 0:
		_show_level(_shown_gauge)


## A risen tide drops its water token into the next socket; an arrival fills the rack and drains it back to zero.
func on_event(event: SiEvent) -> void:
	if not _rack.visible:
		return
	if event is SiEventTideRose:
		_rise((event as SiEventTideRose).gauge)
	elif event is SiEventTideArrived:
		_surge()


func _rise(gauge: int) -> void:
	finish_all()
	_show_level(gauge)
	if gauge < 1 or gauge > _tokens.size():
		return
	var token := _tokens[gauge - 1]
	var rest := token.position
	token.position = rest + Vector3(0.0, DROP_HEIGHT, 0.0)
	var tween := _tween()
	tween.tween_property(token, "position", rest, DROP_SECONDS).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	tween.tween_callback(player.play_sound.bind(&"sfx_ui_click"))


func _surge() -> void:
	finish_all()
	for token in _tokens:
		token.visible = true
	var tween := _tween()
	for token in _tokens:
		tween.parallel().tween_property(token, "scale", Vector3(1.4, 1.8, 1.4), SURGE_SECONDS / 2.0)
	tween.tween_interval(0.2)
	for token in _tokens:
		tween.parallel().tween_property(token, "scale", Vector3.ONE, SURGE_SECONDS / 2.0)
	tween.tween_callback(func() -> void: _show_level(0))
