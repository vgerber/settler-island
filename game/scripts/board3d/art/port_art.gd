class_name PortArt
extends RefCounted
## A port: a plank pier and, separately, a sign with the ratio. The pier is built along local +x starting
## at the coast edge midpoint (origin), `PIER_LENGTH` out over the sea; turn it with
## `Basis(Vector3.UP, atan2(-outward.y, outward.x))` for a 2D outward direction. The sign stands on the pier tip
## and is never rotated, so its text always reads for the fixed camera. Pier planks sit on y = `DECK_HEIGHT`
## above the table (the sea surface is at `TableArt.SEA_LEVEL`).

const PIER_LENGTH := 0.82
const DECK_HEIGHT := 0.11
## The sign's post stands this far out from the coast, on the last planks of the pier.
const SIGN_DISTANCE := PIER_LENGTH - 0.08
## The plate faces the camera at the default pitch of 55 degrees: its normal leans 35 degrees toward +z.
const SIGN_TILT := deg_to_rad(35.0)
## Low on its post, so the plate never stands in front of the pieces on the port's corners.
const SIGN_HEIGHT := 0.15
## The ratio is as tall as the stroke text of a number chip allows on a sign that fits beside a pier.
const TEXT_HEIGHT := 0.18
const STROKE_WIDTH := 0.036
const ICON_SIZE := 0.2
const ROUNDEL_RADIUS := 0.115
const ROUNDEL_SIDES := 16
const PADDING := 0.04
const ICON_GAP := 0.025
const PLATE_DEPTH := 0.27
const MIN_PLATE_WIDTH := 0.42
## The coloured board behind the paper face shows this wide around it.
const RIM_WIDTH := 0.022
const BOARD_HALF_THICKNESS := 0.014
const FACE_HALF_THICKNESS := 0.005
const POST_HALF_WIDTH := 0.022
const INLAY_LIFT := 0.003

const LIBRARY := "ports"

static var _signs: Dictionary = {}


## `resource` is a `SiResource` value for a 2:1 port (its sacks and crate lids show the resource) or "" for 3:1.
static func pier(resource := "") -> ArrayMesh:
	return ModelLibrary.mesh(LIBRARY, _model("pier", resource))


static func pier_builder(resource := "") -> ClayBuilder:
	return ModelLibrary.builder(LIBRARY, _model("pier", resource))


static func _model(kind: String, resource: String) -> String:
	return "%s_%s" % [kind, "generic" if resource.is_empty() else resource.to_lower()]


## Sign with the ratio; `resource` is a `SiResource` value for a 2:1 port or "" for a 3:1 port. The origin is
## the foot of the post. Dark ink on a paper face, framed by the resource colour (walnut for 3:1), the ratio large
## and the resource icon on a roundel left of it.
static func flag(ratio: int, resource: String) -> ArrayMesh:
	var key := "%d:%s" % [ratio, resource]
	if not _signs.has(key):
		_signs[key] = flag_builder(ratio, resource).to_mesh()
	return _signs[key]


## The plate centre of a sign, relative to the foot of its post: y is the plate normal, -z the text's up.
static func plate_frame() -> Transform3D:
	return Transform3D(Basis(Vector3.RIGHT, SIGN_TILT), Vector3(0.0, SIGN_HEIGHT, 0.0))


static func flag_builder(ratio: int, resource: String) -> ClayBuilder:
	var text := "%d:1" % ratio
	var text_width := StrokeFont.text_width(text) * TEXT_HEIGHT
	var content_width := text_width if resource.is_empty() else ROUNDEL_RADIUS * 2.0 + ICON_GAP + text_width
	var half_width := maxf(content_width + PADDING * 2.0, MIN_PLATE_WIDTH) * 0.5
	var frame := Palette.WALNUT if resource.is_empty() else Palette.resource_color(resource)
	var plate := plate_frame()
	var result := ClayBuilder.new()
	var post_top := SIGN_HEIGHT - BOARD_HALF_THICKNESS
	result.add_bevelled_box(Transform3D(Basis.IDENTITY, Vector3(0.0, post_top * 0.5, 0.0)), Vector3(POST_HALF_WIDTH, post_top * 0.5, POST_HALF_WIDTH), 0.008, ClayPalette.mute(Palette.WALNUT))
	result.add_bevelled_box(plate, Vector3(half_width, BOARD_HALF_THICKNESS, PLATE_DEPTH * 0.5), 0.01, ClayPalette.mute(frame), 0.6)
	var face_offset := BOARD_HALF_THICKNESS + FACE_HALF_THICKNESS
	var face_half := Vector3(half_width - RIM_WIDTH, FACE_HALF_THICKNESS, PLATE_DEPTH * 0.5 - RIM_WIDTH)
	result.add_bevelled_box(plate.translated_local(Vector3(0.0, face_offset, 0.0)), face_half, 0.004, ClayPalette.mute(ClayPalette.CHIP_FACE), 0.85)
	var face := plate.translated_local(Vector3(0.0, face_offset + FACE_HALF_THICKNESS + INLAY_LIFT, 0.0))
	if resource.is_empty():
		StrokeFont.add_text(result, text, face, TEXT_HEIGHT, STROKE_WIDTH, Palette.INK)
		return result
	var roundel_centre := Vector2(-content_width * 0.5 + ROUNDEL_RADIUS, 0.0)
	_add_roundel(result, face, roundel_centre, resource)
	FlatIconArt.add(result, resource, face, roundel_centre, ICON_SIZE, 0.0)
	var text_centre := content_width * 0.5 - text_width * 0.5
	StrokeFont.add_text(result, text, face.translated_local(Vector3(text_centre, 0.0, 0.0)), TEXT_HEIGHT, STROKE_WIDTH, Palette.INK)
	return result


## A pale disc of the resource colour under the icon, like the field of a resource card.
static func _add_roundel(result: ClayBuilder, face: Transform3D, centre: Vector2, resource: String) -> void:
	var fill := ClayPalette.mute(Palette.resource_color(resource)).lerp(ClayPalette.CHIP_FACE, CardArt.FIELD_PALE)
	var points := PackedVector3Array()
	var colors := PackedColorArray()
	for side in ROUNDEL_SIDES:
		var first := Vector2.from_angle(TAU * side / ROUNDEL_SIDES) * ROUNDEL_RADIUS + centre
		var second := Vector2.from_angle(TAU * (side + 1) / ROUNDEL_SIDES) * ROUNDEL_RADIUS + centre
		points.append_array([face * Vector3(centre.x, 0.0, centre.y), face * Vector3(first.x, 0.0, first.y), face * Vector3(second.x, 0.0, second.y)])
		colors.append(fill)
	result.add_facets(points, colors)
