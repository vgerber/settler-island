class_name DiceDeckChip
extends UiCard
## "N cards left" beside the dice tray while the lobby plays with even dice; hidden otherwise.

const GAP := Vector2(96.0, 10.0)

var _player: EventPlayer = null
var _label := HudUi.label("", &"SmallLabel")


func _init() -> void:
	super(Vector4(8.0, 3.0, 8.0, 4.0))
	name = &"DiceDeck"
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_content(_label)


func bind(event_player: EventPlayer) -> void:
	_player = event_player
	_player.committed.connect(refresh)
	refresh()


func refresh() -> void:
	var left: Variant = _player.shown_view.dice_deck_left
	visible = left != null
	if left == null:
		return
	_label.text = "%d cards left" % int(left)
	tooltip_text = "Rolls come from a shuffled deck of all 36 results"
	reset_size()


## Stands the chip right of the tray, level with the turn button.
func dock(tray_pixel: Vector2) -> void:
	if is_finite(tray_pixel.x) and is_finite(tray_pixel.y):
		position = (tray_pixel + GAP).round()
