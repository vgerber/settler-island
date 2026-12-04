class_name TableTurnSweep
extends UiCard
## "Your turn" sweeping in at the top centre of the 3D table when the own turn starts, then shrinking into the turn
## card at the top left. Ignores the mouse; with animations off it does not show (the chime still plays).

const FONT := preload("res://theme/fonts/Bitter-Bold.res")
const FONT_SIZE := 44
const TOP := 14.0
const SLIDE_SECONDS := 0.3
const HOLD_SECONDS := 0.9
const SETTLE_SECONDS := 0.3

## Plays of the sweep since the start, for tests.
var plays := 0

var _label := Label.new()
var _tween: Tween = null


func _init() -> void:
	super(Vector4(36.0, 8.0, 36.0, 12.0))
	name = "TurnSweep"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.add_theme_font_override("font", FONT)
	_label.add_theme_font_size_override("font_size", FONT_SIZE)
	_label.add_theme_color_override("font_color", Palette.PLUM)
	add_content(_label)
	hide()


## Sweeps `text` in; `target` is the global point the banner settles toward (the turn card).
func announce(text: String, target: Vector2) -> void:
	plays += 1
	if _tween != null:
		_tween.kill()
	_label.text = text
	reset_size()
	var parent_size := (get_parent() as Control).size
	var rest := Vector2((parent_size.x - size.x) / 2.0, TOP)
	pivot_offset = size / 2.0
	scale = Vector2.ONE
	modulate = Color.WHITE
	position = Vector2(rest.x, -size.y)
	show()
	_tween = create_tween()
	_tween.tween_property(self, "position", rest, SLIDE_SECONDS).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_tween.tween_interval(HOLD_SECONDS)
	var settle := target - (get_parent() as Control).global_position - size / 2.0
	_tween.set_parallel(true)
	_tween.tween_property(self, "position", settle, SETTLE_SECONDS).set_trans(Tween.TRANS_CUBIC).set_delay(SLIDE_SECONDS + HOLD_SECONDS)
	_tween.tween_property(self, "scale", Vector2.ONE * 0.4, SETTLE_SECONDS).set_delay(SLIDE_SECONDS + HOLD_SECONDS)
	_tween.tween_property(self, "modulate:a", 0.0, SETTLE_SECONDS).set_delay(SLIDE_SECONDS + HOLD_SECONDS)
	_tween.chain().tween_callback(hide)
