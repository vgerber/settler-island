class_name WaterArt
extends RefCounted
## The sea as hexes on the lattice of the land: one low chamfered, flat-shaded hex mesh (`water.gdshader` varies
## colour per instance and the wave per vertex) in every free lattice cell of a rectangle around the island. Water tops are lower
## than land tops (`HexSlabArt.HEIGHT`), so the island stands out; piers stand on the coastal hexes. The mesh sits
## on y = 0 and is `HEIGHT` high.

const HEIGHT := 0.09
const BEVEL := 0.03
## Apothem: nearly the lattice's own (sqrt 3 / 2), so only a thin seam of table shows between hexes.
const APOTHEM := 0.86
const COLUMNS := 12
## Cells whose centre lies inside this rectangle (hex units, x and z) get water.
const HALF_WIDTH := 8.0
const HALF_DEPTH := 5.0
const CELL_EPSILON := 0.05
## The sea around the large island (more than `SMALL_TILES` tiles): rectangle half sizes, in hex units.
const SMALL_TILES := 19
const LARGE_HALF_WIDTH := 9.6
const LARGE_HALF_DEPTH := 7.5
## Steps along a hex edge of the triangular grid that tiles the top (6 sectors of GRID_STEPS squared triangles each).
const GRID_STEPS := 4
## Peak of the travelling wave on the water top and the lift of the shoal beside land (`water.gdshader` uniforms).
const WAVE := 0.016
const SHOAL_LIFT := 0.008
## Shoal level of a water hex next to land and of one a ring further out.
const SHOAL_NEAR := 1.0
const SHOAL_FAR := 0.45

static var _mesh: ArrayMesh = null


static func hex() -> ArrayMesh:
	if _mesh == null:
		_mesh = builder().to_mesh()
	return _mesh


static func builder() -> ClayBuilder:
	var result := ClayBuilder.new()
	var grey := Color(0.85, 0.85, 0.85)
	result.add_slab(outline, HEIGHT, BEVEL, Color.WHITE, grey, Color(0.6, 0.6, 0.6), 0.8, 0, COLUMNS)
	_add_swell_top(result)
	return result


## A triangular grid on the top, from the slab's rim inward: six sectors from the centre to two neighbouring corners,
## each cut into `GRID_STEPS` rows, flat here and moved by the shader's wave. The outline is the hex itself, so edges
## stay straight. Red is the grey AO. The wave comes from world positions, so neighbouring hexes meet without a step.
static func _add_swell_top(result: ClayBuilder) -> void:
	var points := PackedVector3Array()
	var colors := PackedColorArray()
	for sector in 6:
		var first := _top_corner(sector)
		var second := _top_corner(sector + 1)
		for row in range(1, GRID_STEPS + 1):
			var color := Color(0.95, 0.95, 0.95, 1.0)
			for step in row:
				var inner_first := _grid_point(first, second, row - 1, step)
				var inner_second := _grid_point(first, second, row - 1, step + 1)
				var outer_first := _grid_point(first, second, row, step)
				var outer_second := _grid_point(first, second, row, step + 1)
				points.append_array([outer_first, outer_second, inner_first])
				colors.append(color)
				if step < row - 1:
					points.append_array([inner_first, outer_second, inner_second])
					colors.append(color)
	result.add_facets(points, colors)


static func _top_corner(index: int) -> Vector3:
	var angle := deg_to_rad(30.0 + 60.0 * index)
	var radius := outline(angle, BEVEL)
	return Vector3(cos(angle) * radius, HEIGHT, sin(angle) * radius)


## Vertex `step` of grid row `row` in the sector between corners `first` and `second` (row 0 is the centre).
static func _grid_point(first: Vector3, second: Vector3, row: int, step: int) -> Vector3:
	var along := float(step) / row if row > 0 else 0.0
	var at_row := first.lerp(second, along)
	return Vector3(at_row.x, HEIGHT, at_row.z) * Vector3(float(row) / GRID_STEPS, 1.0, float(row) / GRID_STEPS)


## The highest the water top ever reaches above the table: slab, wave and shoal lift together.
static func max_surface() -> float:
	return HEIGHT + WAVE + SHOAL_LIFT


static func outline(angle: float, inset: float) -> float:
	return HexSlabArt.hex_outline(angle, inset - (APOTHEM - HexSlabArt.APOTHEM))


## Half width and depth of the sea around an island of `tile_count` tiles.
static func half_extent(tile_count: int) -> Vector2:
	if tile_count > SMALL_TILES:
		return Vector2(LARGE_HALF_WIDTH, LARGE_HALF_DEPTH)
	return Vector2(HALF_WIDTH, HALF_DEPTH)


