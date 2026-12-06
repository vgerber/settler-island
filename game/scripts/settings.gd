extends Node
## Player settings in user://settings.cfg next to session.cfg: animation speed, skipping while unfocused and
## the sound volumes. Volumes go to the AudioServer buses "Master", "Sfx", "Ambience" and "Music"; a missing bus is skipped.
## On the web `user://` lives in the browser's IndexedDB, so the file persists there too.

signal changed

enum AnimationSpeed { OFF, FAST, NORMAL, RELAXED }

const PATH := "user://settings.cfg"
const SPEED_NAMES := ["Off", "Fast", "Normal", "Relaxed"]
## Tween speed multiplier per `AnimationSpeed`; 0 means every beat commits at once.
const SPEED_FACTORS := [0.0, 2.0, 1.0, 0.75]
const GRAPHICS_NAMES := ["Standard", "High"]
const TILE_STYLE_NAMES := ["Detailed", "Flat"]
## Godot reads this file from the executable's directory at start-up; it can switch the renderer.
const OVERRIDE_FILE := "override.cfg"
const BUSES := {"master_volume": "Master", "sfx_volume": "Sfx", "ambience_volume": "Ambience", "music_volume": "Music"}

var animation_speed := AnimationSpeed.NORMAL
var skip_when_unfocused := true
var sound_enabled := true
## Scales every other volume; the default leaves headroom so the sliders below can stay where they sound balanced.
var master_volume := 0.7
var sfx_volume := 0.8
var ambience_volume := 0.4
var music_volume := 0.5
## Answer every trade offer addressed to the own seat with a refusal, so nobody can spam it with offers.
var auto_decline_trades := false
## `GRAPHICS_NAMES` entry; `High` runs Forward+ after a restart and is not offered on the web.
var graphics_quality := "Standard"
## `TILE_STYLE_NAMES` entry; Flat shows every land tile as a plain slab with a flat icon, so nothing hides a piece.
var tile_style := "Detailed"


func _ready() -> void:
	_load()
	apply_volumes()


func flat_tiles() -> bool:
	return tile_style == "Flat"


func speed_factor() -> float:
	return SPEED_FACTORS[animation_speed]


## Sets one of the properties above by name, applies it and saves.
func update(key: String, value: Variant) -> void:
	set(key, value)
	if key == "graphics_quality":
		write_renderer_override()
	apply_volumes()
	_save()
	changed.emit()


## Path of `override.cfg` beside the executable, or empty when there is none (web, editor runs).
static func override_path() -> String:
	if OS.has_feature("web") or OS.has_feature("editor"):
		return ""
	return OS.get_executable_path().get_base_dir().path_join(OVERRIDE_FILE)


## High writes the Forward+ renderer into `override.cfg`, Standard removes the file again. Returns false when
## the directory is not writable; the `--rendering-method forward_plus` flag works then (game/README.md).
func write_renderer_override(path: String = override_path()) -> bool:
	if path.is_empty():
		return false
	if graphics_quality != "High":
		if FileAccess.file_exists(path):
			return DirAccess.remove_absolute(path) == OK
		return true
	var file := ConfigFile.new()
	file.set_value("rendering", "renderer/rendering_method", "forward_plus")
	var error := file.save(path)
	if error != OK:
		push_warning("Settings: could not write %s (error %d); start with --rendering-method forward_plus" % [path, error])
	return error == OK


func apply_volumes() -> void:
	for key: String in BUSES:
		var bus := AudioServer.get_bus_index(BUSES[key])
		if bus < 0:
			continue
		var volume: float = get(key)
		AudioServer.set_bus_mute(bus, not sound_enabled or volume <= 0.0)
		AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(volume, 0.0001)))


func _load() -> void:
	var file := ConfigFile.new()
	if file.load(PATH) != OK:
		return
	var stored := int(file.get_value("feedback", "animation_speed", animation_speed))
	animation_speed = clampi(stored, 0, SPEED_NAMES.size() - 1) as AnimationSpeed
	skip_when_unfocused = bool(file.get_value("feedback", "skip_when_unfocused", skip_when_unfocused))
	var quality := str(file.get_value("table", "graphics_quality", graphics_quality))
	graphics_quality = quality if GRAPHICS_NAMES.has(quality) else "Standard"
	var style := str(file.get_value("table", "tile_style", tile_style))
	tile_style = style if TILE_STYLE_NAMES.has(style) else "Detailed"
	auto_decline_trades = bool(file.get_value("table", "auto_decline_trades", auto_decline_trades))
	sound_enabled = bool(file.get_value("sound", "sound_enabled", sound_enabled))
	# Files saved before the master volume existed stored the old default of music off; those get the music back.
	var before_master := not file.has_section_key("sound", "master_volume")
	for key: String in BUSES:
		if before_master and key == "music_volume":
			continue
		set(key, clampf(float(file.get_value("sound", key, get(key))), 0.0, 1.0))


func _save() -> void:
	var file := ConfigFile.new()
	file.set_value("feedback", "animation_speed", int(animation_speed))
	file.set_value("feedback", "skip_when_unfocused", skip_when_unfocused)
	file.set_value("table", "graphics_quality", graphics_quality)
	file.set_value("table", "tile_style", tile_style)
	file.set_value("table", "auto_decline_trades", auto_decline_trades)
	file.set_value("sound", "sound_enabled", sound_enabled)
	for key: String in BUSES:
		file.set_value("sound", key, get(key))
	var error := file.save(PATH)
	if error != OK:
		push_warning("Settings: could not save %s (error %d)" % [PATH, error])
