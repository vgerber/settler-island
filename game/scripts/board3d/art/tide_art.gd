class_name TideArt
extends RefCounted
## The clay pieces of the Tide and Watchfires mode: watchfires, walls, landmarks, the Pedlar, the tide gauge rack and
## its water, and the event die. Seat-tinted parts and neutral parts are separate meshes: `ClayMaterials.piece(seat)`
## tints the first, `ClayMaterials.terrain()` leaves the second alone. Origins sit on the ground of their spot.

## Torch, brazier and beacon stand this much larger than drawn: at 1.3 a dark torch stood 0.83 of a settlement's height
## at the six-seat zoom (7.9 px at 1280x720), too small for its silhouette to read.
const WATCHFIRE_SCALE := 1.4
const STONE := Color("#A9A59B")
const STONE_DARK := Color("#7C7A75")
const ASH := Color("#3A3036")
const EMBER := Color("#9A4A2C")
const GREY := Color(0.94, 0.94, 0.94)
## The tide gauge rack: socket pitch along x and the half size of its walnut body.
const RACK_PITCH := 0.36
const RACK_HALF := Vector3(1.32, 0.045, 0.19)
const RACK_SOCKETS := 7
const DIE_HALF := 0.14

static var _cache: Dictionary = {}


static func _at(position: Vector3, yaw := 0.0) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, yaw), position)


static func _mute(color: Color) -> Color:
	return ClayPalette.mute(color)


static func _cached(key: String, build: Callable) -> Variant:
	if not _cache.has(key):
		_cache[key] = build.call()
	return _cache[key]


## {"seat": mesh, "trim": mesh} of a watchfire of `rank` (1 torch, 2 brazier, 3 beacon), lit or dark.
static func watchfire(rank: int, lit: bool) -> Dictionary:
	return _cached("watchfire %d %s" % [rank, lit], func() -> Dictionary: return _build_watchfire(rank, lit))


static func _build_watchfire(rank: int, lit: bool) -> Dictionary:
	var seat := ClayBuilder.new()
	var trim := ClayBuilder.new()
	match rank:
		1: _torch(seat, trim)
		2: _brazier(seat, trim)
		_: _beacon(seat, trim)
	var top: float = [0.2, 0.3, 0.33][clampi(rank, 1, 3) - 1]
	_flame(trim, clampi(rank, 1, 3), lit, top)
	return {"seat": seat.to_mesh(), "trim": trim.to_mesh()}


## The height of a watchfire's flame tip above its ground, unscaled.
static func watchfire_height(rank: int) -> float:
	return [0.36, 0.48, 0.52][clampi(rank, 1, 3) - 1]


static func _ring(builder: ClayBuilder, radius: float, height: float, thickness := 0.026, color := Palette.BRASS) -> void:
	var profile := PackedVector2Array([Vector2(radius, height), Vector2(radius + 0.012, height + 0.004), Vector2(radius + 0.012, height + thickness), Vector2(radius, height + thickness + 0.004)])
	builder.add_lathe(profile, Transform3D.IDENTITY, _mute(color), 1.0, 8)


static func _torch(seat: ClayBuilder, trim: ClayBuilder) -> void:
	var foot := PackedVector2Array([Vector2(0.0, 0.0), Vector2(0.105, 0.0), Vector2(0.105, 0.028), Vector2(0.07, 0.05), Vector2(0.0, 0.05)])
	seat.add_lathe(foot, Transform3D.IDENTITY, GREY, 0.8, 8)
	var pole := PackedVector2Array([Vector2(0.0, 0.04), Vector2(0.052, 0.04), Vector2(0.034, 0.2), Vector2(0.0, 0.2)])
	seat.add_lathe(pole, Transform3D.IDENTITY, GREY, 0.85, 6)
	_ring(trim, 0.046, 0.1)
	var cup := PackedVector2Array([Vector2(0.0, 0.19), Vector2(0.04, 0.196), Vector2(0.08, 0.255), Vector2(0.066, 0.258), Vector2(0.0, 0.225)])
	trim.add_lathe(cup, Transform3D.IDENTITY, _mute(Palette.BRASS), 0.9, 8)


