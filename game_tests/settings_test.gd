extends SceneTree
## Runs inside a copy of the game project: `Settings` keeps the graphics quality across a
## restart, falls back to Standard for unknown stored values, ignores a stored `board_view` of the removed 2D table, and writes or removes the renderer override.
## Usage: godot --headless --path <copy of game> -s settings_test.gd

const SettingsScript := preload("res://scripts/settings.gd")

var _failures: PackedStringArray = []


func _initialize() -> void:
	_check_stored_values()
	_check_override()
	_check_volumes()
	SiTestSupport.finish(self, 0 if _failures.is_empty() else 1, "SETTINGS_OK" if _failures.is_empty() else "SETTINGS_FAILED " + "; ".join(_failures))


func _check_stored_values() -> void:
	DirAccess.remove_absolute(SettingsScript.PATH)
	var fresh := SettingsScript.new()
	fresh._ready()
	_expect(not fresh.auto_decline_trades, "auto-decline is off by default")
	_expect(fresh.tile_style == "Detailed" and not fresh.flat_tiles(), "tiles are detailed by default")
	fresh.free()
	var file := ConfigFile.new()
	file.set_value("table", "board_view", "2d")
	file.set_value("table", "graphics_quality", "Ultra")
	file.set_value("table", "tile_style", "Pyramid")
	file.save(SettingsScript.PATH)
	var settings := SettingsScript.new()
	settings._ready()
	_expect(settings.get("board_view") == null, "a stored board view is ignored")
	_expect(settings.graphics_quality == "Standard", "unknown quality falls back to Standard, got %s" % settings.graphics_quality)
	_expect(settings.tile_style == "Detailed", "unknown tile style falls back to Detailed")
	settings.update("graphics_quality", "High")
	settings.update("tile_style", "Flat")
	settings.update("auto_decline_trades", true)
	var again := SettingsScript.new()
	again._ready()
	_expect(again.graphics_quality == "High", "the graphics quality survives a reload")
	_expect(again.auto_decline_trades, "auto-decline survives a reload")
	_expect(again.flat_tiles(), "the flat tile style survives a reload")

	DirAccess.remove_absolute(SettingsScript.PATH)
	settings.free()
	again.free()


## The master volume scales every bus and survives a reload; music plays by default, also for a settings file
## saved before the master volume existed (those kept the old default of music off).
func _check_volumes() -> void:
	DirAccess.remove_absolute(SettingsScript.PATH)
	var fresh := SettingsScript.new()
	fresh._ready()
	_expect(fresh.music_volume > 0.0, "music plays by default")
	_expect(fresh.master_volume > 0.0 and fresh.master_volume < 1.0, "the master volume leaves headroom by default")
	fresh.free()
	var old := ConfigFile.new()
	old.set_value("sound", "sound_enabled", true)
	old.set_value("sound", "sfx_volume", 0.5)
	old.set_value("sound", "music_volume", 0.0)
	old.save(SettingsScript.PATH)
	var migrated := SettingsScript.new()
	migrated._ready()
	_expect(migrated.music_volume > 0.0, "a file from before the master volume gets the music back")
	_expect(is_equal_approx(migrated.sfx_volume, 0.5), "the stored effects volume stays")
	migrated.update("master_volume", 0.3)
	migrated.update("music_volume", 0.0)
	var master := AudioServer.get_bus_index(&"Master")
	_expect(is_equal_approx(AudioServer.get_bus_volume_db(master), linear_to_db(0.3)), "the master volume drives the Master bus")
	var again := SettingsScript.new()
	again._ready()
	_expect(is_equal_approx(again.master_volume, 0.3), "the master volume survives a reload")
	_expect(is_zero_approx(again.music_volume), "music turned down on purpose stays down")
	DirAccess.remove_absolute(SettingsScript.PATH)
	migrated.free()
	again.free()


func _check_override() -> void:
	var path := "user://override_test.cfg"
	var settings := SettingsScript.new()
	settings.graphics_quality = "High"
	_expect(settings.write_renderer_override(path), "High writes the override")
	var file := ConfigFile.new()
	file.load(path)
	_expect(file.get_value("rendering", "renderer/rendering_method", "") == "forward_plus", "High asks for forward_plus")
	settings.graphics_quality = "Standard"
	_expect(settings.write_renderer_override(path) and not FileAccess.file_exists(path), "Standard removes the override")
	_expect(settings.write_renderer_override(path), "Standard without a file is fine")
	_expect(not settings.write_renderer_override(""), "no executable directory means no override")
	settings.free()


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
