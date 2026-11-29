class_name ConnectScreen
extends Control
## Server address and guest name. With a stored session it connects on its own, so a restarted
## client goes straight back into a running game.

const FRAME_WIDTH := 460.0
const DEFAULT_SERVER := "http://127.0.0.1:%d" % SiLimits.DEFAULT_PORT

## Only the first connect screen of a run connects on its own; after a failure the player decides.
static var _tried_stored_session: bool = false

var _server_edit := LineEdit.new()
var _name_edit := LineEdit.new()
var _connect_button := HudUi.button("Connect", _on_connect, &"PrimaryButton")
var _status_label := HudUi.label("", &"MutedLabel")


func _ready() -> void:
	_build()
	_name_edit.max_length = SiLimits.MAX_USER_NAME_CHARS
	_name_edit.text_submitted.connect(func(_text: String) -> void: _on_connect())
	Net.failed.connect(_on_failed)
	Net.online.connect(_on_online)
	var last_login := Net.last_login()
	_server_edit.text = str(last_login.get("server", default_server()))
	_name_edit.text = str(last_login.get("name", ""))
	if _tried_stored_session or Net.stored_token(_server_edit.text, _name_edit.text).is_empty():
		return
	_tried_stored_session = true
	_on_connect()


func _build() -> void:
	add_child(WoodBackdrop.new())
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var frame := UiFrame.create("Settler Island")
	frame.note("Join a [b]table[/b]")
	frame.custom_minimum_size.x = FRAME_WIDTH
	center.add_child(frame)
	var login := HudUi.well("Login")
	frame.body.add_child(login)
	login.content.add_child(HudUi.label("Server", HudUi.SMALL))
	login.content.add_child(_server_edit)
	login.content.add_child(HudUi.label("Name", HudUi.SMALL))
	_name_edit.placeholder_text = "Your name"
	login.content.add_child(_name_edit)
	frame.body.add_child(_connect_button)
	_status_label.visible = false
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	frame.body.add_child(_status_label)
	ScreenNodes.name_all(self, {"ServerEdit": _server_edit, "NameEdit": _name_edit, "ConnectButton": _connect_button, "StatusLabel": _status_label})


## On the web the `server` query parameter, else the page's own origin; elsewhere the local default.
static func default_server() -> String:
	if not OS.has_feature("web"):
		return DEFAULT_SERVER
	var from_query := str(JavaScriptBridge.eval("new URLSearchParams(window.location.search).get('server') || ''"))
	if not from_query.is_empty():
		return from_query
	return str(JavaScriptBridge.eval("window.location.origin"))


func _on_connect() -> void:
	var user_name := _name_edit.text.strip_edges()
	if user_name.is_empty():
		_show_status("Enter a name")
		return
	_set_busy(true)
	_show_status("Connecting...")
	Net.start(_server_edit.text, user_name)


func _on_failed(reason: String) -> void:
	_set_busy(false)
	_show_status(reason)


func _on_online(user: SiUser, running_lobby: Variant) -> void:
	_show_status("Rejoining the running game..." if running_lobby != null else "Welcome, %s" % user.name)


## The label stays hidden while empty so the frame has no blank strip.
func _show_status(text: String) -> void:
	_status_label.text = text
	_status_label.visible = not text.is_empty()


func _set_busy(busy: bool) -> void:
	_connect_button.disabled = busy
	_server_edit.editable = not busy
	_name_edit.editable = not busy
