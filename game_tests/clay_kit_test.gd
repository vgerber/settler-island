extends SceneTree
## Runs inside a copy of the game project: every clay kit builder returns a non-empty mesh, props depend only on the
## tile coordinates (and stay clear of the chip and the tile edge), the number chip colours 6 and 8 as hot, and the
## dice face table turns every value to the top with exactly that many pips on that face, and the Blender-modelled ore
## mountain has the plateau, robber ledge and tool shelf where the game puts the chip, robber and tools, and its
## colours, the model library paints every face of its models, and the committed palette.json for Blender is fresh.
## The calm sea's lying robber rests on its tile from base to hood, clear of the chip and the slab edge, and the
## Pedlar carries its pack on the side away from the camera.
## Usage: godot --headless --path <copy of game> -s clay_kit_test.gd

const PROP_RING_LIMIT := 0.86
## Clay the mountain and the mining tools keep inside the slab top's edge.
const ORE_RIM_MARGIN := 0.02
## Low poly: no mesh of the kit exceeds its triangle budget (the lead's rule: faceted, few segments).
const BUDGET_SLAB := 700
const BUDGET_ORE_SLAB := 2400 # the ore slab carries the Blender-modelled mountain (about 2.2k with its summits)
const BUDGET_PROPS := 2700 # straight wheat rows (2.6k) are the costliest tile; 19 tiles stay near 24k triangles
const BUDGET_CHIP := 400
const BUDGET_PIECE := 700
const BUDGET_ROBBER := 600
const BUDGET_DIE := 300
const BUDGET_PORT := 900
const BUDGET_TABLE := 1500
## Water hex: triangular top grid (4 steps per edge) so the wave tilts individually shaded triangles.
const BUDGET_WATER := 240
const BUDGET_TILE := 3100
const BUDGET_CARD := 160
## Icon bounding boxes sit this close to the box centre and fill this share of it (longest side).
const ICON_CENTRE_TOLERANCE := 0.01
const ICON_FILL_MIN := 0.8
const ICON_FILL_MAX := 0.92
const YAWS := [0.0, 0.7, 2.1, -1.3]
## A lying robber's base and hood rest this close to the ground (the relief of the slab top is about 0.01).
const LYING_GROUND_TOLERANCE := 0.02
## The middle of the Pedlar's pack in its model (`TideArt.pedlar`).
const PEDLAR_PACK := Vector3(-0.11, 0.2, 0.0)

var _failures: PackedStringArray = []


func _init() -> void:
	_check_meshes_are_not_empty()
	_check_props_are_deterministic()
	_check_props_stay_on_the_tile()
	_check_flat_tiles_are_low()
	_check_triangle_budgets()
	_check_flat_shading()
	_check_icons_are_centred()
	_check_cards_print_the_current_icons()
	_check_icon_facets_carry_no_ink()
	_check_water_cells()
	_check_hot_numbers()
	_check_dice_faces()
	_check_ore_mountain()
	_check_model_library()
	_check_palette_file_is_fresh()
	_check_lying_robber()
	_check_pedlar_faces_the_camera()
	if _failures.is_empty():
		SiTestSupport.finish(self, 0, "CLAY_KIT_OK")
		return
	SiTestSupport.finish(self, 1, "CLAY_KIT_FAILED %s" % "; ".join(_failures))


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)


