class_name TideMotion
extends PieceMotion
## The Tide and Watchfires pieces in motion, as ghosts over the static pieces like `PieceMotion`: watchfires drop in,
## flare up when raised or lit, hop along roads, get knocked off and go dark; walls and landmarks rise; the tide takes
## a city back to a settlement; the Pedlar hops; a raised track lifts its pennant over the seat; a drawn progress
## card flies from the deck to its seat (its back for everyone else).

const RISE_SECONDS := 0.35
const POP_SECONDS := 0.18
const FLOOD_SECONDS := 0.6
const PENNANT_RISE := 0.9
const PENNANT_SECONDS := 0.8
const CARD_SECONDS := 0.5

var _flood_material: StandardMaterial3D = null


func _init() -> void:
	name = "TideGhosts"


func on_event(event: SiEvent) -> void:
	if event is SiEventWatchfireBuilt:
		_built(event.seat, event.corner)
	elif event is SiEventWatchfireRaised:
		_flare(event.corner, event.seat, event.rank, null)
	elif event is SiEventWatchfireLit:
		_flare(event.corner, event.seat, -1, true)
	elif event is SiEventWatchfireMoved:
		_moved(event.seat, event.from, event.to)
	elif event is SiEventWatchfireDisplaced:
		_displaced(event.seat, event.from, event.to)
	elif event is SiEventWatchfiresDarkened:
		_darkened()
	elif event is SiEventWallBuilt:
		_rise(scene.node_of("w%d" % event.corner), TideArt.wall(), layout.corner(event.corner))
	elif event is SiEventLandmarkChanged:
		_landmark(event as SiEventLandmarkChanged)
	elif event is SiEventCityFlooded:
		_flooded(event as SiEventCityFlooded)
	elif event is SiEventPedlarMoved:
		_pedlar(event as SiEventPedlarMoved)
	elif event is SiEventTrackRaised:
		_track_raised(event.seat, event.track)
	elif event is SiEventProgressCardDrawn:
		_card_drawn(event as SiEventProgressCardDrawn)


## The watchfire at `corner` in the shown view, null when there is none.
func _watchfire_at(corner: int) -> SiWatchfire:
	var watchfires: Variant = player.shown_view.board.watchfires
	if watchfires == null or corner < 0 or corner >= (watchfires as Array).size():
		return null
	return watchfires[corner] as SiWatchfire


func _watchfire_ghost(seat: int, rank: int, lit: bool, position: Vector3) -> Node3D:
	var node := TidePieces.watchfire_piece(seat, rank, lit, Vector2(position.x, position.z), false)
	node.position = position
	_adopt(node)
	return node


## A new torch drops onto its corner, dark, with a puff of dust.
func _built(seat: int, corner: int) -> void:
	var rest := layout.corner(corner)
	var node := _watchfire_ghost(seat, 1, false, rest + Vector3(0.0, HOP_LIFT * 2.0, 0.0))
	var tween := _tween()
	tween.tween_property(node, "position", rest, RISE_SECONDS).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_callback(_dust.bind(rest))
	tween.tween_callback(player.play_sound.bind(&"sfx_place_settlement"))


## A raised or lit watchfire swells and settles at its new look; `rank` -1 keeps the rank, `lit` null keeps the fire.
func _flare(corner: int, seat: int, rank: int, lit: Variant) -> void:
	var old := _watchfire_at(corner)
	var new_rank := rank if rank > 0 else (old.rank if old != null else 1)
	var new_lit: bool = lit if lit != null else (old.lit if old != null else false)
	var rest := layout.corner(corner)
	_hide(scene.node_of("f%d" % corner))
	var node := _watchfire_ghost(seat, new_rank, new_lit, rest)
	var size := node.scale
	node.scale = size * 0.7
	var tween := _tween()
	tween.tween_property(node, "scale", size * 1.15, POP_SECONDS).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(node, "scale", size, POP_SECONDS)
	tween.tween_callback(player.play_sound.bind(&"sfx_build_city"))


