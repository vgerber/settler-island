class_name HudActionList
extends HudDialog
## One choice tile per legal action, e.g. the steal targets after the robber moved, each with the avatar of the seat.

signal chosen(action: SiAction)

const TILE_GAP := 10

var _area := Rect2()
var _bottom := Callable()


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
	# Placed now, not at the next frame: a frame at the old spot lets a click land where the tiles are not.
	_place()


## Stands the list centred in `area` (global pixels) with its bottom edge at `bottom` (a Callable returning a global y),
## above the hand tray like the trade panel, instead of in the middle of the board.
func dock(area: Rect2, bottom: Callable) -> void:
	_area = area
	_bottom = bottom
	set_process(true)


func _process(_delta: float) -> void:
	_place()


func _place() -> void:
	if not visible or not _bottom.is_valid():
		return
	size = get_combined_minimum_size()
	global_position = Vector2(_area.get_center().x - size.x / 2.0, _bottom.call() - size.y)


func _choose(action: SiAction) -> void:
	hide()
	chosen.emit(action)
