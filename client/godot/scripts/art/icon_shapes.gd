class_name IconShapes
extends RefCounted
## Flat icons as convex polygons in a unit box (-0.5..0.5, y down) for every resource and development card kind. One
## source for the 3D card and port faces (`FlatIconArt`) and the 2D HUD (`ResourceArt.draw_icon`). A layer is
## {points, fill, ink, group}: `ink` layers get an ink outline, and consecutive layers of one `group` (>= 0) share one
## outer outline (all outlines first, then all fills), which is how the fleece cloud and the star stay seamless.
## Low poly like the clay kit: few straight-edged convex polygons and a lighter and a darker facet per part. `layers`
## centres the bounding box of every icon on the origin and scales it to `EXTENT`, so all icons sit alike in the box.

## Longest side of an icon's bounding box in the unit box; the ink outline and padding use the rest.
const EXTENT := 0.86
const DISC_SIDES := 8
const GOLD := Color("#E0A82A")
const GOLD_DARK := Color("#B07C14")
const STEEL := Color("#A9B1C2")
const PLUM := Color("#5B4378")
const ROAD := Color("#8C7B62")


static func layers(icon: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	match icon:
		SiResource.WOOD:
			_wood(result)
		SiResource.SHEEP:
			_sheep(result)
		SiResource.WHEAT:
			_wheat(result)
		SiResource.CLAY:
			_clay(result)
		SiResource.ORE:
			_ore(result)
		SiDevelopmentCard.KNIGHT:
			_knight(result)
		SiDevelopmentCard.ROAD_BUILDING:
			_roads(result)
		SiDevelopmentCard.YEAR_OF_PLENTY:
			_plenty(result)
		SiDevelopmentCard.MONOPOLY:
			_coins(result)
		SiDevelopmentCard.VICTORY_POINT:
			_star(result)
		_:
			push_error("IconShapes: unknown icon '%s'" % icon)
			return result
	_fit(result)
	return result


## The bounding box of all layer points, without the ink outline.
static func bounds(icon_layers: Array[Dictionary]) -> Rect2:
	var box := Rect2(icon_layers[0]["points"][0], Vector2.ZERO)
	for layer in icon_layers:
		for point: Vector2 in layer["points"]:
			box = box.expand(point)
	return box


static func _fit(result: Array[Dictionary]) -> void:
	var box := bounds(result)
	var scale := EXTENT / maxf(box.size.x, box.size.y)
	var centre := box.get_center()
	for layer in result:
		var points := PackedVector2Array()
		for point: Vector2 in layer["points"]:
			points.append((point - centre) * scale)
		layer["points"] = points


## A polygon moved outward by `distance` along every edge (convex input).
static func grown(points: PackedVector2Array, distance: float) -> PackedVector2Array:
	var centre := Vector2.ZERO
	for point in points:
		centre += point / points.size()
	var result := PackedVector2Array()
	for index in points.size():
		var before := points[(index + points.size() - 1) % points.size()]
		var after := points[(index + 1) % points.size()]
		var outward_before := _outward(before, points[index], centre)
		var outward_after := _outward(points[index], after, centre)
		result.append(points[index] + (outward_before + outward_after) * distance / (1.0 + outward_before.dot(outward_after)))
	return result


static func _outward(from: Vector2, to: Vector2, centre: Vector2) -> Vector2:
	var normal := (to - from).orthogonal().normalized()
	return normal if normal.dot(centre - from) < 0.0 else -normal


static func _add(result: Array[Dictionary], points: PackedVector2Array, fill: Color, ink := true, group := -1) -> void:
	result.append({"points": points, "fill": fill, "ink": ink, "group": group})


## A flat facet on top of its part: no outline, a lighter or darker tone.
static func _facet(result: Array[Dictionary], points: PackedVector2Array, fill: Color) -> void:
	_add(result, points, fill, false)


static func _rect(position: Vector2, extent: Vector2) -> PackedVector2Array:
	return PackedVector2Array([position, position + Vector2(extent.x, 0.0), position + extent, position + Vector2(0.0, extent.y)])


## A regular polygon squashed to an ellipse; `turn` is the angle of the first corner in sides.
static func _disc(centre: Vector2, radius: float, squash := 1.0, sides := DISC_SIDES, turn := 0.5) -> PackedVector2Array:
	var points := PackedVector2Array()
	for side in sides:
		var around := Vector2.from_angle(TAU * (side + turn) / sides)
		points.append(centre + Vector2(around.x * radius, around.y * radius * squash))
	return points


## A log lying on its side: a cut branch stub, faceted bark, and the octagonal end with two growth rings.
static func _wood(result: Array[Dictionary]) -> void:
	var bark := Palette.LOG_BARK
	var cut := Palette.LOG_CUT
	_add(result, PackedVector2Array([Vector2(-0.3, -0.22), Vector2(-0.26, -0.38), Vector2(-0.14, -0.38), Vector2(-0.1, -0.22)]), bark)
	_add(result, _disc(Vector2(-0.2, -0.38), 0.07, 0.5, 6), cut)
	_add(result, PackedVector2Array([
		Vector2(-0.48, -0.1), Vector2(-0.4, -0.24), Vector2(0.1, -0.28), Vector2(0.1, 0.28), Vector2(-0.4, 0.24), Vector2(-0.48, 0.1),
	]), bark)
	_facet(result, PackedVector2Array([Vector2(-0.4, -0.24), Vector2(0.1, -0.28), Vector2(0.1, -0.13), Vector2(-0.44, -0.1)]), bark.lightened(0.2))
	_facet(result, PackedVector2Array([Vector2(-0.44, 0.1), Vector2(0.1, 0.13), Vector2(0.1, 0.28), Vector2(-0.4, 0.24)]), bark.darkened(0.25))
	var centre := Vector2(0.1, 0.0)
	_add(result, _disc(centre, 0.2, 1.4), cut)
	_facet(result, _disc(centre, 0.13, 1.4), cut.darkened(0.28))
	_facet(result, _disc(centre, 0.06, 1.4), cut.lightened(0.15))


## A fleece of four faceted puffs, a dark head and two legs.
static func _sheep(result: Array[Dictionary]) -> void:
	var fleece := Palette.FLEECE
	var dark := Palette.INK.lightened(0.15)
	_add(result, _rect(Vector2(-0.22, 0.14), Vector2(0.09, 0.28)), dark)
	_add(result, _rect(Vector2(0.1, 0.14), Vector2(0.09, 0.28)), dark)
	var puffs := {
		Vector2(-0.2, 0.06): fleece.darkened(0.1), Vector2(0.0, -0.12): fleece.lightened(0.05),
		Vector2(0.2, 0.06): fleece.darkened(0.06), Vector2(0.0, 0.12): fleece.darkened(0.16),
	}
	for spot: Vector2 in puffs:
		_add(result, _disc(spot, 0.21, 1.0, 6, 0.0), puffs[spot], true, 1)
	_facet(result, PackedVector2Array([Vector2(-0.12, -0.24), Vector2(0.0, -0.32), Vector2(0.12, -0.24), Vector2(0.0, -0.1)]), fleece.lightened(0.2))
	_add(result, PackedVector2Array([Vector2(0.3, -0.2), Vector2(0.4, -0.22), Vector2(0.46, -0.08), Vector2(0.38, 0.0), Vector2(0.3, -0.06)]), dark)


## A kite from `base` to `tip`, widest `half_width` at `bulge` of the way: a rhombus grain or leaf.
static func _kite(base: Vector2, tip: Vector2, half_width: float, bulge := 0.4) -> PackedVector2Array:
	var across := (tip - base).orthogonal().normalized() * half_width
	var middle := base.lerp(tip, bulge)
	return PackedVector2Array([base, middle + across, tip, middle - across])


## A rhombus grain or leaf with its lighter half as a facet.
static func _add_kite(result: Array[Dictionary], base: Vector2, tip: Vector2, half_width: float, color: Color) -> void:
	var kite := _kite(base, tip, half_width)
	_add(result, kite, color)
	_facet(result, PackedVector2Array([kite[0], kite[1], kite[2]]), color.lightened(0.22))


## One stalk: two leaves, a stem and an ear of rhombus grains with awns on top.
static func _wheat(result: Array[Dictionary]) -> void:
	var straw := Palette.resource_pattern_color(SiResource.WHEAT)
	var leaf := straw.darkened(0.25)
	_add_kite(result, Vector2(0.0, 0.4), Vector2(-0.27, 0.18), 0.05, leaf)
	_add_kite(result, Vector2(0.0, 0.32), Vector2(0.27, 0.08), 0.05, leaf)
	_add(result, PackedVector2Array([Vector2(-0.03, 0.5), Vector2(0.03, 0.5), Vector2(0.015, -0.1), Vector2(-0.015, -0.1)]), leaf)
	for awn_tip: Vector2 in [Vector2(-0.1, -0.5), Vector2(0.0, -0.52), Vector2(0.1, -0.5)]:
		_add(result, PackedVector2Array([Vector2(-0.02, -0.4), Vector2(0.02, -0.4), awn_tip]), straw.darkened(0.2), false)
	for row in 3:
		var left_base := Vector2(-0.01, 0.12 - row * 0.14)
		var right_base := Vector2(0.01, 0.05 - row * 0.14)
		_add_kite(result, left_base, left_base + Vector2.from_angle(-PI * 0.5 - 0.5) * 0.22, 0.06, straw)
		_add_kite(result, right_base, right_base + Vector2.from_angle(-PI * 0.5 + 0.5) * 0.22, 0.06, straw)
	_add_kite(result, Vector2(0.0, -0.26), Vector2(0.0, -0.44), 0.06, straw)


## Three bricks stacked as a pyramid, each with a lighter top and a darker bottom facet.
static func _clay(result: Array[Dictionary]) -> void:
	var brick := Palette.resource_pattern_color(SiResource.CLAY)
	var extent := Vector2(0.44, 0.26)
	for corner: Vector2 in [Vector2(-0.47, 0.03), Vector2(0.03, 0.03), Vector2(-0.22, -0.29)]:
		_add(result, _rect(corner, extent), brick)
		_facet(result, _rect(corner, Vector2(extent.x, 0.08)), brick.lightened(0.28))
		_facet(result, _rect(corner + Vector2(0.0, 0.19), Vector2(extent.x, 0.07)), brick.darkened(0.22))


## Two faceted lumps of dark iron ore with rust-red streaks and a dull metallic glint.
static func _ore(result: Array[Dictionary]) -> void:
	var iron := ClayPalette.IRON_DARK.lightened(0.12)
	_add(result, PackedVector2Array([
		Vector2(-0.46, 0.3), Vector2(-0.4, -0.08), Vector2(-0.12, -0.38), Vector2(0.2, -0.3), Vector2(0.3, 0.3),
	]), iron)
	_facet(result, PackedVector2Array([Vector2(-0.46, 0.3), Vector2(-0.4, -0.08), Vector2(-0.12, -0.38), Vector2(-0.1, 0.3)]), iron.lightened(0.22))
	_facet(result, PackedVector2Array([Vector2(-0.12, -0.38), Vector2(0.2, -0.3), Vector2(0.3, 0.3), Vector2(-0.1, 0.3)]), iron.darkened(0.3))
	_facet(result, PackedVector2Array([Vector2(-0.3, 0.02), Vector2(-0.12, -0.08), Vector2(-0.04, 0.12), Vector2(-0.24, 0.2)]), ClayPalette.IRON_RUST)
	_facet(result, PackedVector2Array([Vector2(0.06, -0.12), Vector2(0.2, -0.3), Vector2(0.26, 0.0), Vector2(0.12, 0.08)]), ClayPalette.IRON_RUST_LIGHT)
	_facet(result, PackedVector2Array([Vector2(-0.28, -0.16), Vector2(-0.16, -0.3), Vector2(-0.14, -0.16)]), iron.lightened(0.55))
	_add(result, PackedVector2Array([Vector2(0.24, 0.3), Vector2(0.28, 0.08), Vector2(0.42, -0.02), Vector2(0.48, 0.3)]), iron.darkened(0.1))
	_facet(result, PackedVector2Array([Vector2(0.24, 0.3), Vector2(0.28, 0.08), Vector2(0.42, -0.02), Vector2(0.36, 0.3)]), ClayPalette.IRON_RUST)


## A shield with a gold cross and a sword behind it.
static func _knight(result: Array[Dictionary]) -> void:
	_add(result, PackedVector2Array([Vector2(-0.04, -0.5), Vector2(0.04, -0.5), Vector2(0.06, 0.32), Vector2(-0.06, 0.32)]), STEEL)
	_facet(result, PackedVector2Array([Vector2(0.0, -0.5), Vector2(0.04, -0.5), Vector2(0.06, 0.32), Vector2(0.0, 0.32)]), STEEL.darkened(0.2))
	_add(result, _rect(Vector2(-0.2, 0.3), Vector2(0.4, 0.07)), GOLD_DARK)
	_add(result, PackedVector2Array([Vector2(-0.34, -0.3), Vector2(0.34, -0.3), Vector2(0.34, 0.06), Vector2(0.0, 0.46), Vector2(-0.34, 0.06)]), PLUM)
	_facet(result, PackedVector2Array([Vector2(0.0, -0.3), Vector2(0.34, -0.3), Vector2(0.34, 0.06), Vector2(0.0, 0.46)]), PLUM.darkened(0.25))
	_facet(result, _rect(Vector2(-0.05, -0.2), Vector2(0.1, 0.5)), GOLD)
	_facet(result, _rect(Vector2(-0.2, -0.08), Vector2(0.4, 0.1)), GOLD)
	_facet(result, _rect(Vector2(-0.05, -0.08), Vector2(0.1, 0.1)), GOLD.lightened(0.25))


## A road with a dashed centre line.
static func _roads(result: Array[Dictionary]) -> void:
	_add(result, PackedVector2Array([Vector2(-0.12, -0.44), Vector2(0.12, -0.44), Vector2(0.46, 0.44), Vector2(-0.46, 0.44)]), ROAD)
	_facet(result, PackedVector2Array([Vector2(0.0, -0.44), Vector2(0.12, -0.44), Vector2(0.46, 0.44), Vector2(0.0, 0.44)]), ROAD.darkened(0.2))
	for step in 3:
		var along := 0.3 - step * 0.28
		var half := 0.025 + (along + 0.5) * 0.03
		_facet(result, _rect(Vector2(-half, along - 0.08), Vector2(half * 2.0, 0.16)), Palette.CREAM)


## A cornucopia spilling three fruits, each with a lighter facet.
static func _plenty(result: Array[Dictionary]) -> void:
	var horn := Color("#B5773A")
	_add(result, PackedVector2Array([Vector2(-0.46, 0.4), Vector2(-0.02, -0.26), Vector2(0.44, 0.12), Vector2(0.1, 0.42)]), horn)
	_facet(result, PackedVector2Array([Vector2(-0.46, 0.4), Vector2(0.44, 0.12), Vector2(0.1, 0.42)]), horn.darkened(0.22))
	for fruit: Array in [[Vector2(0.2, -0.26), 0.15, Color("#C23A2E")], [Vector2(-0.12, -0.36), 0.14, Color("#5E9A3C")], [Vector2(0.34, -0.02), 0.13, GOLD]]:
		var points := _disc(fruit[0], fruit[1], 1.0, 6, 0.0)
		_add(result, points, fruit[2])
		_facet(result, PackedVector2Array([points[3], points[4], points[5]]), fruit[2].lightened(0.28))


## A stack of three coins as flat hexagons.
static func _coins(result: Array[Dictionary]) -> void:
	for step in 3:
		var top := 0.26 - step * 0.2
		_add(result, _rect(Vector2(-0.36, top), Vector2(0.72, 0.1)), GOLD_DARK)
		_add(result, _disc(Vector2(0.0, top + 0.1), 0.36, 0.4, 6, 0.0), GOLD_DARK)
		_add(result, _disc(Vector2(0.0, top), 0.36, 0.4, 6, 0.0), GOLD)
		_facet(result, _disc(Vector2(0.0, top), 0.2, 0.4, 6, 0.0), GOLD.lightened(0.22))


## A five-pointed star of ten triangles, each point split into a lighter and a darker facet.
static func _star(result: Array[Dictionary]) -> void:
	var tips: Array[Vector2] = []
	var notches: Array[Vector2] = []
	for point in 5:
		tips.append(Vector2.from_angle(-PI * 0.5 + TAU * point / 5.0) * 0.5)
		notches.append(Vector2.from_angle(-PI * 0.5 + TAU * (point + 0.5) / 5.0) * 0.22)
	_add(result, PackedVector2Array(notches), GOLD, true, 1)
	for point in 5:
		var before := notches[(point + 4) % 5]
		_add(result, PackedVector2Array([before, tips[point], Vector2.ZERO]), GOLD.lightened(0.2), true, 1)
		_add(result, PackedVector2Array([Vector2.ZERO, tips[point], notches[point]]), GOLD_DARK.lerp(GOLD, 0.35), true, 1)
