extends Node
## Autoload `Sfx`: plays a sound effect by hook name from `res://audio/<hook>.ogg`. Callers only name the hook, so a
## missing file never breaks gameplay. A hook may have variants (`<hook>.ogg`, `<hook>_1.ogg` ... `<hook>_9.ogg`); one
## is picked at random, never the same twice in a row.

const BUS := &"Sfx"
const POOL_SIZE := 6
const DUPLICATE_WINDOW_MILLISECONDS := 80
const PITCH_SPREAD := 0.05
const MAX_VARIANTS := 9
## Per-hook overrides of `window` (minimum milliseconds between two plays, so a burst of cards is not machine-gunned),
## `pitch` (spread around 1.0) and `volume_db`; hooks not listed use the defaults above.
const CUES := {
	&"sfx_card_land": {"window": 110, "pitch": 0.03, "volume_db": 0.0},
	&"sfx_ui_hover": {"window": 120, "pitch": 0.06, "volume_db": -12.0},
	&"sfx_status_tick": {"window": 150, "volume_db": -10.0},
	# Bots trade all game: at most one of each trade cue per 1.5 s so a run of offers and answers is not a rattle.
	&"sfx_trade_offer": {"window": 1500, "pitch": 0.03},
	&"sfx_trade_sent": {"window": 1500, "pitch": 0.03},
	&"sfx_trade_reject": {"window": 1500, "pitch": 0.03},
	&"sfx_trade_cancel": {"window": 1500, "pitch": 0.03},
	&"sfx_trade_done": {"window": 1500, "pitch": 0.03},
	&"sfx_trade_bank": {"window": 1500, "pitch": 0.03},
}
## The hooks of `doc/design/feedback.md`; each has a file in `res://audio`.
const HOOKS: Array[StringName] = [
	&"sfx_place_settlement", &"sfx_place_road", &"sfx_build_city", &"sfx_dice_shake", &"sfx_dice_land",
	&"sfx_roll_seven", &"sfx_card_gain", &"sfx_pay", &"sfx_discard", &"sfx_robber_move", &"sfx_steal",
	&"sfx_stolen_from_me", &"sfx_trade_bank", &"sfx_trade_offer", &"sfx_trade_reject",
	&"sfx_trade_done", &"sfx_trade_cancel", &"sfx_dev_buy", &"sfx_dev_play_knight",
	&"sfx_dev_play_road_building", &"sfx_dev_play_year_of_plenty", &"sfx_dev_play_monopoly",
	&"sfx_dev_play_victory_point", &"sfx_monopoly", &"sfx_dev_gain", &"sfx_award_road", &"sfx_award_army",
	&"sfx_turn_start", &"sfx_attention", &"sfx_error", &"sfx_victory", &"sfx_game_over", &"sfx_ui_click",
	&"sfx_ui_hover", &"sfx_ui_disabled", &"sfx_status_tick", &"sfx_card_land", &"sfx_card_flip",
	&"sfx_robber_lift", &"sfx_trade_sent", &"sfx_award_gain", &"sfx_award_loss", &"sfx_win_fanfare",
	&"sfx_lose_sting",
]

var _streams: Dictionary[StringName, Array] = {}
var _last_variant: Dictionary[StringName, int] = {}
var _last_played_milliseconds: Dictionary[StringName, int] = {}
var _warned: Dictionary[StringName, bool] = {}
var _players: Array[AudioStreamPlayer] = []
var _next_player := 0
## Headless runs have no audio output, and playbacks still running at quit are reported as leaks.
var _silent := DisplayServer.get_name() == "headless"


func _ready() -> void:
	for _index in POOL_SIZE:
		var player := AudioStreamPlayer.new()
		player.bus = BUS
		add_child(player)
		_players.append(player)
	for hook in HOOKS:
		_load(hook)


func _exit_tree() -> void:
	# Streams still held at quit are reported as leaked resources.
	for player in _players:
		player.stop()
		player.stream = null
	_streams.clear()


## Starts the sound of `hook`, `volume_offset_db` quieter or louder than its cue; false when it is unknown, missing or a
## repeat within the duplicate window.
func play(hook: StringName, volume_offset_db := 0.0) -> bool:
	var variants := _variants_of(hook)
	if variants.is_empty():
		return false
	var cue: Dictionary = CUES.get(hook, {})
	var window: int = cue.get("window", DUPLICATE_WINDOW_MILLISECONDS)
	var now := Time.get_ticks_msec()
	if now - _last_played_milliseconds.get(hook, -window) < window:
		return false
	_last_played_milliseconds[hook] = now
	var player := _free_player()
	player.stream = variants[_pick_variant(hook, variants.size())]
	var spread: float = cue.get("pitch", PITCH_SPREAD)
	player.pitch_scale = randf_range(1.0 - spread, 1.0 + spread)
	player.volume_db = cue.get("volume_db", 0.0) + volume_offset_db
	if not _silent:
		player.play()
	return true


func _variants_of(hook: StringName) -> Array:
	if not _streams.has(hook) and not _warned.has(hook):
		_load(hook)
	return _streams.get(hook, [])


func _pick_variant(hook: StringName, count: int) -> int:
	var index := randi_range(0, count - 1)
	if count > 1 and index == _last_variant.get(hook, -1):
		index = (index + 1) % count
	_last_variant[hook] = index
	return index


func _load(hook: StringName) -> void:
	var variants: Array = []
	for path in variant_paths(hook):
		variants.append(load(path))
	if not variants.is_empty():
		_streams[hook] = variants
		return
	_warned[hook] = true
	push_warning("Sfx: no sound file for hook %s" % hook)


## The files of a hook that exist: `<hook>.ogg` and `<hook>_1.ogg` to `<hook>_9.ogg`.
static func variant_paths(hook: StringName) -> PackedStringArray:
	var paths: PackedStringArray = []
	var candidates: PackedStringArray = ["res://audio/%s.ogg" % hook]
	for number in range(1, MAX_VARIANTS + 1):
		candidates.append("res://audio/%s_%d.ogg" % [hook, number])
	for path in candidates:
		if ResourceLoader.exists(path):
			paths.append(path)
	return paths


## An idle player, else the next one in turn so a burst replaces the oldest sound.
func _free_player() -> AudioStreamPlayer:
	for player in _players:
		if not player.playing:
			return player
	_next_player = (_next_player + 1) % POOL_SIZE
	return _players[_next_player]
