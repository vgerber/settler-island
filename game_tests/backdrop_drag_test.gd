extends SceneTree
## Runs inside a copy of the game project: a left-button drag on the empty backdrop turns the island (a screen width
## is one turn), a drag that starts on a menu button does not, the automatic spin pauses while the button is held and
## resumes from the new angle after the release, dragging works with animations off, and the real connect screen and
## lobby browser and lobby room let a drag on their empty area through to the island.
## Usage: godot --headless --path <copy of game> -s backdrop_drag_test.gd

const ROOM_INFO := {
	"id": 7, "name": "Reach", "owner": {"id": "u1", "name": "Ada", "kind": "Guest"}, "has_password": false,
	"started": false, "points_to_win": 13, "bot_difficulty": "Heuristic", "away_policy": "BotTakesOver", "turn_seconds": 0,
	"rules": {"even_dice": false, "harbour_master": false, "newcomer_shelter": false}, "scenario": "Classic", "ruleset": "Classic",
}

var _started := false


func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	root.size = Vector2i(1600, 900)
	_run()
	return false


func _run() -> void:
	var settings := root.get_node("Settings")
	var speed: int = settings.animation_speed
	var failure := await _drag_failure(settings)
	if failure.is_empty():
		failure = await _spin_failure(settings)
	if failure.is_empty():
		failure = await _screens_failure(settings)
	settings.update("animation_speed", speed)
	SiTestSupport.finish(self, 0 if failure.is_empty() else 1, "BACKDROP_DRAG_OK" if failure.is_empty() else "BACKDROP_DRAG_FAILED " + failure)


func _backdrop(settings: Node, animation_speed: int) -> Control:
	settings.update("animation_speed", animation_speed)
	# Loaded at run time: the backdrop names autoloads, which a `-s` script cannot see while it compiles.
	var backdrop: Control = (load("res://scripts/screens/welcome_backdrop.gd") as GDScript).new()
	root.add_child(backdrop)
	return backdrop


func _click(position: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = position
	event.global_position = position
	root.push_input(event)


func _move(position: Vector2, relative: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = position
	event.global_position = position
	event.relative = relative
	root.push_input(event)


## Drags `distance` pixels right from `start`, releasing at the end.
func _drag(start: Vector2, distance: float) -> void:
	_click(start, true)
	_move(start + Vector2(distance, 0.0), Vector2(distance, 0.0))
	_click(start + Vector2(distance, 0.0), false)


func _drag_failure(settings: Node) -> String:
	# Animations off: the manual turn must still work while the auto spin stays off.
	var backdrop := _backdrop(settings, 0)
	var button := Button.new()
	button.position = Vector2(20.0, 20.0)
	button.size = Vector2(200.0, 60.0)
	root.add_child(button)
	await process_frame
	var before: float = backdrop.get("yaw")
	_drag(Vector2(900.0, 500.0), 400.0)
	var turned: float = backdrop.get("yaw") - before
	if not is_equal_approx(absf(turned), 400.0 / 1600.0 * TAU):
		return "a 400 px drag turned the island by %s" % turned
	before = backdrop.get("yaw")
	_drag(Vector2(100.0, 50.0), 400.0)
	if backdrop.get("yaw") != before:
		return "a drag that began on a button turned the island"
	if Input.get_current_cursor_shape() != Input.CURSOR_ARROW:
		return "the drag cursor stays after the release"
	button.free()
	backdrop.free()
	return ""


func _spin_failure(settings: Node) -> String:
	var backdrop := _backdrop(settings, 2)
	await process_frame
	_click(Vector2(900.0, 500.0), true)
	var held: float = backdrop.get("yaw")
	for frame in 5:
		await process_frame
	if backdrop.get("yaw") != held:
		return "the island kept spinning under the held button"
	_click(Vector2(900.0, 500.0), false)
	var released: float = backdrop.get("yaw")
	for frame in 30:
		await process_frame
	if backdrop.get("yaw") <= released:
		return "the island did not spin on after the release"
	backdrop.free()
	return ""


## Full-window screen roots must not swallow the press meant for the island behind them.
func _screens_failure(settings: Node) -> String:
	settings.update("animation_speed", 0)
	var net := root.get_node("Net")
	var original: SiClient = net.client
	var client := SiRecordingClient.new()
	net.client = client
	var main := (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	var failure := _turn_failure(main, "connect screen")
	if failure.is_empty():
		net.online.emit(SiUser.from_dict({"id": "u1", "name": "Ada", "kind": "Guest"}), null)
		await process_frame
		failure = _turn_failure(main, "lobby browser")
	if failure.is_empty():
		var details := {"info": ROOM_INFO, "seats": [{"type": "Open"}]}
		client.lobby_state_received.emit(SiServerMessageLobbyState.from_dict({"lobby": details}))
		await process_frame
		failure = _turn_failure(main, "lobby room")
	main.free()
	client.free()
	net.client = original
	return failure


func _turn_failure(main: Node, screen: String) -> String:
	var backdrop: Control = main.get("_backdrop")
	var before: float = backdrop.get("yaw")
	# The right edge: the menu column sits on the left.
	_drag(Vector2(1300.0, 450.0), 200.0)
	if backdrop.get("yaw") == before:
		return "a drag on the empty %s did not turn the island" % screen
	return ""
