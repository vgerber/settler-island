class_name ChoiceTile
extends Button
## A partner or option of a choice row ("Trade with"): avatar disc, name and a state line. The state decides the
## theme variation and the badge: ready glows with a hint above, declined fades, unavailable is dashed and grey.

enum State { NORMAL, READY, WAITING, DECLINED, UNAVAILABLE }

const SIZE := Vector2(170.0, 58.0)
const FADED := 0.55

var avatar := AvatarDisc.new()
var _name_label := HudUi.label("", &"TileName")
var _line_label := HudUi.label("", &"TileLine")
var _hint_label := HudUi.label("", &"HintTag")
var _row := HudUi.hbox(UiSpacing.SPACE_S)
var _builds_next := BuildsNextTag.new()


func _init() -> void:
	custom_minimum_size = SIZE
	focus_mode = Control.FOCUS_NONE
	UiSounds.attach(self)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", UiSpacing.SPACE_S)
	margin.add_theme_constant_override("margin_right", UiSpacing.SPACE_S)
	margin.add_theme_constant_override("margin_bottom", UiSpacing.SPACE_XS)
	add_child(margin)
	_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(_row)
	avatar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_row.add_child(avatar)
	var texts := HudUi.vbox(0)
	texts.alignment = BoxContainer.ALIGNMENT_CENTER
	texts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.add_child(_name_label)
	texts.add_child(_line_label)
	_row.add_child(texts)
	_hint_label.visible = false
	_hint_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_hint_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hint_label.offset_top = -UiSpacing.SPACE_XS
	_hint_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hint_label)
	_builds_next.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_builds_next.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_builds_next.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_builds_next.offset_top = -UiSpacing.SPACE_XS
	_builds_next.offset_right = -UiSpacing.SPACE_S
	_builds_next.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_builds_next)


## An action inside the tile at the right (a lobby seat's "Remove bot"), so every tile keeps one width.
func add_trailing(action: Control) -> void:
	action.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_row.add_child(action)


## The brass "builds next" tag on the top edge, for the partner of the seat on the move.
func mark_builds_next(builds_next: bool) -> void:
	_builds_next.visible = builds_next


## `line` is the state line under the name; `hint` only shows while the tile is ready.
func show_state(state: State, title: String, line: String, hint := "") -> void:
	_name_label.text = title
	_line_label.text = line
	_hint_label.text = hint
	_hint_label.visible = state == State.READY and not hint.is_empty()
	theme_type_variation = _variation(state)
	_line_label.theme_type_variation = _line_variation(state)
	avatar.badge = _badge(state)
	modulate.a = FADED if state == State.DECLINED or state == State.UNAVAILABLE else 1.0


static func _variation(state: State) -> StringName:
	match state:
		State.READY:
			return &"ChoiceTileReady"
		State.DECLINED:
			return &"ChoiceTileDeclined"
		State.UNAVAILABLE:
			return &"ChoiceTileUnavailable"
	return &"ChoiceTile"


static func _line_variation(state: State) -> StringName:
	match state:
		State.READY:
			return &"TileLineYes"
		State.DECLINED:
			return &"TileLineNo"
	return &"TileLine"


static func _badge(state: State) -> AvatarDisc.Badge:
	match state:
		State.READY:
			return AvatarDisc.Badge.ACCEPTED
		State.WAITING:
			return AvatarDisc.Badge.WAITING
		State.DECLINED:
			return AvatarDisc.Badge.DECLINED
	return AvatarDisc.Badge.NONE
