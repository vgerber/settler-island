extends SceneTree
## Builds the UI theme of doc/design/visual-style.md section 5 and its fonts. The TTF sources in
## assets/fonts/ are hidden from the importer (.gdignore) and saved here as FontFile resources, so the
## project theme loads on a fresh checkout before anything is imported.
## Usage: godot --headless --path game -s tools/build_theme.gd

const FONT_SOURCES := "res://assets/fonts/"
const FONT_OUTPUT := "res://theme/fonts/"
const THEME_PATH := "res://theme/main_theme.tres"

const Palette := preload("res://scripts/palette.gd")
const UiSpacing := preload("res://scripts/hud/ui_spacing.gd")
const ThemeTextures := preload("res://tools/theme_textures.gd")
const TEXTURE_OUTPUT := "res://theme/textures/"

var theme := Theme.new()
var regular: FontFile
var bold: FontFile
var bitter_bold: FontFile
var bitter_semibold: FontFile


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(FONT_OUTPUT))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEXTURE_OUTPUT))
	regular = _build_font("AtkinsonHyperlegible-Regular", false)
	bold = _build_font("AtkinsonHyperlegible-Bold", false)
	# Board numerals are drawn at many sizes as the board scales, so the board font is MSDF.
	bitter_bold = _build_font("Bitter-Bold", true)
	bitter_semibold = _build_font("Bitter-SemiBold", false)
	theme.default_font = regular
	theme.default_font_size = 20
	_panels()
	_buttons()
	_inputs()
	_sliders()
	_labels()
	_variations()
	_workshop()
	var error := ResourceSaver.save(theme, THEME_PATH)
	print("saved %s (%d)" % [THEME_PATH, error])
	quit(error)


func _build_font(font_name: String, distance_field: bool) -> FontFile:
	var font := FontFile.new()
	font.data = FileAccess.get_file_as_bytes(FONT_SOURCES + font_name + ".ttf")
	font.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	font.hinting = TextServer.HINTING_LIGHT
	font.generate_mipmaps = false
	font.multichannel_signed_distance_field = distance_field
	var path := FONT_OUTPUT + font_name + ".res"
	var error := ResourceSaver.save(font, path, ResourceSaver.FLAG_COMPRESS)
	print("saved %s (%d)" % [path, error])
	# Loading back gives the theme a reference to the saved file instead of an embedded copy.
	return load(path) as FontFile


