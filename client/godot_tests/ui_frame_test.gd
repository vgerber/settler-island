extends SceneTree
## Runs inside a copy of the game project: a `UiFrame` shows its title and note in the title band, runs the callback
## of a header button when it is pressed, hides the note line when the note is empty and keeps the body below the band.
## Usage: godot --headless --path <copy of client/godot> -s ui_frame_test.gd

var _pressed := 0


func _initialize() -> void:
	var frame := UiFrame.create("Trade")
	frame.note("[b]Bot 2[/b] accepts")
	var button := frame.add_header_button(null, "Close", func() -> void: _pressed += 1)
	var content := Label.new()
	content.text = "Body"
	frame.body.add_child(content)
	root.add_child(frame)
	await process_frame
	await process_frame
	var failure := _failure(frame, button, content)
	frame.free()
	SiTestSupport.finish(self, 0 if failure.is_empty() else 1, "UI_FRAME_OK" if failure.is_empty() else "UI_FRAME_FAILED " + failure)


func _failure(frame: UiFrame, button: Button, content: Label) -> String:
	var title := _texts(frame, "BandTitle")
	if title != ["Trade"]:
		return "title is %s" % [title]
	var note := frame.find_children("*", "RichTextLabel", true, false)[0] as RichTextLabel
	if not note.visible or note.get_parsed_text() != "Bot 2 accepts":
		return "note shows %s" % note.get_parsed_text()
	button.pressed.emit()
	if _pressed != 1:
		return "the header button ran its callback %d times" % _pressed
	var band := frame.find_children("*", "PanelContainer", true, false)[0] as PanelContainer
	if content.global_position.y < band.get_global_rect().end.y:
		return "the body starts inside the title band"
	frame.note("")
	if note.visible:
		return "an empty note stays visible"
	frame.set_title("Done")
	var titles := _texts(frame, "BandTitle")
	if titles != ["Done"]:
		return "set_title left %s" % [titles]
	# Without a note the title takes the band's free width, so the header button sits at the right edge.
	return "" if button.get_global_rect().end.x >= frame.get_global_rect().end.x - 24.0 else "the header button is not at the right edge"


func _texts(frame: Node, variation: StringName) -> Array:
	var result := []
	for node in frame.find_children("*", "Label", true, false):
		if (node as Label).theme_type_variation == variation:
			result.append((node as Label).text)
	return result