## A watchfire hops along its roads from `from` to `to` and lands dark (acting darkens it).
func _moved(seat: int, from: int, to: int) -> void:
	var old := _watchfire_at(from)
	var start := layout.corner(from)
	var end := layout.corner(to)
	_hide(scene.node_of("f%d" % from))
	var node := _watchfire_ghost(seat, old.rank if old != null else 1, false, start)
	var tween := _tween()
	tween.tween_property(node, "position:y", start.y + HOP_LIFT, LIFT_SECONDS).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_method(_hop.bind(node, start + Vector3(0.0, HOP_LIFT, 0.0), end), 0.0, 1.0, ARC_SECONDS * 1.5)
	tween.tween_callback(player.play_sound.bind(&"sfx_robber_move"))


## A displaced watchfire tumbles off its corner to its new one, or sinks away when it has none.
func _displaced(seat: int, from: int, to: Variant) -> void:
	var old := _watchfire_at(from)
	var rank := old.rank if old != null and old.seat == seat else 1
	var start := layout.corner(from)
	if old != null and old.seat == seat:
		_hide(scene.node_of("f%d" % from))
	var node := _watchfire_ghost(seat, rank, false, start)
	var tween := _tween()
	if to == null:
		tween.tween_property(node, "scale", Vector3.ONE * 0.05, RISE_SECONDS).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
		tween.parallel().tween_property(node, "rotation:z", PI / 2.0, RISE_SECONDS)
		return
	var end := layout.corner(int(to))
	tween.tween_method(_hop.bind(node, start, end), 0.0, 1.0, ARC_SECONDS * 2.0)
	tween.parallel().tween_property(node, "rotation:y", TAU, ARC_SECONDS * 2.0)
	tween.tween_callback(_dust.bind(end))


## After the tide every lit watchfire goes out: its flame drops to ash in a puff of smoke.
func _darkened() -> void:
	var watchfires: Variant = player.shown_view.board.watchfires
	if watchfires == null:
		return
	for corner in (watchfires as Array).size():
		var watchfire := _watchfire_at(corner)
		if watchfire == null or not watchfire.lit:
			continue
		var rest := layout.corner(corner)
		_hide(scene.node_of("f%d" % corner))
		_watchfire_ghost(watchfire.seat, watchfire.rank, false, rest)
		_dust(rest + Vector3(0.0, TideArt.watchfire_height(watchfire.rank) * TideArt.WATCHFIRE_SCALE * 0.7, 0.0))


## A piece grows up out of the ground at `rest` (a wall, a landmark).
func _rise(old: Node3D, mesh: Mesh, rest: Vector3) -> void:
	_hide(old)
	var node := _ghost(mesh, ClayMaterials.terrain(), rest)
	node.scale = Vector3(1.0, 0.05, 1.0)
	var tween := _tween()
	tween.tween_property(node, "scale", Vector3.ONE, RISE_SECONDS).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_callback(_dust.bind(rest))


## A landmark leaves its old city and rises under the new one.
func _landmark(event: SiEventLandmarkChanged) -> void:
	var key := "m%d" % SiTrack.VALUES.find(event.track)
	if event.corner == null:
		_hide(scene.node_of(key))
		return
	_rise(scene.node_of(key), TideArt.landmark(event.track), layout.corner(int(event.corner)))
	player.play_sound(&"sfx_build_city")