## The frame water of a map with sea tiles reaches this far past the map's outermost corners, in hex units.
const MAP_MARGIN := Vector2(4.0, 3.5)


## Half width and depth of the sea of `geometry`: the island's rectangle, or on a map with sea tiles one around the
## whole map (the frame water then rings the map's own sea).
static func frame_half(geometry: BoardGeometry) -> Vector2:
	if not geometry.has_sea():
		return half_extent(geometry.tile_centers.size())
	var bounds := geometry.map_bounds
	var reach := Vector2(maxf(absf(bounds.position.x), absf(bounds.end.x)), maxf(absf(bounds.position.y), absf(bounds.end.y)))
	return reach + MAP_MARGIN


## The centres of the sea tiles in play of `geometry`, which are water to the coast mask but get no frame hex.
static func sea_tile_centres(geometry: BoardGeometry) -> Array[Vector2]:
	var result: Array[Vector2] = []
	for index in geometry.tile_centers.size():
		if geometry.sea[index]:
			result.append(geometry.tile_centers[index])
	return result


## Centres of the water hexes: every lattice cell in the rectangle that is not the centre of a tile (land or sea).
static func cells(land_centres: Array[Vector2], half := Vector2.ZERO) -> Array[Vector2]:
	if half == Vector2.ZERO:
		half = half_extent(land_centres.size())
	var result: Array[Vector2] = []
	var rows := int(half.y / 1.5)
	for row in range(-rows, rows + 1):
		var columns := int(half.x / BoardGeometry.SQUARE_ROOT_OF_THREE) + 1
		for column in range(-columns - rows, columns + rows + 1):
			var centre := Vector2(BoardGeometry.SQUARE_ROOT_OF_THREE * (column + row / 2.0), 1.5 * row)
			if absf(centre.x) > half.x or not _is_free(centre, land_centres):
				continue
			result.append(centre)
	return result


static func _is_free(centre: Vector2, land_centres: Array[Vector2]) -> bool:
	for land in land_centres:
		if land.distance_to(centre) < CELL_EPSILON:
			return false
	return true


## Per water cell, parallel to `cells` (`sea_tiles` are water too): x is a bitmask of the hex edges that touch land (bit k is the edge
## toward angle 60 k degrees, the way `HexSlabArt` faces), y the shoal level (`SHOAL_NEAR` beside land,
## `SHOAL_FAR` one hex further out, 0 in open sea). Lattice cells inside the rectangle that are not water are land.
static func coast(cells: Array[Vector2], half := Vector2(HALF_WIDTH, HALF_DEPTH), sea_tiles: Array[Vector2] = []) -> Array[Vector2]:
	var index_of := {}
	for index in cells.size():
		index_of[_key(cells[index])] = index
	# Sea tiles count as water for the mask (key present) but never as a coastal neighbour (index past the cells).
	for centre in sea_tiles:
		index_of[_key(centre)] = cells.size()
	var masks: Array[int] = []
	for cell in cells:
		masks.append(_land_mask(cell, index_of, half))
	var result: Array[Vector2] = []
	for index in cells.size():
		var shoal := SHOAL_NEAR if masks[index] != 0 else 0.0
		if shoal == 0.0 and _has_coastal_neighbour(cells[index], index_of, masks):
			shoal = SHOAL_FAR
		result.append(Vector2(masks[index], shoal))
	return result


static func _land_mask(cell: Vector2, index_of: Dictionary, half: Vector2) -> int:
	var mask := 0
	for direction in 6:
		var neighbour := cell + _step(direction)
		var inside := absf(neighbour.x) <= half.x and absf(neighbour.y) <= half.y
		if inside and not index_of.has(_key(neighbour)):
			mask |= 1 << direction
	return mask


static func _has_coastal_neighbour(cell: Vector2, index_of: Dictionary, masks: Array[int]) -> bool:
	for direction in 6:
		var found: Variant = index_of.get(_key(cell + _step(direction)))
		if found != null and found < masks.size() and masks[found] != 0:
			return true
	return false


static func _step(direction: int) -> Vector2:
	var angle := PI / 3.0 * direction
	return Vector2(cos(angle), sin(angle)) * BoardGeometry.SQUARE_ROOT_OF_THREE


static func _key(centre: Vector2) -> Vector2i:
	return Vector2i(roundi(centre.x * 10.0), roundi(centre.y * 10.0))
