extends SceneTree
## Runs inside a copy of the game project against a real server with guests off and a published
## Keycloak sign-in: a guest start fails with the plain reason, and the desktop connect screen hides
## the guest form, offers Sign in, waits for the system browser with a Cancel button, and Cancel ends
## the wait. The opener records the URL instead of starting a browser.
## Usage: godot --headless --path <project> -s connect_guests_off_test.gd -- <http://host:port>

const TIMEOUT_MILLISECONDS := 15000
const NetScript := preload("res://scripts/net.gd")

var _net: Node
var _screen: Control
var _server_http := ""
var _deadline := 0
var _guest_refused := false
var _done := false
var _opened: PackedStringArray = []
var _pressed_sign_in := false
var _pressed_cancel := false


func _initialize() -> void:
	_server_http = SiTestSupport.argument(0)
	_deadline = SiTestSupport.deadline_in(TIMEOUT_MILLISECONDS)
	_net = root.get_node("Net")
	_start_guest.call_deferred()


func _process(_delta: float) -> bool:
	if _done:
		return true
	if SiTestSupport.expired(_deadline):
		_finish(1, "CONNECT_GUESTS_OFF_FAILED timed out (guest refused: %s, sign in pressed: %s, cancel pressed: %s, status: %s)" % [_guest_refused, _pressed_sign_in, _pressed_cancel, _status()])
		return true
	if _screen == null:
		return false
	if not _pressed_sign_in and _visible("SignInButton"):
		_check_sign_in_offered()
	# The screen's script needs the `Net` autoload, so it is read at run time, not preloaded.
	elif _pressed_sign_in and not _pressed_cancel and _status() == _screen.get_script().WAITING_FOR_BROWSER:
		_check_waiting()
	elif _pressed_cancel and not _visible("CancelButton") and _status().is_empty():
		_check_cancelled()
	return _done


func _start_guest() -> void:
	_net.failed.connect(_on_failed)
	_net.start(_server_http, "Guest")


func _on_failed(reason: String) -> void:
	if _guest_refused:
		return
	_guest_refused = true
	if reason != NetScript.GUESTS_DISABLED:
		_finish(1, "CONNECT_GUESTS_OFF_FAILED a guest start failed with: %s" % reason)
		return
	_screen = load("res://scenes/connect.tscn").instantiate()
	root.add_child(_screen)
	var server_edit: LineEdit = _screen.get_node("%ServerEdit")
	server_edit.text = _server_http
	server_edit.text_submitted.emit(_server_http)


func _check_sign_in_offered() -> void:
	if _visible("NameEdit") or _visible("ConnectButton") or not _visible("RegisterButton"):
		_finish(1, "CONNECT_GUESTS_OFF_FAILED the guest form is shown or Create an account is missing")
		return
	_pressed_sign_in = true
	_net.keycloak.browser.open_url = func(url: String) -> Error:
		_opened.append(url)
		return OK
	(_screen.get_node("%SignInButton") as Button).pressed.emit()


func _check_waiting() -> void:
	if not _visible("CancelButton") or _opened.size() != 1 or not _opened[0].contains("redirect_uri=http%3A%2F%2F127.0.0.1%3A"):
		_finish(1, "CONNECT_GUESTS_OFF_FAILED waiting without Cancel or without the loopback authorize URL: %s" % _opened)
		return
	_pressed_cancel = true
	(_screen.get_node("%CancelButton") as Button).pressed.emit()


func _check_cancelled() -> void:
	if (_screen.get_node("%SignInButton") as Button).disabled:
		_finish(1, "CONNECT_GUESTS_OFF_FAILED Sign in stays disabled after Cancel")
		return
	_finish(0, "CONNECT_GUESTS_OFF_OK")


func _visible(node_name: String) -> bool:
	return (_screen.get_node("%" + node_name) as Control).visible


func _status() -> String:
	if _screen == null:
		return ""
	var label: Label = _screen.get_node("%StatusLabel")
	return label.text if label.visible else ""


func _finish(code: int, line: String) -> void:
	_done = true
	SiTestSupport.finish(self, code, line)
