class_name ShipArt
extends RefCounted
## The sea pieces (design in doc/plans/ships-and-islands.md, wave 7): the ship, a low-poly hull with a double sail and
## an athwart topsail so it never shows end-on, in two meshes (hull and sails tinted with `ClayMaterials.piece`,
## mast and brass ball neutral); the corsair, a dark longboat with a ragged square sail; and the flat marks around
## them (the open-end ring and chevron, the corsair's blocked-edge dashes). Ships lie along x with the bow at +x.

## A ship is drawn at its model size, about 0.67 of an edge (a road piece is 0.62 of a hex side), sails inside the hull: a chain of ships on a route reads as single boats with a gap
## at every corner, like a chain of roads. The camera fit of the sea maps keeps them big enough on the screen.
const SHIP_SCALE := 1.0
## Half length and half beam of the drawn hull, for outlines and picking.
const HULL_HALF_LENGTH := 0.36 * SHIP_SCALE
const HULL_HALF_BEAM := 0.105 * SHIP_SCALE
const CORSAIR_SCALE := 1.2
const WALNUT := Color("#7B5634")
const BOOM := Color("#5A3E2A")
const BRASS := Color("#E8C77C")
const FOAM := Color("#E6F1EC")
const CREAM := Color("#E8DFC8")

static var _cache: Dictionary = {}


## Hull and sails in three greys; the seat tint carries the colour.
static func ship_tinted() -> ArrayMesh:
	return _cached("ship tinted", _ship_tinted_builder)


## The ship stowed in the supply: hull only, sails furled away (they go up when it is placed).
static func ship_stowed() -> ArrayMesh:
	return _cached("ship stowed", _ship_tinted_builder.bind(false))


## Mast, boom, masthead ball and bow foam in their own colours.
static func ship_neutral() -> ArrayMesh:
	return _cached("ship neutral", _ship_neutral_builder)


static func corsair() -> ArrayMesh:
	return _cached("corsair", _corsair_builder)


## Short red bars along the six edges of a sea tile: the corsair blocks ships there.
static func blocked_dashes() -> ArrayMesh:
	return _cached("blocked", _blocked_builder)


static func _cached(key: String, build: Callable) -> ArrayMesh:
	if not _cache.has(key):
		_cache[key] = (build.call() as ClayBuilder).to_mesh()
	return _cache[key]


static func _grey(value: float) -> Color:
	return Color(value, value, value)


static func _turned(origin := Vector3.ZERO) -> Transform3D:
	return Transform3D(Basis.IDENTITY, origin)


## An upright triangle in the x/y plane, `thickness` along z.
static func _sail(builder: ClayBuilder, points: Array, thickness: float, color: Color) -> void:
	var outline := PackedVector2Array()
	for point: Vector2 in points:
		outline.append(Vector2(point.x, -point.y))
	builder.add_prism(Transform3D(Basis(Vector3.RIGHT, PI / 2.0), Vector3(0.0, 0.0, -thickness / 2.0)), outline, thickness, color, 0.85)


static func _scaled(outline: PackedVector2Array, along: float, across: float) -> PackedVector2Array:
	var result := PackedVector2Array()
	for point in outline:
		result.append(Vector2(point.x * along, point.y * across))
	return result


static func _flip_y(points: PackedVector2Array) -> PackedVector2Array:
	var result := PackedVector2Array()
	for point in points:
		result.append(Vector2(point.x, -point.y))
	return result


