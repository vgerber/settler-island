class_name ResourceArt
extends RefCounted
## Resource and development icons (doc/design/visual-style.md section 4) drawn onto any CanvasItem so they read on
## parchment and on terrain. Shapes are laid out in a unit box (-0.5..0.5) and scaled to `size` pixels around `center`.


## A resource or development card icon from `IconShapes`, the same shapes the 3D cards print: filled polygons with an
## ink outline of 1.5 px at the 20-44 px HUD sizes, thinner on tiny board badges.
static func draw_icon(canvas: CanvasItem, kind: String, center: Vector2, size: float) -> void:
	var outline_width := clampf(size * 0.06, 0.8, 1.5)
	var layers := IconShapes.layers(kind)
	for part in IconShapes.parts(layers):
		for print_layer in IconShapes.part_prints(layers, part, outline_width / size):
			canvas.draw_colored_polygon(_scaled(print_layer["points"], center, size), print_layer["fill"])


static func _scaled(points: PackedVector2Array, center: Vector2, size: float) -> PackedVector2Array:
	var result := PackedVector2Array()
	for point in points:
		result.append(center + point * size)
	return result
