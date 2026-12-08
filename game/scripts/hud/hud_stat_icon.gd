class_name HudStatIcon
extends HBoxContainer
## A small icon with an optional count and a tooltip, for the status cards (cards, development cards, knights,
## pieces and the two awards) and the lobby table (lock, bot). An award that is not held is drawn grey and faint, so
## every card shows both.

const SIZE := 18.0
const GREY_ALPHA := 0.35

var kind := ""
var award := false
var held := true:
	set(value):
		if held == value:
			return
		held = value
		_face.queue_redraw()
var _tint := Color.WHITE
var _face := Control.new()
var _count := HudUi.label("", &"SmallLabel")


## `kind` is one of cards, dev, knight, roads (the road building shape), route (a plank with a small ship), road, town,
## city, ship, landfall (a pennant on a post), harbour, lock, bot.
func _init(icon_kind: String, with_count := true, is_award := false) -> void:
	kind = icon_kind
	award = is_award
	add_theme_constant_override("separation", 3)
	_face.custom_minimum_size = Vector2(SIZE, SIZE)
	_face.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_face.draw.connect(_draw_face)
	add_child(_face)
	_count.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_count.visible = with_count
	add_child(_count)
	mouse_filter = Control.MOUSE_FILTER_PASS


func show_count(value: int, tooltip: String) -> void:
	_count.text = str(value)
	tooltip_text = tooltip


## Draws another icon in the same place (the road award reads as a trade route on a scenario map).
func show_kind(icon_kind: String) -> void:
	if icon_kind == kind:
		return
	kind = icon_kind
	_face.queue_redraw()


func warn(on: bool) -> void:
	var variation: StringName = &"DangerLabel" if on else &"SmallLabel"
	if _count.theme_type_variation != variation:
		_count.theme_type_variation = variation


func set_tint(color: Color) -> void:
	_tint = color
	_face.queue_redraw()


func count_text() -> String:
	return _count.text


func _draw_face() -> void:
	var center := Vector2(SIZE, SIZE) / 2.0
	if award and not held:
		_face.draw_circle(center, SIZE / 2.0, Color(Palette.INK_MUTED, 0.12))
	elif award:
		_face.draw_circle(center, SIZE / 2.0, Color(Palette.FOCUS_ON_DARK, 0.45))
		_face.draw_arc(center, SIZE / 2.0 - 0.5, 0.0, TAU, 24, Palette.FOCUS_ON_DARK, 1.5, true)
	match kind:
		"knight", "roads":
			_draw_shape(center)
		"dev":
			_draw_dev_back(center)
		"cards":
			_draw_cards(center)
		"harbour":
			_draw_harbour(center)
		"lock":
			_draw_lock(center)
		"bot":
			_draw_bot(center)
		"route":
			_draw_route(center)
		"ship":
			_draw_ship(center)
		"landfall":
			_draw_landfall(center)
		"road":
			_poly(_slanted_bar(center), _tint)
		"town":
			_poly(_house(center, 0.34, 0.2), _tint)
		"city":
			_poly(_house(center, 0.42, 0.3), _tint)
		_:
			# The glyphs of the tide mode (bale, pcard, flame_solid, wall, star, mark) are ink shapes of `TideGlyphs`.
			TideGlyphs.draw(_face, kind, center, SIZE * 0.9, _grade(_tint if _tint != Color.WHITE else Palette.INK))


## A sail over a hull: flat polygons in the style of the other award icons.
func _draw_harbour(center: Vector2) -> void:
	var sail := PackedVector2Array([center + Vector2(-0.5, -6.5), center + Vector2(5.0, 1.5), center + Vector2(-0.5, 1.5)])
	var hull := PackedVector2Array([center + Vector2(-6.0, 3.0), center + Vector2(6.0, 3.0), center + Vector2(3.5, 6.5), center + Vector2(-3.5, 6.5)])
	for part: Array in [[sail, Palette.CREAM], [hull, Color("#6B3A5E")]]:
		_face.draw_colored_polygon(part[0], _grade(part[1]))
		_outline(part[0], _grade(Palette.INK))



## A plank with a small sail above it: the trade route, a road and a ship in one.
func _draw_route(center: Vector2) -> void:
	var plank := PackedVector2Array([center + Vector2(-7.5, 4.0), center + Vector2(7.5, 4.0), center + Vector2(7.5, 7.0), center + Vector2(-7.5, 7.0)])
	var sail := PackedVector2Array([center + Vector2(-0.5, -7.0), center + Vector2(4.5, 0.5), center + Vector2(-0.5, 0.5)])
	var hull := PackedVector2Array([center + Vector2(-4.5, 1.5), center + Vector2(5.0, 1.5), center + Vector2(3.0, 3.8), center + Vector2(-3.0, 3.8)])
	for part: Array in [[plank, Color("#8A6A3E")], [sail, Palette.CREAM], [hull, Color("#6B3A5E")]]:
		_face.draw_colored_polygon(part[0], _grade(part[1]))
		_outline(part[0], _grade(Palette.INK))


## A ship in the seat colour: hull and sail.
func _draw_ship(center: Vector2) -> void:
	var sail := PackedVector2Array([center + Vector2(-0.5, -7.0), center + Vector2(5.5, 1.5), center + Vector2(-0.5, 1.5)])
	var hull := PackedVector2Array([center + Vector2(-7.0, 2.5), center + Vector2(7.0, 2.5), center + Vector2(4.0, 6.5), center + Vector2(-4.0, 6.5)])
	_poly(sail, Palette.CREAM)
	_poly(hull, _tint)


