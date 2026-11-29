extends SceneTree
## Runs inside a copy of the game project: the welcome backdrop renders at the window's pixel size after every resize,
## also when the window keeps the design aspect (the control then keeps its size and only the stretch factor changes),
## and the settings popup asks inside itself before it leaves the game.
## Usage: godot --headless --path <copy of client/godot> -s welcome_backdrop_test.gd

const SIZES: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(2560, 1440), Vector2i(800, 450), Vector2i(1000, 700)]


func _initialize() -> void:
	# Loaded at run time: these scripts name autoloads, which a `-s` script cannot see while it compiles.
	var backdrop: Control = (load("res://scripts/screens/welcome_backdrop.gd") as GDScript).new()
	root.add_child(backdrop)
	var failure := await _resize_failure(backdrop)
	if failure.is_empty():
		failure = await _leave_failure()
	SiTestSupport.finish(self, 0 if failure.is_empty() else 1, "BACKDROP_OK" if failure.is_empty() else "BACKDROP_FAILED " + failure)


func _resize_failure(backdrop: Control) -> String:
	var viewport: SubViewport = backdrop.get("_viewport")
	# The headless window sets its own size once in the first frame.
	await process_frame
	for window_size in SIZES:
		root.size = window_size
		await process_frame
		await process_frame
		if viewport.size != window_size:
			return "render size %s at window %s" % [viewport.size, window_size]
	return ""


func _leave_failure() -> String:
	var popup: Control = (load("res://scripts/hud/hud_settings_popup.gd") as GDScript).new()
	root.add_child(popup)
	var requests: Array[bool] = []
	popup.leave_requested.connect(func(quit_afterwards: bool) -> void: requests.append(quit_afterwards))
	var leave := _button(popup, "Leave game")
	if leave == null:
		return "no Leave game button"
	leave.pressed.emit()
	await process_frame
	if not requests.is_empty():
		return "leaving without a confirmation"
	var confirm := popup.find_child("ConfirmLeaveButton", true, false) as Button
	if confirm == null:
		return "no confirmation after Leave game"
	popup.find_child("StayButton", true, false).pressed.emit()
	await process_frame
	if _button(popup, "Leave game") == null or not requests.is_empty():
		return "Stay did not restore the buttons"
	_button(popup, "Leave game").pressed.emit()
	await process_frame
	popup.find_child("ConfirmLeaveButton", true, false).pressed.emit()
	return "" if requests == [false] else "requests %s" % [requests]


func _button(parent: Node, text: String) -> Button:
	for button in parent.find_children("*", "Button", true, false):
		if (button as Button).text == text and not button.is_queued_for_deletion():
			return button
	return null
