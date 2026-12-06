class_name TideGlyphs
extends RefCounted
## Ink glyphs of the Tide and Watchfires mode as polygon lists in the unit box (x right, y down, -0.5..0.5). One
## source for the 2D HUD (draw_colored_polygon) and the 3D faces (flat sheets). Ink only: no colour is part of a glyph.

## The glyph of each track, each commodity and each die face.
const TRACK_GLYPHS := {SiTrack.HARBOUR: "anchor", SiTrack.LAMPLIGHTERS: "lantern", SiTrack.FOUNDRY: "bell"}
const COMMODITY_GLYPHS := {SiCommodity.SAILCLOTH: "sail", SiCommodity.IRONWARE: "anvil", SiCommodity.RESIN: "drop"}
## Each progress card's deck (`SiTrack`) and glyph; the deck colour and the glyph tell a card apart without text.
const PROGRESS_CARDS := {
	SiProgressCard.MARKET_BELL: [SiTrack.HARBOUR, "coin"], SiProgressCard.CARGO_CLAIM: [SiTrack.HARBOUR, "bale"],
	SiProgressCard.PEDLAR: [SiTrack.HARBOUR, "pedlar"], SiProgressCard.SAIL_BARGAIN: [SiTrack.HARBOUR, "sail"],
	SiProgressCard.GUILD_FACTOR: [SiTrack.HARBOUR, "hand"], SiProgressCard.HARBOUR_EXCHANGE: [SiTrack.HARBOUR, "swap"],
	SiProgressCard.WATCH_PATROL: [SiTrack.LAMPLIGHTERS, "sword"], SiProgressCard.SEA_CHARTER: [SiTrack.LAMPLIGHTERS, "star"],
	SiProgressCard.TURNCOAT: [SiTrack.LAMPLIGHTERS, "flame"], SiProgressCard.ENVOY: [SiTrack.LAMPLIGHTERS, "road"],
	SiProgressCard.WHISPER: [SiTrack.LAMPLIGHTERS, "hand"], SiProgressCard.SAPPER: [SiTrack.LAMPLIGHTERS, "cards"],
	SiProgressCard.LOOKOUT: [SiTrack.LAMPLIGHTERS, "eye"], SiProgressCard.MUSTER: [SiTrack.LAMPLIGHTERS, "flame_solid"],
	SiProgressCard.BANQUET: [SiTrack.LAMPLIGHTERS, "feast"], SiProgressCard.SET_THE_DICE: [SiTrack.FOUNDRY, "dice"],
	SiProgressCard.HOIST: [SiTrack.FOUNDRY, "plus"], SiProgressCard.STONE_MASON: [SiTrack.FOUNDRY, "wall"],
	SiProgressCard.SWAP_CHIPS: [SiTrack.FOUNDRY, "swap"], SiProgressCard.GOOD_HARVEST: [SiTrack.FOUNDRY, "wheat"],
	SiProgressCard.RAISE_THE_BEAMS: [SiTrack.FOUNDRY, "city"], SiProgressCard.DEEP_SEAM: [SiTrack.FOUNDRY, "anvil"],
	SiProgressCard.CORNERSTONE: [SiTrack.FOUNDRY, "star"], SiProgressCard.ROAD_CREW: [SiTrack.FOUNDRY, "road"],
	SiProgressCard.FORGE_HANDS: [SiTrack.FOUNDRY, "hammer"],
}


## The deck (`SiTrack`) a progress card belongs to.
static func progress_deck(card: String) -> String:
	return PROGRESS_CARDS[card][0] if PROGRESS_CARDS.has(card) else SiTrack.HARBOUR


static func progress_glyph(card: String) -> String:
	return PROGRESS_CARDS[card][1] if PROGRESS_CARDS.has(card) else "pcard"


## `color` pulled toward card stock by `amount`, for light fields behind ink.
static func pale(color: Color, amount := 0.72) -> Color:
	return color.lerp(Palette.CARD_STOCK, amount)


