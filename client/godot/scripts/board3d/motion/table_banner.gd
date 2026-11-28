class_name TableBanner
extends MotionLayer
## A short sign above the table for an event that deserves a headline ("7! The robber moves", "Longest road!"): the
## prompt sign's look with a title and a second line, facing the camera. It rises, stays, and drops away; a new one
## replaces the one showing.

const SIGN_SCALE := 2.4
const TITLE_HEIGHT := 0.15
const SUBTITLE_HEIGHT := 0.105
const LINE_SHIFT := 0.085
const RISE_SECONDS := 0.25
const HOLD_SECONDS := 1.0
const DROP_SECONDS := 0.25
## Where the sign stands, above the middle of the island and toward the viewer.
const OFFSET := Vector3(0.0, 1.9, 1.1)
const HIDDEN_SCALE := 0.2

## Who sits where, for the lines that name seats; set by the board when the lobby is known.
var names := SeatNames.new()
var _sign: Node3D = null


func _init() -> void:
	name = "TableBanner"


## True while a banner stands.
func is_showing() -> bool:
	return _sign != null


## The text of the banner showing now, "" when none.
func text() -> String:
	if _sign == null:
		return ""
	return "\n".join(_sign.find_children("Line*", "Label3D", false, false).map(func(label: Node) -> String: return (label as Label3D).text))


func finish_all() -> void:
	super.finish_all()
	_drop()


## "7! The robber moves" with the seats that must discard, once the dice rest.
func seven(discarding: Array[int]) -> void:
	show_lines("7! The robber moves", _discard_line(discarding), player.shown_view.current, DiceTray.TOTAL_MILLISECONDS / 1000.0)


func award(title: String, holder: int) -> void:
	show_lines(title, names.subject(holder), holder)


## Shows `title` and `subtitle` on a sign whose seat tab has the colour of `seat`, after `delay` seconds.
func show_lines(title: String, subtitle: String, seat: int, delay := 0.0) -> void:
	finish_all()
	_sign = _build(title, subtitle, seat)
	_sign.visible = false
	add_child(_sign)
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	var stand := layout.center() + OFFSET
	_sign.position = stand
	_sign.basis = _facing(camera, stand) * Basis.from_scale(Vector3.ONE * HIDDEN_SCALE)
	var tween := _tween()
	tween.tween_interval(delay)
	tween.tween_callback(_sign.set_visible.bind(true))
	var shown := _facing(camera, stand).scaled(Vector3.ONE * SIGN_SCALE)
	tween.tween_property(_sign, "basis", shown, RISE_SECONDS).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_interval(HOLD_SECONDS)
	tween.tween_property(_sign, "basis", _facing(camera, stand).scaled(Vector3.ONE * HIDDEN_SCALE), DROP_SECONDS)
	tween.tween_callback(_drop)


## The sign faces the camera; the art leans the board back, so the sign is tipped forward by the same angle.
func _facing(camera: Camera3D, stand: Vector3) -> Basis:
	var toward := Vector3.BACK if camera == null else (camera.global_position - stand).normalized()
	var facing := Basis.looking_at(-toward, Vector3.UP)
	return facing * Basis(Vector3.RIGHT, OwnSideArt.SIGN_TILT)


func _discard_line(discarding: Array[int]) -> String:
	if discarding.is_empty():
		return "Nobody discards"
	if discarding.size() > 2:
		return "%d players discard" % discarding.size()
	var parts: PackedStringArray = []
	for seat in discarding:
		parts.append(names.subject(seat))
	return "%s discard" % " and ".join(parts)


func _build(title: String, subtitle: String, seat: int) -> Node3D:
	var root := Node3D.new()
	var board := MeshInstance3D.new()
	board.mesh = OwnSideArt.prompt_sign()
	board.material_override = ClayMaterials.terrain()
	root.add_child(board)
	var tab := MeshInstance3D.new()
	tab.mesh = OwnSideArt.prompt_sign_tab()
	tab.material_override = ClayMaterials.piece(seat)
	root.add_child(tab)
	root.add_child(_line("Line1", title, TITLE_HEIGHT, LINE_SHIFT))
	root.add_child(_line("Line2", subtitle, SUBTITLE_HEIGHT, -LINE_SHIFT))
	return root


func _line(label_name: String, line: String, height: float, shift: float) -> Label3D:
	var field := OwnSideArt.sign_text()
	field.origin += field.basis * Vector3(0.0, shift, 0.0)
	var label := TableText.label(line, height, field)
	label.name = label_name
	label.width = OwnSideArt.SIGN_TEXT_WIDTH / label.pixel_size
	return label


func _drop() -> void:
	if _sign != null:
		_sign.queue_free()
		_sign = null
