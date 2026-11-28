extends SceneTree
## Renders the player status column over a table-coloured background in three states (own turn with awards, a bot
## thinking with an away player, an open trade) and saves one PNG each, for judging the look at the window size.
## Needs a window. Quits by itself.
## Usage: godot --path client/godot --resolution 1600x900 --position 200,200 -s tools/status_cards_preview.gd -- <fixtures.json> <output directory> [suffix]

const SETTLE_FRAMES := 6

var _fixtures: Dictionary = {}
var _output_directory := ""
var _suffix := ""
var _steps: Array[Callable] = []
var _client: SiClient = null
var _name := ""
var _frames_left := -1


func _init() -> void:
	var arguments := OS.get_cmdline_user_args()
	if arguments.size() < 2:
		push_error("usage: -s tools/status_cards_preview.gd -- <fixtures.json> <output directory> [suffix]")
		quit(1)
		return
	_fixtures = JSON.parse_string(FileAccess.get_file_as_string(arguments[0]))
	_output_directory = arguments[1]
	_suffix = arguments[2] if arguments.size() > 2 else ""
	_steps = [_own_turn, _bot_thinking, _trade, _tooltip]


func _process(_delta: float) -> bool:
	if _frames_left > 0:
		_frames_left -= 1
		return false
	if _frames_left == 0:
		_save()
	if _steps.is_empty():
		quit(0)
		return true
	_steps.pop_front().call()
	return false


func _own_turn() -> void:
	var message := _message(0)
	message["view"]["longest_road"] = 2
	message["view"]["largest_army"] = 0
	message["view"]["players"][1]["resource_count"] = 9
	_show("status_cards_own_turn", message)


func _bot_thinking() -> void:
	var message := _message(0)
	message["view"]["current"] = 1
	message["view"]["largest_army"] = 3
	_show("status_cards_bot_thinking", message)


func _trade() -> void:
	var message := _message(0)
	message["view"]["current"] = 1
	message["view"]["phase"] = {"type": "TradeOffered", "offer": {"offerer": 1, "give": [0, 2, 0, 0, 0], "receive": [0, 0, 0, 1, 0], "answers": [[2, false]], "addressed": null}}
	_show("status_cards_trade", message)


## The Longest road icon of the third card with its tooltip drawn by hand in the theme's tooltip styles: a -s script has
## no real mouse, so the engine never shows the tooltip itself.
func _tooltip() -> void:
	var message := _message(0)
	message["view"]["longest_road"] = 2
	_show("status_cards_tooltip", message)
	_frames_left = 100000
	for frame in 3:
		await root.get_tree().process_frame
	var icon := root.find_children("AwardRoad", "HudStatIcon", true, false)[2] as Control
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"TooltipPanel"
	var label := Label.new()
	label.theme_type_variation = &"TooltipLabel"
	label.text = icon.tooltip_text
	panel.add_child(label)
	panel.position = icon.get_global_rect().position + Vector2(-60.0, 26.0)
	root.add_child(panel)
	_frames_left = 6


func _message(own: int) -> Dictionary:
	var message: Dictionary = (_fixtures["middle"] as Dictionary).duplicate(true)
	message["seat"] = own
	message["view"]["own"]["seat"] = own
	message["view"]["phase"] = {"type": "Main"}
	message["view"]["current"] = own
	message["legal_actions"] = []
	message["type"] = "GameStarted"
	return message


func _show(key: String, message: Dictionary) -> void:
	_release()
	_name = key
	var background := ColorRect.new()
	background.color = Palette.TABLE
	background.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(background)
	_client = SiClient.new()
	var player := EventPlayer.new()
	player.speed_factor = 0.0
	root.add_child(player)
	player.bind(GameState.new(_client, SiServerMessage.from_dict(message) as SiServerMessageGameStarted))
	var column := PlayerStatusCards.new()
	column.position = Vector2(16.0, 16.0)
	root.add_child(column)
	column.bind(player, _names(int(message["seat"])))
	_frames_left = SETTLE_FRAMES


## The own player, a bot, an away player and a bot.
func _names(own: int) -> SeatNames:
	var user := {"id": "me", "name": "Mira", "kind": "Guest"}
	var seats: Array = [{"type": "Bot", "difficulty": "Heuristic"}, {"type": "Bot", "difficulty": "Heuristic"}, {"type": "Away", "user": {"id": "ada", "name": "Ada", "kind": "Guest"}}, {"type": "Bot", "difficulty": "Heuristic"}]
	seats[own] = {"type": "Human", "user": user}
	var info := {"id": 1, "name": "Preview", "owner": user, "has_password": false, "started": true, "points_to_win": 10, "bot_difficulty": "Heuristic"}
	return SeatNames.from_lobby(SiLobbyDetails.from_dict({"info": info, "seats": seats}), own)


func _release() -> void:
	for node in root.get_children():
		if node is ColorRect or node is PanelContainer or node is EventPlayer or node is PlayerStatusCards:
			node.free()
	if _client != null:
		_client.free()


func _save() -> void:
	var path := _output_directory.path_join("%s%s.png" % [_name, _suffix])
	var error := root.get_viewport().get_texture().get_image().save_png(path)
	print("saved %s (%d)" % [path, error])
