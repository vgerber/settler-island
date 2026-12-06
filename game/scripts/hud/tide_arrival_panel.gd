class_name TideArrivalPanel
extends Control
## "The tide arrives": opens when the event of an arrival starts and says what happened in numbers. Strength is the cities
## on the board, defence the lit watchfire ranks per seat. Held: the best defender takes the Keeper's mark (a tie
## draws a card each). Breached: the weakest defenders give up a city. Continue closes it; nothing waits on it.

const WIDTH := 408.0
const TOP := 96.0
const MARGIN := 12.0

var _names := SeatNames.new()
var _player: EventPlayer = null
var _frame := UiFrame.create("The tide arrives")
var _verdict := TideCanvas.new(Vector2(WIDTH, 58.0))
var _numbers := TideCanvas.new(Vector2(WIDTH, 176.0))
var _outcome := HudUi.label("", &"SmallLabel")
var _continue := HudUi.button("Continue", hide, &"PrimaryButton")
var _arrival: SiEventTideArrived = null


func _init() -> void:
	name = "TideArrivalPanel"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false
	_verdict.painter = _paint_verdict
	_numbers.painter = _paint_numbers
	_outcome.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_outcome.custom_minimum_size.x = WIDTH
	var body := HudUi.vbox(10)
	for part: Control in [_verdict, _numbers, _outcome, _continue]:
		body.add_child(part)
	_frame.body.add_child(body)
	_frame.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_frame)
	_frame.name = "Frame"
	_continue.name = "ContinueButton"
	_outcome.name = "Outcome"


func bind(event_player: EventPlayer, seat_names: SeatNames) -> void:
	_player = event_player
	_names = seat_names
	_player.event_started.connect(_on_event_started)


func show_names(seat_names: SeatNames) -> void:
	_names = seat_names


func continue_button() -> Button:
	return _continue


func outcome_text() -> String:
	return _outcome.text


func verdict() -> String:
	return "" if _arrival == null else ("HELD" if _arrival.held else "BREACHED")


func _on_event_started(event: SiEvent) -> void:
	if event is SiEventTideArrived:
		show_arrival(event as SiEventTideArrived)


func show_arrival(arrival: SiEventTideArrived) -> void:
	_arrival = arrival
	_frame.note("Sea at %d" % TideText.GAUGE_PEAK)
	_outcome.text = _outcome_sentence(arrival)
	_verdict.queue_redraw()
	_numbers.queue_redraw()
	visible = true
	_place()


func _outcome_sentence(arrival: SiEventTideArrived) -> String:
	if arrival.held:
		var leaders := TideText.top_defence_seats(arrival.defence)
		if leaders.is_empty():
			return "Nobody has a lit watchfire: nobody takes the mark. Watchfires go dark, the sea falls back to 0."
		if leaders.size() == 1:
			return "%s takes the Keeper's mark, +1 point. Watchfires go dark, the sea falls back to 0." % _names.subject(leaders[0])
		return "%s share the best defence: each draws a progress card of their choice. Watchfires go dark." % _seat_list(leaders)
	return "%s have the lowest defence: each with a city that can be lost gives one up. Watchfires go dark; the robber is free from now on." % _seat_list(TideText.lowest_defence_seats(arrival.defence))


func _seat_list(seats: Array[int]) -> String:
	var parts: Array[String] = []
	for seat in seats:
		parts.append(_names.subject(seat))
	return " and ".join(parts)


func _place() -> void:
	_frame.size = _frame.get_combined_minimum_size()
	_frame.position = Vector2(maxf(size.x - _frame.size.x - MARGIN, MARGIN), TOP).round()


func _paint_verdict(item: TideCanvas) -> void:
	if _arrival == null:
		return
	var colour := Palette.BADGE_YES if _arrival.held else Palette.DANGER
	TideCanvas.rounded(item, Rect2(0, 0, WIDTH, 58), colour, Palette.WALNUT_DARK, 2, 12)
	TideCanvas.text(item, "HELD" if _arrival.held else "BREACHED", Vector2(16, 39), 28, Palette.CARD_STOCK, TideCanvas.SERIF)
	TideCanvas.text(item, "Defence %d, cities %d" % [TideText.defence_total(_arrival.defence), _arrival.strength], Vector2(214, 25), 16, Palette.CARD_STOCK, TideCanvas.SANS_BOLD)
	TideCanvas.text(item, "The towns stand." if _arrival.held else "The sea takes cities.", Vector2(214, 46), 13, Palette.CARD_STOCK)


func _paint_numbers(item: TideCanvas) -> void:
	if _arrival == null:
		return
	TideCanvas.text(item, "Strength: cities on the board", Vector2(0, 12), 13, Palette.INK_MUTED, TideCanvas.SANS_BOLD)
	for index in mini(_arrival.strength, 13):
		TideGlyphs.draw(item, "city", Vector2(14 + index * 30, 38), 24, Palette.INK)
	TideCanvas.text(item, "Defence: lit watchfire ranks per seat", Vector2(0, 76), 13, Palette.INK_MUTED, TideCanvas.SANS_BOLD)
	var left := 0.0
	for seat in _arrival.defence.size():
		var rank: int = _arrival.defence[seat]
		var width := maxf(rank * 28.0 + 12.0, 22.0)
		TideCanvas.rounded(item, Rect2(left, 86, width, 32), Palette.seat_color(seat), Palette.seat_outline(seat), 2, 8)
		for pip in rank:
			TideGlyphs.draw(item, "flame_solid", Vector2(left + 18 + pip * 26, 102), 20, Palette.seat_outline(seat))
		TideCanvas.text(item, _names.name_of(seat), Vector2(left - 4, 134), 11, Palette.INK_MUTED, TideCanvas.SANS, width + 8, HORIZONTAL_ALIGNMENT_CENTER)
		left += width + 10.0
	TideCanvas.text(item, "= %d" % TideText.defence_total(_arrival.defence), Vector2(left + 4, 110), 22, Palette.INK, TideCanvas.SERIF)
	TideCanvas.text(item, "Cities with a landmark can never be lost.", Vector2(0, 166), 12, Palette.INK_MUTED)
