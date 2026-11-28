class_name TableTicker
extends Node3D
## The last two things that happened, as a walnut plate on the sea: the newest event lines, and for a few seconds a
## message for the player (a refused action) in their place. Text is a `Label3D` on the plate, never a widget.

const PLATE_HALF := Vector3(1.5, 0.02, 0.4)
## The plate is drawn larger so its text reads at the far top of the table.
const DRAWN_SCALE := 1.7
const TEXT_HEIGHT := 0.18
const LINES := 2
const MESSAGE_SECONDS := 4.0
const WIDTH_CHARACTERS := 28

var _label: Label3D = null
var _lines: Array[String] = []
var _message := ""
var _message_until := 0


func _init() -> void:
	name = "Ticker"
	scale = Vector3.ONE * DRAWN_SCALE
	visible = false
	var builder := ClayBuilder.new()
	builder.add_bevelled_box(Transform3D(Basis.IDENTITY, Vector3(0.0, PLATE_HALF.y, 0.0)), PLATE_HALF, TableText.PLATE_BEVEL, OwnSideArt.WALNUT)
	var board := MeshInstance3D.new()
	board.mesh = builder.to_mesh()
	board.material_override = ClayMaterials.terrain()
	add_child(board)
	var flat := Basis(Vector3.RIGHT, -PI * 0.5)
	_label = TableText.label("", TEXT_HEIGHT, Transform3D(flat, Vector3(0.0, PLATE_HALF.y * 2.0 + 0.003, 0.0)))
	_label.width = int(PLATE_HALF.x * 2.0 * 0.95 / _label.pixel_size)
	_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	add_child(_label)


## Adds the newest event line; older ones scroll off.
func add_line(text: String) -> void:
	_lines.append(_fitted(text))
	while _lines.size() > LINES:
		_lines.remove_at(0)
	_show()


## Shows `text` instead of the lines for `MESSAGE_SECONDS`; errors are tinted.
func notify(text: String, kind: StringName) -> void:
	_message = _fitted(text)
	_message_until = Time.get_ticks_msec() + int(MESSAGE_SECONDS * 1000.0)
	_label.modulate = Palette.CREAM if kind != &"error" else Color("#F2A08A")
	_show()
	get_tree().create_timer(MESSAGE_SECONDS).timeout.connect(_show)


func shown_text() -> String:
	return _label.text


func _show() -> void:
	var is_message := Time.get_ticks_msec() < _message_until
	if not is_message:
		_label.modulate = Palette.CREAM
	_label.text = _message if is_message else "\n".join(_lines)
	visible = not _label.text.is_empty()


func _fitted(text: String) -> String:
	if text.length() <= WIDTH_CHARACTERS:
		return text
	return text.substr(0, WIDTH_CHARACTERS - 1) + "."
