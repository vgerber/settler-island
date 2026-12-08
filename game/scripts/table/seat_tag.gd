class_name SeatTag
extends RefCounted
## What makes an opponent's station readable from the camera: a paper name tag floating above the stand (the seat's
## shape and colour band, the name in ink, a brass border when the seat is on the move) and the brass frame laid on
## the table around the stand's footprint (strong for the seat on the move, thin and dim for the partner who builds
## next).

const FONT := preload("res://theme/fonts/Bitter-Bold.res")
## The tag floats this high above the stand's origin and leans back toward the default camera.
const HEIGHT := 1.55
## The far station's tag floats lower: from the camera it would stand under the toast strip at the top.
const BACK_HEIGHT := 1.0
const PAPER_HEIGHT := 0.66
const BORDER := 0.06
const BAND_WIDTH := 0.18
const CHIP_SIZE := 0.44
const PADDING := 0.13
const FONT_SIZE := 64
const TEXT_PIXEL := 0.0062
const MAX_WIDTH := 3.2
## Layers of the tag stand this far apart along its normal, so they never fight over depth.
const LAYER := 0.008
const CHIP_PIXELS := 48

## The frame: its half size on the table (the stand is 0.95 by 0.3), bar thickness and height.
const FRAME_HALF := Vector2(1.16, 0.52)
const FRAME_ACTIVE_BAR := 0.11
const FRAME_PARTNER_BAR := 0.06
const FRAME_HEIGHT := 0.03

static var _materials: Dictionary = {}


## The tag of `seat` named `text`; `active` is the seat on the move.
static func tag(seat: int, text: String, active: bool) -> Node3D:
	var root := Node3D.new()
	root.name = "Tag"
	root.rotation.x = -deg_to_rad(CameraRig.DEFAULT_PITCH)
	var pixel := TEXT_PIXEL
	var text_width := FONT.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x * pixel
	var lead := BAND_WIDTH + PADDING + CHIP_SIZE + PADDING * 0.6
	var width := lead + text_width + PADDING
	if width > MAX_WIDTH:
		pixel *= (MAX_WIDTH - lead - PADDING) / text_width
		width = MAX_WIDTH
	var border := Palette.FOCUS_ON_DARK if active else SeatStationArt.WALNUT
	var border_width := BORDER * (1.5 if active else 1.0)
	_quad(root, Vector2(width + border_width * 2.0, PAPER_HEIGHT + border_width * 2.0), Vector2.ZERO, border, 0.0)
	_quad(root, Vector2(width, PAPER_HEIGHT), Vector2.ZERO, Palette.PARCHMENT, LAYER)
	_quad(root, Vector2(BAND_WIDTH, PAPER_HEIGHT), Vector2(-width / 2.0 + BAND_WIDTH / 2.0, 0.0), Palette.seat_color(seat), LAYER * 2.0)
	root.add_child(_chip(seat, Vector2(-width / 2.0 + BAND_WIDTH + PADDING + CHIP_SIZE / 2.0, 0.0)))
	root.add_child(_label(text, pixel, Vector2(-width / 2.0 + lead, 0.0)))
	return root


## The brass frame around the stand: bright and thick for the seat on the move, thin and dim for the partner.
static func frame(active: bool) -> Node3D:
	var root := Node3D.new()
	root.name = "Frame"
	var bar := FRAME_ACTIVE_BAR if active else FRAME_PARTNER_BAR
	var color := SeatStationArt.BRASS_LIGHT if active else SeatStationArt.BRASS
	var material := _material(color)
	var long := Vector3(FRAME_HALF.x * 2.0, FRAME_HEIGHT, bar)
	var short := Vector3(bar, FRAME_HEIGHT, FRAME_HALF.y * 2.0 - bar * 2.0)
	for side in [-1.0, 1.0]:
		_bar(root, long, Vector3(0.0, FRAME_HEIGHT / 2.0, side * (FRAME_HALF.y - bar / 2.0)), material)
		_bar(root, short, Vector3(side * (FRAME_HALF.x - bar / 2.0), FRAME_HEIGHT / 2.0, 0.0), material)
	return root


static func _bar(parent: Node3D, size: Vector3, position: Vector3, material: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = position
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)


static func _quad(parent: Node3D, size: Vector2, centre: Vector2, color: Color, layer: float) -> void:
	var mesh := QuadMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = _material(color)
	instance.position = Vector3(centre.x, centre.y, layer)
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)


static func _chip(seat: int, centre: Vector2) -> Sprite3D:
	var sprite := Sprite3D.new()
	sprite.texture = HudSeatChip.texture(seat, CHIP_PIXELS)
	sprite.pixel_size = CHIP_SIZE / CHIP_PIXELS
	sprite.shaded = false
	sprite.position = Vector3(centre.x, centre.y, LAYER * 3.0)
	return sprite


static func _label(text: String, pixel: float, centre: Vector2) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.font = FONT
	label.font_size = FONT_SIZE
	label.pixel_size = pixel
	label.modulate = Palette.INK
	label.outline_size = 0
	label.shaded = false
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.position = Vector3(centre.x, centre.y, LAYER * 3.0)
	return label


static func _material(color: Color) -> StandardMaterial3D:
	var key := str(color)
	if not _materials.has(key):
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = color
		_materials[key] = material
	return _materials[key]