static func _ship_tinted_builder(sails := true) -> ClayBuilder:
	var builder := ClayBuilder.new()
	var low := _grey(0.62)
	var main := _grey(0.84)
	var light := _grey(0.99)
	var outline := PackedVector2Array([Vector2(0.36, 0.0), Vector2(0.12, -0.105), Vector2(-0.22, -0.105), Vector2(-0.31, -0.075), Vector2(-0.31, 0.075), Vector2(-0.22, 0.105), Vector2(0.12, 0.105)])
	builder.add_prism(_turned(), _scaled(outline, 0.92, 0.9), 0.05, low, 0.7)
	builder.add_prism(_turned(Vector3(0.0, 0.05, 0.0)), outline, 0.055, main, 0.75)
	builder.add_prism(_turned(Vector3(0.0, 0.105, 0.0)), _scaled(outline, 0.8, 0.7), 0.012, light, 0.9)
	var bow := PackedVector2Array([Vector2(0.33, 0.0), Vector2(0.14, -0.08), Vector2(0.06, -0.08), Vector2(0.06, 0.08), Vector2(0.14, 0.08)])
	builder.add_prism(_turned(Vector3(0.0, 0.105, 0.0)), bow, 0.05, main, 0.8)
	builder.add_box(_turned(Vector3(-0.255, 0.14, 0.0)), Vector3(0.055, 0.035, 0.07), main, 0.8)
	if not sails:
		return builder
	# Main sail aft of the mast and a jib ahead of it, plus a narrow athwart topsail (inside the hull beam): some sail faces the camera at every edge angle.
	_sail(builder, [Vector2(0.0, 0.14), Vector2(0.0, 0.52), Vector2(-0.25, 0.16)], 0.024, light)
	_sail(builder, [Vector2(0.03, 0.16), Vector2(0.03, 0.42), Vector2(0.31, 0.14)], 0.02, main)
	var across := PackedVector2Array([Vector2(-0.1, -0.3), Vector2(0.1, -0.3), Vector2(0.07, -0.5), Vector2(-0.07, -0.5)])
	builder.add_prism(Transform3D(Basis(Vector3.UP, PI / 2.0) * Basis(Vector3.RIGHT, PI / 2.0), Vector3(0.015, 0.0, 0.0)), across, 0.02, main, 0.85)
	return builder


static func _ship_neutral_builder() -> ClayBuilder:
	var builder := ClayBuilder.new()
	builder.add_bevelled_box(_turned(Vector3(0.015, 0.31, 0.0)), Vector3(0.017, 0.2, 0.017), 0.005, WALNUT, 0.8)
	builder.add_bevelled_box(_turned(Vector3(-0.09, 0.15, 0.0)), Vector3(0.12, 0.01, 0.01), 0.004, BOOM, 0.8)
	builder.add_sphere(Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 0.026), Vector3(0.015, 0.525, 0.0)), BRASS, 0.9, 6)
	for side in [-1.0, 1.0]:
		var wedge := PackedVector2Array([Vector2(0.33, 0.0), Vector2(0.14, side * 0.16), Vector2(0.17, side * 0.1)])
		builder.add_prism(_turned(Vector3(0.0, 0.002, 0.0)), wedge, 0.006, FOAM, 1.0)
	return builder


## About 1.35 times a ship: dark double-ended hull with a cream strake, stem posts, a brass ball and a ragged square sail.
static func _corsair_builder() -> ClayBuilder:
	var builder := ClayBuilder.new()
	var dark := ClayPalette.DARK_CLAY
	var outline := PackedVector2Array([Vector2(0.4, 0.0), Vector2(0.26, -0.12), Vector2(-0.26, -0.12), Vector2(-0.4, 0.0), Vector2(-0.26, 0.12), Vector2(0.26, 0.12)])
	builder.add_prism(_turned(), _scaled(outline, 0.9, 0.88), 0.06, ClayPalette.shade(dark, 0.78), 0.7)
	builder.add_prism(_turned(Vector3(0.0, 0.06, 0.0)), outline, 0.07, dark, 0.75)
	builder.add_prism(_turned(Vector3(0.0, 0.13, 0.0)), _scaled(outline, 0.8, 0.72), 0.012, ClayPalette.shade(dark, 1.35), 0.9)
	builder.add_prism(_turned(Vector3(0.0, 0.088, 0.0)), _scaled(outline, 1.012, 1.012), 0.018, CREAM, 0.95)
	builder.add_prism(_turned(Vector3(0.0, 0.13, 0.0)), PackedVector2Array([Vector2(0.4, 0.0), Vector2(0.33, -0.05), Vector2(0.33, 0.05)]), 0.16, dark, 0.8)
	builder.add_prism(_turned(Vector3(0.0, 0.13, 0.0)), PackedVector2Array([Vector2(-0.4, 0.0), Vector2(-0.33, -0.05), Vector2(-0.33, 0.05)]), 0.11, dark, 0.8)
	builder.add_sphere(Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 0.032), Vector3(0.375, 0.305, 0.0)), BRASS, 0.9, 6)
	builder.add_bevelled_box(_turned(Vector3(0.0, 0.36, 0.0)), Vector3(0.018, 0.24, 0.018), 0.006, ClayPalette.WOOD_BROWN, 0.8)
	builder.add_bevelled_box(_turned(Vector3(0.0, 0.56, 0.0)), Vector3(0.012, 0.012, 0.2), 0.004, ClayPalette.WOOD_BROWN, 0.8)
	var half := 0.19
	var athwart := Transform3D(Basis(Vector3.UP, PI / 2.0) * Basis(Vector3.RIGHT, PI / 2.0), Vector3.ZERO)
	var sail := PackedVector2Array([Vector2(-half, 0.55), Vector2(half, 0.55), Vector2(half, 0.27), Vector2(half * 0.45, 0.33), Vector2(0.0, 0.25), Vector2(-half * 0.45, 0.33), Vector2(-half, 0.27)])
	builder.add_prism(athwart, _flip_y(sail), 0.02, dark, 0.8)
	var hem := PackedVector2Array([Vector2(-half, 0.5), Vector2(half, 0.5), Vector2(half, 0.44), Vector2(-half, 0.44)])
	builder.add_prism(athwart, _flip_y(hem), 0.026, CREAM, 0.95)
	return builder


