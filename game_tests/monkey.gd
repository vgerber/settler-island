extends SceneTree
## Monkey: plays the main scene of a copy of the game project with random mouse and key input and checks that nothing
## raises a script error, that the screen never ends up empty and that visible buttons stay inside the window.
## Not wired into the gate; the Rust harness fails on SCRIPT ERROR lines in the log.
## Usage: godot --headless --path <copy of game> -s monkey.gd -- http://127.0.0.1:<port> <seed> [seconds]

const STEP_MILLISECONDS := 60
const SIZES: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(800, 600), Vector2i(640, 480), Vector2i(2560, 1440), Vector2i(1600, 900), Vector2i(400, 800), Vector2i(320, 200)]

var _server_http := ""
var _seed := 0
var _main: Control = null
var _random := RandomNumberGenerator.new()
var _deadline := 0
var _next_step := 0
var _steps := 0
var _screens_seen := {}
var _empty_since := -1
var _typed_connect := false
var _recent: PackedStringArray = []
var _done := false
var _seconds := 90
var _resized_at := 0
var _off_since := {}
var _reported := {}


func _init() -> void:
	_server_http = SiTestSupport.argument(0)
	_seed = int(SiTestSupport.argument(1))
	var seconds := SiTestSupport.argument(2)
	if not seconds.is_empty():
		_seconds = int(seconds)
	_random.seed = _seed
	_deadline = SiTestSupport.deadline_in(_seconds * 1000)


func _process(_delta: float) -> bool:
	if _done:
		return true
	if _main == null:
		root.size = Vector2i(1280, 720)
		_main = (load("res://scenes/main.tscn") as PackedScene).instantiate() as Control
		root.add_child(_main)
		root.get_node("Net").get("client").message_received.connect(_remember)
		return false
	if SiTestSupport.expired(_deadline):
		_done = true
		print("MONKEY_OK seed=%d steps=%d final=%s screens=%s" % [_seed, _steps, _screen().name if _screen() != null else "none", _screens_seen.keys()])
		root.get_node("Net").call("stop")
		_main.queue_free()
		quit(0)
		return true
	if Time.get_ticks_msec() < _next_step:
		return false
	_next_step = Time.get_ticks_msec() + STEP_MILLISECONDS
	_steps += 1
	_step()
	return false


func _screen() -> Node:
	var parent := _main.get_node_or_null("%Screen")
	if parent == null or parent.get_child_count() == 0:
		return null
	return parent.get_child(0)


func _log(text: String) -> void:
	_recent.append(text)
	if _recent.size() > 12:
		_recent.remove_at(0)


func _step() -> void:
	var screen := _screen()
	if screen == null:
		if _empty_since < 0:
			_empty_since = Time.get_ticks_msec()
		elif Time.get_ticks_msec() - _empty_since > 5000:
			print("MONKEY_FINDING seed=%d no screen for 5s; last: %s" % [_seed, " | ".join(_recent)])
			_empty_since = Time.get_ticks_msec() + 100000
		return
	_empty_since = -1
	_screens_seen[screen.name] = true
	if screen.name == "ConnectScreen" and not _typed_connect and _random.randf() < 0.7:
		_typed_connect = true
		_set_text(screen, "ServerEdit", _server_http)
		_set_text(screen, "NameEdit", "Monkey%d" % _random.randi_range(0, 99))
		_log("typed connect")
		return
	_check_offscreen(screen)
	var roll := _random.randf()
	if _random.randf() < 0.05 and _inject():
		return
	if _random.randf() < 0.4 and _guide(screen):
		return
	if roll < 0.55:
		_click_random_control()
	elif roll < 0.68:
		_click_anywhere(false)
	elif roll < 0.76:
		_click_anywhere(true)
	elif roll < 0.82:
		_key(KEY_ESCAPE)
	elif roll < 0.87:
		_key(_random.randi_range(KEY_A, KEY_Z) as Key)
	elif roll < 0.91:
		_resize()
	elif roll < 0.94:
		_focus()
	elif roll < 0.97:
		_wheel()
	else:
		_key([KEY_ENTER, KEY_TAB, KEY_SPACE, KEY_BACKSPACE, KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT][_random.randi() % 8] as Key)


