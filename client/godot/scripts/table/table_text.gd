class_name TableText
extends RefCounted
## Text of the 3D table: a `Label3D` sits on a mesh (sign, bell, plate, chip), never as a loose widget. Bitter Bold
## for digits and titles, Atkinson Hyperlegible for labels.

const BOLD_FONT := "res://theme/fonts/Bitter-Bold.res"
const LABEL_FONT := "res://theme/fonts/AtkinsonHyperlegible-Bold.res"
const FONT_SIZE := 96
const PLATE_HALF_HEIGHT := 0.012
const PLATE_PADDING := 0.08
const PLATE_BEVEL := 0.01
## Width of one glyph relative to the text height, for sizing a plate to its text.
const GLYPH_WIDTH := 0.62


## A flat `Label3D` of letter height `height` (world units) in its parent's space; `transform` places and turns it.
static func label(text: String, height: float, transform: Transform3D, color := Palette.CREAM, bold := true) -> Label3D:
	var result := Label3D.new()
	result.text = text
	result.font = load(BOLD_FONT if bold else LABEL_FONT)
	result.font_size = FONT_SIZE
	result.pixel_size = height / FONT_SIZE
	result.modulate = color
	result.outline_size = 0
	result.shaded = false
	result.double_sided = false
	result.transform = transform
	return result


## A walnut plate lying on the table, sized to `text` at letter height `size`, with the text on its top.
static func plate(text: String, size: float) -> Node3D:
	var width := text.length() * size * GLYPH_WIDTH + PLATE_PADDING * 2.0
	var half := Vector3(width * 0.5, PLATE_HALF_HEIGHT, size * 0.5 + PLATE_PADDING * 0.5)
	var builder := ClayBuilder.new()
	builder.add_bevelled_box(Transform3D(Basis.IDENTITY, Vector3(0.0, half.y, 0.0)), half, PLATE_BEVEL, OwnSideArt.WALNUT)
	var root := Node3D.new()
	var board := MeshInstance3D.new()
	board.mesh = builder.to_mesh()
	board.material_override = ClayMaterials.terrain()
	root.add_child(board)
	var flat := Basis(Vector3.RIGHT, -PI * 0.5)
	root.add_child(label(text, size, Transform3D(flat, Vector3(0.0, half.y * 2.0 + 0.003, 0.0))))
	return root
