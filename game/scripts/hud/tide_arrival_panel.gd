class_name TideArrivalPanel
extends Control
## "The tide arrives": opens when the event of an arrival starts and says what happened in numbers. Strength is the cities
## on the board, defence the lit watchfire ranks per seat. Held: the best defender takes the Keeper's mark (a tie
## draws a card each). Breached: the weakest defenders give up a city. Continue closes it; nothing waits on it.

const WIDTH := 276.0
## The panel's centre sits a little right of the window's, clear of the name plates of the left stations.
const CHIP_WIDTH := 40.0
const CHIP_GAP := 3.0
## The verdict band: the word at the left, the numbers from `DETAIL_LEFT` on, so the longest word stays clear of them.
const VERDICT_LEFT := 12.0
const VERDICT_SIZE := 20
const DETAIL_LEFT := 140.0

var table_area := Rect2()
var _names := SeatNames.new()
var _player: EventPlayer = null
var _frame := UiFrame.create("The tide arrives")
var _verdict := TideCanvas.new(Vector2(WIDTH, 46.0))
var _numbers := TideCanvas.new(Vector2(WIDTH, 52.0))
var _outcome := HudUi.label("", &"SmallLabel")
var _continue := HudUi.button("Continue", hide, &"PrimaryButton")
var _arrival: SiEventTideArrived = null


func _init() -> void:
	add_to_group(PanelDock.GROUP)
	name = "TideArrivalPanel"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false
	_verdict.painter = _paint_verdict
	_numbers.painter = _paint_numbers
	_outcome.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_outcome.custom_minimum_size.x = WIDTH
	var body := HudUi.vbox(8)
	for part: Control in [_verdict, _numbers, _outcome, _continue]:
		body.add_child(part)
	_frame.body.add_child(body)
	_frame.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_frame)
	_frame.name = "Frame"
	_continue.name = "ContinueButton"
	_outcome.name = "Outcome"


## Keeps the panel in the middle of the window and inside the area the table leaves free.
func dock(area: Rect2) -> void:
	table_area = area
	if visible:
		_place()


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
			return "Nobody has a lit watchfire, so nobody takes the mark. Watchfires go dark."
		if leaders.size() == 1:
			var verb := "take" if leaders[0] == _names.own_seat else "takes"
			return "%s %s the Keeper's mark, +1 point. Watchfires go dark." % [_names.subject(leaders[0]), verb]
		return "%s share the best defence: each draws a progress card. Watchfires go dark." % _seat_list(leaders)
	return "%s have the lowest defence and give up a city. Watchfires go dark; the robber is free." % _seat_list(TideText.lowest_defence_seats(arrival.defence))


func _seat_list(seats: Array[int]) -> String:
	var parts: Array[String] = []
	for seat in seats:
		parts.append(_names.subject(seat))
	return " and ".join(parts)


func _place() -> void:
	var area := table_area if table_area.has_area() else Rect2(Vector2.ZERO, size)
	_frame.size = _frame.get_combined_minimum_size()
	_frame.position = Vector2(PanelDock.left(_frame.size.x, size.x, area), TableStatusBar.BELOW_TOASTS).round()


func _paint_verdict(item: TideCanvas) -> void:
	if _arrival == null:
		return
	var colour := Palette.BADGE_YES if _arrival.held else Palette.DANGER
	TideCanvas.rounded(item, Rect2(0, 0, WIDTH, 46), colour, Palette.WALNUT_DARK, 2, 10)
	TideCanvas.text(item, "HELD" if _arrival.held else "BREACHED", Vector2(VERDICT_LEFT, 31), VERDICT_SIZE, Palette.CARD_STOCK, TideCanvas.SERIF)
	TideCanvas.text(item, "Defence %d, cities %d" % [TideText.defence_total(_arrival.defence), _arrival.strength], Vector2(DETAIL_LEFT, 20), 13, Palette.CARD_STOCK, TideCanvas.SANS_BOLD)
	TideCanvas.text(item, "The towns stand." if _arrival.held else "The sea takes cities.", Vector2(DETAIL_LEFT, 37), 12, Palette.CARD_STOCK)


## One chip per seat in its colour with its lit watchfire ranks as a number; the names are in the sentence below.
func _paint_numbers(item: TideCanvas) -> void:
	if _arrival == null:
		return
	TideCanvas.text(item, "Defence: lit watchfire ranks per seat", Vector2(0, 11), 12, Palette.INK_MUTED, TideCanvas.SANS_BOLD)
	for seat in _arrival.defence.size():
		var left := seat * (CHIP_WIDTH + CHIP_GAP)
		TideCanvas.rounded(item, Rect2(left, 20, CHIP_WIDTH, 28), Palette.seat_color(seat), Palette.seat_outline(seat), 2, 8)
		TideGlyphs.draw(item, "flame_solid", Vector2(left + 11, 34), 14, Palette.seat_outline(seat))
		TideCanvas.text(item, str(_arrival.defence[seat]), Vector2(left + 21, 41), 16, Palette.seat_outline(seat), TideCanvas.SERIF)
