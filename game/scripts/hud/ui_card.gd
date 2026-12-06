class_name UiCard
extends PanelContainer
## The small frame of the workshop look, without a title band: paper, walnut border, brass hairline and drop edge.
## Status cards, toasts and the turn card are one; add their content with `add_content`.

## Left, top, right and bottom inside the frame border, the same for every card so stacked cards share a content edge.
const CARD_PADDING := Vector4(8.0, 6.0, 8.0, 8.0)

var _margin := MarginContainer.new()


func _init(padding := CARD_PADDING) -> void:
	theme_type_variation = &"FramePanel"
	add_child(FrameChrome.new())
	_margin.add_theme_constant_override("margin_left", int(padding.x))
	_margin.add_theme_constant_override("margin_top", int(padding.y))
	_margin.add_theme_constant_override("margin_right", int(padding.z))
	_margin.add_theme_constant_override("margin_bottom", int(padding.w))
	_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_margin)


func add_content(content: Control) -> void:
	_margin.add_child(content)
