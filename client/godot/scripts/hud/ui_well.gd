class_name UiWell
extends PanelContainer
## An inset area of a `UiFrame`: an upper case section label with a muted note at the right, then `content`.

var content := HudUi.vbox(6)


func _init(title: String, note: String) -> void:
	theme_type_variation = &"WellPanel"
	var rows := HudUi.vbox(2)
	add_child(rows)
	var heading := HudUi.hbox()
	rows.add_child(heading)
	var title_label := HudUi.label(title.to_upper(), &"WellLabel")
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(title_label)
	heading.add_child(HudUi.label(note, &"WellNote"))
	rows.add_child(content)
