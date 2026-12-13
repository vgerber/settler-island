extends SceneTree
## Runs inside a copy of the game project: an online guest at a lobby room who presses "Sign out" first sends a
## leave message, then lands on the connect screen and is not connected again.
## Usage: godot --headless --path <copy of game> -s lobby_room_sign_out_test.gd

const ROOM_INFO := {
	"id": 7, "name": "Reach", "owner": {"id": "u1", "name": "Ada", "kind": "Guest"}, "has_password": false,
	"started": false, "points_to_win": 13, "bot_difficulty": "Heuristic", "away_policy": "BotTakesOver", "turn_seconds": 0,
	"rules": {"even_dice": false, "harbour_master": false, "newcomer_shelter": false}, "scenario": "Classic", "ruleset": "Classic",
}
const SETTLE_FRAMES := 10

var _started := false
var _went_online_again := false


func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	_run()
	return false


func _run() -> void:
	var failure := await _failure()
	SiTestSupport.finish(self, 0 if failure.is_empty() else 1, "LOBBY_ROOM_SIGN_OUT_OK" if failure.is_empty() else "LOBBY_ROOM_SIGN_OUT_FAILED " + failure)


func _failure() -> String:
	var net := root.get_node("Net")
	var original: SiClient = net.client
	var client := SiRecordingClient.new()
	net.client = client
	var main := (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	var user := SiUser.from_dict({"id": "u1", "name": "Ada", "kind": "Guest"})
	net.user = user
	# The connect screen asks this server for its config once the guest is signed out; nothing listens there.
	net.server_http = "http://127.0.0.1:1"
	net.online.emit(user, null)
	var details := {"info": ROOM_INFO, "seats": [{"type": "Open"}]}
	# `Net` listens to the original client, so the lobby it tracks is set by hand.
	net.lobby = SiLobbyDetails.from_dict(details)
	client.lobby_state_received.emit(SiServerMessageLobbyState.from_dict({"lobby": details}))
	await process_frame
	var failure := await _sign_out_failure(net, main, client)
	main.free()
	client.free()
	net.client = original
	return failure


func _sign_out_failure(net: Node, main: Node, client: SiRecordingClient) -> String:
	net.online.connect(func(_user: SiUser, _lobby: Variant) -> void: _went_online_again = true)
	var button := main.find_child("SignOutButton", true, false) as Button
	if button == null:
		return "the lobby room has no SignOutButton for an online guest"
	button.pressed.emit()
	await process_frame
	var leaves := client.messages.filter(func(message: SiClientMessage) -> bool: return message is SiClientMessageLeaveLobby)
	if leaves.size() != 1:
		return "signing out of a lobby room sent %d leave messages" % leaves.size()
	if _on_connect_screen(main):
		return "the connect screen came before the server confirmed the leave"
	# The server's confirmation, which the recording client cannot send.
	net.lobby = null
	client.lobby_left_received.emit(SiServerMessageLobbyLeft.new())
	for frame in SETTLE_FRAMES:
		await process_frame
	if not _on_connect_screen(main):
		return "signing out of a lobby room did not end on the connect screen"
	if _went_online_again or net.is_online():
		return "signing out connected again"
	return ""


## By its nodes: the screen's class names the `Net` autoload, which a `-s` script cannot see while it compiles.
func _on_connect_screen(main: Node) -> bool:
	return main.find_child("ConnectButton", true, false) != null
