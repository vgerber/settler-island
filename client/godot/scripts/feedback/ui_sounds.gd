class_name UiSounds
extends RefCounted
## Sounds of the interface for scripts that also load without the `Sfx` autoload in scope (test scripts run as a
## `SceneTree` script, where autoloads are no compile-time globals): every call is a no-op when `Sfx` is not in the tree.


static func play(hook: StringName) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var sfx := tree.root.get_node_or_null("Sfx") if tree != null else null
	if sfx != null:
		sfx.play(hook)


## Gives a 2D button its table sounds: a quiet tick on hover, a tap on press, a dull knock when a disabled one is clicked.
static func attach(button: BaseButton) -> void:
	button.mouse_entered.connect(func() -> void:
		if not button.disabled:
			play(&"sfx_ui_hover"))
	button.pressed.connect(play.bind(&"sfx_ui_click"))
	button.gui_input.connect(func(event: InputEvent) -> void:
		var click := event as InputEventMouseButton
		if button.disabled and click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
			play(&"sfx_ui_disabled"))