## A post with a pennant in the seat colour: the landfall flag.
func _draw_landfall(center: Vector2) -> void:
	var flag := PackedVector2Array([center + Vector2(-3.0, -7.0), center + Vector2(6.0, -4.0), center + Vector2(-3.0, -1.0)])
	_face.draw_line(center + Vector2(-3.0, -8.0), center + Vector2(-3.0, 7.0), _grade(Palette.INK), 1.5)
	_poly(flag, _tint)


## A padlock in the text colour: shackle, outlined body and a keyhole.
func _draw_lock(center: Vector2) -> void:
	var ink := _grade(Palette.INK)
	_face.draw_arc(center + Vector2(0.0, -2.5), 3.6, PI, TAU, 12, ink, 2.0, true)
	for side in [-3.6, 3.6]:
		_face.draw_line(center + Vector2(side, -2.5), center + Vector2(side, 0.5), ink, 2.0, true)
	_face.draw_rect(Rect2(center + Vector2(-6.0, -0.5), Vector2(12.0, 8.5)), ink, false, 1.5)
	_face.draw_circle(center + Vector2(0.0, 2.8), 1.4, ink)
	_face.draw_line(center + Vector2(0.0, 3.5), center + Vector2(0.0, 5.8), ink, 1.5)


## A bot head in the text colour: antenna, outlined face, two eyes and a mouth.
func _draw_bot(center: Vector2) -> void:
	var ink := _grade(Palette.INK)
	_face.draw_line(center + Vector2(0.0, -8.0), center + Vector2(0.0, -4.5), ink, 1.5)
	_face.draw_circle(center + Vector2(0.0, -7.8), 1.6, ink)
	var head := PackedVector2Array([center + Vector2(-6.5, -4.5), center + Vector2(6.5, -4.5), center + Vector2(6.5, 5.5), center + Vector2(-6.5, 5.5)])
	var closed := head.duplicate()
	closed.append(head[0])
	_face.draw_polyline(closed, ink, 1.5, true)
	for eye in [-2.8, 2.8]:
		_face.draw_rect(Rect2(center + Vector2(eye - 1.3, -1.5), Vector2(2.6, 2.6)), ink)
	_face.draw_line(center + Vector2(-2.5, 3.2), center + Vector2(2.5, 3.2), ink, 1.0)


func _draw_shape(center: Vector2) -> void:
	var scale := SIZE * (0.66 if award else 0.95)
	for layer in IconShapes.layers(SiDevelopmentCard.KNIGHT if kind == "knight" else SiDevelopmentCard.ROAD_BUILDING):
		var points := PackedVector2Array()
		for point in layer["points"]:
			points.append(center + point * scale)
		_face.draw_colored_polygon(points, _grade(layer["fill"]))
		if layer["ink"]:
			_outline(points, _grade(Palette.INK))


## Plum card back with a cream diamond, the look of the 3D development deck.
func _draw_dev_back(center: Vector2) -> void:
	var box := Rect2(center + Vector2(-5.5, -7.5), Vector2(11.0, 15.0))
	_face.draw_rect(box, _grade(Color("#6B3A5E")))
	_face.draw_rect(box.grow(-1.5), _grade(Color("#8A5A7C")), false, 1.0)
	var diamond := PackedVector2Array([center + Vector2(0, -3), center + Vector2(2.5, 0), center + Vector2(0, 3), center + Vector2(-2.5, 0)])
	_face.draw_colored_polygon(diamond, _grade(Palette.CREAM))
	_face.draw_rect(box, _grade(Palette.INK), false, 1.0)


func _draw_cards(center: Vector2) -> void:
	for offset in [Vector2(-2.5, 1.0), Vector2(2.0, -1.0)]:
		var box := Rect2(center + offset + Vector2(-5.0, -6.5), Vector2(10.0, 13.0))
		_face.draw_rect(box, _grade(Palette.CARD_STOCK))
		_face.draw_rect(box, _grade(Palette.INK), false, 1.0)


func _slanted_bar(center: Vector2) -> PackedVector2Array:
	return PackedVector2Array([center + Vector2(-8, 3), center + Vector2(-3, 6), center + Vector2(8, -3), center + Vector2(3, -6)])


func _house(center: Vector2, half_width: float, wall_height: float) -> PackedVector2Array:
	var width := SIZE * half_width
	var roof := center + Vector2(0, -SIZE * 0.42)
	var eave := -SIZE * (0.42 - 0.22)
	var floor_y := SIZE * wall_height + SIZE * 0.2
	return PackedVector2Array([roof, center + Vector2(width, eave), center + Vector2(width, floor_y), center + Vector2(-width, floor_y), center + Vector2(-width, eave)])


func _poly(points: PackedVector2Array, color: Color) -> void:
	_face.draw_colored_polygon(points, color)
	_outline(points, Palette.INK)


func _outline(points: PackedVector2Array, color: Color) -> void:
	var closed := points.duplicate()
	closed.append(points[0])
	_face.draw_polyline(closed, color, 1.0, true)


## Held icons keep their colours; an unheld one is desaturated and faint.
func _grade(color: Color) -> Color:
	if held:
		return color
	var grey := color.get_luminance()
	return Color(grey, grey, grey, GREY_ALPHA)
