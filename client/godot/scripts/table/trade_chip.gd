class_name TradeChip
extends TableControl
## One player on the trade mat: a clay plate in the seat colour with a state token (waiting, accepted, declined) and
## the name. A dimmed chip is a player the offer does not go to, or one who declined. It stays on the mat when it
## cannot be clicked.

const HALF := Vector3(0.3, 0.035, 0.075)
const BEVEL := 0.012
const NAME_HEIGHT := 0.1
const NAME_WIDTH := 0.38
const NAME_X := 0.1
const TOKEN_X := -0.18
const TOKEN_SCALE := 0.95
const DIM_BLEND := 0.7
const DIM_GREY := Color(0.38, 0.36, 0.33)

static var _meshes: Dictionary[String, ArrayMesh] = {}

var seat := -1
var _body := MeshInstance3D.new()
var _token := MeshInstance3D.new()
var _name: Label3D = null
var _token_kind := ""
var _dimmed := false


func _init() -> void:
	super()
	pick_offset = Vector3(0.0, HALF.y * 2.0, 0.0)
	set_rim_radius(HALF.x)
	_rim.scale.z = HALF.z / HALF.x
	_body.material_override = ClayMaterials.terrain()
	visual.add_child(_body)
	_token.material_override = ClayMaterials.terrain()
	_token.position = Vector3(TOKEN_X, HALF.y * 2.0, 0.0)
	_token.scale = Vector3.ONE * TOKEN_SCALE
	visual.add_child(_token)
	var flat := Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(NAME_X, HALF.y * 2.0 + 0.003, 0.0))
	_name = TableText.label("", NAME_HEIGHT, flat)
	visual.add_child(_name)
	# The chip stays on the mat when it cannot be clicked.
	set_lid(Node3D.new())


## Shows `seat_name` on the plate of `for_seat`, with `token` (a `SeatStationArt` kind, or "" for none) and `dimmed`.
func show_player(for_seat: int, seat_name: String, token: String, dimmed: bool) -> void:
	seat = for_seat
	_dimmed = dimmed
	_body.mesh = _plate(for_seat, dimmed)
	_name.text = seat_name
	var fill := _fill(for_seat, dimmed)
	_name.modulate = Palette.readable_on(fill)
	var width := NAME_WIDTH if token.is_empty() else NAME_WIDTH - 0.04
	var height := minf(NAME_HEIGHT, width / (maxf(seat_name.length(), 1.0) * TableText.GLYPH_WIDTH))
	_name.pixel_size = height / TableText.FONT_SIZE
	_name.position.x = NAME_X if not token.is_empty() else 0.0
	_token.visible = not token.is_empty()
	if token != _token_kind and not token.is_empty():
		_token.mesh = SeatStationArt.token(token)
	_token_kind = token


func is_dimmed() -> bool:
	return _dimmed


func token_kind() -> String:
	return _token_kind


static func _fill(for_seat: int, dimmed: bool) -> Color:
	var colour := Palette.seat_color(for_seat)
	return colour.lerp(DIM_GREY, DIM_BLEND) if dimmed else colour


static func _plate(for_seat: int, dimmed: bool) -> ArrayMesh:
	var key := "%d_%s" % [for_seat % Palette.SEAT_COLORS.size(), dimmed]
	if not _meshes.has(key):
		var builder := ClayBuilder.new()
		builder.add_bevelled_box(Transform3D(Basis.IDENTITY, Vector3(0.0, HALF.y, 0.0)), HALF, BEVEL, _fill(for_seat, dimmed), 0.75)
		_meshes[key] = builder.to_mesh()
	return _meshes[key]
