extends SceneTree
## Writes the game's 3D palette for the Blender helpers (`tools/blender/clay_style.py`) after a colour changed:
## godot --headless --path client/godot -s tools/export_palette.gd


func _init() -> void:
	var file := FileAccess.open(PaletteExport.PATH, FileAccess.WRITE)
	if file == null:
		push_error("cannot write %s: %s" % [PaletteExport.PATH, error_string(FileAccess.get_open_error())])
		quit(1)
		return
	file.store_string(PaletteExport.json())
	print("wrote ", PaletteExport.PATH)
	quit()
