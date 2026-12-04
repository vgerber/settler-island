class_name UiWell
extends PanelContainer
## An inset area of a `UiFrame`: an upper case section label with a muted note at the right, then `content`.

var content := HudUi.vbox(6)
var title_label := HudUi.label("", &"WellLabel")
## The muted note at the right of the label, for owners that update it.
var note_label := HudUi.label("", &"WellNote")


func _init(title: String, note: String) -> void:
	theme_type_variation = &"WellPanel"
	var rows := HudUi.vbox(2)
	add_child(rows)
	var heading := HudUi.hbox()
	rows.add_child(heading)
	title_label.text = title.to_upper()
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(title_label)
	note_label.text = note
	heading.add_child(note_label)
	rows.add_child(content)
