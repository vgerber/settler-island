extends SceneTree
## Runs inside a copy of the game project against a real server that takes guests. With the
## argument `account`, the server also publishes a Keycloak sign-in and the desktop connect screen
## must offer both ways in; with `guest`, it must offer the guest form only.
## Usage: godot --headless --path <project> -s connect_guests_both_test.gd -- <http://host:port> <account|guest>

var _screen: Control
var _done := false


func _initialize() -> void:
	_run.call_deferred()


func _process(_delta: float) -> bool:
	return _done


func _run() -> void:
	var server_http := SiTestSupport.argument(0)
	var with_account := SiTestSupport.argument(1) == "account"
	_screen = load("res://scenes/connect.tscn").instantiate()
	root.add_child(_screen)
	await _screen._load_config(server_http)
	var guest_form := _visible("NameEdit") and _visible("ConnectButton")
	var sign_in := _visible("SignInButton") and _visible("RegisterButton")
	if not guest_form or sign_in != with_account:
		_finish(1, "CONNECT_BOTH_FAILED guest form: %s, sign in: %s, expected sign in: %s" % [guest_form, sign_in, with_account])
		return
	_finish(0, "CONNECT_BOTH_OK")


func _visible(node_name: String) -> bool:
	return (_screen.get_node("%" + node_name) as Control).visible


func _finish(code: int, line: String) -> void:
	_done = true
	SiTestSupport.finish(self, code, line)