static func _brazier(seat: ClayBuilder, trim: ClayBuilder) -> void:
	var foot := PackedVector2Array([Vector2(0.0, 0.0), Vector2(0.12, 0.0), Vector2(0.12, 0.024), Vector2(0.0, 0.03)])
	seat.add_lathe(foot, Transform3D.IDENTITY, GREY, 0.8, 8)
	for leg in 3:
		var angle := TAU * leg / 3.0 + 0.4
		var basis := Basis(Vector3.UP, -angle) * Basis(Vector3.BACK, -0.32)
		seat.add_box(Transform3D(basis, Vector3(cos(angle) * 0.04, 0.12, sin(angle) * 0.04)), Vector3(0.016, 0.11, 0.016), GREY, 0.9)
	var bowl := PackedVector2Array([Vector2(0.0, 0.2), Vector2(0.06, 0.21), Vector2(0.125, 0.285), Vector2(0.14, 0.31), Vector2(0.115, 0.31), Vector2(0.0, 0.24)])
	seat.add_lathe(bowl, Transform3D.IDENTITY, GREY, 0.85, 8)
	_ring(trim, 0.05, 0.14)
	_ring(trim, 0.138, 0.292, 0.024)


static func _beacon(seat: ClayBuilder, trim: ClayBuilder) -> void:
	var turn := Basis(Vector3.UP, PI / 4)
	seat.add_prism(Transform3D(turn, Vector3.ZERO), _square(0.13), 0.14, GREY, 0.75)
	seat.add_prism(Transform3D(turn, Vector3(0, 0.14, 0)), _square(0.095), 0.12, GREY, 0.85)
	seat.add_prism(Transform3D(turn, Vector3(0, 0.26, 0)), _square(0.125), 0.035, GREY, 0.9)
	_ring(trim, 0.135, 0.1, 0.024)
	_ring(trim, 0.1, 0.2, 0.024)
	for corner in 4:
		var angle := PI / 4 + TAU * corner / 4.0
		trim.add_box(_at(Vector3(cos(angle) * 0.1, 0.34, sin(angle) * 0.1)), Vector3(0.014, 0.05, 0.014), _mute(Palette.BRASS), 0.9)
	_ring(trim, 0.105, 0.385, 0.022)


static func _square(half: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(-half, -half), Vector2(half, -half), Vector2(half, half), Vector2(-half, half)])


## Lit: a three-layer flame (two side tongues from rank 2) and a warm ring on the ground; dark: an ash dome with one ember.
static func _flame(trim: ClayBuilder, rank: int, lit: bool, base: float) -> void:
	var turn := Basis(Vector3.UP, PI / 4)
	if not lit:
		trim.add_sphere(Transform3D(Basis.IDENTITY.scaled(Vector3(0.06, 0.022, 0.06)), Vector3(0, base + 0.03 + rank * 0.004, 0)), _mute(ASH), 0.9)
		trim.add_pyramid(Transform3D(turn, Vector3(0.018, base + 0.04, 0.0)), 0.014, 0.014, 0.028, _mute(EMBER), 1.0)
		return
	_glow(trim, 0.15 + 0.02 * rank)
	var scale := 0.72 + 0.2 * rank
	trim.add_pyramid(Transform3D(turn, Vector3(0, base, 0)), 0.05 * scale, 0.05 * scale, 0.15 * scale, _mute(Palette.FLAME_OUTER), 1.0)
	trim.add_pyramid(Transform3D(turn, Vector3(0, base + 0.01, 0)), 0.034 * scale, 0.034 * scale, 0.13 * scale, _mute(Palette.FLAME_MID), 1.0)
	trim.add_pyramid(Transform3D(turn, Vector3(0, base + 0.02, 0)), 0.018 * scale, 0.018 * scale, 0.09 * scale, _mute(Palette.FLAME_CORE), 1.0)
	if rank < 2:
		return
	for side in [-1.0, 1.0]:
		trim.add_pyramid(Transform3D(turn, Vector3(side * 0.045 * scale, base, 0.0)), 0.03, 0.03, 0.09 * scale, _mute(Palette.FLAME_OUTER), 1.0)


## A thin warm ring on the ground around a lit watchfire, readable on every terrain.
static func _glow(trim: ClayBuilder, radius: float) -> void:
	var line := []
	for index in 13:
		line.append(Vector2(cos(TAU * index / 12), sin(TAU * index / 12)) * radius)
	_add_polygons(trim, TideGlyphs.stroke(line, 0.03, true), 0.008, _mute(Palette.FLAME_MID))


