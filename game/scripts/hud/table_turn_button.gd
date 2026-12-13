class_name TableTurnButton
extends Button
## Roll dice while a roll is due, else End turn, each only when legal: the plum button that stands next to the dice
## tray of the 3D table. The keys (Space, Enter) are the HUD's. Reads only the `EventPlayer`.

const GAP := float(UiSpacing.GAP)
## Rolling is the move to find first, so its button is larger than End turn.
const ROLL_SIZE := UiSpacing.BUTTON_ROLL_SIZE
const END_SIZE := UiSpacing.BUTTON_SIZE
## "End build turn" with its clock is the longest text.
const BUILD_END_SIZE := UiSpacing.BUTTON_WIDE_SIZE
const ROLL_FONT := 22

var _player: EventPlayer = null
var _legal: HudLegal = null
var _script: Script = null
## The whole second last ticked, so the tick sounds once per second.
var _ticked_second := -1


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


func _process(_delta: float) -> void:
	_show_clock()


func refresh() -> void:
	_script = _action()
	visible = _script != null
	var rolling := _script == SiActionRollDice
	icon = HudGlyphs.dice() if rolling else null
	custom_minimum_size = ROLL_SIZE if rolling else (BUILD_END_SIZE if _building() else END_SIZE)
	if rolling:
		add_theme_font_size_override("font_size", ROLL_FONT)
	else:
		remove_theme_font_size_override("font_size")
	tooltip_text = "Space" if rolling else "Enter"
	reset_size()
	_show_clock()


## Counts the own turn clock down on the button; a soft tick marks each of the last seconds.
func _show_clock() -> void:
	var clocks := _player.clocks() if _player != null else null
	var remaining := clocks.remaining_ms(_player.seat) if clocks != null else -1
	var own_turn := remaining >= 0 and clocks.kind_of(_player.seat) == SiClockKind.TURN
	var base := "Roll dice" if _script == SiActionRollDice else _end_text()
	text = "%s  %s" % [base, TurnClocks.format(remaining)] if own_turn else base
	theme_type_variation = &"DangerButton" if own_turn and clocks.is_urgent(_player.seat) else &"PrimaryButton"
	if own_turn and remaining <= TurnClocks.TICK_MS:
		_tick(remaining)
	else:
		_ticked_second = -1


func _end_text() -> String:
	return "End build turn" if _building() else "End turn"


func _building() -> bool:
	return _player != null and _player.shown_view != null and _player.shown_view.partner_turn


func _tick(remaining: int) -> void:
	var second := ceili(remaining / 1000.0)
	if second == _ticked_second or second == 0:
		return
	_ticked_second = second
	UiSounds.play(&"sfx_status_tick")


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
