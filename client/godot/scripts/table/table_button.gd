class_name TableButton
extends TableControl
## A wood push button of the 3D table (Accept, Decline, Offer ...): the cap is tinted by `kind`, the caption lies on
## its top and shrinks until it fits.

const CAPTION_HEIGHT := 0.12
const CAPTION_WIDTH := 0.6

var _body := MeshInstance3D.new()
var _caption: Label3D = null


func _init(kind: BankArt.ButtonKind, size_scale: float) -> void:
	super()
	resize(size_scale)
	pick_offset = Vector3(0.0, BankArt.BUTTON_TOP, 0.0)
	_body.material_override = ClayMaterials.terrain()
	visual.add_child(_body)
	set_kind(kind)
	set_rim_radius(BankArt.BUTTON_HALF_WIDTH + 0.02)
	var flat := Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0.0, BankArt.BUTTON_TOP + 0.002, 0.0))
	_caption = TableText.label("", CAPTION_HEIGHT, flat)
	visual.add_child(_caption)


## `parent_scale` is the scale of the fixture the button stands on, which the pick radius (world units) includes.
func resize(size_scale: float, parent_scale := 1.0) -> void:
	scale = Vector3.ONE * size_scale
	pick_radius = BankArt.BUTTON_HALF_WIDTH * size_scale * parent_scale


func set_kind(kind: BankArt.ButtonKind) -> void:
	_body.mesh = BankArt.wood_button(kind)
	if _caption != null:
		_caption.modulate = Palette.CREAM


## The cap in the colour of `seat`.
func set_seat(seat: int) -> void:
	_body.mesh = BankArt.seat_button(seat)
	_caption.modulate = Palette.readable_on(Palette.seat_color(seat))


## `name_for_clicks` is what the control is called to anyone who lists the table's controls.
func set_caption(text: String, name_for_clicks := "") -> void:
	label = text if name_for_clicks.is_empty() else name_for_clicks
	var height := minf(CAPTION_HEIGHT, CAPTION_WIDTH / (maxf(text.length(), 1.0) * TableText.GLYPH_WIDTH))
	_caption.pixel_size = height / TableText.FONT_SIZE
	_caption.text = text