static func _add_polygons(builder: ClayBuilder, polygons: Array[PackedVector2Array], height: float, color: Color) -> void:
	for polygon in polygons:
		var triangles := Geometry2D.triangulate_polygon(polygon)
		var points := PackedVector3Array()
		var colors := PackedColorArray()
		for triangle in triangles.size() / 3:
			for offset in 3:
				var point := polygon[triangles[triangle * 3 + offset]]
				points.append(Vector3(point.x, height, point.y))
			colors.append(color)
		builder.add_facets(points, colors, true)


## Low crenellated stone ring around a city (origin at the city's centre).
static func wall() -> ArrayMesh:
	return _cached("wall", _build_wall)


static func _build_wall() -> ArrayMesh:
	var builder := ClayBuilder.new()
	var radius := Vector2(0.41, 0.25)
	var count := 14
	for index in count:
		var from := Vector2(cos(TAU * index / count), sin(TAU * index / count)) * radius
		var to := Vector2(cos(TAU * (index + 1) / count), sin(TAU * (index + 1) / count)) * radius
		var middle := (from + to) * 0.5
		var direction := to - from
		var basis := Basis(Vector3.UP, atan2(-direction.y, direction.x))
		builder.add_bevelled_box(Transform3D(basis, Vector3(middle.x, 0.04, middle.y)), Vector3(direction.length() * 0.5 + 0.005, 0.04, 0.03), 0.008, _mute(STONE), 0.8)
		if index % 2 == 0:
			builder.add_bevelled_box(Transform3D(basis, Vector3(middle.x, 0.1, middle.y)), Vector3(direction.length() * 0.28, 0.025, 0.034), 0.006, _mute(STONE_DARK), 0.85)
	return builder.to_mesh()


## How far a city on a landmark plinth stands above the ground.
const PLINTH_HEIGHT := 0.036


## Brass plinth under the city and a mast with a pennant in the track colour and the track's topper (sail, lantern,
## bell): the only tall piece, so the protected city reads at a glance.
static func landmark(track: String) -> ArrayMesh:
	return _cached("landmark " + track, func() -> ArrayMesh: return _build_landmark(track))


static func _build_landmark(track: String) -> ArrayMesh:
	var builder := ClayBuilder.new()
	builder.add_prism(Transform3D.IDENTITY, _ellipse(Vector2(0.5, 0.3)), 0.028, _mute(Palette.BRASS_DARK), 0.8)
	builder.add_prism(_at(Vector3(0, 0.028, 0)), _ellipse(Vector2(0.46, 0.26)), 0.008, _mute(Palette.BRASS), 0.95)
	var mast := Vector3(0.05, 0.0, -0.19)
	builder.add_box(_at(mast + Vector3(0, 0.45, 0)), Vector3(0.012, 0.42, 0.012), _mute(Palette.WALNUT), 0.9)
	var colour := Palette.track_color(track)
	builder.add_bevelled_box(_at(mast + Vector3(0.1, 0.72, 0)), Vector3(0.1, 0.035, 0.008), 0.003, _mute(colour), 1.0)
	builder.add_pyramid(Transform3D(Basis(Vector3.UP, PI / 2) * Basis(Vector3.BACK, -PI / 2), mast + Vector3(0.2, 0.72, 0)), 0.035, 0.008, 0.05, _mute(colour), 1.0)
	var top := mast + Vector3(0, 0.87, 0)
	match track:
		SiTrack.HARBOUR:
			builder.add_pyramid(Transform3D(Basis.IDENTITY, top + Vector3(0.0, -0.19, 0)), 0.09, 0.008, 0.2, _mute(Palette.CARD_STOCK), 0.9)
			builder.add_sphere(Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 0.03), top + Vector3(0, 0.03, 0)), _mute(Palette.BRASS), 1.0)
		SiTrack.LAMPLIGHTERS:
			builder.add_bevelled_box(_at(top + Vector3(0, -0.02, 0)), Vector3.ONE * 0.05, 0.008, _mute(Palette.BRASS), 0.9)
			builder.add_bevelled_box(_at(top + Vector3(0, -0.02, 0)), Vector3(0.036, 0.036, 0.052), 0.004, _mute(Palette.FLAME_CORE), 1.0)
			builder.add_pyramid(Transform3D(Basis(Vector3.UP, PI / 4), top + Vector3(0, 0.03, 0)), 0.07, 0.07, 0.06, _mute(Palette.BRASS_DARK), 0.9)
		_:
			builder.add_gable(_at(top + Vector3(0, 0.03, 0)), 0.075, 0.055, 0.07, _mute(Palette.WALNUT_GROOVE), 0.9)
			var bell := PackedVector2Array([Vector2(0.0, -0.1), Vector2(0.028, -0.095), Vector2(0.045, -0.05), Vector2(0.08, -0.02), Vector2(0.0, -0.02)])
			builder.add_lathe(bell, _at(top + Vector3(0, 0.03, 0)), _mute(Palette.BRASS_LIGHT), 0.9, 8)
			builder.add_sphere(Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 0.016), top + Vector3(0, -0.075, 0)), _mute(Palette.BRASS_DARK), 1.0)
	return builder.to_mesh()


