class_name Notice
extends UiCard
## A card at the top of the window for what is not about one field: a lost connection, a kicked session, an
## unexpected error. Paper in the walnut frame with a coloured stripe at the left (danger for errors, brass for
## information); information dismisses itself, errors wait for the close button.

const WIDTH := 480.0
const INFO_SECONDS := 5.0

var _stripe := HudUi.panel()
var _title := HudUi.label("")
var _text := HudUi.label("", &"ToastText")
var _timer := Timer.new()


func _init() -> void:
	super(Vector4(UiCard.CARD_PADDING.x, UiCard.CARD_PADDING.y, UiSpacing.SPACE_M, UiCard.CARD_PADDING.w))
	visible = false
	custom_minimum_size.x = WIDTH
	set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, int(UiSpacing.SCREEN_MARGIN))
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	var row := HudUi.hbox(UiSpacing.SPACE_M)
	_stripe.custom_minimum_size.x = UiSpacing.SPACE_S
	row.add_child(_stripe)
	var words := HudUi.vbox(UiSpacing.SPACE_XS)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	words.add_child(_title)
	words.add_child(_text)
	var padded := MarginContainer.new()
	padded.add_theme_constant_override("margin_top", UiSpacing.SPACE_M)
	padded.add_theme_constant_override("margin_bottom", UiSpacing.SPACE_M)
	padded.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	padded.add_child(words)
	row.add_child(padded)
	var close := HudUi.button("", dismiss, &"HeaderButton")
	close.icon = HudGlyphs.cross()
	close.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	close.tooltip_text = "Close"
	close.focus_mode = Control.FOCUS_NONE
	close.custom_minimum_size = UiFrame.HEADER_BUTTON
	close.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	close.name = "CloseButton"
	row.add_child(close)
	add_content(row)
	_timer.one_shot = true
	_timer.timeout.connect(dismiss)
	add_child(_timer)
	_title.name = "TitleLabel"
	_text.name = "TextLabel"


## Shows `text` under `title`; a kind of `error` stays until closed, anything else goes after a few seconds.
func show_notice(title: String, text: String, kind: StringName = &"error") -> void:
	var is_error := kind == &"error"
	_stripe.theme_type_variation = &"NoticeStripeError" if is_error else &"NoticeStripeInfo"
	_title.theme_type_variation = &"NoticeTitleError" if is_error else &"NoticeTitleInfo"
	_title.text = title
	_text.text = text
	_dock()
	visible = true
	if is_error:
		_timer.stop()
		return
	_timer.start(INFO_SECONDS)


func dismiss() -> void:
	_timer.stop()
	visible = false


## At the top of the window; at a table below the tide strip and the toasts, which the notice must not cover, and
## above any open panel, which it must not cover either.
func _dock() -> void:
	var at_table := not get_tree().root.find_children("*", "TableStatusBar", true, false).is_empty()
	var top: float = TableStatusBar.BELOW_TOASTS if at_table else UiSpacing.SCREEN_MARGIN
	var frames := PanelDock.frame_rects(get_tree().get_nodes_in_group(PanelDock.GROUP))
	var height := get_combined_minimum_size().y
	for rect in frames:
		if Rect2(global_position.x, top, size.x, height).intersects(rect):
			top = maxf(rect.position.y - UiSpacing.GAP - height, UiSpacing.SCREEN_MARGIN)
	# The height follows the text; only the top edge moves.
	offset_top = top
	offset_bottom = top


func _process(_delta: float) -> void:
	if visible:
		_dock()
