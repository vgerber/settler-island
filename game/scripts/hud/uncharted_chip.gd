class_name UnchartedChip
extends UiCard
## "N tiles uncharted" beside the dice tray while hidden sea tiles are left to chart; hidden otherwise.

const GAP := Vector2(96.0, 10.0)
const ROW := 34.0

var _player: EventPlayer = null
var _label := HudUi.label("", &"SmallLabel")


func _init() -> void:
	super(Vector4(8.0, 3.0, 8.0, 4.0))
	name = &"UnchartedChip"
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_content(_label)


func bind(event_player: EventPlayer) -> void:
	_player = event_player
	_player.committed.connect(refresh)
	refresh()


func refresh() -> void:
	var left := _player.shown_view.uncharted_left
	visible = left > 0
	if left == 0:
		return
	_label.text = "%d %s uncharted" % [left, "tile" if left == 1 else "tiles"]
	tooltip_text = "Build a road or ship next to a misty tile to chart it"
	reset_size()


## Stands the chip right of the tray, under the dice deck chip when that one shows.
func dock(tray_pixel: Vector2, below_deck_chip: bool) -> void:
	if is_finite(tray_pixel.x) and is_finite(tray_pixel.y):
		position = (tray_pixel + GAP + Vector2(0.0, ROW if below_deck_chip else 0.0)).round()
