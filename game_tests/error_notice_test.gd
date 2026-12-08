extends SceneTree
## Runs inside a copy of the game project: error codes become plain sentences in one place, never the server's own
## text; a connection failure shows a notice (not a toast) over the screen that was left, and Close dismisses it.
## Usage: godot --headless --path <copy of game> -s error_notice_test.gd

var _started := false


func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	root.size = Vector2i(1280, 720)
	_run()
	return false


func _run() -> void:
	var failure := _sentence_failure()
	if failure.is_empty():
		failure = await _notice_failure()
	if failure.is_empty():
		SiTestSupport.finish(self, 0, "NOTICE_TEST_OK")
	else:
		SiTestSupport.finish(self, 1, "NOTICE_TEST_FAILED %s" % failure)


func _sentence_failure() -> String:
	var wrong := SiErrorCodeWrongPassword.new()
	if ErrorText.sentence(wrong) != "That password is not right.":
		return "wrong password reads '%s'" % ErrorText.sentence(wrong)
	if ErrorText.sentence(SiErrorCodeLobbyFull.new()) != "That table is full.":
		return "a full lobby reads '%s'" % ErrorText.sentence(SiErrorCodeLobbyFull.new())
	if ErrorText.sentence(SiErrorCodeNotABot.new()) != ErrorText.FALLBACK or ErrorText.sentence(null) != ErrorText.FALLBACK:
		return "a code without a sentence does not use the fallback"
	for code: SiErrorCode in [wrong, SiErrorCodeLobbyFull.new(), SiErrorCodeLobbyNotFound.new(), SiErrorCodeGameAlreadyStarted.new(), SiErrorCodeAlreadyInLobby.new()]:
		if not ErrorText.is_join_problem(code):
			return "%s is not a join problem" % code.get_script().get_global_name()
	if ErrorText.is_join_problem(SiErrorCodeRateLimited.new()):
		return "rate limiting is a join problem"
	return ""


func _notice_failure() -> String:
	var net := root.get_node("Net")
	var original: SiClient = net.client
	net.client = SiRecordingClient.new()
	var main := (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	var user := SiUser.from_dict({"id": "u1", "name": "Ada", "kind": "Guest"})
	net.online.emit(user, null)
	await process_frame
	var notice := main.find_child("Notice", true, false) as Notice
	var failure := ""
	if notice.visible:
		failure = "a notice shows before any trouble"
	else:
		net.failed.emit(ErrorText.CONNECTION_LOST)
		await process_frame
		failure = _shown_failure(notice)
		if failure.is_empty():
			failure = await _reconnect_failure(notice)
		if failure.is_empty():
			failure = await _signed_out_failure(main, notice)
	main.free()
	net.client.free()
	net.client = original
	return failure


func _has_stripe(notice: Notice, variation: StringName) -> bool:
	return notice.find_children("*", "PanelContainer", true, false).any(func(node: Node) -> bool: return node.theme_type_variation == variation)


func _shown_failure(notice: Notice) -> String:
	if not notice.visible:
		return "a lost connection shows no notice"
	var text := notice.find_child("TextLabel", true, false) as Label
	if text.text != ErrorText.CONNECTION_LOST:
		return "the notice says '%s'" % text.text
	if not _has_stripe(notice, &"NoticeStripeError"):
		return "an error notice has no danger stripe"
	(notice.find_child("CloseButton", true, false) as Button).pressed.emit()
	if notice.visible:
		return "Close does not dismiss the notice"
	notice.show_notice("Heads up", "Info", &"info")
	if not notice.visible or not _has_stripe(notice, &"NoticeStripeInfo"):
		return "an info notice does not show with the neutral stripe"
	return ""


## Connecting again brings the game back: the old disconnect notice must not stay over it.
func _reconnect_failure(notice: Notice) -> String:
	var net := root.get_node("Net")
	net.failed.emit(ErrorText.CONNECTION_LOST)
	await process_frame
	net.online.emit(SiUser.from_dict({"id": "u1", "name": "Ada", "kind": "Guest"}), 7)
	await process_frame
	if notice.visible:
		return "the disconnect notice stays after the connection is back"
	return ""


## Signing out is not trouble: it reads as information, not as an error.
func _signed_out_failure(main: Node, notice: Notice) -> String:
	root.get_node("Net").online.emit(SiUser.from_dict({"id": "u1", "name": "Ada", "kind": "Guest"}), null)
	await process_frame
	root.get_node("Net").failed.emit(ErrorText.SIGNED_OUT)
	await process_frame
	if not notice.visible or not _has_stripe(notice, &"NoticeStripeInfo") or _has_stripe(notice, &"NoticeStripeError"):
		return "signing out does not show an information notice"
	return ""
