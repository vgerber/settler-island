class_name HudEventLog
extends RichTextLabel
## The game so far as readable lines, newest at the bottom. A line starts with the chip of its seat; text
## stays ink on parchment because seat colours as text colour are unreadable for Rose and Plum.

## Older lines are dropped so a long game does not grow the label without bound.
const MAX_LINES := 200

var _line_count := 0


func _init() -> void:
	scroll_following = true
	selection_enabled = false
	fit_content = false
	custom_minimum_size = Vector2(0.0, 60.0)


## Appends one line, led by the chip of `seat` when it is not negative.
func add_line(text: String, seat: int) -> void:
	if _line_count > 0:
		newline()
	if seat >= 0:
		add_image(HudSeatChip.texture(seat), 16, 16)
		add_text(" ")
	add_text(text)
	_line_count += 1
	while _line_count > MAX_LINES:
		remove_paragraph(0)
		_line_count -= 1


## The acting seat of an event, or -1; a steal names its seats `thief` and `victim`, not `seat`.
static func seat_of(event: SiEvent) -> int:
	if event is SiEventResourceStolen:
		return (event as SiEventResourceStolen).thief
	var seat: Variant = event.get("seat")
	return seat if seat is int else -1
