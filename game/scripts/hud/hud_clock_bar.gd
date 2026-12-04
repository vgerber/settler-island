class_name HudClockBar
extends ProgressBar
## A thin bar that drains with the time left on a seat's clock, plum until `TurnClocks.URGENT_MS`, then danger red.
## Only the theme variation changes between the two, never a colour.

const HEIGHT := 8.0

var _total_ms := 1


func _init() -> void:
	name = &"ClockBar"
	show_percentage = false
	min_value = 0.0
	max_value = 1.0
	custom_minimum_size = Vector2(0.0, HEIGHT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme_type_variation = &"ClockBar"


## `total_ms` is the clock's full length, so the bar drains from full; `remaining_ms` below zero hides it.
func show_time(remaining_ms: int, total_ms: int) -> void:
	visible = remaining_ms >= 0
	if not visible:
		return
	value = clampf(float(remaining_ms) / float(maxi(total_ms, 1)), 0.0, 1.0)
	var urgent := remaining_ms <= TurnClocks.URGENT_MS
	theme_type_variation = &"ClockBarUrgent" if urgent else &"ClockBar"
