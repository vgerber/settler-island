class_name PaletteExport
extends RefCounted
## The colours the 3D art uses, as `tools/blender/palette.json`, so Blender authors paint with the game's palette.
## `tools/export_palette.gd` writes the file; the clay kit test fails when the committed file differs from `json()`.

const PATH := "res://tools/blender/palette.json"
## `Palette` colours the board art uses; they are written muted, as `ClayPalette.mute` turns them in the game.
const GAME_COLORS: Array[String] = [
	"SAND", "PIER", "PIER_TIE", "CHIP_RIM", "CREAM_MUTED", "CARD_STOCK", "INK", "OUTLINE", "KEYLINE", "HOT_NUMBER",
	"LOG_CUT", "ROBBER", "DESERT", "DESERT_PATTERN", "FLEECE", "PINE_LIGHT", "DESERT_ROCK", "SEA", "WAVE", "TABLE",
	"PEAK_SNOW",
]


static func data() -> Dictionary:
	return {
		"saturation": ClayPalette.SATURATION,
		"facet_shades": HexSlabArt.FACET_SHADES,
		"terrain": _terrain(),
		"clay": _clay(),
		"game": _game(),
		"seat": _seats(),
	}


static func json() -> String:
	return JSON.stringify(data(), "\t", true) + "\n"


static func _terrain() -> Dictionary:
	var result := {}
	for terrain in HexSlabArt.terrains():
		result[terrain] = _hex(ClayPalette.mute(HexSlabArt.terrain_color(terrain)))
	return result


## Every `ClayPalette` colour constant as is: they are clay colours already.
static func _clay() -> Dictionary:
	var result := {}
	var script: GDScript = ClayPalette
	var constants := script.get_script_constant_map()
	for name: String in constants:
		if constants[name] is Color:
			result[name] = _hex(constants[name])
	return result


static func _game() -> Dictionary:
	var result := {}
	var script: GDScript = Palette
	var constants := script.get_script_constant_map()
	for name in GAME_COLORS:
		result[name] = _hex(ClayPalette.mute(constants[name]))
	return result


static func _seats() -> Dictionary:
	var result := {}
	for seat_index in Palette.SEAT_COLORS.size():
		result[str(seat_index)] = _hex(ClayPalette.seat(seat_index))
	return result


static func _hex(color: Color) -> String:
	return color.to_html(false)