static func _blocked_builder() -> ClayBuilder:
	var builder := ClayBuilder.new()
	var color := ClayPalette.mute(Palette.DANGER).lerp(Color("#D2574B"), 0.3)
	for index in 6:
		var angle := deg_to_rad(60.0 * index)
		var middle := Vector3(cos(angle), 0.0, sin(angle)) * (WaterArt.APOTHEM - 0.09)
		var turn := Basis(Vector3.UP, -angle + PI / 2.0)
		for step in [-0.36, 0.0, 0.36]:
			builder.add_box(Transform3D(turn, middle + turn * Vector3(step, 0.004, 0.0)), Vector3(0.1, 0.004, 0.012), color, 1.0)
	return builder


## A flat elliptic ring in the xz plane (the open-end lantern ring under a ship).
static func ring(radius_x: float, radius_z: float, width: float, segments := 28) -> ArrayMesh:
	var points := PackedVector3Array()
	for index in segments:
		var first := TAU * index / segments
		var second := TAU * (index + 1) / segments
		var outer_first := Vector3(cos(first) * radius_x, 0.0, sin(first) * radius_z)
		var outer_second := Vector3(cos(second) * radius_x, 0.0, sin(second) * radius_z)
		var inner_first := Vector3(cos(first) * (radius_x - width), 0.0, sin(first) * (radius_z - width))
		var inner_second := Vector3(cos(second) * (radius_x - width), 0.0, sin(second) * (radius_z - width))
		points.append_array([outer_first, outer_second, inner_first, outer_second, inner_second, inner_first])
	return _flat(points)


## A flat chevron pointing along +x (ahead of an open bow).
static func chevron(length: float, half: float, thickness: float) -> ArrayMesh:
	var tip := Vector3(length, 0.0, 0.0)
	var notch := Vector3(length - thickness * 1.4, 0.0, 0.0)
	return _flat(PackedVector3Array([
		tip, Vector3(0.0, 0.0, -half), Vector3(thickness, 0.0, -half), tip, Vector3(thickness, 0.0, -half), notch,
		tip, notch, Vector3(thickness, 0.0, half), tip, Vector3(thickness, 0.0, half), Vector3(0.0, 0.0, half),
	]))


## Triangles facing up whatever their winding, with up normals.
static func _flat(points: PackedVector3Array) -> ArrayMesh:
	var fixed := PackedVector3Array()
	var normals := PackedVector3Array()
	for index in range(0, points.size(), 3):
		var first := points[index]
		var second := points[index + 1]
		var third := points[index + 2]
		var upward := (second - first).cross(third - first).y > 0.0
		fixed.append_array([first, third, second] if upward else [first, second, third])
	for index in fixed.size():
		normals.append(Vector3.UP)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = fixed
	arrays[Mesh.ARRAY_NORMAL] = normals
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
