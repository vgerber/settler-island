class_name PortArt
extends RefCounted
## A port: a plank pier and, separately, a flag with the ratio. The pier is built along local +x starting
## at the coast edge midpoint (origin), `PIER_LENGTH` out over the sea; turn it with
## `Basis(Vector3.UP, atan2(-outward.y, outward.x))` for a 2D outward direction. The flag stands on the pier tip
## and is never rotated, so its text always reads for the fixed camera. Pier planks sit on y = `DECK_HEIGHT`
## above the table (the sea surface is at `TableArt.SEA_LEVEL`).

const PIER_LENGTH := 0.82
const DECK_HEIGHT := 0.11
const FLAG_TILT := 0.5
const FLAG_HEIGHT := 0.3
const ROUNDEL_SIDES := 12
const ROUNDEL_LIFT := 0.0006

const LIBRARY := "ports"

static var _flags: Dictionary = {}


## `resource` is a `SiResource` value for a 2:1 port (its sacks and crate lids show the resource) or "" for 3:1.
static func pier(resource := "") -> ArrayMesh:
	return ModelLibrary.mesh(LIBRARY, _model("pier", resource))


static func pier_builder(resource := "") -> ClayBuilder:
	return ModelLibrary.builder(LIBRARY, _model("pier", resource))


static func _model(kind: String, resource: String) -> String:
	return "%s_%s" % [kind, "generic" if resource.is_empty() else resource.to_lower()]


## Flag with the ratio; `resource` is a `SiResource` value for a 2:1 port or "" for a 3:1 port. The origin is
## the foot of the pole.
static func flag(ratio: int, resource: String) -> ArrayMesh:
	var key := "%d:%s" % [ratio, resource]
	if not _flags.has(key):
		_flags[key] = flag_builder(ratio, resource).to_mesh()
	return _flags[key]


static func flag_builder(ratio: int, resource: String) -> ClayBuilder:
	var cloth := ClayPalette.mute(Palette.CARD_STOCK if resource.is_empty() else Palette.resource_color(resource))
	var ink := Palette.INK if cloth.get_luminance() > 0.4 else Palette.CARD_STOCK
	var result := ModelLibrary.builder(LIBRARY, _model("flag", resource))
	var plate_basis := Basis(Vector3.RIGHT, FLAG_TILT)
	var plate_centre := Vector3(0.0, FLAG_HEIGHT + 0.03, 0.0)
	var surface := plate_centre + plate_basis * Vector3(0.0, 0.016 + 0.003, 0.0)
	var face := Transform3D(plate_basis, surface)
	if resource.is_empty():
		StrokeFont.add_text(result, "%d:1" % ratio, face, 0.08, 0.016, ink)
		return result
	_add_resource_mark(result, face, ratio, resource, ink)
	return result


## A 2:1 flag: a card-stock roundel with the flat resource icon on the left, the ratio on the right.
static func _add_resource_mark(result: ClayBuilder, face: Transform3D, ratio: int, resource: String, ink: Color) -> void:
	var centre := Vector2(-0.052, 0.0)
	var rim: Array[Vector3] = []
	for side in ROUNDEL_SIDES:
		var around := Vector2.from_angle(TAU * side / ROUNDEL_SIDES) * 0.07 + centre
		rim.append(face * Vector3(around.x, ROUNDEL_LIFT, around.y))
	var points := PackedVector3Array()
	var colors := PackedColorArray()
	for side in ROUNDEL_SIDES:
		points.append_array([face * Vector3(centre.x, ROUNDEL_LIFT, centre.y), rim[side], rim[(side + 1) % ROUNDEL_SIDES]])
		colors.append(ClayPalette.mute(Palette.CREAM_MUTED.lerp(Palette.CARD_STOCK, 0.3)))
	result.add_facets(points, colors)
	FlatIconArt.add(result, resource, face, centre, 0.105, ROUNDEL_LIFT)
	StrokeFont.add_text(result, "%d:1" % ratio, face.translated_local(Vector3(0.07, 0.0, 0.0)), 0.055, 0.013, ink)
