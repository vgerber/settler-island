extends SceneTree
## BUG repro, not wired into the gate: the camera can be panned, tilted and zoomed with the mouse, and the Roll dice / End turn
## button is docked to the dice tray's projected point, so a panned camera carries it out of the window.
## Usage: godot --headless --path <copy of game> -s camera_turn_button_bug.gd -- <fixtures.json>

const WINDOW := Vector2(1280.0, 720.0)

var _fixtures: Dictionary = {}
var _started := false


func _init() -> void:
	_fixtures = JSON.parse_string(FileAccess.get_file_as_string(SiTestSupport.argument(0)))


func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	root.size = Vector2i(WINDOW)
	_run()
	return false


func _run() -> void:
	var message: Dictionary = (_fixtures["middle"] as Dictionary).duplicate(true)
	message["type"] = "GameStarted"
	message["view"]["phase"] = {"type": "Main"}
	message["view"]["current"] = message["seat"]
	message["legal_actions"] = [{"type": "EndTurn"}]
	var screen := (load("res://scenes/game.tscn") as PackedScene).instantiate() as Control
	root.add_child(screen)
	screen.size = WINDOW
	screen.call("begin", SiServerMessage.from_dict(message) as SiServerMessageGameStarted)
	for _frame in 4:
		await process_frame
	var rig: Node = screen.get_node("%Board").get("camera_rig")
	var button := screen.find_child("TurnButton", true, false) as Control
	var docked_parts: Array[Control] = []
	for part_name in ["TurnButton", "DiceDeck", "UnchartedChip", "ShipButtons", "TideButtons"]:
		var part := screen.find_child(part_name, true, false) as Control
		if part != null:
			docked_parts.append(part)
	var window := Rect2(Vector2.ZERO, WINDOW)
	for pan: Vector2 in [Vector2(0, 2000), Vector2(0, -2000), Vector2(2000, 0), Vector2(-2000, 0)]:
		rig.reset(false)
		rig.pan_by(pan)
		for _frame in 3:
			await process_frame
		for docked: Control in docked_parts:
			if docked.visible and not window.encloses(docked.get_global_rect()):
				SiTestSupport.finish(self, 1, "CAMERA_BUTTON_FAILED panning by %s puts %s at %s outside %s" % [pan, docked.name, docked.get_global_rect(), window])
				return
	SiTestSupport.finish(self, 0, "CAMERA_BUTTON_OK")
