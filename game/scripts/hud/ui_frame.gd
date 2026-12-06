class_name UiFrame
extends PanelContainer
## The one surface of every popup, dialog and screen box: a walnut title band (title, one-line note, icon buttons
## at the right) over a paper body. Fill `body`; the look comes from the theme variations FramePanel and TitleBand.

const HEADER_BUTTON := Vector2(34.0, 34.0)
## A note narrower than this has not been laid out yet.
const MIN_NOTE_WIDTH := 40.0
const BODY_MARGIN := Vector4(14.0, 10.0, 14.0, 12.0)

var body := HudUi.vbox()
var header := HudUi.hbox(14)
var _title_label := Label.new()
var _note_label := RichTextLabel.new()


static func create(title: String) -> UiFrame:
	var frame := UiFrame.new()
	frame._title_label.text = title
	return frame


func _init() -> void:
	theme_type_variation = &"FramePanel"
	add_child(FrameChrome.new())
	var rows := HudUi.vbox(0)
	add_child(rows)
	rows.add_child(_band())
	rows.add_child(_padded_body())


func set_title(text: String) -> void:
	_title_label.text = text


## Sets the title's font size in pixels, for a frame that carries the game name.
func set_title_size(font_size: int) -> void:
	_title_label.add_theme_font_size_override("font_size", font_size)


## One line under the title bar's title; `[b]` marks the part to light up.
func note(text: String) -> void:
	_note_label.text = text.replace("[b]", "[b][color=#%s]" % Palette.BAND_BOLD.to_html(false)).replace("[/b]", "[/color][/b]")
	_note_label.visible = not text.is_empty()
	_fit_note()
	# The title takes the free width only when no note does, so header buttons stay at the edge.
	_title_label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN if _note_label.visible else Control.SIZE_EXPAND_FILL


func _fit_note() -> void:
	if _note_label.size.x >= MIN_NOTE_WIDTH:
		_note_label.custom_minimum_size.y = _note_label.get_content_height()


## Lets the body take the frame's full height, for a frame that fills its column (the lobby table).
func fill_height() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.get_parent().size_flags_vertical = Control.SIZE_EXPAND_FILL


func add_header_button(icon: Texture2D, tooltip: String, on_pressed: Callable) -> Button:
	var created := HudUi.button("", on_pressed, &"IconButton")
	created.icon = icon
	# The default left alignment parks a small icon at the left of the plate.
	created.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	created.tooltip_text = tooltip
	created.custom_minimum_size = HEADER_BUTTON
	created.focus_mode = Control.FOCUS_NONE
	header.add_child(created)
	return created


func _band() -> PanelContainer:
	var band := HudUi.panel(&"TitleBand")
	band.add_child(header)
	_title_label.theme_type_variation = &"BandTitle"
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title_label)
	_note_label.theme_type_variation = &"TitleNote"
	_note_label.bbcode_enabled = true
	# `fit_content` reports its height a frame late, so a note shown in a frame it was not laid out in stacks a character per
	# line; the height is read from the content at the width the label has instead.
	_note_label.resized.connect(_fit_note)
	_note_label.scroll_active = false
	_note_label.visible = false
	_note_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_note_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_note_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(_note_label)
	return band


func _padded_body() -> MarginContainer:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", int(BODY_MARGIN.x))
	margin.add_theme_constant_override("margin_top", int(BODY_MARGIN.y))
	margin.add_theme_constant_override("margin_right", int(BODY_MARGIN.z))
	margin.add_theme_constant_override("margin_bottom", int(BODY_MARGIN.w))
	margin.add_child(body)
	return margin
