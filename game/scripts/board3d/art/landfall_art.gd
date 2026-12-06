class_name LandfallArt
extends RefCounted
## The landfall marker: a walnut post with a pennant in the seat colour and a gold points chip ("+2") hung on it like
## a port sign, one per seat on each island it earned.

const FONT := "res://theme/fonts/Bitter-Bold.res"
const POINTS_TEXT := "+2"
const CHIP_POSITION := Vector3(0.0, 0.34, 0.09)
const CHIP_TILT := deg_to_rad(52.0)
const CHIP_SCALE := 1.15
const TEXT_HEIGHT := 0.3
const FONT_SIZE := 96

static var _cache: Dictionary = {}


## The pennant, white clay; tint it with `ClayMaterials.piece(seat)`.
static func pennant() -> ArrayMesh:
	if not _cache.has("pennant"):
		var builder := ClayBuilder.new()
		var outline := PackedVector2Array([Vector2(0.012, -0.62), Vector2(0.012, -0.44), Vector2(0.24, -0.53)])
		builder.add_prism(Transform3D(Basis(Vector3.RIGHT, PI / 2.0), Vector3(0.0, 0.0, -0.015)), outline, 0.03, Color(0.98, 0.98, 0.98), 0.85)
		_cache["pennant"] = builder.to_mesh()
	return _cache["pennant"]


static func post() -> ArrayMesh:
	if not _cache.has("post"):
		var builder := ClayBuilder.new()
		builder.add_bevelled_box(Transform3D(Basis.IDENTITY, Vector3(0.0, 0.31, 0.0)), Vector3(0.016, 0.31, 0.016), 0.005, ShipArt.WALNUT, 0.8)
		builder.add_sphere(Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 0.02), Vector3(0.0, 0.645, 0.0)), ShipArt.BRASS, 0.9, 6)
		_cache["post"] = builder.to_mesh()
	return _cache["post"]


## The gold points chip: a lathe disc with a brass rim and a cream face; the text is a label on it.
static func points_chip() -> ArrayMesh:
	if not _cache.has("chip"):
		var builder := ClayBuilder.new()
		var rim := PackedVector2Array([Vector2(0.0, 0.0), Vector2(0.29, 0.0), Vector2(0.29, 0.04), Vector2(0.28, 0.06), Vector2(0.0, 0.06)])
		builder.add_lathe(rim, Transform3D.IDENTITY, ClayPalette.mute(Palette.TARGET), 0.8, 8)
		var face := PackedVector2Array([Vector2(0.0, 0.062), Vector2(0.22, 0.062), Vector2(0.22, 0.066), Vector2(0.0, 0.066)])
		builder.add_lathe(face, Transform3D.IDENTITY, ClayPalette.mute(ClayPalette.CHIP_FACE), 0.95, 8)
		_cache["chip"] = builder.to_mesh()
	return _cache["chip"]


## The "+2" lying on the chip's face.
static func points_label() -> Label3D:
	var label := Label3D.new()
	label.text = POINTS_TEXT
	label.font = load(FONT)
	label.font_size = FONT_SIZE
	label.pixel_size = TEXT_HEIGHT / FONT_SIZE
	label.modulate = Palette.INK
	label.shaded = false
	label.outline_size = 0
	label.rotation.x = -PI / 2.0
	label.position = Vector3(0.0, 0.072, 0.0)
	return label