static func shapes(glyph: String) -> Array[PackedVector2Array]:
	match glyph:
		"wave": return _wave()
		"anchor": return _anchor()
		"lantern": return _lantern()
		"bell": return _bell()
		"sail": return _sail()
		"anvil": return _anvil()
		"drop": return _drop()
		"flame": return _flame()
		"flame_solid": return _flame_solid()
		"wall": return _wall()
		"mark": return _mark()
		"pedlar": return _pedlar()
		"house": return _house()
		"cards": return _cards()
		"hand": return _hand()
		"coin": return _coin()
		"swap": return _swap()
		"sword": return _sword()
		"eye": return _eye()
		"road": return _road()
		"feast": return _feast()
		"dice": return _dice()
		"wheat": return _wheat()
		"hammer": return _hammer()
		"star": return _star()
		"bale": return _bale()
		"pcard": return _pcard()
		"check": return _check()
		"lock": return _lock()
		"city": return _city()
		"plus": return _join([rect(-0.36, -0.05, 0.36, 0.05), rect(-0.05, -0.36, 0.05, 0.36)])
	return []


static func _bale() -> Array[PackedVector2Array]:
	return _join([stroke([Vector2(-0.34, -0.26), Vector2(0.34, -0.26), Vector2(0.34, 0.3), Vector2(-0.34, 0.3)], 0.08, true), stroke([Vector2(-0.12, -0.26), Vector2(-0.12, 0.3)], 0.06), stroke([Vector2(0.12, -0.26), Vector2(0.12, 0.3)], 0.06), stroke([Vector2(-0.34, 0.02), Vector2(0.34, 0.02)], 0.06)])


static func _pcard() -> Array[PackedVector2Array]:
	return _join([PackedVector2Array([Vector2(-0.3, -0.42), Vector2(0.1, -0.42), Vector2(0.3, -0.22), Vector2(0.3, 0.42), Vector2(-0.3, 0.42)])])


static func _check() -> Array[PackedVector2Array]:
	return _join([stroke([Vector2(-0.34, 0.04), Vector2(-0.1, 0.28), Vector2(0.36, -0.28)], 0.12)])


static func _lock() -> Array[PackedVector2Array]:
	return _join([rect(-0.28, -0.06, 0.28, 0.4), stroke(_arc(Vector2(0, -0.08), 0.18, PI, TAU), 0.09)])


static func _city() -> Array[PackedVector2Array]:
	return _join([PackedVector2Array([Vector2(-0.42, 0.38), Vector2(-0.42, -0.02), Vector2(-0.12, -0.02), Vector2(-0.12, -0.2), Vector2(0.06, -0.42), Vector2(0.24, -0.2), Vector2(0.24, -0.02), Vector2(0.42, -0.02), Vector2(0.42, 0.38)])])


static func stroke(points: Array, width: float, closed := false) -> Array[PackedVector2Array]:
	var result: Array[PackedVector2Array] = []
	var count := points.size()
	# One stadium per segment: a single closed offset would return the hole as a second filled polygon.
	for index in (count if closed else count - 1):
		var pair := PackedVector2Array([points[index], points[(index + 1) % count]])
		for piece in Geometry2D.offset_polyline(pair, width * 0.5, Geometry2D.JOIN_ROUND, Geometry2D.END_ROUND):
			result.append(piece)
	return result


static func circle(centre: Vector2, radius: float, sides := 18) -> PackedVector2Array:
	var result := PackedVector2Array()
	for index in sides:
		var angle := TAU * index / sides
		result.append(centre + Vector2(cos(angle), sin(angle)) * radius)
	return result


static func ring(centre: Vector2, radius: float, width: float) -> Array[PackedVector2Array]:
	return stroke(Array(circle(centre, radius, 24)), width, true)


static func rect(left: float, top: float, right: float, bottom: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(left, top), Vector2(right, top), Vector2(right, bottom), Vector2(left, bottom)])


static func _join(parts: Array) -> Array[PackedVector2Array]:
	var result: Array[PackedVector2Array] = []
	for part in parts:
		if part is PackedVector2Array:
			result.append(part)
		else:
			result.append_array(part)
	return result


static func _arc(centre: Vector2, radius: float, from: float, to: float, steps := 12) -> Array:
	var result := []
	for step in steps + 1:
		var angle := lerpf(from, to, float(step) / steps)
		result.append(centre + Vector2(cos(angle), sin(angle)) * radius)
	return result


static func _wave() -> Array[PackedVector2Array]:
	var parts := []
	for row in [-0.27, 0.0, 0.27]:
		var line := []
		for step in 13:
			var x := lerpf(-0.42, 0.42, float(step) / 12)
			line.append(Vector2(x, row + sin(float(step) / 12 * TAU * 1.5) * 0.09))
		parts.append(stroke(line, 0.11))
	return _join(parts)


