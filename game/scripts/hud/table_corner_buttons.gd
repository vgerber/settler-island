class_name TableCornerButtons
extends HBoxContainer
## The dice chart, the history book and the settings gear in the top right corner of the 3D table; the popups open under them.

signal dice_requested
signal ledger_requested
signal settings_requested

const GAP := float(UiSpacing.GAP)
const WIDTH := HudIconButton.SIZE * 3.0 + GAP * 2.0

var chart := HudIconButton.new(HudIconButton.Icon.CHART, "Dice")
var book := HudIconButton.new(HudIconButton.Icon.BOOK, "History")
var gear := HudIconButton.new(HudIconButton.Icon.GEAR, "Settings")


func _init() -> void:
	name = "TableCornerButtons"
	add_theme_constant_override("separation", int(GAP))
	chart.pressed.connect(dice_requested.emit)
	book.pressed.connect(ledger_requested.emit)
	gear.pressed.connect(settings_requested.emit)
	add_child(chart)
	add_child(book)
	add_child(gear)
