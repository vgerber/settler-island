class_name TideCanvas
extends Control
## A small custom-drawn area of the tide HUD (strip cells, dice faces, ladders): `painter` draws on it, and the static
## helpers draw the shared shapes with theme fonts and the `Palette`, so no widget keeps its own copy.

const SERIF := "res://theme/fonts/Bitter-Bold.res"
const SANS := "res://theme/fonts/AtkinsonHyperlegible-Regular.res"
const SANS_BOLD := "res://theme/fonts/AtkinsonHyperlegible-Bold.res"
## The water of a risen tide cell: the sea colour of the board, darker at the edge.
const WATER := Palette.WAVE
const WATER_EDGE := Color("#24616B")
const IVORY := Palette.CARD_STOCK

var painter := Callable()


func _init(minimum := Vector2.ZERO, paint := Callable()) -> void:
	custom_minimum_size = minimum
	painter = paint
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	if painter.is_valid():
		painter.call(self)


static func rounded(item: CanvasItem, rect: Rect2, fill: Color, border := Palette.CLEAR, border_width := 0, radius := 6) -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = border
	box.set_border_width_all(border_width)
	box.set_corner_radius_all(radius)
	box.anti_aliasing = true
	item.draw_style_box(box, rect)


static func text(item: CanvasItem, content: String, position: Vector2, size: int, color: Color, font_path := SANS, width := -1.0, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	item.draw_string(load(font_path) as Font, position, content, align, width, size, color)


static func disc(item: CanvasItem, centre: Vector2, radius: float, fill: Color, edge := Palette.OUTLINE, edge_width := 1.5) -> void:
	item.draw_circle(centre, radius, fill)
	item.draw_arc(centre, radius, 0.0, TAU, 28, edge, edge_width, true)


static func seat_dot(item: CanvasItem, centre: Vector2, seat: int, radius := 6.0) -> void:
	disc(item, centre, radius, Palette.seat_color(seat), Palette.seat_outline(seat), 1.5)


## A commodity card face: the pale tint of its track, a brass inner frame and the ink glyph.
static func commodity_chip(item: CanvasItem, rect: Rect2, commodity_index: int) -> void:
	var colour := TideGlyphs.track_color(SiTrack.VALUES.find(TideText.track_of_commodity(commodity_index)))
	rounded(item, rect, TideGlyphs.pale(colour, 0.5), Palette.INK, 1, 5)
	rounded(item, rect.grow(-3.0), Palette.CLEAR, Palette.BRASS, 1, 3)
	TideGlyphs.draw(item, TideGlyphs.COMMODITY_GLYPHS[commodity_index], rect.get_center(), minf(rect.size.x, rect.size.y) * 0.56, Palette.INK)


const PIP_LAYOUTS := {1: [[1, 1]], 2: [[0, 0], [2, 2]], 3: [[0, 0], [1, 1], [2, 2]], 4: [[0, 0], [2, 0], [0, 2], [2, 2]],
	5: [[0, 0], [2, 0], [1, 1], [0, 2], [2, 2]], 6: [[0, 0], [2, 0], [0, 1], [2, 1], [0, 2], [2, 2]]}
## A pip is this share of the die's side: big enough to count at a glance when the window is scaled down.
const PIP_RADIUS := 0.1


## The centres of the pips of a die showing `pips` (1 to 6) on a face drawn in `rect`.
static func die_pips(rect: Rect2, pips: int) -> Array[Vector2]:
	var centres: Array[Vector2] = []
	for pip: Array in PIP_LAYOUTS.get(pips, []):
		centres.append(rect.position + rect.size * (Vector2(pip[0], pip[1]) * 0.3 + Vector2(0.2, 0.2)))
	return centres


## A production die with its pips (1 to 6).
static func die_face(item: CanvasItem, rect: Rect2, pips: int) -> void:
	rounded(item, rect, IVORY, Palette.INK_MUTED, 1, 4)
	for centre in die_pips(rect, pips):
		item.draw_circle(centre, rect.size.x * PIP_RADIUS, Palette.INK)


## The event die: a tide face (waves on the sea tint) or a track face (glyph on the track's tint), by `SiDieFace` value.
static func event_face(item: CanvasItem, rect: Rect2, face: String) -> void:
	if face == SiDieFace.TIDE:
		rounded(item, rect, IVORY, Palette.INK_MUTED, 1, 4)
		rounded(item, rect.grow(-3.0), TideGlyphs.pale(Palette.SEA, 0.55), Palette.CLEAR, 0, 2)
		TideGlyphs.draw(item, "wave", rect.get_center(), rect.size.x * 0.68, Palette.INK)
		return
	var index := SiTrack.VALUES.find(face)
	var colour := TideGlyphs.track_color(maxi(index, 0))
	rounded(item, rect, colour, Palette.INK_MUTED, 1, 4)
	rounded(item, rect.grow(-3.0), TideGlyphs.pale(colour, 0.78), Palette.CLEAR, 0, 2)
	TideGlyphs.draw(item, TideGlyphs.TRACK_GLYPHS[maxi(index, 0)], rect.get_center(), rect.size.x * 0.6, Palette.INK)
