class_name TideStrip
extends UiCard
## The tide at the top centre of the table, mirroring the gauge: seven cells (the seventh the danger), a "calm sea" tag
## until the first arrival, the cities on the board against the lit watchfires, what an arrival now would do, and the
## Pedlar where it stands. Hidden outside the mode. Reads only the `EventPlayer`.

const CELL := Vector2(26.0, 28.0)
const CELL_STEP := 30.0
const CELLS_LEFT := 150.0
const SIZE := Vector2(342.0, 54.0)

var _player: EventPlayer = null
var _names := SeatNames.new()
var _canvas := TideCanvas.new(SIZE, _paint)
var _view: SiPlayerView = null


func _init() -> void:
	super(Vector4(12.0, 7.0, 12.0, 8.0))
	name = "TideStrip"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	add_content(_canvas)


func bind(event_player: EventPlayer, seat_names: SeatNames) -> void:
	_player = event_player
	_names = seat_names
	_player.committed.connect(refresh)
	refresh()


func show_names(seat_names: SeatNames) -> void:
	_names = seat_names
	refresh()


func refresh() -> void:
	_view = _player.shown_view
	visible = TideText.is_tide(_view)
	if visible:
		tooltip_text = summary()
		_canvas.queue_redraw()


## The gauge as a sentence, for the tooltip and the tests.
func summary() -> String:
	var tide := _view.tide
	var sea := "calm sea" if tide.calm else "sea at %d of %d" % [tide.gauge, tide.gauge_peak]
	var parts: Array[String] = [sea, "cities %d" % tide.strength, "watch %d" % watch()]
	parts.append("held if the tide came now" if is_holding() else "breached if the tide came now")
	var pedlar := TideText.pedlar_holder(_view)
	if pedlar >= 0:
		parts.append("%s holds the Pedlar" % _names.name_of(pedlar))
	return ", ".join(parts)


## The sum of the lit ranks of all seats.
func watch() -> int:
	return TideText.defence_total(_view.tide.defence)


func is_holding() -> bool:
	return watch() >= _view.tide.strength


func _paint(item: TideCanvas) -> void:
	if _view == null or _view.tide == null:
		return
	var tide := _view.tide
	TideGlyphs.draw(item, "wave", Vector2(13, 14), 22, Palette.INK)
	TideCanvas.text(item, "Tide", Vector2(29, 20), 17, Palette.INK, TideCanvas.SERIF)
	if tide.calm:
		TideCanvas.rounded(item, Rect2(76, 3, 66, 22), Palette.WELL, Palette.WELL_BORDER, 1, 11)
		TideCanvas.text(item, "calm sea", Vector2(84, 19), 12, Palette.INK_MUTED, TideCanvas.SANS_BOLD)
	for index in tide.gauge_peak:
		_paint_cell(item, index, tide)
	var holding := is_holding()
	TideCanvas.text(item, "Cities %d" % tide.strength, Vector2(2, 47), 13, Palette.INK_MUTED)
	TideGlyphs.draw(item, "flame_solid", Vector2(88, 42), 14, Palette.INK)
	var verdict_color := Palette.ANSWER_YES_TEXT if holding else Palette.DANGER
	TideCanvas.text(item, "Watch %d" % watch(), Vector2(98, 47), 13, verdict_color, TideCanvas.SANS_BOLD)
	var note := "held if the tide came now" if holding else "breached if the tide came now"
	TideCanvas.text(item, note, Vector2(176, 47), 12, Palette.INK_MUTED if holding else Palette.DANGER)
	var pedlar := TideText.pedlar_holder(_view)
	if pedlar >= 0:
		TideGlyphs.draw(item, "pedlar", Vector2(SIZE.x - 10, 14), 20, Palette.INK)


func _paint_cell(item: TideCanvas, index: int, tide: SiTideView) -> void:
	var rect := Rect2(Vector2(CELLS_LEFT + index * CELL_STEP, 1.0), CELL)
	var risen := index < tide.gauge
	var last := index == tide.gauge_peak - 1
	var fill := Palette.WELL
	var edge := Palette.WELL_BORDER
	if risen:
		fill = Palette.DANGER if last else TideCanvas.WATER
		edge = Palette.WALNUT_DARK if last else TideCanvas.WATER_EDGE
	elif last:
		edge = Palette.DANGER
	TideCanvas.rounded(item, rect, fill, edge, 2, 6)
	if risen and not last:
		TideGlyphs.draw(item, "wave", rect.get_center() + Vector2(0, 1), 18, Palette.CARD_STOCK)
	else:
		var number_color := Palette.DANGER if last else Palette.INK_MUTED
		TideCanvas.text(item, str(index + 1), Vector2(rect.position.x, rect.position.y + 20), 14, number_color, TideCanvas.SERIF, rect.size.x, HORIZONTAL_ALIGNMENT_CENTER)
	if index == tide.gauge - 1:
		TideCanvas.rounded(item, rect.grow(2.5), Palette.CLEAR, Palette.BRASS_DARK, 2, 8)
