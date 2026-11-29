class_name HudDialog
extends MarginContainer
## A dialog over the board: a `UiFrame` with the title in its band, a body for its controls and a row of buttons.
## Hidden until used.

var body: VBoxContainer = HudUi.vbox(10)
var buttons: HBoxContainer = HudUi.hbox(10)
## The action variant this dialog works on; the HUD closes it once no such action is legal.
var depends_on: Script = null

var _frame := UiFrame.create("")


func _init() -> void:
	custom_minimum_size = Vector2(440, 0)
	buttons.alignment = BoxContainer.ALIGNMENT_END
	_frame.body.add_theme_constant_override("separation", 12)
	_frame.body.add_child(body)
	_frame.body.add_child(buttons)
	add_child(_frame)
	hide()


func set_title(text: String) -> void:
	_frame.set_title(text)


func set_note(text: String) -> void:
	_frame.note(text)


## A close button at the right of the title band.
func add_close_button() -> void:
	_frame.add_header_button(HudGlyphs.cross(), "Close", hide)
