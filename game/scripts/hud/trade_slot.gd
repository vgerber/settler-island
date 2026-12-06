class_name TradeSlot
extends VBoxContainer
## One resource (or, in the Tide and Watchfires mode, one commodity) of the trade panel: a card, the count under it ("n/held" on the give side), a minus token that takes
## one back, and the bank rate (give) or the resource name (get). Clicking the card adds one; the owner decides what
## may be added and taken back and reads the signals.

signal added
signal removed

const WIDTH := 62.0
const CARD := Vector2(54.0, 72.0)
const MINUS_CENTER := Vector2(52.0, 9.0)
const MINUS_RADIUS := 10.0
const DIMMED := Color(0.62, 0.62, 0.62, 0.42)
const SELECTED_RADIUS := 8.0

var resource := ""
var count := 0
var can_add := false
var can_remove := false
var _held := -1
var _card := Control.new()
var _count_label := HudUi.label("0", &"CountLabel")
var _held_label := HudUi.label("", &"WellNote")
var _caption := HudUi.label("", &"RateBadge")


func _init(slot_resource: String) -> void:
	resource = slot_resource
	custom_minimum_size.x = WIDTH
	add_theme_constant_override("separation", 0)
	_card.custom_minimum_size = Vector2(WIDTH, CARD.y)
	_card.draw.connect(_draw_card)
	_card.gui_input.connect(_card_input)
	add_child(_card)
	var counts := HudUi.hbox(0)
	counts.alignment = BoxContainer.ALIGNMENT_CENTER
	counts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	counts.add_child(_count_label)
	counts.add_child(_held_label)
	add_child(counts)
	_caption.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_caption)


## `held` is how many the hand holds (-1 on the get side, which has no limit); `caption` is a rate or a name and `port`
## paints a port rate.
func show_counts(shown: int, held: int, caption: String, port: bool, may_add: bool, may_remove: bool) -> void:
	count = shown
	_held = held
	can_add = may_add
	can_remove = may_remove
	_count_label.text = str(shown)
	_held_label.text = "" if held < 0 else "/%d" % held
	_caption.text = caption if not caption.is_empty() else " "
	_caption.modulate.a = 0.0 if caption.is_empty() else 1.0
	_caption.theme_type_variation = &"PortBadge" if port else (&"RateBadge" if held >= 0 else &"WellNote")
	_count_label.modulate.a = 1.0 if shown > 0 else 0.6
	_card.modulate = DIMMED if held == 0 else Color.WHITE
	_card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if may_add else Control.CURSOR_ARROW
	_card.queue_redraw()
	queue_redraw()


## The "/held" text under the count, empty on the get side.
func held_text() -> String:
	return _held_label.text


func _draw() -> void:
	if count == 0:
		return
	var plate := StyleBoxFlat.new()
	plate.bg_color = Palette.PAPER_LIGHT
	plate.border_color = Palette.BRASS
	plate.set_border_width_all(2)
	plate.set_corner_radius_all(int(SELECTED_RADIUS))
	draw_style_box(plate, Rect2(Vector2.ZERO, size))


func _draw_card() -> void:
	var rect := Rect2(Vector2((WIDTH - CARD.x) / 2.0, 0.0), CARD)
	var stock := StyleBoxFlat.new()
	stock.bg_color = Palette.CARD_STOCK
	stock.border_color = Palette.CHIP_RIM
	stock.set_border_width_all(2)
	stock.set_corner_radius_all(6)
	stock.shadow_color = Color(0.24, 0.16, 0.08, 0.35)
	stock.shadow_size = 2
	stock.shadow_offset = Vector2(0.0, 2.0)
	_card.draw_style_box(stock, rect)
	var commodity_index := SiCommodity.VALUES.find(resource)
	if commodity_index >= 0:
		TideCanvas.commodity_chip(_card, rect.grow(-3.0), commodity_index)
		if can_remove:
			_draw_minus()
		return
	var face := StyleBoxFlat.new()
	face.bg_color = Palette.RESOURCE_COLORS[resource]
	face.set_corner_radius_all(3)
	_card.draw_style_box(face, rect.grow(-5.0))
	ResourceArt.draw_icon(_card, resource, rect.get_center(), 36.0)
	if can_remove:
		_draw_minus()


func _draw_minus() -> void:
	_card.draw_circle(MINUS_CENTER, MINUS_RADIUS, Palette.WALNUT, true, -1.0, true)
	_card.draw_circle(MINUS_CENTER, MINUS_RADIUS - 2.0, Palette.PAPER, true, -1.0, true)
	_card.draw_line(MINUS_CENTER + Vector2(-4.5, 0.0), MINUS_CENTER + Vector2(4.5, 0.0), Palette.WALNUT, 2.4, true)


func _card_input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click == null or not click.pressed or click.button_index != MOUSE_BUTTON_LEFT:
		return
	if can_remove and click.position.distance_to(MINUS_CENTER) <= MINUS_RADIUS + 3.0:
		removed.emit()
	elif can_add:
		added.emit()