## Floodwater spreads round the city, which sinks; a settlement stays behind unless the city was removed.
func _flooded(event: SiEventCityFlooded) -> void:
	var rest := layout.corner(event.corner)
	_hide(scene.node_of("c%d" % event.corner))
	_hide(scene.node_of("w%d" % event.corner))
	var water := _ghost(_flood_disc(), _flood_look(), rest + Vector3(0.0, 0.01, 0.0))
	water.scale = Vector3.ONE * 0.2
	var city := _ghost(PieceArt.city(), ClayMaterials.piece(event.seat), rest)
	var tween := _tween()
	tween.tween_property(water, "scale", Vector3.ONE, FLOOD_SECONDS).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(city, "position:y", rest.y - 0.35, FLOOD_SECONDS).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.parallel().tween_property(city, "scale", Vector3(1.0, 0.3, 1.0), FLOOD_SECONDS)
	if not event.removed:
		var house := _ghost(PieceArt.settlement(), ClayMaterials.piece(event.seat), rest)
		house.scale = Vector3(1.0, 0.05, 1.0)
		tween.tween_property(house, "scale", Vector3.ONE, RISE_SECONDS).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(water, "scale", Vector3.ONE * 0.01, FLOOD_SECONDS)


func _flood_disc() -> CylinderMesh:
	var disc := CylinderMesh.new()
	disc.top_radius = 0.5
	disc.bottom_radius = 0.5
	disc.height = 0.02
	disc.radial_segments = 14
	disc.rings = 1
	return disc


func _flood_look() -> StandardMaterial3D:
	if _flood_material == null:
		_flood_material = StandardMaterial3D.new()
		_flood_material.albedo_color = Color(ClayPalette.mute(Palette.WAVE), 0.85)
		_flood_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_flood_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return _flood_material


## The Pedlar hops from its old tile, or drops in on its first move.
func _pedlar(event: SiEventPedlarMoved) -> void:
	var terrain := scene.terrain_of(event.tile)
	var end := layout.tile(event.tile) + _pedlar_offset(terrain)
	_hide(scene.node_of("pedlar"))
	var start := end + Vector3(0.0, HOP_LIFT * 2.0, 0.0)
	if event.from != null:
		start = layout.tile(int(event.from)) + _pedlar_offset(scene.terrain_of(int(event.from)))
	var node := _ghost(TideArt.pedlar(), ClayMaterials.terrain(), start)
	node.scale = Vector3.ONE * TidePieces.pedlar_scale(terrain)
	node.rotation.y = TidePieces.PEDLAR_YAW
	var tween := _tween()
	tween.tween_method(_hop.bind(node, start, end), 0.0, 1.0, ARC_SECONDS * 1.5)
	tween.tween_callback(_dust.bind(end))
	tween.tween_callback(player.play_sound.bind(&"sfx_robber_move"))


static func _pedlar_offset(terrain: String) -> Vector3:
	var spot := TidePieces.pedlar_spot(terrain)
	return Vector3(spot.x, TidePieces.pedlar_lift(terrain), spot.y)


## A pennant in the track colour rises over the seat's station and fades into the air.
func _track_raised(seat: int, track: String) -> void:
	var start := layout.seat_point(seat) + Vector3(0.0, 0.3, 0.0)
	var node := _ghost(TideArt.landmark(track), ClayMaterials.terrain(), start)
	node.scale = Vector3.ONE * 0.6
	var tween := _tween()
	tween.tween_property(node, "position:y", start.y + PENNANT_RISE, PENNANT_SECONDS).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(node, "scale", Vector3.ONE * 0.05, PENNANT_SECONDS).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_callback(player.play_sound.bind(&"sfx_build_city"))


## The drawn card flies from the deck to the seat: face up only for its owner, the deck's back for everyone else.
func _card_drawn(event: SiEventProgressCardDrawn) -> void:
	var start := layout.deck_point() + Vector3(0.0, 0.1, 0.0)
	var end := layout.seat_point(event.seat) + Vector3(0.0, 0.2, 0.0)
	var face := event.card != null and event.seat == player.seat
	var mesh := CardArt.progress_card(String(event.card)) if face else CardArt.progress_back(event.track)
	var node := _ghost(mesh, ClayMaterials.stock(), start)
	node.scale = Vector3.ONE * 1.6
	var tween := _tween()
	tween.tween_method(_arc.bind(node, node.transform, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 0.8), end)), 0.0, 1.0, CARD_SECONDS)
	tween.tween_property(node, "scale", Vector3.ONE * 0.01, POP_SECONDS)
