class_name HudActionList
extends HudDialog
## One choice tile per legal action, e.g. the steal targets after the robber moved, each with the avatar of the seat.

signal chosen(action: SiAction)

const TILE_GAP := 10


## `entries` holds `[label: String, line: String, action: SiAction, seat: int]` quadruples.
func open(title: String, entries: Array, script: Script) -> void:
	set_title(title)
	depends_on = script
	HudUi.clear(body)
	var row := HudUi.hbox(TILE_GAP)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	for entry: Array in entries:
		var seat := int(entry[3])
		var tile := HudUi.choice_tile(str(entry[0]), str(entry[1]), Palette.seat_color(seat), ChoiceTile.State.NORMAL, _choose.bind(entry[2]))
		tile.avatar.seat = seat
		row.add_child(tile)
	body.add_child(row)
	show()


func _choose(action: SiAction) -> void:
	hide()
	chosen.emit(action)
