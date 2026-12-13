extends Control
## Swaps the four screens on what the server says: `Welcome` leads to the lobby browser (or back
## into a running game), `LobbyState` to the lobby room, `GameStarted` to the game, `LobbyLeft` back
## to the browser. Trouble that is not about one field shows as a `Notice`.

const CONNECT_SCENE := preload("res://scenes/connect.tscn")
const LOBBY_BROWSER_SCENE := preload("res://scenes/lobby_browser.tscn")
const LOBBY_ROOM_SCENE := preload("res://scenes/lobby_room.tscn")
const GAME_SCENE := preload("res://scenes/game.tscn")

@onready var _screen_parent: Control = %Screen

var _screen: Node = null
## Behind the connect, lobby browser and lobby room screens; built on first need, freed when a game starts.
var _backdrop: WelcomeBackdrop = null
var _notice := Notice.new()


func _ready() -> void:
	Net.online.connect(_on_online)
	Net.failed.connect(_on_failed)
	Net.upgrade_stopped.connect(_on_upgrade_stopped)
	Net.upgraded.connect(_on_upgraded)
	Net.client.lobby_state_received.connect(_on_lobby_state)
	Net.client.game_started_received.connect(_on_game_started)
	Net.client.lobby_left_received.connect(_on_lobby_left)
	Net.client.error_received.connect(_on_error)
	_notice.name = "Notice"
	add_child(_notice)
	_show(CONNECT_SCENE)


func show_notice(title: String, text: String, kind: StringName = &"error") -> void:
	_notice.show_notice(title, text, kind)


## Replaces the current screen at once, so messages later in the same frame reach the new one.
func _show(scene: PackedScene) -> Node:
	if _screen != null:
		_screen_parent.remove_child(_screen)
		_screen.queue_free()
	_show_backdrop(scene != GAME_SCENE)
	_screen = scene.instantiate()
	# A menu's full-window root lets presses on its empty area through to the island behind it.
	if scene != GAME_SCENE:
		(_screen as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	_screen_parent.add_child(_screen)
	if _backdrop != null:
		_backdrop.show_game({})
		# The create form and the lobby room show their game behind them.
		if _screen.has_signal("backdrop_wanted"):
			_screen.connect("backdrop_wanted", _backdrop.show_game)
	Atmosphere.set_mood(Atmosphere.MOOD_TABLE if scene == GAME_SCENE else Atmosphere.MOOD_MENU)
	return _screen


func _show_backdrop(wanted: bool) -> void:
	if not wanted:
		if _backdrop != null:
			# Out of the tree at once, so its board builder stops before the game builds its table.
			remove_child(_backdrop)
			_backdrop.queue_free()
			_backdrop = null
		return
	if _backdrop != null:
		return
	_backdrop = WelcomeBackdrop.new()
	add_child(_backdrop)
	# Behind the screens, above the plain colour.
	move_child(_backdrop, 1)


func _on_online(_user: SiUser, running_lobby: Variant) -> void:
	# A notice about the lost connection must not stay over the rejoined game.
	_notice.dismiss()
	if running_lobby == null:
		_show(LOBBY_BROWSER_SCENE)
		return
	# The seat is held for us; joining brings `LobbyState` and `GameStarted`.
	Net.client.send_join_lobby(int(running_lobby))


func _on_failed(reason: String) -> void:
	# The connect screen says it in its status line; a notice is for the screens that were left.
	if _screen is ConnectScreen:
		return
	_show(CONNECT_SCENE)
	if reason == ErrorText.SIGNED_OUT:
		show_notice("Signed out", "You can sign in again any time.", &"info")
		return
	show_notice("Disconnected", reason)


func _on_upgrade_stopped(reason: String) -> void:
	# Cancelling is no failure.
	if not reason.is_empty():
		show_notice("Could not save the account", reason)


func _on_upgraded() -> void:
	show_notice("Account saved", "Your games now belong to your account.", &"info")


func _on_lobby_state(message: SiServerMessageLobbyState) -> void:
	# A started lobby is followed by `GameStarted`; the game screen keeps the stage until the player leaves.
	if _screen is GameScreen or message.lobby.info.started:
		return
	if not _screen is LobbyRoomScreen:
		_show(LOBBY_ROOM_SCENE)
	(_screen as LobbyRoomScreen).show_lobby(message.lobby)


func _on_game_started(message: SiServerMessageGameStarted) -> void:
	# A running game screen resynchronises itself through its `GameState`.
	if _screen is GameScreen:
		return
	(_show(GAME_SCENE) as GameScreen).begin(message)


func _on_lobby_left(_message: SiServerMessageLobbyLeft) -> void:
	_show(LOBBY_BROWSER_SCENE)


func _on_error(message: SiServerMessageError) -> void:
	push_warning("server error %s: %s" % [message.code.get_script().get_global_name(), message.message])
	# In a game, errors answering a request belong to its acts; the game screen's toasts show them.
	if _screen is GameScreen and message.request_id != null:
		return
	# A taken-over session is reported by `Net` when the socket closes.
	if message.code is SiErrorCodeTakenOver:
		return
	var browser := _screen as LobbyBrowserScreen
	if browser != null and (browser.answers_join(message) or browser.answers_create(message)):
		return
	show_notice("Something went wrong", ErrorText.sentence(message.code))
	# A rejoin can fail when the game ended meanwhile; the browser is the way on from there.
	if _screen is ConnectScreen and Net.is_online():
		_show(LOBBY_BROWSER_SCENE)
