class_name HudToasts
extends VBoxContainer
## Short messages at the top right of the game: at most three, newest on top, errors a second longer. They
## never cover the board centre or the action bar and ignore the mouse. Kinds: `error`, `info`, `alert`.

const MAX_VISIBLE := 3
const SECONDS := 3.0
const ERROR_SECONDS := 4.0
const SLIDE_SECONDS := 0.15
const FADE_SECONDS := 0.25
const EDGE_COLORS := {&"error": Color("#C8372D"), &"info": Color("#6B5A45"), &"alert": Color("#E0A32E")}

## Off skips the slide and the fade.
var animated := true


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 6)
	set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 12)
	grow_horizontal = Control.GROW_DIRECTION_BEGIN


func push(text: String, kind: StringName = &"info") -> void:
	var toast := _build(text, kind)
	add_child(toast)
	move_child(toast, 0)
	# Dropped at once: a toast that only fades stays a child, and the limit must hold within this call.
	while get_child_count() > MAX_VISIBLE:
		var oldest := get_child(get_child_count() - 1)
		remove_child(oldest)
		oldest.queue_free()
	var seconds := ERROR_SECONDS if kind == &"error" else SECONDS
	if animated:
		toast.modulate.a = 0.0
		toast.create_tween().tween_property(toast, "modulate:a", 1.0, SLIDE_SECONDS)
	get_tree().create_timer(seconds).timeout.connect(_remove.bind(toast))


## The toasts that are not on their way out.
func visible_count() -> int:
	var count := 0
	for toast in get_children():
		if not toast.is_queued_for_deletion():
			count += 1
	return count


func _build(text: String, kind: StringName) -> PanelContainer:
	var toast := UiCard.new()
	toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast.custom_minimum_size = Vector2(240.0, 0.0)
	var row := HudUi.hbox(8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var stripe := ColorRect.new()
	stripe.color = EDGE_COLORS.get(kind, EDGE_COLORS[&"info"])
	stripe.custom_minimum_size = Vector2(6.0, 0.0)
	stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(stripe)
	var label := HudUi.label(text)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size = Vector2(210.0, 0.0)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(label)
	toast.add_content(row)
	return toast


## Untyped: the timer of a toast that was dropped for the limit fires with an instance that is already freed.
func _remove(toast: Variant) -> void:
	if not is_instance_valid(toast) or (toast as Control).is_queued_for_deletion():
		return
	var shown := toast as Control
	if not animated:
		shown.queue_free()
		return
	var fade := shown.create_tween()
	fade.tween_property(shown, "modulate:a", 0.0, FADE_SECONDS)
	fade.tween_callback(shown.queue_free)
