extends SceneTree
## A frame sequence of the opening deal on a fresh setup board, one PNG every `STEP` seconds (frame_000.png ...).
## Needs a window.
## Usage: godot --path client/godot --resolution 1600x900 --position 2760,200 -s tools/deal_screenshots.gd -- <fixtures.json> <output dir>

const STEP := 0.25
const SLOT := Vector2(1260.0, 676.0)

var _begun := false


func _process(_delta: float) -> bool:
	if _begun:
		return false
	_begun = true
	_run()
	return false


func _run() -> void:
	var arguments := OS.get_cmdline_user_args()
	DirAccess.make_dir_recursive_absolute(arguments[1])
	root.size = Vector2i(1600, 900)
	var fixtures: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(arguments[0]))
	var board := Board3D.new()
	root.add_child(board)
	board.size = SLOT
	var player := EventPlayer.new()
	board.add_child(player)
	player.bind(GameState.new(SiClient.new(), SiServerMessage.from_dict(fixtures["setup"]) as SiServerMessageGameStarted))
	board.bind(player)
	await create_timer(0.3).timeout
	for frame in int((DealMotion.DURATION + 1.0) / STEP):
		root.get_texture().get_image().save_png("%s/frame_%03d.png" % [arguments[1], frame])
		await create_timer(STEP).timeout
	quit(0)