static func _anchor() -> Array[PackedVector2Array]:
	var arms := _arc(Vector2(0, 0.08), 0.3, PI * 0.08, PI * 0.92)
	return _join([
		ring(Vector2(0, -0.34), 0.07, 0.06),
		stroke([Vector2(0, -0.27), Vector2(0, 0.38)], 0.08),
		stroke([Vector2(-0.18, -0.16), Vector2(0.18, -0.16)], 0.08),
		stroke(arms, 0.08),
		PackedVector2Array([Vector2(-0.38, 0.04), Vector2(-0.2, 0.18), Vector2(-0.36, 0.22)]),
		PackedVector2Array([Vector2(0.38, 0.04), Vector2(0.36, 0.22), Vector2(0.2, 0.18)]),
	])


static func _lantern() -> Array[PackedVector2Array]:
	return _join([
		stroke(_arc(Vector2(0, -0.3), 0.12, PI, TAU), 0.05),
		PackedVector2Array([Vector2(-0.16, -0.28), Vector2(0.16, -0.28), Vector2(0.24, -0.18), Vector2(-0.24, -0.18)]),
		stroke([Vector2(-0.2, -0.16), Vector2(-0.2, 0.28), Vector2(0.2, 0.28), Vector2(0.2, -0.16)], 0.06),
		rect(-0.26, 0.28, 0.26, 0.38),
		PackedVector2Array([Vector2(0, -0.1), Vector2(0.1, 0.08), Vector2(0.05, 0.22), Vector2(-0.05, 0.22), Vector2(-0.1, 0.08)]),
	])


static func _bell() -> Array[PackedVector2Array]:
	var left := [Vector2(0, -0.3), Vector2(-0.07, -0.28), Vector2(-0.11, -0.2), Vector2(-0.14, -0.05), Vector2(-0.19, 0.1), Vector2(-0.29, 0.2), Vector2(-0.34, 0.25)]
	var outline := PackedVector2Array(left)
	for index in range(left.size() - 1, 0, -1):
		outline.append(Vector2(-left[index].x, left[index].y))
	return _join([
		outline,
		rect(-0.36, 0.25, 0.36, 0.31),
		circle(Vector2(0, 0.4), 0.07),
		circle(Vector2(0, -0.37), 0.06),
	])


static func _sail() -> Array[PackedVector2Array]:
	return _join([
		stroke([Vector2(-0.04, -0.42), Vector2(-0.04, 0.26)], 0.06),
		PackedVector2Array([Vector2(0.0, -0.38), Vector2(0.38, 0.2), Vector2(0.0, 0.2)]),
		PackedVector2Array([Vector2(-0.08, -0.16), Vector2(-0.08, 0.2), Vector2(-0.34, 0.2)]),
		PackedVector2Array([Vector2(-0.42, 0.28), Vector2(0.44, 0.28), Vector2(0.3, 0.4), Vector2(-0.28, 0.4)]),
	])


static func _anvil() -> Array[PackedVector2Array]:
	return _join([
		PackedVector2Array([Vector2(-0.45, -0.18), Vector2(0.36, -0.18), Vector2(0.4, -0.06), Vector2(0.18, -0.02), Vector2(0.12, 0.12), Vector2(0.2, 0.26), Vector2(-0.2, 0.26), Vector2(-0.12, 0.12), Vector2(-0.12, -0.02), Vector2(-0.3, -0.04)]),
		rect(-0.28, 0.26, 0.28, 0.38),
	])


static func _drop() -> Array[PackedVector2Array]:
	return _join([_drop_polygon(), stroke([Vector2(-0.12, 0.18), Vector2(-0.02, 0.28)], 0.05)])


static func _drop_polygon() -> PackedVector2Array:
	var outline := PackedVector2Array([Vector2(0, -0.44)])
	for step in 15:
		var angle := lerpf(-PI * 0.3, PI * 1.3, float(step) / 14)
		outline.append(Vector2(0, 0.14) + Vector2(cos(angle), -sin(angle)) * 0.3 * Vector2(1, -1))
	outline.append(Vector2(0, -0.44))
	return Geometry2D.convex_hull(outline)


