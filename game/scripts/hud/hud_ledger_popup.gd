class_name HudLedgerPopup
extends HudCardPopup
## The history of the game behind the book button: every event line with the chip of its seat, newest at the bottom.

var _log := HudEventLog.new()


func _init() -> void:
	super("History")
	body.custom_minimum_size = Vector2(UiSpacing.POPUP_WIDTH, 0.0)
	var well := HudUi.well("Every event, newest last")
	_log.custom_minimum_size = Vector2(0.0, 360.0)
	well.content.add_child(_log)
	body.add_child(well)


func add_line(text: String, seat: int) -> void:
	_log.add_line(text, seat)


func line_count() -> int:
	return _log.get_paragraph_count()
