class_name ResourceArt
extends RefCounted
## Resource and development icons (doc/design/visual-style.md section 4) drawn onto any CanvasItem so they read on
## parchment and on terrain. Shapes are laid out in a unit box (-0.5..0.5) and scaled to `size` pixels around `center`.


## A resource or development card icon from `IconShapes`, the same shapes the 3D cards print: filled polygons with an
## ink outline of 1.5 px at the 20-44 px HUD sizes, thinner on tiny board badges.
static func draw_icon(canvas: CanvasItem, kind: String, center: Vector2, size: float) -> void:
	var outline_width := clampf(size * 0.06, 0.8, 1.5)
	var layers := IconShapes.layers(kind)
	var index := 0
	while index < layers.size():
		var last := index
		var group: int = layers[index]["group"]
		while group >= 0 and last + 1 < layers.size() and layers[last + 1]["group"] == group:
			last += 1
		# Outline then fill per layer (per group for seamless clouds), so overlapping parts keep their edge.
		for member in range(index, last + 1):
			if layers[member]["ink"]:
				canvas.draw_colored_polygon(_scaled(IconShapes.grown(layers[member]["points"], outline_width / size), center, size), Palette.INK)
		for member in range(index, last + 1):
			canvas.draw_colored_polygon(_scaled(layers[member]["points"], center, size), layers[member]["fill"])
		index = last + 1


static func _scaled(points: PackedVector2Array, center: Vector2, size: float) -> PackedVector2Array:
	var result := PackedVector2Array()
	for point in points:
		result.append(center + point * size)
	return result
