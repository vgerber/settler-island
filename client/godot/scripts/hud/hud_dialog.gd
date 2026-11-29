class_name HudDialog
extends MarginContainer
## A dialog over the board: a `UiFrame` with the title in its band and a body for its controls. Hidden until used.

var body: VBoxContainer = HudUi.vbox(10)
## The action variant this dialog works on; the HUD closes it once no such action is legal.
var depends_on: Script = null

var _frame := UiFrame.create("")


func _init() -> void:
	custom_minimum_size = Vector2(440, 0)
	_frame.body.add_theme_constant_override("separation", 12)
	_frame.body.add_child(body)
	add_child(_frame)
	hide()


func set_title(text: String) -> void:
	_frame.set_title(text)