func _style_box(bg: Color, border: Color, border_width: int, radius: int, margins: Array, shadow_size := 0,
		shadow_offset := Vector2.ZERO, shadow_alpha := 0.0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(radius)
	style.corner_detail = 6
	style.anti_aliasing = true
	style.content_margin_left = margins[0]
	style.content_margin_top = margins[1]
	style.content_margin_right = margins[2]
	style.content_margin_bottom = margins[3]
	style.shadow_size = shadow_size
	style.shadow_offset = shadow_offset
	style.shadow_color = Color(Color.BLACK, shadow_alpha)
	return style


func _panels() -> void:
	var panel := _style_box(Palette.PARCHMENT, Palette.BORDER, 2, 10, [16, 14, 16, 14], 8, Vector2(0, 4), 0.35)
	theme.set_stylebox("panel", "Panel", panel)
	theme.set_stylebox("panel", "PanelContainer", panel)
	var popup := _style_box(Palette.PARCHMENT, Palette.BORDER, 2, 12, [20, 18, 20, 18], 16, Vector2(0, 8), 0.45)
	theme.set_stylebox("panel", "PopupPanel", popup)
	theme.set_stylebox("panel", "AcceptDialog", popup)
	theme.set_stylebox("panel", "PopupMenu", _style_box(Palette.PARCHMENT, Palette.BORDER, 2, 8, [6, 6, 6, 6], 8, Vector2(0, 4), 0.35))
	theme.set_stylebox("hover", "PopupMenu", _style_box(Palette.PARCHMENT_DEEP, Palette.PARCHMENT_DEEP, 0, 6, [8, 4, 8, 4]))
	for color_name in ["font_color", "font_hover_color", "font_accelerator_color"]:
		theme.set_color(color_name, "PopupMenu", Palette.INK)
	theme.set_color("font_disabled_color", "PopupMenu", Palette.DISABLED_TEXT)
	theme.set_stylebox("panel", "TooltipPanel", _style_box(Palette.INK, Palette.INK, 0, 6, [16, 8, 16, 8], 4, Vector2(0, 2), 0.4))
	theme.set_color("font_color", "TooltipLabel", Palette.CREAM)
	theme.set_font_size("font_size", "TooltipLabel", 16)
	theme.set_stylebox("panel", "ItemList", _style_box(Palette.WELL, Palette.WELL_BORDER, 2, 10, [6, 6, 6, 6]))
	theme.set_stylebox("panel", "Tree", _style_box(Palette.CARD_STOCK, Palette.BORDER, 1, 8, [6, 6, 6, 6]))
	theme.set_stylebox("focus", "ItemList", StyleBoxEmpty.new())
	theme.set_stylebox("cursor", "ItemList", StyleBoxEmpty.new())
	theme.set_stylebox("cursor_unfocused", "ItemList", StyleBoxEmpty.new())
	var selected := _style_box(Palette.PAPER_LIGHT, Palette.BRASS, 2, 6, [8, 4, 8, 4])
	# Every selected state looks the same; Godot's defaults for the hovered ones are white on white.
	for style_name in ["selected", "selected_focus", "hovered_selected", "hovered_selected_focus"]:
		theme.set_stylebox(style_name, "ItemList", selected)
	theme.set_stylebox("hovered", "ItemList", _style_box(Palette.WELL_FAINT, Palette.WELL_FAINT, 0, 6, [8, 4, 8, 4]))
	for color_name in ["font_color", "font_hovered_color", "font_selected_color", "font_hovered_selected_color"]:
		theme.set_color(color_name, "ItemList", Palette.INK)
	theme.set_color("guide_color", "ItemList", Palette.RULE_FAINT)
	theme.set_color("font_color", "Tree", Palette.INK)
	theme.set_stylebox("background", "ProgressBar", _style_box(Palette.DISABLED_FILL, Palette.DISABLED_FILL, 0, 6, [0, 0, 0, 0]))
	theme.set_stylebox("fill", "ProgressBar", _style_box(Palette.PLUM, Palette.PLUM, 0, 6, [0, 0, 0, 0]))
	theme.set_color("font_color", "ProgressBar", Palette.INK)
	# The turn clock: plum while time is plenty, danger in its last seconds.
	_variation("ClockBar", "ProgressBar")
	_variation("ClockBarUrgent", "ProgressBar")
	theme.set_stylebox("fill", "ClockBarUrgent", _style_box(Palette.DANGER, Palette.DANGER, 0, 6, [0, 0, 0, 0]))
	for separator in ["HSeparator", "VSeparator"]:
		var line := StyleBoxLine.new()
		line.color = Palette.RULE
		line.thickness = 1
		line.vertical = separator == "VSeparator"
		theme.set_stylebox("separator", separator, line)


func _button_states(type_name: String, normal: Color, hover: Color, pressed: Color, border: Color,
		hover_border: Color) -> void:
	var border_width := 0 if border.a == 0.0 else 1
	theme.set_stylebox("normal", type_name, _style_box(normal, border, border_width, 8, [16, 8, 16, 8], 2, Vector2(0, 2), 0.3))
	theme.set_stylebox("hover", type_name, _style_box(hover, hover_border, border_width, 8, [16, 8, 16, 8], 3, Vector2(0, 2), 0.3))
	# Pressed: no shadow and the content shifted one pixel down, as if pushed into the table.
	theme.set_stylebox("pressed", type_name, _style_box(pressed, hover_border, border_width, 8, [16, 9, 16, 7]))
	theme.set_stylebox("hover_pressed", type_name, _style_box(pressed, hover_border, border_width, 8, [16, 9, 16, 7]))


func _buttons() -> void:
	_button_states("Button", Palette.BUTTON, Palette.BUTTON_HOVER, Palette.BUTTON_PRESSED, Palette.BORDER, Palette.BUTTON_HOVER_BORDER)
	theme.set_stylebox("disabled", "Button", _style_box(Palette.DISABLED_FILL, Palette.DISABLED_BORDER, 1, 8, [16, 8, 16, 8]))
	var focus := _style_box(Palette.CLEAR, Palette.FOCUS_ON_LIGHT, 2, 10, [0, 0, 0, 0])
	focus.set_expand_margin_all(3)
	theme.set_stylebox("focus", "Button", focus)
	for color_name in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		theme.set_color(color_name, "Button", Palette.INK)
	theme.set_color("font_disabled_color", "Button", Palette.DISABLED_TEXT)
	theme.set_constant("h_separation", "Button", 8)
	theme.set_font("font", "Button", bold)
	# A check box is a Button subclass; it keeps a flat look instead of inheriting the button plate.
	var flat := StyleBoxEmpty.new()
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		theme.set_stylebox(state, "CheckBox", flat)
		theme.set_stylebox(state, "CheckButton", flat)


func _inputs() -> void:
	theme.set_stylebox("normal", "LineEdit", _style_box(Palette.PAPER_LIGHT, Palette.WELL_BORDER, 2, 7, [16, 8, 16, 8]))
	theme.set_stylebox("focus", "LineEdit", _style_box(Palette.PAPER_LIGHT, Palette.BRASS_DARK, 2, 7, [16, 8, 16, 8]))
	theme.set_stylebox("read_only", "LineEdit", _style_box(Palette.PARCHMENT_DEEP, Palette.BORDER, 1, 6, [16, 8, 16, 8]))
	theme.set_font_size("font_size", "LineEdit", 18)
	theme.set_color("font_color", "LineEdit", Palette.INK)
	theme.set_color("font_uneditable_color", "LineEdit", Palette.INK_MUTED)
	theme.set_color("font_placeholder_color", "LineEdit", Palette.INK_MUTED)
	theme.set_color("caret_color", "LineEdit", Palette.INK)
	theme.set_color("selection_color", "LineEdit", Palette.PLUM_SELECTION)
	theme.set_color("font_selected_color", "LineEdit", Palette.INK)
	_spin_box()


## The arrows of a SpinBox are two small plates next to its field, like secondary buttons, with the field keeping the
## LineEdit look; the control stays as high as a LineEdit.
func _spin_box() -> void:
	# The field of a SpinBox is a LineEdit of this variation; it must use the LineEdit text size to be as high.
	_variation("SpinBoxInnerLineEdit", "LineEdit")
	theme.set_font_size("font_size", "SpinBoxInnerLineEdit", 18)
	theme.set_constant("field_and_buttons_separation", "SpinBox", UiSpacing.SPACE_XS)
	theme.set_constant("buttons_vertical_separation", "SpinBox", UiSpacing.SPACE_XS)
	theme.set_constant("buttons_width", "SpinBox", UiSpacing.SPACE_XL)
	for direction in ["up", "down"]:
		theme.set_stylebox(direction + "_background", "SpinBox", _style_box(Palette.BUTTON, Palette.BORDER, 1, 6, [0, 0, 0, 0]))
		theme.set_stylebox(direction + "_hover_background", "SpinBox", _style_box(Palette.BUTTON_HOVER, Palette.BUTTON_HOVER_BORDER, 1, 6, [0, 0, 0, 0]))
		theme.set_stylebox(direction + "_pressed_background", "SpinBox", _style_box(Palette.BUTTON_PRESSED, Palette.BUTTON_HOVER_BORDER, 1, 6, [0, 0, 0, 0]))
		theme.set_stylebox(direction + "_disabled_background", "SpinBox", _style_box(Palette.DISABLED_FILL, Palette.DISABLED_BORDER, 1, 6, [0, 0, 0, 0]))
		for state in ["", "hover_", "pressed_"]:
			theme.set_color(direction + "_" + state + "icon_modulate", "SpinBox", Palette.INK)
		theme.set_color(direction + "_disabled_icon_modulate", "SpinBox", Palette.DISABLED_TEXT)


## Horizontal sliders (volumes): a walnut groove, a plum fill up to the value and a round brass knob 28 units wide.
func _sliders() -> void:
	theme.set_stylebox("slider", "HSlider", _style_box(Palette.WALNUT_GROOVE, Palette.WALNUT_DARK, 1, 5, [0, 4, 0, 4]))
	theme.set_stylebox("grabber_area", "HSlider", _style_box(Palette.PLUM, Palette.PLUM, 0, 5, [0, 4, 0, 4]))
	theme.set_stylebox("grabber_area_highlight", "HSlider", _style_box(Palette.PLUM_HOVER, Palette.PLUM_HOVER, 0, 5, [0, 4, 0, 4]))
	theme.set_icon("grabber", "HSlider", _knob(Palette.BRASS))
	theme.set_icon("grabber_highlight", "HSlider", _knob(Palette.BRASS_LIGHT))
	theme.set_icon("grabber_disabled", "HSlider", _knob(Palette.DISABLED_TEXT))
	theme.set_constant("center_grabber", "HSlider", 0)
	theme.set_constant("grabber_offset", "HSlider", 0)


## A round knob with a dark brass ring, drawn as a radial gradient so the theme needs no image file.
func _knob(fill: Color) -> GradientTexture2D:
	var gradient := Gradient.new()
	gradient.colors = PackedColorArray([fill, fill, Palette.BRASS_DARK, Palette.BRASS_DARK, Palette.CLEAR])
	gradient.offsets = PackedFloat32Array([0.0, 0.6, 0.64, 0.92, 0.96])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	texture.width = 28
	texture.height = 28
	return texture


func _labels() -> void:
	theme.set_color("font_color", "Label", Palette.INK)
	theme.set_color("default_color", "RichTextLabel", Palette.INK)
	theme.set_font("normal_font", "RichTextLabel", regular)
	theme.set_font_size("normal_font_size", "RichTextLabel", 18)
	theme.set_constant("line_spacing", "Label", 2)


func _variations() -> void:
	_notice()

	_label_variation("HeadingLabel", bitter_semibold, 28, Palette.INK)
	_label_variation("HeadingLabelDark", bitter_semibold, 28, Palette.CREAM)
	_label_variation("SubheadingLabel", bitter_semibold, 22, Palette.INK)
	_label_variation("CountLabel", bold, 20, Palette.INK)
	_label_variation("SmallLabel", regular, 16, Palette.INK)
	_label_variation("MutedLabel", regular, 20, Palette.INK_MUTED)
	_label_variation("CreamLabel", regular, 20, Palette.CREAM)
	_label_variation("CreamCountLabel", bold, 20, Palette.CREAM)
	_label_variation("DangerLabel", bold, 20, Palette.DANGER)
	_label_variation("CreamMutedLabel", regular, 20, Palette.CREAM_MUTED)
	_label_variation("DangerLabelDark", bold, 28, Palette.DANGER_ON_DARK)
	_label_variation("ToastText", regular, 16, Palette.INK)
	_label_variation("CardName", bold, 20, Palette.INK)
	_label_variation("CardNameCompact", bold, 18, Palette.INK)
	_label_variation("CardPoints", bold, 22, Palette.INK)
	_label_variation("CardLabel", bold, 18, Palette.INK)
	_label_variation("CardLabelLight", bold, 18, Palette.CREAM)
	_label_variation("CardCount", bold, 28, Palette.INK)
	_label_variation("CardCountLight", bold, 28, Palette.CREAM)
	_hud_panels()
	_dev_card_button()
	_resource_cards()
	_build_button()


## Panels of the game screen: dark bars on the table, dice, trade card and dialogs.
## The notice card: its frame is `FramePanel`; the stripe and the texts say error or information. The danger
## line edit marks a rejected password, the note is the message under it.
func _notice() -> void:
	for kind: Array in [["Error", Palette.DANGER], ["Info", Palette.BRASS_DARK]]:
		_variation("NoticeStripe" + kind[0], "PanelContainer")
		theme.set_stylebox("panel", "NoticeStripe" + kind[0], _style_box(kind[1], kind[1], 0, 3, [0, 0, 0, 0]))
	_label_variation("NoticeTitleError", bold, 20, Palette.DANGER)
	_label_variation("NoticeTitleInfo", bold, 20, Palette.INK)
	_label_variation("NoticeText", regular, 18, Palette.INK)
	_label_variation("DangerNote", bold, 16, Palette.DANGER)
	_variation("LineEditDanger", "LineEdit")
	for state in ["normal", "focus"]:
		theme.set_stylebox(state, "LineEditDanger", _style_box(Palette.PAPER_LIGHT, Palette.DANGER, 2, 7, [16, 8, 16, 8]))


func _hud_panels() -> void:
	for bar in [["TopBarPanel", [12, 4, 12, 4]], ["BottomBarPanel", [12, 8, 12, 8]]]:
		_variation(bar[0], "PanelContainer")
		theme.set_stylebox("panel", bar[0], _style_box(Palette.TABLE_PANEL, Palette.TABLE_PANEL_BORDER, 1, 0, bar[1]))
	_variation("DieFace", "PanelContainer")
	theme.set_stylebox("panel", "DieFace", _style_box(Palette.CARD_STOCK, Palette.INK, 2, 10, [4, 4, 4, 4], 4, Vector2(0, 2), 0.3))


## One card style per resource: the terrain colour with the card border.
func _resource_cards() -> void:
	for resource: String in Palette.RESOURCE_COLORS:
		var name := "ResourceCard" + resource
		_variation(name, "PanelContainer")
		theme.set_stylebox("panel", name, _style_box(Palette.RESOURCE_COLORS[resource], Palette.BORDER, 2, 8, [4, 4, 4, 4], 3, Vector2(0, 2), 0.3))


## The development card buttons of the bottom bar: a Button with narrow side margins, so a card name fits on a
## line in a button barely wider than the name.
func _dev_card_button() -> void:
	_variation("DevCardButton", "Button")
	# 17 px keeps the longest single word ("Monopoly") whole in a 100 px button.
	theme.set_font_size("font_size", "DevCardButton", 17)
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var plate := theme.get_stylebox(state, "Button").duplicate() as StyleBoxFlat
		plate.content_margin_left = 6
		plate.content_margin_right = 6
		theme.set_stylebox(state, "DevCardButton", plate)


## A toggle button that reads as armed when pressed (build mode).
func _build_button() -> void:
	_variation("BuildButton", "Button")
	_button_states("BuildButton", Palette.BUTTON, Palette.BUTTON_HOVER, Palette.PLUM, Palette.BORDER, Palette.BUTTON_HOVER_BORDER)
	theme.set_stylebox("disabled", "BuildButton", _style_box(Palette.DISABLED_FILL, Palette.DISABLED_BORDER, 1, 8, [16, 8, 16, 8]))
	for color_name in ["font_color", "font_hover_color", "font_focus_color"]:
		theme.set_color(color_name, "BuildButton", Palette.INK)
	for color_name in ["font_pressed_color", "font_hover_pressed_color"]:
		theme.set_color(color_name, "BuildButton", Color.WHITE)
	theme.set_color("font_disabled_color", "BuildButton", Palette.DISABLED_TEXT)


func _variation(name: String, base: String) -> void:
	theme.set_type_variation(name, base)


func _label_variation(name: String, font: Font, size: int, color: Color) -> void:
	_variation(name, "Label")
	theme.set_font("font", name, font)
	theme.set_font_size("font_size", name, size)
	theme.set_color("font_color", name, color)


## The workshop style of doc/plans/ui-style-pass.md: frame, title band, wells, buttons, switch, tiles, badges.
func _workshop() -> void:
	_frame_and_band()
	_workshop_labels()
	_workshop_buttons()
	_switch()
	_choice_tiles()
	_badges()
	_lobby_table()


func _saved_texture(texture: Texture2D, file_name: String) -> Texture2D:
	var path := TEXTURE_OUTPUT + file_name + ".res"
	print("saved %s (%d)" % [path, ResourceSaver.save(texture, path, ResourceSaver.FLAG_COMPRESS)])
	# Loading back gives the theme a reference to the saved file instead of an embedded copy.
	return load(path) as Texture2D


func _nine_patch(texture: Texture2D, margins: Array, content: Array) -> StyleBoxTexture:
	var style := StyleBoxTexture.new()
	style.texture = texture
	style.texture_margin_left = margins[0]
	style.texture_margin_top = margins[1]
	style.texture_margin_right = margins[2]
	style.texture_margin_bottom = margins[3]
	style.content_margin_left = content[0]
	style.content_margin_top = content[1]
	style.content_margin_right = content[2]
	style.content_margin_bottom = content[3]
	return style


## The frame body; `UiFrame` draws the brass hairline, the drop edge and the soft shadow around it.
func _frame_and_band() -> void:
	_variation("FramePanel", "PanelContainer")
	theme.set_stylebox("panel", "FramePanel", _style_box(Palette.PAPER, Palette.WALNUT, 3, 14, [3, 3, 3, 3]))
	_variation("FramePanelCurrent", "FramePanel")
	theme.set_stylebox("panel", "FramePanelCurrent", _style_box(Palette.PAPER, Palette.FOCUS_ON_DARK, 3, 14, [3, 3, 3, 3]))
	_variation("TitleBand", "PanelContainer")
	var band := _nine_patch(_saved_texture(ThemeTextures.band(), "title_band"), [14, 12, 14, 5], [18, 6, 12, 8])
	band.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
	theme.set_stylebox("panel", "TitleBand", band)
	_variation("WellPanel", "PanelContainer")
	theme.set_stylebox("panel", "WellPanel", _style_box(Palette.WELL, Palette.WELL_BORDER, 2, 10, [10, 6, 10, 8]))


func _workshop_labels() -> void:
	_label_variation("BandTitle", bitter_bold, 26, Palette.BAND_TEXT)
	theme.set_color("font_shadow_color", "BandTitle", Palette.BAND_TEXT_SHADOW)
	theme.set_constant("shadow_offset_y", "BandTitle", 2)
	_variation("TitleNote", "RichTextLabel")
	theme.set_color("default_color", "TitleNote", Palette.BAND_NOTE)
	theme.set_font("normal_font", "TitleNote", regular)
	theme.set_font("bold_font", "TitleNote", bold)
	theme.set_font_size("normal_font_size", "TitleNote", 16)
	theme.set_font_size("bold_font_size", "TitleNote", 16)
	_label_variation("BandSwitchLabel", bold, 16, Palette.BAND_BOLD)
	theme.set_color("font_shadow_color", "BandSwitchLabel", Palette.BAND_TEXT_SHADOW)
	theme.set_constant("shadow_offset_y", "BandSwitchLabel", 1)
	_label_variation("WellLabel", bitter_bold, 14, Palette.WALNUT)
	_label_variation("WellNote", regular, 14, Palette.WELL_MUTED)
	_label_variation("TileName", bold, 16, Palette.INK)
	_label_variation("TileLine", regular, 14, Palette.WELL_MUTED)
	_label_variation("TileLineYes", bold, 14, Palette.ANSWER_YES_TEXT)
	_label_variation("TileLineNo", regular, 14, Palette.ANSWER_NO_TEXT)
	_label_variation("HintTag", bold, 14, Palette.BAND_BOLD)
	theme.set_stylebox("normal", "HintTag", _style_box(Palette.INK, Palette.INK, 0, 6, [9, 3, 9, 3]))


func _workshop_buttons() -> void:
	_primary_button()
	_secondary_button("SecondaryButton", Palette.WALNUT, Palette.WALNUT)
	_secondary_button("DangerButton", Palette.DANGER, Palette.DANGER)
	_icon_button()


## Plum with a 3 px drop: the drop is the bottom border, pressed loses it and the text sinks.
func _primary_button() -> void:
	_variation("PrimaryButton", "Button")
	var states := {"normal": Palette.PLUM, "hover": Palette.PLUM_HOVER, "pressed": Palette.PLUM_PRESSED, "hover_pressed": Palette.PLUM_PRESSED}
	for state: String in states:
		var down := state.contains("pressed")
		var plate := _style_box(states[state], Palette.PLUM_DARK, 2, 8, [16, 11 if down else 8, 16, 8 if down else 11])
		plate.border_width_bottom = 2 if down else 5
		theme.set_stylebox(state, "PrimaryButton", plate)
	var disabled := _style_box(Palette.DISABLED_FILL, Palette.DISABLED_BORDER, 2, 8, [16, 8, 16, 11])
	disabled.border_width_bottom = 5
	theme.set_stylebox("disabled", "PrimaryButton", disabled)
	_button_colors("PrimaryButton", Color.WHITE)
	_button_focus("PrimaryButton")
	theme.set_font_size("font_size", "PrimaryButton", 18)


func _secondary_button(name: String, text: Color, border: Color) -> void:
	_variation(name, "Button")
	var states := {"normal": Palette.PAPER_LIGHT, "hover": Palette.CARD_STOCK, "pressed": Palette.PARCHMENT_DEEP, "hover_pressed": Palette.PARCHMENT_DEEP}
	for state: String in states:
		var down := state.contains("pressed")
		theme.set_stylebox(state, name, _style_box(states[state], border, 2, 8, [16, 9 if down else 8, 16, 7 if down else 8]))
	theme.set_stylebox("disabled", name, _style_box(Palette.DISABLED_FILL, Palette.DISABLED_BORDER, 2, 8, [16, 8, 16, 8]))
	_button_colors(name, text)
	theme.set_font_size("font_size", name, 18)
	_button_focus(name)


func _button_colors(type_name: String, text: Color) -> void:
	for color_name in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		theme.set_color(color_name, type_name, text)
	theme.set_color("font_disabled_color", type_name, Palette.DISABLED_TEXT)


func _button_focus(type_name: String) -> void:
	var focus := _style_box(Palette.CLEAR, Palette.FOCUS_ON_LIGHT, 2, 10, [0, 0, 0, 0])
	focus.set_expand_margin_all(3)
	theme.set_stylebox("focus", type_name, focus)


## The brass square of the title band: texture plates, because a gradient and a drop need pixels.
func _icon_button() -> void:
	_variation("IconButton", "Button")
	var raised := _nine_patch(_saved_texture(ThemeTextures.icon_plate(false), "icon_plate"), [9, 9, 9, 12], [6, 6, 6, 9])
	var pushed := _nine_patch(_saved_texture(ThemeTextures.icon_plate(true), "icon_plate_pressed"), [9, 12, 9, 9], [6, 9, 6, 6])
	theme.set_stylebox("normal", "IconButton", raised)
	theme.set_stylebox("hover", "IconButton", raised)
	theme.set_stylebox("pressed", "IconButton", pushed)
	theme.set_stylebox("hover_pressed", "IconButton", pushed)
	theme.set_stylebox("disabled", "IconButton", raised)
	_button_colors("IconButton", Palette.INK)
	theme.set_color("icon_hover_color", "IconButton", Color.WHITE)
	theme.set_color("icon_disabled_color", "IconButton", Palette.DISABLED_TEXT)
	_button_focus("IconButton")


func _switch() -> void:
	for state in ["on", "off"]:
		for disabled in [false, true]:
			var icon_name := ("checked" if state == "on" else "unchecked") + ("_disabled" if disabled else "")
			var texture := _saved_texture(ThemeTextures.switch_track(state == "on", disabled), "switch_" + icon_name)
			theme.set_icon(icon_name, "CheckButton", texture)
	theme.set_constant("h_separation", "CheckButton", 10)


func _choice_tile_plate(fill: Color, border: Color) -> StyleBoxFlat:
	var plate := _style_box(fill, border, 2, 10, [8, 6, 8, 9])
	plate.border_width_bottom = 5
	return plate


## Normal, ready (gold glow), declined (faded by the widget) and unavailable (dashed border from a texture).
func _choice_tiles() -> void:
	for tile in ["ChoiceTile", "ChoiceTileReady", "ChoiceTileDeclined", "ChoiceTileUnavailable"]:
		_variation(tile, "Button")
		_button_colors(tile, Palette.INK)
		_button_focus(tile)
		theme.set_color("font_disabled_color", tile, Palette.INK)
	for tile in ["ChoiceTile", "ChoiceTileDeclined"]:
		for state in ["normal", "pressed", "hover_pressed", "disabled"]:
			theme.set_stylebox(state, tile, _choice_tile_plate(Palette.PAPER_LIGHT, Palette.WELL_BORDER))
		theme.set_stylebox("hover", tile, _choice_tile_plate(Palette.PAPER_LIGHT, Palette.BRASS))
	var ready := _choice_tile_plate(Palette.GLOW_FILL, Palette.BRASS_DARK)
	ready.shadow_color = Palette.GLOW
	ready.shadow_size = 12
	var dash_margin := ThemeTextures.DASH_MARGIN
	var dashed := _nine_patch(_saved_texture(ThemeTextures.dashed_tile(), "dashed_tile"), [dash_margin, dash_margin, dash_margin, dash_margin], [8, 6, 8, 9])
	dashed.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
	dashed.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		theme.set_stylebox(state, "ChoiceTileReady", ready)
		theme.set_stylebox(state, "ChoiceTileUnavailable", dashed)


## Rank (1st to 4th) and trade answer pills of the status cards: one variation per state, text in ink.
func _badges() -> void:
	for pill in Palette.PILL_COLORS:
		_variation(pill, "PanelContainer")
		theme.set_stylebox("panel", pill, _style_box(Palette.PILL_COLORS[pill], Palette.INK, 1, 9, [6, 0, 6, 0]))
	for badge in [["RateBadge", Palette.RATE_GREY, Palette.WALNUT], ["PortBadge", Palette.PORT_TEAL, Color.WHITE]]:
		_label_variation(badge[0], bold, 12, badge[2])
		theme.set_stylebox("normal", badge[0], _style_box(badge[1], badge[1], 0, 9, [7, 1, 7, 1]))


## The lobby browser table: zebra rows, a hover and an open row with a brass edge, status words and a slim scroll bar.
func _lobby_table() -> void:
	var rows := {"LobbyRow": [Palette.PAPER_LIGHT, Palette.PAPER_LIGHT], "LobbyRowAlt": [Palette.WELL_FAINT, Palette.WELL_FAINT],
		"LobbyRowHover": [Palette.CARD_STOCK, Palette.BRASS], "LobbyRowOpen": [Palette.PAPER_LIGHT, Palette.BRASS_DARK]}
	for row: String in rows:
		_variation(row, "PanelContainer")
		theme.set_stylebox("panel", row, _style_box(rows[row][0], rows[row][1], 2, 8, [16, 8, 16, 8]))
	_label_variation("RowStatusOpen", bold, 16, Palette.ANSWER_YES_TEXT)
	_label_variation("RowStatusBusy", regular, 16, Palette.WELL_MUTED)
	# Bitter for the counts: the Atkinson zero is slashed and reads as a letter in a short number.
	_label_variation("RowNumber", bitter_semibold, 16, Palette.INK)
	_variation("WellScrollBar", "VScrollBar")
	theme.set_stylebox("scroll", "WellScrollBar", _style_box(Palette.WELL_FAINT, Palette.WELL_FAINT, 0, 4, [4, 0, 4, 0]))
	for state in ["grabber", "grabber_highlight", "grabber_pressed"]:
		var grabber := Palette.BRASS_DARK if state == "grabber_pressed" else (Palette.BRASS if state == "grabber_highlight" else Palette.BRASS_LOW)
		theme.set_stylebox(state, "WellScrollBar", _style_box(grabber, grabber, 0, 4, [4, 0, 4, 0]))
