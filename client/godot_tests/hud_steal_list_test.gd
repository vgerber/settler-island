extends SceneTree
## Runs inside a copy of the game project: the steal choice shows one choice tile per victim and a click sends the
## `Steal` of that victim and closes the frame.
## Usage: godot --headless --path <copy of client/godot> -s hud_steal_list_test.gd

var _sent: Array[SiAction] = []


func _initialize() -> void:
	var list := HudActionList.new()
	root.add_child(list)
	var entries: Array = []
	for victim in [1, 3]:
		var action := SiActionSteal.new()
		action.victim = victim
		entries.append(["Bot %d" % victim, "%d cards" % (victim + 2), action, victim])
	list.chosen.connect(func(action: SiAction) -> void: _sent.append(action))
	list.dock(Rect2(0, 0, 1000, 800), func() -> float: return 700.0)
	list.open("Whom to rob?", entries, SiActionSteal)
	var placed_at_once := absf(list.global_position.y + list.size.y - 700.0) < 1.0
	await process_frame
	var failure := "" if placed_at_once else "the list is not at its dock in the frame it opens"
	if failure.is_empty():
		failure = _failure(list)
	list.free()
	SiTestSupport.finish(self, 0 if failure.is_empty() else 1, "HUD_STEAL_LIST_OK" if failure.is_empty() else "HUD_STEAL_LIST_FAILED " + failure)


func _failure(list: HudActionList) -> String:
	var tiles := list.find_children("*", "ChoiceTile", true, false)
	if tiles.size() != 2:
		return "%d tiles instead of 2" % tiles.size()
	(tiles[1] as ChoiceTile).pressed.emit()
	if _sent.size() != 1 or (_sent[0] as SiActionSteal).victim != 3:
		return "clicking the second tile did not send the steal of seat 3"
	return "" if not list.visible else "the list stays open after a choice"
