extends SceneTree
## Runs inside a copy of the game project with its `Net` autoload against a real server: an online guest
## sees "Sign out", pressing it forgets the stored token, keeps the name, reports `SIGNED_OUT` and stays offline.
## Usage: godot --headless --path <project> -s guest_sign_out_test.gd -- <http://host:port>

const TIMEOUT_SECONDS := 15.0
const SETTLE_SECONDS := 1.0

var _net: Node
var _server_http := ""
var _elapsed := 0.0
var _done := false
var _signed_out_reason := ""
var _reconnected := false


func _initialize() -> void:
	_server_http = SiTestSupport.argument(0)
	_net = root.get_node("Net")
	_net.online.connect(_on_online)
	_net.failed.connect(func(reason: String) -> void: _signed_out_reason = reason)
	_net.start.call_deferred(_server_http, "sign-out-test")


func _process(delta: float) -> bool:
	_elapsed += delta
	if _elapsed > TIMEOUT_SECONDS:
		_finish(1, "GUEST_SIGN_OUT_FAILED timeout")
	return _done


func _on_online(_user: SiUser, _running_lobby: Variant) -> void:
	if not _signed_out_reason.is_empty():
		_reconnected = true
		return
	_sign_out.call_deferred()


func _sign_out() -> void:
	if _net.stored_token(_server_http, "sign-out-test").is_empty():
		_finish(1, "GUEST_SIGN_OUT_FAILED no stored token before signing out")
		return
	# Loaded at run time: the menu names the `Net` autoload, which a `-s` script cannot see while it compiles.
	var menu: Node = load("res://scripts/screens/menu_column.gd").new()
	root.add_child(menu)
	menu.add_quit_button()
	var button := menu.find_child("SignOutButton", true, false) as Button
	if button == null:
		_finish(1, "GUEST_SIGN_OUT_FAILED an online guest sees no SignOutButton")
		return
	button.pressed.emit()
	await create_timer(SETTLE_SECONDS).timeout
	var login: Dictionary = _net.last_login()
	if _signed_out_reason != ErrorText.SIGNED_OUT:
		_finish(1, "GUEST_SIGN_OUT_FAILED reason was '%s'" % _signed_out_reason)
	elif not _net.stored_token(_server_http, "sign-out-test").is_empty():
		_finish(1, "GUEST_SIGN_OUT_FAILED the token is still stored")
	elif login.get("name", "") != "sign-out-test" or login.get("server", "") != _server_http:
		_finish(1, "GUEST_SIGN_OUT_FAILED server and name were not kept: %s" % login)
	elif _reconnected or _net.is_online():
		_finish(1, "GUEST_SIGN_OUT_FAILED connected again")
	else:
		_finish(0, "GUEST_SIGN_OUT_OK")


func _finish(code: int, line: String) -> void:
	if _done:
		return
	_done = true
	SiTestSupport.finish(self, code, line)
