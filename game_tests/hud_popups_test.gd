extends SceneTree
## Runs inside a copy of the game project: the notice and the corner popups share the HUD spacing. The notice reads in the
## toast text style, stands below the tide strip and the toasts at a table with its stripe inset from the border, and the
## popups from the corner buttons share one right edge and one width.
## Usage: godot --headless --path <copy of game> -s hud_popups_test.gd


var _started := false


func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	_run()
	return false


func _run() -> void:
	root.size = Vector2i(1280, 720)
	var failure := await _failure()
	SiTestSupport.finish(self, 0 if failure.is_empty() else 1, "HUD_POPUPS_OK" if failure.is_empty() else "HUD_POPUPS_FAILED " + failure)


func _failure() -> String:
	var failure := await _notice_failure()
	if failure.is_empty():
		failure = await _popup_failure()
	return failure


func _notice_failure() -> String:
	var notice := Notice.new()
	root.add_child(notice)
	notice.show_notice("Disconnected", "The connection to the server was lost.")
	await process_frame
	await process_frame
	var text := notice.find_child("TextLabel", true, false) as Label
	var failure := ""
	if text.theme_type_variation != &"ToastText":
		failure = "the notice text is %s, not the toast style" % text.theme_type_variation
	elif notice.get_global_rect().position.y > UiSpacing.SCREEN_MARGIN + 0.5:
		failure = "without a table the notice stands at %s" % notice.get_global_rect().position.y
	else:
		failure = await _docked_failure(notice)
	notice.free()
	return failure


func _docked_failure(notice: Notice) -> String:
	var stripe := notice.find_children("*", "PanelContainer", true, false).filter(func(node: Node) -> bool: return String(node.theme_type_variation).begins_with("NoticeStripe"))[0] as Control
	var inset := stripe.global_position.x - notice.global_position.x
	if not is_equal_approx(inset, 3.0 + UiCard.CARD_PADDING.x):
		return "the stripe starts %s from the border" % inset
	var bar := TableStatusBar.new()
	root.add_child(bar)
	notice.show_notice("Disconnected", "The connection to the server was lost.")
	await process_frame
	await process_frame
	var top := notice.get_global_rect().position.y
	bar.free()
	if top < TableStatusBar.BELOW_TOASTS - 0.5:
		return "at a table the notice starts at %s, over the strip and toasts" % top
	return await _panel_failure(notice)


## A trade-panel-sized frame standing where the notice would: the notice moves above it, whole.
func _panel_failure(notice: Notice) -> String:
	var bar := TableStatusBar.new()
	var panel := Control.new()
	panel.add_to_group(PanelDock.GROUP)
	var frame := UiFrame.create("Trade")
	frame.custom_minimum_size = Vector2(873.0, 453.0)
	panel.add_child(frame)
	root.add_child(bar)
	root.add_child(panel)
	frame.position = Vector2(363.0, 292.0)
	await process_frame
	await process_frame
	var notice_rect := notice.get_global_rect()
	var frame_rect := frame.get_global_rect()
	bar.free()
	panel.free()
	if notice_rect.intersects(frame_rect):
		return "the notice %s covers the open panel %s" % [notice_rect, frame_rect]
	return ""


func _popup_failure() -> String:
	# The settings popup reads an autoload, so its script loads only after the autoloads stand.
	var popups: Array[HudCardPopup] = []
	for path in ["hud_settings_popup", "hud_ledger_popup", "hud_dice_stats_popup"]:
		popups.append((load("res://scripts/hud/%s.gd" % path) as GDScript).new())
	var anchors := [Rect2(1500.0, 12.0, 48.0, 48.0), Rect2(1440.0, 12.0, 48.0, 48.0), Rect2(1380.0, 12.0, 48.0, 48.0)]
	for popup in popups:
		root.add_child(popup)
	root.size = Vector2i(1600, 900)
	await process_frame
	for index in popups.size():
		popups[index].open_below(anchors[index])
		await process_frame
		await process_frame
	var edge := popups[0].get_global_rect().end.x
	var failure := ""
	for popup in popups:
		var rect := popup.get_global_rect()
		if not is_equal_approx(rect.end.x, edge):
			failure = "%s ends at %s, not at %s" % [popup.name, rect.end.x, edge]
		elif not is_equal_approx(rect.size.x, popups[0].get_global_rect().size.x):
			failure = "%s is %s wide, not %s" % [popup.name, rect.size.x, popups[0].get_global_rect().size.x]
		elif not is_equal_approx(rect.end.x, 1600.0 - UiSpacing.SCREEN_MARGIN):
			failure = "%s ends %s from the window edge" % [popup.name, 1600.0 - rect.end.x]
		popup.hide()
	for popup in popups:
		popup.free()
	return failure
