class_name HudDiceChart
extends Control
## A bar per dice total 2 to 12: the count rolled above each bar, the most rolled in brass, and a thin plum marker
## where the bar would stand if the dice followed the odds (rolls times probability).

const LOWEST_TOTAL := 2
const TOTAL_COUNT := 11
## Ways two dice make each total out of 36.
const WAYS: Array[int] = [1, 2, 3, 4, 5, 6, 5, 4, 3, 2, 1]
const NUMBER_FONT := preload("res://theme/fonts/Bitter-SemiBold.res")
const COUNT_FONT_SIZE := 15
const AXIS_FONT_SIZE := 14
const TOP_SPACE := 22.0
const AXIS_SPACE := 22.0
const BAR_GAP := 0.28
const MARKER_WIDTH := 2.0
const GROW_SECONDS := 0.35

## Times each total was rolled, index 0 is a 2.
var counts: Array[int] = []
## Fraction of the newest growth shown, 0 to 1; only the bars that grew since the last view move.
var _grow := 1.0
var _previous: Array[int] = []
var _tween: Tween = null


func _init() -> void:
	custom_minimum_size = Vector2(400.0, 200.0)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	counts.resize(TOTAL_COUNT)
	_previous.resize(TOTAL_COUNT)


## Shows `new_counts`; with `animate` the bars that grew rise from their old height.
func show_counts(new_counts: Array[int], animate: bool) -> void:
	_previous = counts.duplicate()
	counts = new_counts.duplicate()
	if _tween != null:
		_tween.kill()
	_grow = 1.0
	if animate and counts != _previous:
		_grow = 0.0
		_tween = create_tween()
		_tween.tween_property(self, "_grow", 1.0, GROW_SECONDS).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	queue_redraw()


func rolls() -> int:
	var sum := 0
	for count in counts:
		sum += count
	return sum


## The count the odds give `total_index` (0 is a 2) after the rolls shown.
func expected(total_index: int) -> float:
	return rolls() * WAYS[total_index] / 36.0


## The pixel height of the expected marker of `total_index` above the axis.
func marker_height(total_index: int) -> float:
	return expected(total_index) * _pixels_per_roll()


func _process(_delta: float) -> void:
	if _tween != null and _tween.is_running():
		queue_redraw()


func _draw() -> void:
	var slot := size.x / TOTAL_COUNT
	var baseline := size.y - AXIS_SPACE
	var most: int = counts.max()
	var pixels_per_roll := _pixels_per_roll()
	var rolled := rolls() > 0
	draw_line(Vector2(0.0, baseline), Vector2(size.x, baseline), Palette.WELL_BORDER, 1.0)
	for index in TOTAL_COUNT:
		var left := slot * index + slot * BAR_GAP / 2.0
		var width := slot * (1.0 - BAR_GAP)
		var shown := lerpf(_previous[index], counts[index], _grow)
		var height := shown * pixels_per_roll
		var highlighted := most > 0 and counts[index] == most
		if height > 0.0:
			draw_rect(Rect2(left, baseline - height, width, height), Palette.BRASS if highlighted else Palette.WALNUT)
			draw_rect(Rect2(left, baseline - height, width, 2.0), Palette.BRASS_LIGHT if highlighted else Palette.BAND_HIGHLIGHT)
		var marker_y := baseline - marker_height(index)
		if rolled:
			draw_line(Vector2(left - 3.0, marker_y), Vector2(left + width + 3.0, marker_y), Palette.PLUM, MARKER_WIDTH)
		var top := minf(baseline - height, marker_y if rolled else baseline)
		_draw_centered(str(counts[index]), left + width / 2.0, top - 6.0, COUNT_FONT_SIZE, Palette.BRASS_DARK if highlighted else Palette.INK)
		_draw_centered(str(LOWEST_TOTAL + index), left + width / 2.0, size.y - 4.0, AXIS_FONT_SIZE, Palette.INK_MUTED)


## Pixels per roll so the tallest bar or marker reaches just under the count labels.
func _pixels_per_roll() -> float:
	var tallest := 1.0
	var total := rolls()
	for index in TOTAL_COUNT:
		tallest = maxf(tallest, maxf(counts[index], total * WAYS[index] / 36.0))
	return (size.y - AXIS_SPACE - TOP_SPACE) / tallest


func _draw_centered(text: String, center_x: float, baseline_y: float, font_size: int, color: Color) -> void:
	var width := NUMBER_FONT.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x
	draw_string(NUMBER_FONT, Vector2(center_x - width / 2.0, baseline_y), text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, color)
