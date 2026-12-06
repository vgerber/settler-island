class_name PanelDock
extends RefCounted
## Where the docked panels of the table stand sideways: the window's middle, kept inside the table area.


static func left(panel_width: float, window_width: float, area: Rect2) -> float:
	return clampf(window_width / 2.0 - panel_width / 2.0, area.position.x, maxf(area.end.x - panel_width, area.position.x))
