extends SceneTree
## Runs inside a copy of the game project against a real server with guests off and a published
## Keycloak sign-in: a guest start fails with the plain reason, and the desktop connect screen hides
## the guest form and says to use the web version instead of offering a sign-in it cannot do.
## Usage: godot --headless --path <project> -s connect_guests_off_test.gd -- <http://host:port>

const TIMEOUT_MILLISECONDS := 15000
const NetScript := preload("res://scripts/net.gd")

var _net: Node
var _screen: Control
var _server_http := ""
var _deadline := 0
var _guest_refused := false
var _done := false


func _initialize() -> void:
	_server_http = SiTestSupport.argument(0)
	_deadline = SiTestSupport.deadline_in(TIMEOUT_MILLISECONDS)
	_net = root.get_node("Net")
	_start_guest.call_deferred()


func _process(_delta: float) -> bool:
	if _done:
		return true
	if SiTestSupport.expired(_deadline):
		_finish(1, "CONNECT_GUESTS_OFF_FAILED timed out (guest refused: %s, status: %s)" % [_guest_refused, _status()])
		return true
	# The screen's script needs the `Net` autoload, so it is read at run time, not preloaded.
	if _screen != null and _status() == _screen.get_script().DESKTOP_NEEDS_WEB:
		_check_screen()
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


func _check_screen() -> void:
	var hidden := not (_screen.get_node("%NameEdit") as Control).visible \
		and not (_screen.get_node("%ConnectButton") as Control).visible \
		and not (_screen.get_node("%SignInButton") as Control).visible
	if not hidden:
		_finish(1, "CONNECT_GUESTS_OFF_FAILED the guest form or a sign-in button is still shown")
		return
	_finish(0, "CONNECT_GUESTS_OFF_OK")


func _status() -> String:
	if _screen == null:
		return ""
	var label: Label = _screen.get_node("%StatusLabel")
	return label.text if label.visible else ""


func _finish(code: int, line: String) -> void:
	_done = true
	SiTestSupport.finish(self, code, line)
