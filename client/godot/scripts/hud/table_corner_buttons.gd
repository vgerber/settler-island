class_name TableCornerButtons
extends HBoxContainer
## The history book and the settings gear in the top right corner of the 3D table; the popups open under them.

signal ledger_requested
signal settings_requested

const GAP := 8.0
const WIDTH := HudIconButton.SIZE * 2.0 + GAP

var book := HudIconButton.new(HudIconButton.Icon.BOOK, "History")
var gear := HudIconButton.new(HudIconButton.Icon.GEAR, "Settings")


func _init() -> void:
	name = "TableCornerButtons"
	add_theme_constant_override("separation", int(GAP))
	book.pressed.connect(ledger_requested.emit)
	gear.pressed.connect(settings_requested.emit)
	add_child(book)
	add_child(gear)
