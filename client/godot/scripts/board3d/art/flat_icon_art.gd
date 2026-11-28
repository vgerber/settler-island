class_name FlatIconArt
extends RefCounted
## Printed icons for card and flag faces: the `IconShapes` polygons as flat sheets of vertex colour, like ink on stock.
## Draws on the plane y = `lift` of `transform` (x right, z down on the icon); every layer sits `LAYER_STEP` above
## the one before, so overlaps resolve without z-fighting.

const LAYER_STEP := 0.0006
## Outline thickness as a share of the icon size.
const INK_SHARE := 0.045


## `centre` is (x, z) in the plane of `transform`; `size` is the edge of the icon's unit box.
static func add(builder: ClayBuilder, icon: String, transform: Transform3D, centre: Vector2, size: float, lift: float) -> void:
	var layers := IconShapes.layers(icon)
	var height := lift
	for part in IconShapes.parts(layers):
		for print_layer in IconShapes.part_prints(layers, part, INK_SHARE):
			height += LAYER_STEP
			_sheet(builder, print_layer["points"], transform, centre, size, height, print_layer["fill"])


static func _sheet(
	builder: ClayBuilder, outline: PackedVector2Array, transform: Transform3D, centre: Vector2, size: float, height: float, color: Color
) -> void:
	var points := PackedVector3Array()
	var colors := PackedColorArray()
	var corners := Geometry2D.triangulate_polygon(outline)
	for triangle in corners.size() / 3:
		for offset in 3:
			var corner := outline[corners[triangle * 3 + offset]]
			points.append(transform * Vector3(centre.x + corner.x * size, height, centre.y + corner.y * size))
		colors.append(color)
	builder.add_facets(points, colors)
