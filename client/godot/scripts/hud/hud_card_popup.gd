class_name HudCardPopup
extends PopupPanel
## A panel of the status-card style that drops down under a corner button, right-aligned with it.

const GAP_BELOW_ANCHOR := 6


## Opens right-aligned under `anchor`, a rect in the coordinates of the control that asked.
func open_below(anchor: Rect2) -> void:
	var real := get_viewport().get_final_transform() * anchor
	var width := get_contents_minimum_size().x
	popup(Rect2i(Vector2i(int(real.end.x - width), int(real.end.y) + GAP_BELOW_ANCHOR), Vector2i.ZERO))