static func _flame() -> Array[PackedVector2Array]:
	var outline := [Vector2(0.02, -0.46), Vector2(0.2, -0.14), Vector2(0.3, 0.12), Vector2(0.18, 0.36), Vector2(-0.18, 0.36), Vector2(-0.3, 0.12), Vector2(-0.18, -0.06), Vector2(-0.1, -0.26)]
	return _join([stroke(outline, 0.075, true), PackedVector2Array([Vector2(0.0, -0.08), Vector2(0.11, 0.12), Vector2(0.06, 0.26), Vector2(-0.06, 0.26), Vector2(-0.11, 0.12)])])


static func _flame_solid() -> Array[PackedVector2Array]:
	return _join([PackedVector2Array([Vector2(0.02, -0.46), Vector2(0.2, -0.12), Vector2(0.28, 0.14), Vector2(0.16, 0.36), Vector2(-0.16, 0.36), Vector2(-0.28, 0.14), Vector2(-0.16, -0.06), Vector2(-0.1, -0.24)])])


static func _wall() -> Array[PackedVector2Array]:
	return _join([
		PackedVector2Array([Vector2(-0.42, -0.24), Vector2(-0.26, -0.24), Vector2(-0.26, -0.12), Vector2(-0.08, -0.12), Vector2(-0.08, -0.24), Vector2(0.08, -0.24), Vector2(0.08, -0.12), Vector2(0.26, -0.12), Vector2(0.26, -0.24), Vector2(0.42, -0.24), Vector2(0.42, 0.34), Vector2(-0.42, 0.34)]),
	])


static func _mark() -> Array[PackedVector2Array]:
	return _join([ring(Vector2.ZERO, 0.38, 0.07), stroke([Vector2(-0.24, 0.0), Vector2(-0.12, -0.08), Vector2(0.0, 0.0), Vector2(0.12, 0.08), Vector2(0.24, 0.0)], 0.07),
		stroke([Vector2(-0.24, 0.16), Vector2(-0.12, 0.08), Vector2(0.0, 0.16), Vector2(0.12, 0.24), Vector2(0.24, 0.16)], 0.06),
		PackedVector2Array([Vector2(0, -0.3), Vector2(0.09, -0.14), Vector2(-0.09, -0.14)])])


static func _pedlar() -> Array[PackedVector2Array]:
	return _join([
		circle(Vector2(-0.02, 0.06), 0.28),
		stroke([Vector2(0.3, -0.42), Vector2(0.3, 0.42)], 0.06),
		PackedVector2Array([Vector2(0.18, -0.42), Vector2(0.42, -0.42), Vector2(0.36, -0.3), Vector2(0.24, -0.3)]),
		PackedVector2Array([Vector2(-0.12, -0.44), Vector2(0.06, -0.44), Vector2(0.1, -0.28), Vector2(-0.16, -0.28)]),
	])


static func _house() -> Array[PackedVector2Array]:
	return _join([PackedVector2Array([Vector2(-0.38, -0.02), Vector2(0, -0.4), Vector2(0.38, -0.02), Vector2(0.3, -0.02), Vector2(0.3, 0.36), Vector2(-0.3, 0.36), Vector2(-0.3, -0.02)])])


static func _cards() -> Array[PackedVector2Array]:
	return _join([stroke([Vector2(-0.3, -0.3), Vector2(0.1, -0.3), Vector2(0.1, 0.3), Vector2(-0.3, 0.3)], 0.07, true), PackedVector2Array([Vector2(-0.05, -0.38), Vector2(0.35, -0.38), Vector2(0.35, 0.22), Vector2(-0.05, 0.22)])])


static func _hand() -> Array[PackedVector2Array]:
	return _join([rect(-0.3, -0.04, 0.3, 0.34), rect(-0.3, -0.38, -0.2, 0.0), rect(-0.14, -0.44, -0.04, 0.0), rect(0.02, -0.42, 0.12, 0.0), rect(0.18, -0.36, 0.28, 0.0)])


static func _coin() -> Array[PackedVector2Array]:
	return _join([ring(Vector2.ZERO, 0.36, 0.08), rect(-0.2, -0.2, 0.2, -0.12), rect(-0.2, -0.04, 0.2, 0.04), rect(-0.2, 0.12, 0.2, 0.2)])