static func _ellipse(radius: Vector2, sides := 12) -> PackedVector2Array:
	var outline := PackedVector2Array()
	for index in sides:
		outline.append(Vector2(cos(TAU * index / sides), sin(TAU * index / sides)) * radius)
	return outline


## The Pedlar: a clay figure in a bark cloak with a cream pack and a lantern staff, on a gold coin (its point).
static func pedlar() -> ArrayMesh:
	return _cached("pedlar", _build_pedlar)


static func _build_pedlar() -> ArrayMesh:
	var builder := ClayBuilder.new()
	builder.add_lathe(PackedVector2Array([Vector2(0, 0.0), Vector2(0.14, 0.0), Vector2(0.14, 0.014), Vector2(0.0, 0.014)]), Transform3D.IDENTITY, _mute(Palette.TARGET), 0.9, 8)
	var cloak := PackedVector2Array([Vector2(0, 0.014), Vector2(0.095, 0.014), Vector2(0.085, 0.09), Vector2(0.05, 0.2), Vector2(0.05, 0.25), Vector2(0.0, 0.26)])
	builder.add_lathe(cloak, Transform3D.IDENTITY, _mute(Palette.LOG_BARK), 0.8, 8)
	builder.add_sphere(Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 0.042), Vector3(0, 0.3, 0)), _mute(ClayPalette.BONE), 0.9)
	var hat := PackedVector2Array([Vector2(0.0, 0.33), Vector2(0.045, 0.335), Vector2(0.09, 0.32), Vector2(0.09, 0.325), Vector2(0.05, 0.37), Vector2(0.0, 0.4)])
	builder.add_lathe(hat, Transform3D.IDENTITY, _mute(Palette.WALNUT), 0.9, 8)
	builder.add_bevelled_box(_at(Vector3(-0.11, 0.2, 0.0)), Vector3(0.06, 0.1, 0.09), 0.014, _mute(ClayPalette.PLASTER), 0.85)
	builder.add_box(_at(Vector3(-0.11, 0.2, 0.0)), Vector3(0.063, 0.012, 0.092), _mute(Palette.BRASS), 0.95)
	builder.add_box(_at(Vector3(-0.11, 0.26, 0.0)), Vector3(0.063, 0.01, 0.092), _mute(Palette.BADGE_NO), 0.95)
	builder.add_box(Transform3D(Basis(Vector3.BACK, 0.08), Vector3(0.115, 0.17, 0.03)), Vector3(0.008, 0.17, 0.008), _mute(Palette.BRASS_DARK), 0.9)
	builder.add_sphere(Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 0.02), Vector3(0.12, 0.34, 0.03)), _mute(Palette.FLAME_MID), 1.0)
	return builder.to_mesh()


## The walnut tide rack: {"body", "trim"}; seven brass sockets along +x, the last one danger red.
static func rack() -> Dictionary:
	return _cached("rack", _build_rack)


