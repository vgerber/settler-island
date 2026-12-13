class_name PanelDock
extends RefCounted
## Where the docked panels of the table stand sideways: the window's middle, kept inside the table area. Every docked
## panel joins `GROUP`, so what must keep clear of them (the notice) finds them without knowing the game screen.

const GROUP := &"docked_panel"


static func left(panel_width: float, window_width: float, area: Rect2) -> float:
	return clampf(window_width / 2.0 - panel_width / 2.0, area.position.x, maxf(area.end.x - panel_width, area.position.x))


## The global rectangles of the visible frames inside the visible `panels`.
static func frame_rects(panels: Array) -> Array[Rect2]:
	var rects: Array[Rect2] = []
	for panel: Control in panels:
		if not panel.is_visible_in_tree():
			continue
		for child in panel.get_children():
			if child is UiFrame and (child as Control).visible:
				rects.append((child as Control).get_global_rect())
	return rects
