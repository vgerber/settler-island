class_name HudCardPopup
extends UiFrame
## A `UiFrame` that drops down under a corner button, right-aligned with it. One popup is open at a time; a click
## outside, the close button or the corner button again closes it.

const GAP_BELOW_ANCHOR := 6.0
const EDGE_MARGIN := 8.0
const GROUP := &"card_popups"

var _anchor := Rect2()


func _init(title := "") -> void:
	super()
	_title_label.text = title
	top_level = true
	add_to_group(GROUP)
	add_header_button(HudGlyphs.cross(), "Close", hide)
	hide()


## Opens right-aligned under `anchor`, a rect in the coordinates of the control that asked; asking again closes it.
func open_below(anchor: Rect2) -> void:
	if visible:
		hide()
		return
	for other: Node in get_tree().get_nodes_in_group(GROUP):
		(other as Control).hide()
	_anchor = anchor
	reset_size()
	var width := get_combined_minimum_size().x
	var window_width := get_viewport_rect().size.x
	position = Vector2(clampf(anchor.end.x - width, EDGE_MARGIN, maxf(window_width - width - EDGE_MARGIN, EDGE_MARGIN)), anchor.end.y + GAP_BELOW_ANCHOR)
	show()


## Opens in the middle of the window (the tracks and the progress cards), toggling like `open_below`.
func open_centered() -> void:
	if visible:
		hide()
		return
	for other: Node in get_tree().get_nodes_in_group(GROUP):
		(other as Control).hide()
	_anchor = Rect2()
	reset_size()
	var window := get_viewport_rect().size
	position = ((window - get_combined_minimum_size()) / 2.0).round().max(Vector2(EDGE_MARGIN, EDGE_MARGIN))
	show()


func _process(_delta: float) -> void:
	# Wrapped labels report a tall minimum before their width is known, and `reset_size` at opening keeps that height: once the
	# layout has settled the popup shrinks to its content and stands again where it belongs.
	if not visible or size.y <= get_combined_minimum_size().y + 0.5:
		return
	reset_size()
	if _anchor.has_area():
		var width := get_combined_minimum_size().x
		position.y = _anchor.end.y + GAP_BELOW_ANCHOR
		position.x = clampf(_anchor.end.x - width, EDGE_MARGIN, maxf(get_viewport_rect().size.x - width - EDGE_MARGIN, EDGE_MARGIN))
	else:
		position = ((get_viewport_rect().size - get_combined_minimum_size()) / 2.0).round().max(Vector2(EDGE_MARGIN, EDGE_MARGIN))


func _input(event: InputEvent) -> void:
	var press := event as InputEventMouseButton
	if not visible or press == null or not press.pressed:
		return
	if get_global_rect().has_point(press.position) or _anchor.has_point(press.position):
		return
	hide()
	get_viewport().set_input_as_handled()