static func _swap() -> Array[PackedVector2Array]:
	return _join([
		stroke([Vector2(-0.38, -0.14), Vector2(0.3, -0.14)], 0.08), PackedVector2Array([Vector2(0.4, -0.14), Vector2(0.18, -0.3), Vector2(0.18, 0.02)]),
		stroke([Vector2(0.38, 0.16), Vector2(-0.3, 0.16)], 0.08), PackedVector2Array([Vector2(-0.4, 0.16), Vector2(-0.18, 0.0), Vector2(-0.18, 0.32)]),
	])


static func _sword() -> Array[PackedVector2Array]:
	return _join([PackedVector2Array([Vector2(0, -0.44), Vector2(0.07, -0.34), Vector2(0.06, 0.12), Vector2(-0.06, 0.12), Vector2(-0.07, -0.34)]), rect(-0.2, 0.12, 0.2, 0.2), rect(-0.05, 0.2, 0.05, 0.38), circle(Vector2(0, 0.4), 0.07)])


static func _eye() -> Array[PackedVector2Array]:
	var upper := _arc(Vector2(0, 0.34), 0.5, PI * 1.25, PI * 1.75)
	var lower := _arc(Vector2(0, -0.34), 0.5, PI * 0.25, PI * 0.75)
	var outline := PackedVector2Array()
	for point in upper:
		outline.append(point)
	lower.reverse()
	for point in lower:
		outline.append(point)
	return _join([stroke(Array(outline), 0.07, true), circle(Vector2.ZERO, 0.13)])


static func _road() -> Array[PackedVector2Array]:
	return _join([stroke([Vector2(-0.4, 0.3), Vector2(0.0, -0.1), Vector2(0.4, -0.3)], 0.12), stroke([Vector2(-0.4, 0.42), Vector2(0.4, -0.18)], 0.04)])


static func _feast() -> Array[PackedVector2Array]:
	return _join([stroke(_arc(Vector2(0, 0.0), 0.34, 0.0, PI), 0.09), rect(-0.42, -0.06, 0.42, 0.02), circle(Vector2(0, -0.14), 0.07), rect(-0.2, 0.36, 0.2, 0.42)])


static func _dice() -> Array[PackedVector2Array]:
	return _join([stroke([Vector2(-0.34, -0.34), Vector2(0.34, -0.34), Vector2(0.34, 0.34), Vector2(-0.34, 0.34)], 0.07, true), circle(Vector2(-0.16, -0.16), 0.07), circle(Vector2(0.16, 0.16), 0.07), circle(Vector2(0, 0), 0.07), circle(Vector2(0.16, -0.16), 0.07), circle(Vector2(-0.16, 0.16), 0.07)])


static func _wheat() -> Array[PackedVector2Array]:
	var result := [stroke([Vector2(0, 0.42), Vector2(0, -0.3)], 0.06)]
	for row in 4:
		result.append(PackedVector2Array([Vector2(0, -0.3 + row * 0.15), Vector2(0.2, -0.34 + row * 0.15), Vector2(0.06, -0.2 + row * 0.15)]))
		result.append(PackedVector2Array([Vector2(0, -0.3 + row * 0.15), Vector2(-0.06, -0.2 + row * 0.15), Vector2(-0.2, -0.34 + row * 0.15)]))
	return _join(result)


static func _hammer() -> Array[PackedVector2Array]:
	return _join([rect(-0.34, -0.38, 0.1, -0.12), stroke([Vector2(-0.1, -0.1), Vector2(0.3, 0.38)], 0.1)])


static func _star() -> Array[PackedVector2Array]:
	var outline := PackedVector2Array()
	for index in 10:
		var radius := 0.42 if index % 2 == 0 else 0.18
		outline.append(Vector2(cos(-PI / 2 + TAU * index / 10), sin(-PI / 2 + TAU * index / 10)) * radius)
	return _join([outline])


## Draws the glyph on a CanvasItem as filled polygons; `size` is the edge of the unit box.
static func draw(item: CanvasItem, glyph: String, centre: Vector2, size: float, color: Color) -> void:
	for polygon in shapes(glyph):
		var scaled := PackedVector2Array()
		for point in polygon:
			scaled.append(centre + point * size)
		if Geometry2D.triangulate_polygon(scaled).is_empty():
			continue
		item.draw_colored_polygon(scaled, color)