static func _build_rack() -> Dictionary:
	var body := ClayBuilder.new()
	var trim := ClayBuilder.new()
	body.add_bevelled_box(_at(Vector3(0, RACK_HALF.y, 0)), RACK_HALF, 0.012, _mute(Palette.WALNUT), 0.8)
	body.add_bevelled_box(_at(Vector3(0, RACK_HALF.y * 2.0 - 0.006, 0.02)), Vector3(RACK_HALF.x - 0.03, 0.008, 0.115), 0.004, _mute(Palette.WALNUT_GROOVE), 0.9)
	var rim_profile := PackedVector2Array([Vector2(0.105, 0.0), Vector2(0.14, 0.0), Vector2(0.14, 0.02), Vector2(0.105, 0.024)])
	for index in RACK_SOCKETS:
		var centre := socket_position(index) + Vector3(0, RACK_HALF.y * 2.0 - 0.004, 0)
		var last := index == RACK_SOCKETS - 1
		trim.add_lathe(rim_profile, _at(centre), _mute(Palette.HOT_NUMBER if last else Palette.BRASS), 1.0, 8)
		if last:
			var floor_profile := PackedVector2Array([Vector2(0.0, 0.0), Vector2(0.105, 0.0), Vector2(0.105, 0.006), Vector2(0.0, 0.006)])
			trim.add_lathe(floor_profile, _at(centre + Vector3(0, 0.001, 0)), _mute(Palette.TIDE_DANGER), 1.0, 8)
	return {"body": body.to_mesh(), "trim": trim.to_mesh()}


## Socket `index` (0 to 6) on the rack, on its ground.
static func socket_position(index: int) -> Vector3:
	return Vector3((index - 3) * RACK_PITCH, 0.0, 0.02)


## The top of the rack, where water tokens and the crest stand.
static func rack_top() -> float:
	return RACK_HALF.y * 2.0


## One risen-water token: a low blue clay lozenge with a pale crest.
static func water_token() -> ArrayMesh:
	return _cached("water", _build_water_token)


static func _build_water_token() -> ArrayMesh:
	var builder := ClayBuilder.new()
	builder.add_lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(0.1, 0.0), Vector2(0.1, 0.02), Vector2(0.075, 0.04), Vector2(0.0, 0.045)]), Transform3D.IDENTITY, _mute(Palette.WAVE), 0.8, 8)
	builder.add_pyramid(Transform3D(Basis(Vector3.UP, 0.4), Vector3(0.0, 0.04, 0.0)), 0.05, 0.05, 0.03, _mute(Palette.WAVE).lightened(0.2), 1.0)
	return builder.to_mesh()


## The tide marker: a wave crest standing on the current socket.
static func crest() -> ArrayMesh:
	return _cached("crest", _build_crest)


static func _build_crest() -> ArrayMesh:
	var builder := ClayBuilder.new()
	builder.add_lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(0.12, 0.0), Vector2(0.12, 0.03), Vector2(0.09, 0.06), Vector2(0.0, 0.07)]), Transform3D.IDENTITY, _mute(Palette.SEA), 0.8, 8)
	builder.add_sphere(Transform3D(Basis.IDENTITY.scaled(Vector3(0.11, 0.1, 0.09)), Vector3(0.0, 0.1, 0)), _mute(Palette.WAVE), 0.8)
	var tilt := Basis(Vector3.UP, 0.2) * Basis(Vector3.BACK, 0.45)
	builder.add_pyramid(Transform3D(tilt, Vector3(0.05, 0.12, 0.0)), 0.07, 0.03, 0.1, _mute(Palette.FLEECE), 1.0)
	builder.add_pyramid(Transform3D(tilt, Vector3(0.0, 0.06, 0.0)), 0.06, 0.035, 0.07, _mute(Palette.FLEECE), 1.0)
	return builder.to_mesh()


## Flat ink glyph on the plane y = `lift` of `transform` (x right, z down on the glyph), facing along its y.
static func add_glyph(builder: ClayBuilder, glyph: String, transform: Transform3D, size: float, lift: float, color: Color) -> void:
	var points := PackedVector3Array()
	var colors := PackedColorArray()
	for polygon in TideGlyphs.shapes(glyph):
		var triangles := Geometry2D.triangulate_polygon(polygon)
		for triangle in triangles.size() / 3:
			var corners: Array[Vector3] = []
			for offset in 3:
				var point := polygon[triangles[triangle * 3 + offset]]
				corners.append(transform * Vector3(point.x * size, lift, point.y * size))
			if (corners[1] - corners[0]).cross(corners[2] - corners[0]).dot(transform.basis.y) < 0.0:
				corners.reverse()
			points.append_array(corners)
			colors.append(color)
	builder.add_facets(points, colors, false)


