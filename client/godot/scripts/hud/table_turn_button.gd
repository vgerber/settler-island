class_name TableTurnButton
extends Button
## Roll dice while a roll is due, else End turn, each only when legal: the plum button that stands next to the dice
## tray of the 3D table. The keys (Space, Enter) are the HUD's. Reads only the `EventPlayer`.

const GAP := 10.0
## Rolling is the move to find first, so its button is larger than End turn.
const ROLL_SIZE := Vector2(170.0, 54.0)
const END_SIZE := Vector2(120.0, 40.0)
const ROLL_FONT := 22

var _player: EventPlayer = null
var _legal: HudLegal = null
var _script: Script = null


func _init() -> void:
	name = &"TurnButton"
	theme_type_variation = &"PrimaryButton"
	focus_mode = Control.FOCUS_NONE
	custom_minimum_size = END_SIZE
	visible = false
	pressed.connect(_on_pressed)
	UiSounds.attach(self)


func bind(event_player: EventPlayer) -> void:
	_player = event_player
	_legal = HudLegal.new(_player)
	_player.committed.connect(refresh)
	refresh()


func refresh() -> void:
	_script = _action()
	visible = _script != null
	var rolling := _script == SiActionRollDice
	text = "Roll dice" if rolling else "End turn"
	icon = HudGlyphs.dice() if rolling else null
	custom_minimum_size = ROLL_SIZE if rolling else END_SIZE
	if rolling:
		add_theme_font_size_override("font_size", ROLL_FONT)
	else:
		remove_theme_font_size_override("font_size")
	tooltip_text = "Space" if rolling else "Enter"
	reset_size()


## Stands the button under the tray, centred on `tray_pixel` (the tray's front edge on screen).
func dock(tray_pixel: Vector2) -> void:
	if is_finite(tray_pixel.x) and is_finite(tray_pixel.y):
		position = (tray_pixel + Vector2(-size.x / 2.0, GAP)).round()


func _action() -> Script:
	if _legal.has(SiActionRollDice):
		return SiActionRollDice
	return SiActionEndTurn if _legal.has(SiActionEndTurn) else null


func _on_pressed() -> void:
	var matching := _player.legal_of(_script)
	if not matching.is_empty():
		_player.act(matching[0])
