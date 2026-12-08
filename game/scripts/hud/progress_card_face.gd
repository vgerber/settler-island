class_name ProgressCardFace
extends Control
## The full face of one progress card for the HUD (the 3D cards carry no text): the cut corner of a card you play, the
## side bands and tag of its deck, title, medallion glyph, the effect in words, when it is played and how many of it the
## deck holds. Drawn from `ProgressCardText`; ink and paper only apart from the deck colour.

const SIZE := Vector2(236.0, 330.0)
const CUT := 34.0

var card := ""
var _effect := HudUi.label("", &"")


func _init(shown := "") -> void:
	custom_minimum_size = SIZE
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_effect.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_effect.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_effect.add_theme_font_size_override("font_size", 14)
	_effect.add_theme_color_override("font_color", Palette.INK)
	_effect.position = Vector2(34.0, 198.0)
	_effect.size = Vector2(SIZE.x - 68.0, 82.0)
	_effect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_effect)
	show_card(shown)


func show_card(shown: String) -> void:
	card = shown
	_effect.text = ProgressCardText.effect(shown)
	queue_redraw()


func _draw() -> void:
	if card.is_empty():
		return
	var deck := ProgressCardText.deck(card)
	var index := SiTrack.VALUES.find(deck)
	var colour := TideGlyphs.track_color(index)
	var width := SIZE.x
	var height := SIZE.y
	draw_colored_polygon(PackedVector2Array([Vector2(8, 0), Vector2(width - CUT, 0), Vector2(width, CUT), Vector2(width, height - 8), Vector2(width - 8, height), Vector2(8, height), Vector2(0, height - 8), Vector2(0, 8)]), Palette.CHIP_RIM)
	draw_colored_polygon(PackedVector2Array([Vector2(10, 2), Vector2(width - CUT - 1, 2), Vector2(width - 2, CUT + 1), Vector2(width - 2, height - 10), Vector2(width - 10, height - 2), Vector2(10, height - 2), Vector2(2, height - 10), Vector2(2, 10)]), Palette.CARD_STOCK)
	draw_colored_polygon(PackedVector2Array([Vector2(10, 10), Vector2(width - CUT - 6, 10), Vector2(width - 10, CUT + 6), Vector2(width - 10, height - 10), Vector2(10, height - 10)]), TideGlyphs.pale(colour, 0.62))
	TideCanvas.rounded(self, Rect2(10, 10, 14, height - 20), colour)
	draw_colored_polygon(PackedVector2Array([Vector2(width - 24, CUT + 20), Vector2(width - 10, CUT + 6), Vector2(width - 10, height - 10), Vector2(width - 24, height - 10)]), colour)
	TideCanvas.rounded(self, Rect2(34, 18, 134, 24), colour, Palette.OUTLINE, 1, 12)
	TideCanvas.disc(self, Vector2(48, 30), 9, TideGlyphs.pale(colour, 0.85), Palette.OUTLINE, 1.0)
	TideGlyphs.draw(self, TideGlyphs.TRACK_GLYPHS[index], Vector2(48, 30), 13, Palette.INK)
	TideCanvas.text(self, deck.to_upper(), Vector2(62, 35), 11, TideGlyphs.on_color(colour), TideCanvas.SANS_BOLD)
	TideCanvas.text(self, ProgressCardText.title(card), Vector2(30, 70), 21, Palette.INK, TideCanvas.SERIF, width - 60, HORIZONTAL_ALIGNMENT_CENTER)
	TideCanvas.disc(self, Vector2(width / 2, 140), 46, TideGlyphs.pale(colour, 0.25), Palette.BRASS_DARK, 3)
	TideCanvas.disc(self, Vector2(width / 2, 140), 38, TideGlyphs.pale(colour, 0.8), Palette.BRASS, 1.5)
	TideGlyphs.draw(self, ProgressCardText.glyph(card), Vector2(width / 2, 140), 58, Palette.INK)
	_draw_footer()


func _draw_footer() -> void:
	var width := SIZE.x
	if ProgressCardText.is_point_card(card):
		TideCanvas.rounded(self, Rect2(78, 288, width - 156, 26), Palette.TARGET, Palette.OUTLINE, 1, 13)
		TideCanvas.text(self, ProgressCardText.POINT, Vector2(78, 306), 13, Palette.INK, TideCanvas.SANS_BOLD, width - 156, HORIZONTAL_ALIGNMENT_CENTER)
		return
	TideCanvas.rounded(self, Rect2(34, 288, 118, 26), Palette.WELL, Palette.WELL_BORDER, 1, 13)
	TideCanvas.text(self, ProgressCardText.timing(card), Vector2(34, 306), 12, Palette.INK, TideCanvas.SANS_BOLD, 118, HORIZONTAL_ALIGNMENT_CENTER)
	TideCanvas.text(self, "x%d" % ProgressCardText.copies(card), Vector2(150, 306), 13, Palette.INK_MUTED, TideCanvas.SANS_BOLD, 52, HORIZONTAL_ALIGNMENT_CENTER)
