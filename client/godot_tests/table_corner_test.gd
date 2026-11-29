extends SceneTree
## Runs inside a copy of the game project: on the 3D table the gear in the top right corner opens the settings popup,
## the book next to it opens the history popup (which holds the lines of the game and closes the settings), the chart
## opens the dice popup and closes the history, and the
## buttons and the turn card keep to the strip above the island and the column of the status cards.
## Usage: godot --headless --path <copy of client/godot> -s table_corner_test.gd -- <fixtures.json>

const WINDOW := Vector2(1280.0, 720.0)

var _fixtures: Dictionary = {}
var _started := false
var _screen: Control = null


func _init() -> void:
	var text := FileAccess.get_file_as_string(SiTestSupport.argument(0))
	_fixtures = JSON.parse_string(text) if not text.is_empty() else {}


func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	root.size = Vector2i(WINDOW)
	if _fixtures.is_empty():
		return _finish("missing fixtures")
	_run()
	return false


func _run() -> void:
	_finish(await _failure())


func _finish(failure: String) -> bool:
	if _screen != null:
		_screen.free()
	if failure.is_empty():
		SiTestSupport.finish(self, 0, "CORNER_OK")
	else:
		SiTestSupport.finish(self, 1, "CORNER_FAILED %s" % failure)
	return true


func _failure() -> String:
	var message: Dictionary = (_fixtures["middle"] as Dictionary).duplicate(true)
	message["type"] = "GameStarted"
	message["view"]["phase"] = {"type": "Main"}
	message["view"]["current"] = message["seat"]
	message["legal_actions"] = [{"type": "EndTurn"}]
	root.get_node("Settings").set("board_view", "3d")
	_screen = (load("res://scenes/game.tscn") as PackedScene).instantiate() as Control
	root.add_child(_screen)
	_screen.size = WINDOW
	_screen.call("begin", SiServerMessage.from_dict(message) as SiServerMessageGameStarted)
	for _frame in 4:
		await process_frame
	var corner := _screen.find_child("TableCornerButtons", true, false) as TableCornerButtons
	var bar := _screen.find_child("TableStatusBar", true, false) as TableStatusBar
	var cards := _screen.find_children("*", "PlayerStatusCards", true, false)[0] as Control
	var settings := _screen.find_children("*", "HudSettingsPopup", true, false)[0] as Control
	var ledger := _screen.find_children("*", "HudLedgerPopup", true, false)[0] as HudLedgerPopup
	var failure := _layout_failure(corner, bar, cards)
	if not failure.is_empty():
		return failure
	corner.gear.pressed.emit()
	await process_frame
	if not settings.visible or ledger.visible:
		return "the gear opens settings=%s history=%s" % [settings.visible, ledger.visible]
	_screen.get("_hud").line_logged.emit("Mira rolled 2 + 3 = 5", 0)
	corner.book.pressed.emit()
	await process_frame
	if not ledger.visible:
		return "the book does not open the history"
	if ledger.line_count() != 1:
		return "the history holds %d lines instead of 1" % ledger.line_count()
	var dice := _screen.find_children("*", "HudDiceStatsPopup", true, false)[0] as HudDiceStatsPopup
	corner.chart.pressed.emit()
	await process_frame
	if not dice.visible or ledger.visible:
		return "the chart opens dice=%s history=%s" % [dice.visible, ledger.visible]
	return ""


func _layout_failure(corner: TableCornerButtons, bar: TableStatusBar, cards: Control) -> String:
	var corner_rect := corner.get_global_rect()
	if corner_rect.end.y > TableStatusBar.RESERVED_HEIGHT or corner_rect.end.x > WINDOW.x:
		return "the corner buttons leave their strip: %s" % corner_rect
	if cards.global_position.y < bar.turn_card.get_global_rect().end.y:
		return "the status cards start at %f, inside the turn card" % cards.global_position.y
	return ""