func _set_text(screen: Node, name: String, text: String) -> void:
	var edit := screen.find_child(name, true, false) as LineEdit
	if edit != null:
		edit.text = text
		edit.text_changed.emit(text)


func _interactive() -> Array[Control]:
	var result: Array[Control] = []
	for node in root.find_children("*", "Control", true, false):
		var control := node as Control
		if not control.is_visible_in_tree() or control.mouse_filter == Control.MOUSE_FILTER_IGNORE:
			continue
		if str(control.get("text")).to_lower().contains("quit") or control.name == &"QuitButton":
			continue
		if control is BaseButton or control is Range or control is LineEdit or control is TabBar:
			result.append(control)
	return result


func _click_random_control() -> void:
	var controls := _interactive()
	if controls.is_empty():
		_click_anywhere(false)
		return
	var control := controls[_random.randi() % controls.size()]
	var point := control.get_global_transform_with_canvas() * (control.size * Vector2(_random.randf_range(0.1, 0.9), _random.randf_range(0.1, 0.9)))
	_log("click %s '%s'" % [control.name, control.get("text") if control.get("text") != null else ""])
	_click(point, _random.randf() < 0.15)


func _click_anywhere(double: bool) -> void:
	var size := root.get_visible_rect().size
	_log("click random")
	_click(Vector2(_random.randf() * size.x, _random.randf() * size.y), double)


func _click(canvas_point: Vector2, double: bool) -> void:
	for node in root.find_children("*", "BaseButton", true, false):
		var button := node as BaseButton
		if button.is_visible_in_tree() and str(button.get("text")).to_lower().contains("quit") and button.get_global_rect().has_point(canvas_point):
			return
	var point := root.get_final_transform() * canvas_point
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	root.push_input(motion)
	for round in (2 if double else 1):
		for is_pressed in [true, false]:
			var button := InputEventMouseButton.new()
			button.button_index = MOUSE_BUTTON_LEFT
			button.pressed = is_pressed
			button.double_click = double and round == 1 and is_pressed
			button.position = point
			button.global_position = point
			root.push_input(button)


func _key(keycode: Key) -> void:
	var focused := root.gui_get_focus_owner()
	if focused != null and str(focused.get("text")).to_lower().contains("quit"):
		return
	_log("key %d" % keycode)
	for is_pressed in [true, false]:
		var key := InputEventKey.new()
		key.keycode = keycode
		key.physical_keycode = keycode
		key.pressed = is_pressed
		root.push_input(key)


func _wheel() -> void:
	var point := Vector2(_random.randf() * 1000.0, _random.randf() * 600.0)
	_log("wheel")
	var wheel := InputEventMouseButton.new()
	wheel.button_index = [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN][_random.randi() % 2]
	wheel.pressed = true
	wheel.position = point
	wheel.global_position = point
	root.push_input(wheel)


func _resize() -> void:
	var size := SIZES[_random.randi() % SIZES.size()]
	_log("resize %s" % size)
	root.mode = Window.MODE_WINDOWED
	root.size = size
	_resized_at = Time.get_ticks_msec()


func _focus() -> void:
	_log("focus out/in")
	root.propagate_notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	root.propagate_notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	root.propagate_notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	root.propagate_notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_IN)


## A button that stays outside a window of a normal shape for 1.5 s with no resize and no hidden or faded parent is a layout bug.
func _check_offscreen(screen: Node) -> void:
	var rect := root.get_visible_rect()
	var aspect := rect.size.x / rect.size.y
	if Time.get_ticks_msec() - _resized_at < 1500 or rect.size.x < 1000 or rect.size.y < 600 or aspect < 1.2 or aspect > 2.4:
		_off_since.clear()
		return
	var seen := {}
	for node in screen.find_children("*", "BaseButton", true, false):
		var button := node as BaseButton
		if not button.is_visible_in_tree() or button.get_global_rect().size == Vector2.ZERO or _faded(button):
			continue
		var box := button.get_global_rect()
		if rect.grow(4.0).encloses(box):
			continue
		var key := "%s" % button.get_path()
		seen[key] = true
		if not _off_since.has(key):
			_off_since[key] = Time.get_ticks_msec()
		elif Time.get_ticks_msec() - _off_since[key] > 1500 and not _reported.has(key.get_slice("/", 4) + str(rect.size)):
			_reported[key.get_slice("/", 4) + str(rect.size)] = true
			print("MONKEY_FINDING seed=%d button '%s' (%s) off screen for 1.5 s: %s in %s path %s; last: %s" % [_seed, button.get("text"), button.name, box, rect, key, " | ".join(_recent)])
	for key: String in _off_since.keys():
		if not seen.has(key):
			_off_since.erase(key)


