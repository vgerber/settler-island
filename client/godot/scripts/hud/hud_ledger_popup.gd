class_name HudLedgerPopup
extends HudCardPopup
## The history of the game behind the book button: every event line with the chip of its seat, newest at the bottom.

var _log := HudEventLog.new()


func _init() -> void:
	var column := HudUi.vbox(10)
	column.custom_minimum_size = Vector2(420.0, 0.0)
	column.add_child(HudUi.label("History", &"SubheadingLabel"))
	_log.custom_minimum_size = Vector2(0.0, 360.0)
	column.add_child(_log)
	add_child(column)


func add_line(text: String, seat: int) -> void:
	_log.add_line(text, seat)


func line_count() -> int:
	return _log.get_paragraph_count()