## A flat square sheet of half size `half` on the plane y = `lift` of `transform`.
static func _quad_sheet(builder: ClayBuilder, transform: Transform3D, half: float, lift: float, color: Color) -> void:
	var corners: Array[Vector3] = [
		transform * Vector3(-half, lift, -half), transform * Vector3(half, lift, -half), transform * Vector3(half, lift, half), transform * Vector3(-half, lift, half),
	]
	var points := PackedVector3Array()
	for order in [[0, 1, 2], [0, 2, 3]]:
		var triangle: Array[Vector3] = [corners[order[0]], corners[order[1]], corners[order[2]]]
		if (triangle[1] - triangle[0]).cross(triangle[2] - triangle[0]).dot(transform.basis.y) < 0.0:
			triangle.reverse()
		points.append_array(triangle)
	builder.add_facets(points, PackedColorArray([color, color]), false)


## The event die's faces: its outward normal, the glyph's up, and the face (`SiDieFace`). Opposite faces pair a tide
## with a track, so the three faces the camera sees are never all alike.
const EVENT_DIE_FACES := [
	{"normal": Vector3.UP, "up": Vector3.BACK, "face": SiDieFace.TIDE},
	{"normal": Vector3.BACK, "up": Vector3.UP, "face": SiDieFace.HARBOUR},
	{"normal": Vector3.RIGHT, "up": Vector3.UP, "face": SiDieFace.LAMPLIGHTERS},
	{"normal": Vector3.LEFT, "up": Vector3.UP, "face": SiDieFace.TIDE},
	{"normal": Vector3.FORWARD, "up": Vector3.UP, "face": SiDieFace.FOUNDRY},
	{"normal": Vector3.DOWN, "up": Vector3.BACK, "face": SiDieFace.TIDE},
]


## The ivory event die: tide faces pale sea with ink waves, track faces the track colour with a pale field and glyph.
static func event_die() -> ArrayMesh:
	return _cached("event die", _build_event_die)


static func _build_event_die() -> ArrayMesh:
	var builder := ClayBuilder.new()
	builder.add_bevelled_box(Transform3D.IDENTITY, Vector3.ONE * DIE_HALF, 0.022, _mute(ClayPalette.BONE), 0.7)
	var ink := _mute(Palette.INK)
	for face: Dictionary in EVENT_DIE_FACES:
		var normal: Vector3 = face["normal"]
		var right: Vector3 = (face["up"] as Vector3).cross(normal).normalized()
		var transform := Transform3D(Basis(right, normal, normal.cross(right).normalized()), Vector3.ZERO)
		var kind: String = face["face"]
		if kind == SiDieFace.TIDE:
			_quad_sheet(builder, transform, 0.098, DIE_HALF + 0.001, _mute(TideGlyphs.pale(Palette.SEA, 0.55)))
			add_glyph(builder, "wave", transform, 0.19, DIE_HALF + 0.0022, ink)
			continue
		var colour := Palette.track_color(kind)
		_quad_sheet(builder, transform, 0.098, DIE_HALF + 0.001, _mute(colour))
		_quad_sheet(builder, transform, 0.079, DIE_HALF + 0.0016, _mute(TideGlyphs.pale(colour, 0.78)))
		add_glyph(builder, TideGlyphs.TRACK_GLYPHS[SiTrack.VALUES.find(kind)], transform, 0.145, DIE_HALF + 0.0022, ink)
	return builder.to_mesh()


## The turn that brings a face of `face` up (the first such face in `EVENT_DIE_FACES`), then turns by `yaw`.
static func event_die_orientation(face: String, yaw: float) -> Basis:
	for entry: Dictionary in EVENT_DIE_FACES:
		if entry["face"] != face:
			continue
		var normal: Vector3 = entry["normal"]
		var turn := Basis.IDENTITY if normal == Vector3.UP else Basis(Quaternion(normal, Vector3.UP))
		return Basis(Vector3.UP, yaw) * turn
	return Basis(Vector3.UP, yaw)


## The face of `SiDieFace` lying on top for a die turned by `basis`.
static func event_die_top(basis: Basis) -> String:
	var best := ""
	var height := -INF
	for entry: Dictionary in EVENT_DIE_FACES:
		var up := (basis * (entry["normal"] as Vector3)).y
		if up > height:
			height = up
			best = entry["face"]
	return best