func _faded(control: Control) -> bool:
	var node: Node = control
	while node != null and node is CanvasItem:
		if (node as CanvasItem).modulate.a < 0.2 or (node as CanvasItem).self_modulate.a < 0.2:
			return true
		node = node.get_parent()
	return false


## An exit before the deadline is itself a finding (a quit the monkey did not expect).
func _finalize() -> void:
	if not _done:
		print("MONKEY_EXIT seed=%d step=%d early; last: %s" % [_seed, _steps, " | ".join(_recent)])


## Moves the game on like a player would, so the monkey also sees the room and the table; false when it has nothing to do.
func _guide(screen: Node) -> bool:
	match screen.name:
		&"ConnectScreen":
			return _press(screen, "ConnectButton")
		&"LobbyBrowserScreen":
			return _guide_browser(screen)
		&"LobbyRoomScreen":
			return _press(screen, "AddBotButton") if _random.randf() < 0.7 else _press(screen, "StartButton")
		&"GameScreen":
			return _guide_game(screen)
	return false


func _press(screen: Node, name: String) -> bool:
	var button := screen.find_child(name, true, false) as BaseButton
	if button == null or not button.is_visible_in_tree() or button.disabled:
		return false
	_log("guide press %s" % name)
	_click(button.get_global_transform_with_canvas() * (button.size / 2.0), false)
	return true


func _guide_browser(screen: Node) -> bool:
	var frame := screen.find_child("CreateFrame", true, false) as Control
	if frame == null or not frame.visible:
		return _press(screen, "NewLobbyButton")
	var option := screen.find_child("GameOption", true, false) as OptionButton
	var seats := screen.find_child("SeatsOption", true, false) as OptionButton
	if option != null and seats != null:
		var item := _random.randi() % option.item_count
		option.select(item)
		option.item_selected.emit(item)
		var seat_item := _random.randi() % seats.item_count
		seats.select(seat_item)
		seats.item_selected.emit(seat_item)
		_log("guide form game=%s seats=%s" % [option.get_item_text(item), seats.get_item_text(seat_item)])
	return _press(screen, "CreateButton")


func _guide_game(screen: Node) -> bool:
	var board := screen.get_node_or_null("%Board") as Board3D
	if board == null:
		return false
	var clickables := board.clickables()
	if clickables.is_empty():
		return false
	var clickable: Dictionary = clickables[_random.randi() % clickables.size()]
	if str(clickable["label"]).to_lower().contains("quit"):
		return false
	_log("guide table %s" % clickable["label"])
	_click(clickable["screen_point"], _random.randf() < 0.1)
	return true


## Every server message seen so far as JSON, to be replayed later out of order and out of context.
var _seen_messages: PackedStringArray = []


func _remember(message: SiServerMessage) -> void:
	# A new game or a left lobby ends the session the old messages belong to; replaying across them is not a server fault.
	if message is SiServerMessageGameStarted or message is SiServerMessageLobbyLeft or message is SiServerMessageWelcome:
		_seen_messages.clear()
	_seen_messages.append(JSON.stringify(message.to_dict()))
	if _seen_messages.size() > 300:
		_seen_messages.remove_at(0)


## Feeds the client a message that is schema-valid but stale, duplicated or for another screen.
func _inject() -> bool:
	if _seen_messages.is_empty():
		return false
	var text := _seen_messages[_random.randi() % _seen_messages.size()]
	_log("inject %s" % text.substr(0, 60))
	root.get_node("Net").get("client").call("_receive", text)
	return true
