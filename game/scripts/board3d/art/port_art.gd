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
## Bitter Bold digits are this share of the em size `TextHeight` gives a `Label3D`.
const DIGIT_SHARE := 0.72
const TEXT_SIZE := 0.25
const TEXT_HEIGHT := TEXT_SIZE * DIGIT_SHARE
## Width of the text "2:1" relative to its em size.
const TEXT_WIDTH_SHARE := 1.5
const DISC_RADIUS := 0.115
const DISC_HEIGHT := 0.012
const PADDING := 0.05
const DISC_GAP := 0.03
const PLATE_DEPTH := 0.27
const MIN_PLATE_WIDTH := 0.42
const PLATE_HALF_THICKNESS := 0.014
const RIM_LINE := 0.008
const RIM_LINE_HALF_HEIGHT := 0.003
const POST_HALF_WIDTH := 0.022
const LABEL_LIFT := 0.008
const WALNUT := Color("#5A3E2A")
const WALNUT_TOP := Color("#7B5634")
const WALNUT_GROOVE := Color("#3F2B1A")
const BRASS := Color("#C9A46A")
const BRASS_LIGHT := Color("#E8C77C")

const LIBRARY := "ports"

static var _signs: Dictionary = {}


## `resource` is a `SiResource` value for a 2:1 port (its sacks and crate lids show the resource) or "" for 3:1.
static func pier(resource := "") -> ArrayMesh:
	return ModelLibrary.mesh(LIBRARY, _model("pier", resource))


static func pier_builder(resource := "") -> ClayBuilder:
	return ModelLibrary.builder(LIBRARY, _model("pier", resource))


static func _model(kind: String, resource: String) -> String:
	return "%s_%s" % [kind, "generic" if resource.is_empty() else resource.to_lower()]


## Sign with the ratio; `resource` is a `SiResource` value for a 2:1 port or "" for a 3:1 port. The origin is the
## foot of the post. A walnut plate with a brass rim line like the table's plates; a 2:1 sign carries a card-stock
## disc with the resource glyph left of the ratio, which `label` adds as a `Label3D`.
static func flag(ratio: int, resource: String) -> ArrayMesh:
	var key := "%d:%s" % [ratio, resource]
	if not _signs.has(key):
		_signs[key] = flag_builder(ratio, resource).to_mesh()
	return _signs[key]


## The plate centre of a sign, relative to the foot of its post: y is the plate normal, -z the text's up.
static func plate_frame() -> Transform3D:
	return Transform3D(Basis(Vector3.RIGHT, SIGN_TILT), Vector3(0.0, SIGN_HEIGHT, 0.0))


static func _half_width(resource: String) -> float:
	var content := TEXT_SIZE * TEXT_WIDTH_SHARE
	if not resource.is_empty():
		content += DISC_RADIUS * 2.0 + DISC_GAP
	return maxf(content + PADDING * 2.0, MIN_PLATE_WIDTH) * 0.5


## Plate-local x of the text centre and of the disc centre.
static func _text_x(resource: String) -> float:
	if resource.is_empty():
		return 0.0
	return (DISC_RADIUS * 2.0 + DISC_GAP) * 0.5


## The ratio, flat on the plate and tilted with it (not billboarded); a child of the sign's mesh node.
static func label(ratio: int, resource: String) -> Label3D:
	var flat := Basis(Vector3.RIGHT, -PI * 0.5)
	var top := PLATE_HALF_THICKNESS + LABEL_LIFT
	var place := plate_frame() * Transform3D(flat, Vector3(_text_x(resource), top, 0.0))
	return TableText.label("%d:1" % ratio, TEXT_SIZE, place)


static func flag_builder(ratio: int, resource: String) -> ClayBuilder:
	var half_width := _half_width(resource)
	var plate := plate_frame()
	var result := ClayBuilder.new()
	var post_top := SIGN_HEIGHT - PLATE_HALF_THICKNESS
	result.add_bevelled_box(Transform3D(Basis.IDENTITY, Vector3(0.0, post_top * 0.5, 0.0)), Vector3(POST_HALF_WIDTH, post_top * 0.5, POST_HALF_WIDTH), 0.008, WALNUT_GROOVE, 0.7)
	result.add_bevelled_box(plate, Vector3(half_width, PLATE_HALF_THICKNESS, PLATE_DEPTH * 0.5), 0.01, WALNUT, 0.7)
	var rim_y := PLATE_HALF_THICKNESS + RIM_LINE_HALF_HEIGHT
	var inset := RIM_LINE * 0.5 + 0.004
	for side in [-1.0, 1.0]:
		var along := plate.translated_local(Vector3(0.0, rim_y, side * (PLATE_DEPTH * 0.5 - inset)))
		result.add_box(along, Vector3(half_width - inset, RIM_LINE_HALF_HEIGHT, RIM_LINE * 0.5), BRASS, 0.9)
		var across := plate.translated_local(Vector3(side * (half_width - inset), rim_y, 0.0))
		result.add_box(across, Vector3(RIM_LINE * 0.5, RIM_LINE_HALF_HEIGHT, PLATE_DEPTH * 0.5 - inset * 2.0), BRASS_LIGHT, 0.9)
	if not resource.is_empty():
		_add_disc(result, plate.translated_local(Vector3(-_text_x(resource), PLATE_HALF_THICKNESS, 0.0)), resource)
	return result


## A card-stock chip with a brown rim and the resource glyph on it, like the table's chips.
static func _add_disc(result: ClayBuilder, base: Transform3D, resource: String) -> void:
	var outer := PackedVector2Array([Vector2(DISC_RADIUS, 0.0), Vector2(DISC_RADIUS, DISC_HEIGHT - 0.004), Vector2(DISC_RADIUS - 0.012, DISC_HEIGHT)])
	result.add_lathe(outer, base, ClayPalette.mute(Palette.CHIP_RIM), 0.7, 12)
	var face := PackedVector2Array([Vector2(DISC_RADIUS - 0.012, DISC_HEIGHT - 0.003), Vector2(DISC_RADIUS - 0.02, DISC_HEIGHT + 0.001), Vector2(0.0, DISC_HEIGHT + 0.001)])
	result.add_lathe(face, base, ClayPalette.mute(ClayPalette.CHIP_FACE), 0.95, 12)
	FlatIconArt.add(result, resource, base.translated_local(Vector3(0.0, DISC_HEIGHT + 0.001, 0.0)), Vector2.ZERO, DISC_RADIUS * 1.5, 0.0)