func _expect_mesh(mesh: ArrayMesh, label: String) -> void:
	_expect(mesh != null and mesh.get_surface_count() == 1, "%s has no surface" % label)
	if mesh == null or mesh.get_surface_count() == 0:
		return
	var arrays := mesh.surface_get_arrays(0)
	_expect((arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() > 3, "%s has no vertices" % label)
	_expect((arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() > 0, "%s has no triangles" % label)


func _check_meshes_are_not_empty() -> void:
	for terrain in HexSlabArt.terrains():
		_expect_mesh(HexSlabArt.slab(terrain), "slab %s" % terrain)
		_expect_mesh(TerrainPropsArt.props(terrain, 2, -1), "props %s" % terrain)
	for number in range(2, 13):
		_expect_mesh(ChipArt.chip(number), "chip %d" % number)
	_expect_mesh(PortArt.pier(), "pier")
	_expect_mesh(PortArt.flag(3, ""), "flag 3:1")
	for resource in SiResource.VALUES:
		_expect_mesh(PortArt.flag(2, resource), "flag 2:1 %s" % resource)
	_expect_mesh(RobberArt.robber(), "robber")
	_expect_mesh(PieceArt.road(), "road")
	_expect_mesh(PieceArt.settlement(), "settlement")
	_expect_mesh(PieceArt.city(), "city")
	_expect_mesh(DieArt.die(), "die")
	_expect_mesh(TableArt.table(), "table")
	_expect_mesh(WaterArt.hex(), "water hex")
	_expect_mesh(TableArt.seat_stand_base(), "seat stand base")
	_expect_mesh(TableArt.seat_stand_inlay(), "seat stand inlay")
	for seat in 4:
		_expect(ClayMaterials.piece(seat) != null, "material of seat %d" % seat)


func _check_props_are_deterministic() -> void:
	for terrain in HexSlabArt.terrains():
		var first := TerrainPropsArt.builder(terrain, 3, -2)
		var second := TerrainPropsArt.builder(terrain, 3, -2)
		_expect(first.same_geometry_as(second), "props of %s differ between two builds of one tile" % terrain)
		var elsewhere := TerrainPropsArt.builder(terrain, -1, 4)
		_expect(not first.same_geometry_as(elsewhere), "props of %s ignore the tile coordinates" % terrain)


## A flat tile has no relief, props or mountain: slab and icon stay at the slab top, the icon sits on it, and the lifts
## of chip and robber are zero for every terrain.
func _check_flat_tiles_are_low() -> void:
	for terrain in HexSlabArt.terrains():
		var slab := HexSlabArt.slab(terrain, true)
		_expect(slab.get_aabb().end.y <= HexSlabArt.HEIGHT + 0.0001, "flat slab of %s is %.3f high" % [terrain, slab.get_aabb().end.y])
		var icon := FlatTileArt.icon(terrain)
		_expect(icon.get_aabb().end.y <= 0.03, "flat icon of %s is %.3f high" % [terrain, icon.get_aabb().end.y])
		_expect(terrain == HexSlabArt.DESERT or icon.get_surface_count() > 0, "flat tile of %s has no icon" % terrain)
		_expect(HexSlabArt.chip_lift(terrain, true) == 0.0 and HexSlabArt.robber_lift(terrain, true) == 0.0, "flat %s lifts chip or robber" % terrain)


## Props stay off the number chip in the middle and inside the slab: a mound or tree on the chip hides the number.
func _check_props_stay_on_the_tile() -> void:
	for terrain in HexSlabArt.terrains():
		for tile in [Vector2i(0, 0), Vector2i(1, -1), Vector2i(-2, 1), Vector2i(2, 2)]:
			var mesh := TerrainPropsArt.props(terrain, tile.x, tile.y)
			var reach := 0.0
			for point: Vector3 in mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
				reach = maxf(reach, Vector2(point.x, point.z).length())
			_expect(reach <= PROP_RING_LIMIT, "props of %s at %s reach %.2f" % [terrain, tile, reach])


func _check_hot_numbers() -> void:
	for number in range(2, 13):
		var hot := ChipArt.builder(number).count_vertices(
			func(_position: Vector3, color: Color) -> bool: return color.is_equal_approx(Palette.HOT_NUMBER)
		)
		var expected_hot := number == 6 or number == 8
		_expect((hot > 0) == expected_hot, "chip %d hot colour: %d vertices" % [number, hot])


func _check_dice_faces() -> void:
	var seen: Array[int] = []
	for value in range(1, 7):
		var normal: Vector3 = DieArt.FACE_NORMALS[value]
		for yaw: float in YAWS:
			var top := DieArt.orientation(value, yaw) * normal
			_expect(top.is_equal_approx(Vector3.UP), "die value %d does not land face up at yaw %.1f: %s" % [value, yaw, top])
		_expect(_pips_on_face(normal) == value, "die face %d carries %d pips" % [value, _pips_on_face(normal)])
		var opposite: int = DieArt.FACE_NORMALS.find_key(-normal)
		_expect(opposite + value == 7, "opposite of %d is %d" % [value, opposite])
		seen.append(value)
	_expect(seen.size() == DieArt.FACE_NORMALS.size(), "face table has %d entries" % DieArt.FACE_NORMALS.size())


func _pips_on_face(normal: Vector3) -> int:
	var vertices := DieArt.builder().count_vertices(
		func(position: Vector3, color: Color) -> bool:
			return DieArt.is_pip_color(color) and position.dot(normal) > DieArt.HALF - DieArt.PIP_DEPTH - 0.001
	)
	return vertices / DieArt.PIP_VERTICES


func _triangles(mesh: ArrayMesh) -> int:
	return (mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3


func _expect_budget(mesh: ArrayMesh, budget: int, label: String) -> void:
	var count := _triangles(mesh)
	_expect(count <= budget, "%s has %d triangles, budget %d" % [label, count, budget])
	print("TRIANGLES %s %d" % [label, count])


func _check_triangle_budgets() -> void:
	for terrain in HexSlabArt.terrains():
		_expect_budget(HexSlabArt.slab(terrain), BUDGET_ORE_SLAB if terrain == SiResource.ORE else BUDGET_SLAB, "slab %s" % terrain)
		_expect_budget(TerrainPropsArt.props(terrain, 2, -1), BUDGET_PROPS, "props %s" % terrain)
		var number := 8 if terrain != HexSlabArt.DESERT else 0
		var tile := _triangles(HexSlabArt.slab(terrain)) + _triangles(TerrainPropsArt.props(terrain, 2, -1))
		tile += _triangles(ChipArt.chip(number)) if number > 0 else 0
		_expect(tile <= BUDGET_TILE, "tile %s has %d triangles, budget %d" % [terrain, tile, BUDGET_TILE])
	for number in range(2, 13):
		_expect_budget(ChipArt.chip(number), BUDGET_CHIP, "chip %d" % number)
	_expect_budget(PieceArt.road(), BUDGET_PIECE, "road")
	_expect_budget(PieceArt.settlement(), BUDGET_PIECE, "settlement")
	_expect_budget(PieceArt.city(), BUDGET_PIECE, "city")
	_expect_budget(RobberArt.robber(), BUDGET_ROBBER, "robber")
	_expect_budget(DieArt.die(), BUDGET_DIE, "die")
	_expect_budget(PortArt.pier(), BUDGET_PORT, "pier")
	_expect_budget(PortArt.flag(3, ""), BUDGET_PORT, "flag")
	_expect_budget(TableArt.table(), BUDGET_TABLE, "table")
	_expect_budget(TableArt.seat_stand_base(), BUDGET_TABLE, "stand base")
	_expect_budget(TableArt.seat_stand_inlay(), BUDGET_TABLE, "stand inlay")
	_expect_budget(WaterArt.hex(), BUDGET_WATER, "water hex")
	for resource in SiResource.VALUES:
		_expect_budget(CardArt.resource_card(resource), BUDGET_CARD, "card %s" % resource)
	for kind in SiDevelopmentCard.VALUES:
		_expect_budget(CardArt.development_card(kind), BUDGET_CARD, "card %s" % kind)


## Every icon's layers are centred in the unit box and fill about the same share of it, so cards, flags and the HUD centre them.
func _check_icons_are_centred() -> void:
	var icons: Array[String] = []
	icons.append_array(SiResource.VALUES)
	icons.append_array(SiDevelopmentCard.VALUES)
	for icon in icons:
		var box := IconShapes.bounds(IconShapes.layers(icon))
		_expect(box.get_center().length() <= ICON_CENTRE_TOLERANCE, "icon %s is off centre by %s" % [icon, box.get_center()])
		var fill := maxf(box.size.x, box.size.y)
		_expect(fill >= ICON_FILL_MIN and fill <= ICON_FILL_MAX, "icon %s fills %.2f of the box" % [icon, fill])


## The cards every part of the game draws (hand, bank, mat, rack, flights) come from `CardArt`; each must carry every
## colour of the current `IconShapes` layers of its icon, so a stale or cached face shows up as a missing colour.
func _check_cards_print_the_current_icons() -> void:
	var meshes: Dictionary[String, ArrayMesh] = {}
	for resource in SiResource.VALUES:
		meshes[resource] = CardArt.resource_card(resource)
	for kind in SiDevelopmentCard.VALUES:
		meshes[kind] = CardArt.development_card(kind)
	for icon in meshes:
		var printed := meshes[icon].surface_get_arrays(0)[Mesh.ARRAY_COLOR] as PackedColorArray
		var icon_layers := IconShapes.layers(icon)
		for part in IconShapes.parts(icon_layers):
			for print_layer in IconShapes.part_prints(icon_layers, part, FlatIconArt.INK_SHARE):
				_expect(_has_colour(printed, print_layer["fill"]), "the %s card does not print the colour %s of its current icon" % [icon, print_layer["fill"]])


## Vertex colours are stored in 8 bits, so compare within one step.
func _has_colour(colors: PackedColorArray, wanted: Color) -> bool:
	for color in colors:
		if absf(color.r - wanted.r) < 0.01 and absf(color.g - wanted.g) < 0.01 and absf(color.b - wanted.b) < 0.01:
			return true
	return false


## An inked layer lying inside an earlier layer is a facet of that part: its outline would cut through the shape.
func _check_icon_facets_carry_no_ink() -> void:
	var icons: Array[String] = []
	icons.append_array(SiResource.VALUES)
	icons.append_array(SiDevelopmentCard.VALUES)
	for icon in icons:
		var icon_layers := IconShapes.layers(icon)
		for index in icon_layers.size():
			if not icon_layers[index]["ink"]:
				continue
			for earlier in index:
				_expect(not _lies_inside(icon_layers[index]["points"], icon_layers[earlier]["points"]), "icon %s layer %d is an inked facet of layer %d" % [icon, index, earlier])
		for index in icon_layers.size():
			for earlier in index:
				var one: Dictionary = icon_layers[index]
				var other: Dictionary = icon_layers[earlier]
				if one["ink"] and other["ink"] and (one["group"] < 0 or one["group"] != other["group"]):
					_expect(_shared_corners(one["points"], other["points"]) < 2, "icon %s layers %d and %d are inked parts sharing an edge" % [icon, index, earlier])
		for part in IconShapes.parts(icon_layers):
			var inks := 0
			for print_layer in IconShapes.part_prints(icon_layers, part, 0.01):
				inks += 1 if print_layer["fill"] == Palette.INK else 0
			_expect(inks <= 1, "icon %s part %s has %d ink outlines" % [icon, part, inks])


func _shared_corners(points: PackedVector2Array, other: PackedVector2Array) -> int:
	var shared := 0
	for point in points:
		for candidate in other:
			shared += 1 if point.distance_to(candidate) < 0.0001 else 0
	return shared


func _lies_inside(points: PackedVector2Array, outer: PackedVector2Array) -> bool:
	for point in points:
		if not Geometry2D.is_point_in_polygon(point, outer):
			return false
	return true


## Flat shading: every triangle's three vertices carry one and the same normal, and it is the face normal.
func _check_flat_shading() -> void:
	for mesh: ArrayMesh in [PieceArt.settlement(), PieceArt.road(), HexSlabArt.slab("Wood"), RobberArt.robber(), DieArt.die()]:
		var arrays := mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for triangle in indices.size() / 3:
			var first := indices[triangle * 3]
			var second := indices[triangle * 3 + 1]
			var third := indices[triangle * 3 + 2]
			var face := -(vertices[second] - vertices[first]).cross(vertices[third] - vertices[first]).normalized()
			# Godot stores normals compressed, so compare with a tolerance.
			var flat := normals[first].dot(face) > 0.99 and normals[second].dot(face) > 0.99 and normals[third].dot(face) > 0.99
			if not flat:
				_failures.append("triangle %d of a kit mesh is not flat" % triangle)
				break


## The water fills the free lattice cells around the land and never overlaps a land tile.
func _check_water_cells() -> void:
	var land: Array[Vector2] = [Vector2.ZERO, Vector2(BoardGeometry.SQUARE_ROOT_OF_THREE, 0.0)]
	var cells := WaterArt.cells(land)
	_expect(cells.size() > 30, "only %d water cells" % cells.size())
	for cell in cells:
		_expect(not land.has(cell), "water on land tile %s" % cell)
	_expect(cells.has(Vector2(-BoardGeometry.SQUARE_ROOT_OF_THREE, 0.0)), "no water next to the land")


## The model is shaped in Blender, the chip, robber and tools are placed by the game: their spots must be flat at the
## heights the game assumes, or the chip floats or sinks and the robber stands in rock.
func _check_ore_mountain() -> void:
	var expected := {
		"plateau centre": [Vector2.ZERO, OreMountainArt.PLATEAU],
		"plateau edge": [Vector2(0.0, OreMountainArt.PLATEAU_RADIUS - 0.06), OreMountainArt.PLATEAU],
		"robber ledge": [TerrainPropsArt.ROBBER_SPOT, OreMountainArt.LEDGE_HEIGHT],
		"tool shelf": [OreMountainArt.SHELF_START.lerp(OreMountainArt.SHELF_END, 0.5), OreMountainArt.PLATEAU],
	}
	for label: String in expected:
		var spot: Vector2 = expected[label][0]
		var height := OreMountainArt.height(spot.x, spot.y)
		_expect(absf(height - float(expected[label][1])) < 0.012, "ore mountain %s is at %.3f, expected %.3f" % [label, height, expected[label][1]])
	var summit := 0.0
	for x in range(-8, 9):
		for z in range(-8, 9):
			summit = maxf(summit, OreMountainArt.height(x * 0.1, z * 0.1))
	_expect(summit > OreMountainArt.SNOW_HEIGHT, "ore mountain summit is only %.3f high" % summit)
	_expect(OreMountainArt.height(0.0, 0.84) < 0.02, "ore mountain does not fall to the rim in front")
	_check_ore_mountain_colours()
	_check_ore_mountain_is_closed()
	_check_ore_mountain_reach()
	_check_tools_stand_on_the_shelf()
	_check_ore_props_are_closed()


## The mountain is one closed shell with its faces turned out: with backface culling an open or flipped piece shows a
## hole, and a face turned down above the slab top is a flap seen from below.
func _check_ore_mountain_is_closed() -> void:
	var points := ModelLibrary.triangles(OreMountainArt.LIBRARY, OreMountainArt.MODEL)
	var unmatched := _unmatched_edges(points)
	_expect(unmatched == 0, "ore mountain has %d open or inconsistently wound edges" % unmatched)
	# The winding convention is read from the plateau: its triangles face up.
	var winding := signf(_triangle_normal(points, _triangle_under(points, Vector2.ZERO)).y)
	var volume := 0.0
	var downward := 0
	for first in range(0, points.size(), 3):
		volume += points[first].dot(points[first + 1].cross(points[first + 2])) * winding / 6.0
		var lowest := minf(minf(points[first].y, points[first + 1].y), points[first + 2].y)
		# As `SPECK` and `DOWNWARD` in build_ore_mountain.py: bevel specks under a pixel and walls that lean a few degrees
		# out where the bevel bent them do not count.
		var area := (points[first + 1] - points[first]).cross(points[first + 2] - points[first]).length() / 2.0
		if lowest > 0.01 and area > 0.00005 and _triangle_normal(points, first).y * winding < -0.25:
			downward += 1
	_expect(volume > 0.0, "ore mountain faces point inward (signed volume %.3f)" % volume)
	_expect(downward == 0, "ore mountain has %d faces turned down above the slab top" % downward)


## Edges not matched by one running the other way: open edges, or faces wound against their neighbours.
func _unmatched_edges(points: PackedVector3Array) -> int:
	var edges := {}
	for first in range(0, points.size(), 3):
		for corner in 3:
			var edge := [_weld(points[first + corner]), _weld(points[first + (corner + 1) % 3])]
			edges[edge] = edges.get(edge, 0) + 1
	var unmatched := 0
	for edge: Array in edges:
		if edges.get([edge[1], edge[0]], 0) != edges[edge]:
			unmatched += 1
	return unmatched


## No part of the mountain reaches the slab's bevel: the slab top ends at APOTHEM less BEVEL on the six edge normals.
func _check_ore_mountain_reach() -> void:
	var reach := 0.0
	for point in ModelLibrary.triangles(OreMountainArt.LIBRARY, OreMountainArt.MODEL):
		reach = maxf(reach, _hex_reach(point))
	_expect(reach < HexSlabArt.APOTHEM - HexSlabArt.BEVEL - ORE_RIM_MARGIN, "ore mountain reaches %.3f, over the slab bevel" % reach)


## How far a point lies out along the nearest of the slab's edge normals (at 0, 60, ... degrees, like `hex_outline`).
func _hex_reach(point: Vector3) -> float:
	var reach := 0.0
	for index in 6:
		reach = maxf(reach, Vector2(point.x, point.z).dot(Vector2.from_angle(PI / 3.0 * index)))
	return reach


## The mining tools stand fully on the shelf top: no bottom hangs over a lower terrace (its open or dark
## underside shows from the camera), none reaches the chip or the slab bevel. Their bottoms are their downward faces
## near the shelf height.
func _check_tools_stand_on_the_shelf() -> void:
	for tile_seed in 6:
		var generator := RandomNumberGenerator.new()
		generator.seed = tile_seed
		var builder := ClayBuilder.new()
		OrePropsArt.add_tools(builder, generator)
		var arrays := builder.to_mesh().surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var overhang := PackedStringArray()
		var reach := 0.0
		for vertex in vertices:
			reach = maxf(reach, _hex_reach(vertex))
		for first in range(0, indices.size(), 3):
			if normals[indices[first]].y > -0.5 or vertices[indices[first]].y > OreMountainArt.PLATEAU + 0.02:
				continue
			for corner in 3:
				var point := vertices[indices[first + corner]]
				var off_shelf := OreMountainArt.height(point.x, point.z) < OreMountainArt.PLATEAU - 0.01
				if off_shelf or Vector2(point.x, point.z).length() < ChipArt.RIM_RADIUS:
					overhang.append("%s" % point)
		_expect(overhang.is_empty(), "mining tools (seed %d) have %d bottom corners off the shelf top, first %s" % [tile_seed, overhang.size(), " ".join(overhang.slice(0, 3))])
		_expect(reach < HexSlabArt.APOTHEM - HexSlabArt.BEVEL - ORE_RIM_MARGIN, "mining tools (seed %d) reach %.3f, over the slab bevel" % [tile_seed, reach])


## Props of the ore tile stand at terrace edges and on slopes, where the camera sees under them: each is closed.
func _check_ore_props_are_closed() -> void:
	for model in ModelLibrary.models(OrePropsArt.LIBRARY, ""):
		var unmatched := _unmatched_edges(ModelLibrary.triangles(OrePropsArt.LIBRARY, model))
		_expect(unmatched == 0, "ore prop %s has %d open or inconsistently wound edges" % [model, unmatched])


func _weld(point: Vector3) -> Vector3i:
	return Vector3i((point * 10000.0).round())


func _triangle_normal(points: PackedVector3Array, first: int) -> Vector3:
	return (points[first + 1] - points[first]).cross(points[first + 2] - points[first]).normalized()


## The topmost triangle over `spot` in plan.
func _triangle_under(points: PackedVector3Array, spot: Vector2) -> int:
	var found := 0
	var highest := -INF
	for first in range(0, points.size(), 3):
		var hit: Variant = Geometry3D.ray_intersects_triangle(Vector3(spot.x, 10.0, spot.y), Vector3.DOWN, points[first], points[first + 1], points[first + 2])
		if hit != null and (hit as Vector3).y > highest:
			highest = (hit as Vector3).y
			found = first
	return found


## The facet colours come from the Blender file: every facet has one, and the summits carry snow.
func _check_ore_mountain_colours() -> void:
	var builder := ClayBuilder.new()
	OreMountainArt.add_top(builder)
	var arrays := builder.to_mesh().surface_get_arrays(0)
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var snowy := 0
	for index in colors.size():
		_expect(not colors[index].is_equal_approx(Color.MAGENTA), "ore mountain facet without a colour")
		if vertices[index].y - HexSlabArt.HEIGHT > OreMountainArt.SNOW_HEIGHT and colors[index].v > 0.75 and colors[index].s < 0.15:
			snowy += 1
	_expect(snowy > 0, "ore mountain summits carry no snow colour")


## Every library model exists and carries a colour on every face (a missing colour is magenta, an unpainted face is clear).
func _check_model_library() -> void:
	var models := {
		"ore_mountain": ["ore_mountain"],
		"pieces": ["road", "settlement", "city"],
		"robber": ["robber"],
		"table": ["table", "stand_base", "stand_inlay", "stand_rim"],
		"dice": ["die"],
		"props_wheat": ["windmill_a", "windmill_b", "hay_cart_a", "hay_cart_b", "bale_a", "bale_b"],
		"props_clay": ["mound_a", "mound_b", "mound_c", "brick_stack_a", "brick_stack_b", "brick_stack_c", "kiln_a", "kiln_b", "clump_a", "clump_b"],
		"props_ore": ["pickaxe", "shovel", "ore_cart_a", "ore_cart_b", "ore_heap_a", "ore_heap_b", "crate_a", "crate_b", "boulder_a", "boulder_b", "boulder_c"],
		"props_wood": ["pine_a", "pine_b", "pine_c", "broadleaf_a", "broadleaf_b", "broadleaf_c", "stump_a", "stump_b", "stump_c", "log_a", "log_b", "log_c", "mushroom_a", "mushroom_b", "bush_a", "bush_b", "bush_c"],
		"props_sheep": ["sheep_a", "sheep_b", "sheep_c", "fence_post", "fence_segment_a", "fence_segment_b", "flower_a", "flower_b", "flower_c", "bush_a", "bush_b", "rock_a", "rock_b"],
		"props_desert": ["cactus_a", "cactus_b", "cactus_c", "agave_a", "agave_b", "dead_tree_a", "dead_tree_b", "rock_a", "rock_b", "rock_c", "dune_a", "dune_b", "dune_c"],
	}
	for library: String in models:
		for model: String in models[library]:
			_check_model(library, model)
	_expect(ModelLibrary.models("ore_mountain", "ore_").has("ore_mountain"), "model list misses ore_mountain")


func _check_model(library: String, model: String) -> void:
	_expect(ModelLibrary.triangles(library, model).size() > 0, "model library %s has no triangles for %s" % [library, model])
	var colors: PackedColorArray = ModelLibrary.builder(library, model).to_mesh().surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	var unpainted := 0
	for color in colors:
		if color.is_equal_approx(Color.MAGENTA) or color.a < 0.99:
			unpainted += 1
	_expect(unpainted == 0, "%s/%s has %d unpainted vertices" % [library, model, unpainted])


## `tools/export_palette.gd` rewrites the file after a colour changed.
func _check_palette_file_is_fresh() -> void:
	var committed := FileAccess.get_file_as_string(PaletteExport.PATH)
	_expect(committed == PaletteExport.json(), "tools/blender/palette.json is stale: run `godot --headless --path game -s tools/export_palette.gd`")


## While the sea is calm the robber lies on its tile: base and hood both on the ground (neither sunk nor floating),
## every part inside the slab's flat top and off the number chip, on every terrain whose ground is the slab.
func _check_lying_robber() -> void:
	for terrain in [SiResource.WOOD, SiResource.SHEEP, SiResource.WHEAT, SiResource.CLAY, HexSlabArt.DESERT]:
		var holder := TidePieces.robber(Vector2.ZERO, terrain, false, true)
		var lying := holder.get_node("Lying") as MeshInstance3D
		var placement := holder.transform * lying.transform
		var base_low := INF
		var hood_low := INF
		var reach := 0.0
		var chip_gap := INF
		for point in ModelLibrary.triangles(RobberArt.LIBRARY, "robber"):
			var placed := placement * point
			if point.y < 0.1:
				base_low = minf(base_low, placed.y)
			if point.y > 0.45:
				hood_low = minf(hood_low, placed.y)
			reach = maxf(reach, _hex_reach(placed))
			chip_gap = minf(chip_gap, Vector2(placed.x, placed.z).length() - ChipArt.RIM_RADIUS)
		var label := "lying robber on %s" % terrain
		_expect(absf(base_low - BoardArt.SURFACE_HEIGHT) < LYING_GROUND_TOLERANCE, "%s: base at %.3f, ground at %.3f" % [label, base_low, BoardArt.SURFACE_HEIGHT])
		_expect(absf(hood_low - BoardArt.SURFACE_HEIGHT) < LYING_GROUND_TOLERANCE, "%s: hood at %.3f, ground at %.3f" % [label, hood_low, BoardArt.SURFACE_HEIGHT])
		_expect(reach < HexSlabArt.APOTHEM - HexSlabArt.BEVEL * 0.5, "%s reaches %.3f, over the slab edge" % [label, reach])
		_expect(chip_gap > 0.0, "%s lies %.3f over the chip" % [label, -chip_gap])
		holder.free()


## The Pedlar's pack is on its back: turned so the pack is away from the camera (-z), the figure faces the viewer.
func _check_pedlar_faces_the_camera() -> void:
	var node := TidePieces.pedlar(Vector2.ZERO)
	var pack := node.basis * PEDLAR_PACK
	_expect(pack.z < -0.03, "the Pedlar shows its pack to the camera (pack at z %.3f)" % pack.z)
	node.free()
