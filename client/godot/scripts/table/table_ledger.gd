class_name TableLedger
extends Node3D
## The history book: an open ledger held up over the table, the older lines on the left page and the newest on the
## right. `TableMenus` opens it from its "Ledger" button; a click on the book closes it.

const MAX_LINES := 12
const PAGE_LINES := 6
const SCALE := 5.0
const TEXT_HEIGHT := 0.036
const PAGE_TEXT_WIDTH := 0.54
const PICK_RADIUS := 1.2
const TEXT_MARGIN := 0.06

signal close_requested

var control := TableControl.new()

var _lines: Array[String] = []
var _pages: Array[Label3D] = []


func _init(controls: TableControls) -> void:
	name = "Ledger"
	visible = false
	control.label = "Close ledger"
	control.sends_action = false
	control.pick_radius = PICK_RADIUS
	control.pick_offset = Vector3(0.0, BankArt.LEDGER_PAGE_TOP, 0.0)
	control.activated.connect(close_requested.emit)
	var book := MeshInstance3D.new()
	book.mesh = BankArt.ledger(true)
	book.material_override = ClayMaterials.terrain()
	control.visual.add_child(book)
	for side in [-1, 1]:
		var top_left := Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3.ZERO) * Transform3D(Basis.IDENTITY, Vector3(-PAGE_TEXT_WIDTH * 0.5, BankArt.PAGE_HALF_DEPTH - TEXT_MARGIN, 0.0))
		var page := TableText.label("", TEXT_HEIGHT, BankArt.ledger_page_transform(side) * top_left, Palette.INK, false)
		page.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		page.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		page.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		page.width = int(PAGE_TEXT_WIDTH / page.pixel_size)
		control.visual.add_child(page)
		_pages.append(page)
	scale = Vector3.ONE * SCALE
	add_child(control)
	controls.add(control)


func add_line(text: String) -> void:
	_lines.append(text)
	while _lines.size() > MAX_LINES:
		_lines.remove_at(0)
	_show()


func page_text(side: int) -> String:
	return _pages[side].text


func _show() -> void:
	var newest := _lines.slice(maxi(0, _lines.size() - PAGE_LINES))
	var older := _lines.slice(maxi(0, _lines.size() - MAX_LINES), maxi(0, _lines.size() - PAGE_LINES))
	_pages[0].text = "\n".join(older)
	_pages[1].text = "\n".join(newest)
