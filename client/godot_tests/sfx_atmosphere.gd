extends SceneTree
## Runs inside a copy of the game project with its `Sfx` and `Atmosphere` autoloads: every hook has a loadable
## file and every sound file is a hook, the same hook twice within the duplicate window plays once, and the moods
## switch headless without errors.
## Usage: godot --headless --path <copy of client/godot> -s sfx_atmosphere.gd

const AUDIO_DIRECTORY := "res://audio"


func _initialize() -> void:
	# The autoloads enter the tree before their `_ready` has run.
	_run.call_deferred()


func _run() -> void:
	var failures := _check_files()
	failures.append_array(_check_dedupe())
	failures.append_array(_check_trade_cues())
	failures.append_array(_check_moods())
	# Playbacks still running at quit are reported as leaked resources; both sounds are far shorter.
	await create_timer(0.5).timeout
	if failures.is_empty():
		SiTestSupport.finish(self, 0, "SFX_ATMOSPHERE_OK")
		return
	SiTestSupport.finish(self, 1, "SFX_ATMOSPHERE_FAILED %s" % ", ".join(failures))


func _check_files() -> PackedStringArray:
	var failures: PackedStringArray = []
	var hooks: Array[StringName] = root.get_node("Sfx").HOOKS
	for hook in hooks:
		if root.get_node("Sfx").variant_paths(hook).is_empty():
			failures.append("hook %s has no file" % hook)
	var sources := FileAccess.get_file_as_string("%s/SOURCES.md" % AUDIO_DIRECTORY)
	for file in _audio_files(AUDIO_DIRECTORY):
		var stem := file.get_basename().trim_prefix("%s/" % AUDIO_DIRECTORY)
		if not _belongs_to_a_hook(stem, hooks) and not stem.contains("/"):
			failures.append("%s is no hook" % file)
		if not sources.contains("| %s |" % stem):
			failures.append("%s is not listed in SOURCES.md" % file)
	if not sources.contains("CC0") or DirAccess.get_files_at("%s/licenses" % AUDIO_DIRECTORY).is_empty():
		failures.append("SOURCES.md names no licence or licenses/ is empty")
	failures.append_array(_check_cue_names_in_code(hooks))
	return failures


## Every `.ogg` under `directory`, as `res://` paths.
func _audio_files(directory: String) -> PackedStringArray:
	var files: PackedStringArray = []
	for file in DirAccess.get_files_at(directory):
		if file.ends_with(".ogg"):
			files.append("%s/%s" % [directory, file])
	for sub in DirAccess.get_directories_at(directory):
		files.append_array(_audio_files("%s/%s" % [directory, sub]))
	return files


## `sfx_card_land_3` belongs to the hook `sfx_card_land`; an exact hook name wins.
func _belongs_to_a_hook(stem: String, hooks: Array[StringName]) -> bool:
	if hooks.has(StringName(stem)):
		return true
	var tail := stem.rsplit("_", true, 1)
	return tail.size() == 2 and tail[1].is_valid_int() and hooks.has(StringName(tail[0]))


## Every `sfx_...` name in a script is a hook (so a typo or a forgotten file fails here, not silently in play).
func _check_cue_names_in_code(hooks: Array[StringName]) -> PackedStringArray:
	var failures: PackedStringArray = []
	var pattern := RegEx.create_from_string("&\"(sfx_[a-z_0-9]+)\"")
	for path in _script_files("res://scripts"):
		for found in pattern.search_all(FileAccess.get_file_as_string(path)):
			var name := StringName(found.get_string(1))
			if not hooks.has(name) and not name.ends_with("_"):
				failures.append("%s names the unknown cue %s" % [path, name])
	return failures


func _script_files(directory: String) -> PackedStringArray:
	var files: PackedStringArray = []
	for file in DirAccess.get_files_at(directory):
		if file.ends_with(".gd"):
			files.append("%s/%s" % [directory, file])
	for sub in DirAccess.get_directories_at(directory):
		files.append_array(_script_files("%s/%s" % [directory, sub]))
	return files


func _check_dedupe() -> PackedStringArray:
	var sfx := root.get_node("Sfx")
	var failures: PackedStringArray = []
	if not sfx.play(&"sfx_ui_click"):
		failures.append("first play was dropped")
	if sfx.play(&"sfx_ui_click"):
		failures.append("repeat within the window played")
	if not sfx.play(&"sfx_ui_hover"):
		failures.append("another hook was dropped")
	if sfx.play(&"sfx_no_such_hook"):
		failures.append("unknown hook played")
	if not sfx.play(&"sfx_card_land"):
		failures.append("first card landing was dropped")
	if sfx.play(&"sfx_card_land"):
		failures.append("card landing inside its rate limit played")
	if root.get_node("Sfx").CUES[&"sfx_card_land"]["window"] < 110:
		failures.append("card landing rate limit is under 110 ms")
	OS.delay_msec(120)
	if not sfx.play(&"sfx_card_land"):
		failures.append("card landing after its rate limit was dropped")
	if sfx.variant_paths(&"sfx_card_land").size() < 3:
		failures.append("card landing has fewer than 3 variants")
	return failures


## Bots trade all game: every trade cue is rate limited to one per 1.5 s and short (ticks 250 ms, the completion 500 ms).
func _check_trade_cues() -> PackedStringArray:
	var failures: PackedStringArray = []
	var sfx := root.get_node("Sfx")
	for hook: StringName in [&"sfx_trade_offer", &"sfx_trade_sent", &"sfx_trade_reject", &"sfx_trade_cancel", &"sfx_trade_done", &"sfx_trade_bank"]:
		if sfx.CUES.get(hook, {}).get("window", 0) < 1500:
			failures.append("%s is limited to less than one play per 1.5 s" % hook)
		var longest := 0.5 if hook == &"sfx_trade_done" else 0.25
		for path in sfx.variant_paths(hook):
			if (load(path) as AudioStream).get_length() > longest:
				failures.append("%s is longer than %d ms" % [path, int(longest * 1000)])
	return failures


func _check_moods() -> PackedStringArray:
	var atmosphere := root.get_node("Atmosphere")
	var failures: PackedStringArray = []
	for mood: StringName in [&"menu", &"table", &"silent"]:
		atmosphere.set_mood(mood)
		if atmosphere.mood != mood:
			failures.append("mood %s not set" % mood)
	return failures
