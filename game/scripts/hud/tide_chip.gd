class_name TideChip
extends Button
## One pick of a card's target in the HUD: a resource card, a commodity card, a seat, a track or a die value drawn as a
## small tile with a caption under it. Used by the progress card target panel.

const SIZE := Vector2(64.0, 78.0)

var caption := ""
var _paint := Callable()


## `paint` draws the face in the rect it gets; `label` is the text under the face and the tooltip.
func _init(label: String, paint: Callable) -> void:
	caption = label
	_paint = paint
	tooltip_text = label
	text = ""
	flat = true
	focus_mode = Control.FOCUS_NONE
	custom_minimum_size = SIZE
	UiSounds.attach(self)


func _draw() -> void:
	var face := Rect2(Vector2(5.0, 2.0), Vector2(SIZE.x - 10.0, SIZE.y - 24.0))
	_paint.call(self, face)
	if is_hovered():
		TideCanvas.rounded(self, face.grow(3.0), Palette.CLEAR, Palette.BRASS_DARK, 3, 7)
	TideCanvas.text(self, caption, Vector2(0.0, SIZE.y - 6.0), 12, Palette.INK, TideCanvas.SANS_BOLD, SIZE.x, HORIZONTAL_ALIGNMENT_CENTER)


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_ENTER or what == NOTIFICATION_MOUSE_EXIT:
		queue_redraw()


static func resource(index: int) -> TideChip:
	var kind: String = SiResource.VALUES[index]
	return TideChip.new(kind, func(item: CanvasItem, face: Rect2) -> void:
		TideCanvas.rounded(item, face, Palette.RESOURCE_COLORS[kind], Palette.INK, 1, 5))


static func commodity(index: int) -> TideChip:
	return TideChip.new(TideText.commodity_name(index).capitalize(), func(item: CanvasItem, face: Rect2) -> void:
		TideCanvas.commodity_chip(item, face, index))


static func seat(index: int, seat_name: String) -> TideChip:
	return TideChip.new(seat_name, func(item: CanvasItem, face: Rect2) -> void:
		TideCanvas.rounded(item, face, Palette.PAPER_LIGHT, Palette.BRASS_DARK, 2, 8)
		TideCanvas.seat_dot(item, face.get_center(), index, 14.0))


static func track(index: int) -> TideChip:
	return TideChip.new(SiTrack.VALUES[index], func(item: CanvasItem, face: Rect2) -> void:
		var colour := TideGlyphs.track_color(index)
		TideCanvas.rounded(item, face, colour, Palette.OUTLINE, 1, 6)
		TideCanvas.rounded(item, face.grow(-4.0), TideGlyphs.pale(colour, 0.78), Palette.CLEAR, 0, 3)
		TideGlyphs.draw(item, TideGlyphs.TRACK_GLYPHS[index], face.get_center(), face.size.x * 0.62, Palette.INK))


static func die(value: int) -> TideChip:
	return TideChip.new(str(value), func(item: CanvasItem, face: Rect2) -> void:
		TideCanvas.die_face(item, face, value))
