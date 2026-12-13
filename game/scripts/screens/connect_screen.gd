class_name ConnectScreen
extends Control
## Server address, then the guest name with "Play as guest" where the server takes guests, and the
## Keycloak "Sign in" and "Create an account" where it offers them, both when it has both. On the desktop the sign-in waits for the system browser with a Cancel button. With a stored session it
## connects on its own, so a restarted client goes straight back into a running game; back from the
## realm's sign-in it connects with the new account.

## The game name in the title band, pixels.
const TITLE_SIZE := 44
const DEFAULT_SERVER := "http://127.0.0.1:%d" % SiLimits.DEFAULT_PORT
## Where a release desktop build plays; editor and debug runs keep the local server.
const PUBLIC_SERVER := "https://vgerber.io/games/settlers-island"
const WAITING_FOR_BROWSER := "Waiting for the browser... Finish signing in there."
const STARTUP_RETRY_SECONDS := 1.0
const NO_LOGIN := "This server takes no guests and offers no sign-in."

## Only the first connect screen of a run connects on its own; after a failure the player decides.
static var _tried_stored_session: bool = false

var _server_edit := LineEdit.new()
var _name_edit := LineEdit.new()
var _login_well: UiWell
var _server_label := HudUi.label("Server", HudUi.SMALL)
var _name_label := HudUi.label("Name", HudUi.SMALL)
var _connect_button := HudUi.button("Play as guest", _on_connect, &"PrimaryButton")
var _sign_in_button := HudUi.button("Sign in", _on_sign_in, &"PrimaryButton")
var _register_button := HudUi.button("Create an account", _on_register, &"SecondaryButton")
var _cancel_button := HudUi.button("Cancel", _on_cancel_sign_in, &"SecondaryButton")
## Parts the two ways in, shown only when the server offers both.
var _or_label := HudUi.label("or", &"MutedLabel")
var _status_label := HudUi.label("", &"MutedLabel")
## The server whose config was asked for last, and whether it takes guests.
var _config_server: String = ""
var _guests: bool = true


func _ready() -> void:
	_build()
	_tell_page_ready()
	_name_edit.max_length = SiLimits.MAX_USER_NAME_CHARS
	_name_edit.text_submitted.connect(func(_text: String) -> void: _on_connect())
	Net.failed.connect(_on_failed)
	Net.online.connect(_on_online)
	var last_login := Net.last_login()
	_server_edit.text = str(last_login.get("server", default_server()))
	_name_edit.text = str(last_login.get("name", ""))
	_server_edit.text_submitted.connect(func(text: String) -> void: _load_config(text.strip_edges()))
	# A debug desktop client asks only a server it has used; the local default is asked on Connect.
	if OS.has_feature("web") or not last_login.is_empty() or not OS.is_debug_build():
		await _load_config(_server_edit.text.strip_edges())
		# A browser can drop a request made while the page is still starting; one more try decides.
		if _config_server.is_empty():
			get_tree().create_timer(STARTUP_RETRY_SECONDS).timeout.connect(_retry_config)
	if await _resume_account():
		return
	if not _guests:
		return
	if _tried_stored_session or Net.stored_token(_server_edit.text, _name_edit.text).is_empty():
		return
	_tried_stored_session = true
	_on_connect()


## Lets the web page's loading screen fade out once this screen has drawn its first frames.
func _tell_page_ready() -> void:
	if not OS.has_feature("web"):
		return
	# Two frames: the first draws the menu, the second the backdrop's 3D viewport.
	await get_tree().process_frame
	await get_tree().process_frame
	JavaScriptBridge.eval("window.settlerIslandReady && window.settlerIslandReady()")


## The Server field only where it is needed, and no empty well around nothing.
func _apply_login_visibility() -> void:
	var show_server := ServerConfig.shows_server_field(OS.has_feature("web"), KeycloakLogin.WebBrowser.new().search() if OS.has_feature("web") else "")
	_server_label.visible = show_server
	_server_edit.visible = show_server
	_login_well.visible = show_server or _guests


func _build() -> void:
	var menu := MenuColumn.new()
	add_child(menu)
	var frame := UiFrame.create("Settler Island")
	frame.set_title_size(TITLE_SIZE)
	frame.note("Join a [b]table[/b]")
	menu.column.add_child(frame)
	var login := HudUi.well("Login")
	_login_well = login
	frame.body.add_child(login)
	login.content.add_child(_server_label)
	login.content.add_child(_server_edit)
	login.content.add_child(_name_label)
	_name_edit.placeholder_text = "Your name"
	login.content.add_child(_name_edit)
	frame.body.add_child(_connect_button)
	_or_label.visible = false
	_or_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	frame.body.add_child(_or_label)
	_sign_in_button.visible = false
	frame.body.add_child(_sign_in_button)
	_register_button.visible = false
	frame.body.add_child(_register_button)
	_cancel_button.visible = false
	frame.body.add_child(_cancel_button)
	_status_label.visible = false
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	frame.body.add_child(_status_label)
	menu.add_quit_button()
	ScreenNodes.name_all(self, {"ServerEdit": _server_edit, "NameEdit": _name_edit, "ConnectButton": _connect_button, "SignInButton": _sign_in_button, "RegisterButton": _register_button, "CancelButton": _cancel_button, "StatusLabel": _status_label})


## On the web the page's own address (see `ServerConfig.server_from_location`); on the desktop the
## public server, or the local one in editor and debug runs.
static func default_server() -> String:
	if not OS.has_feature("web"):
		return DEFAULT_SERVER if OS.is_debug_build() else PUBLIC_SERVER
	var location := KeycloakLogin.WebBrowser.new()
	return ServerConfig.server_from_location(location.origin(), location.pathname(), location.search())


## Asks `server` whether it takes guests and how it signs in, and shows the matching login.
func _load_config(server: String) -> void:
	_config_server = server
	var config: ServerConfig = await ServerConfig.fetch(self, server)
	if server != _config_server:
		return
	# An unreachable server keeps the guest form; connecting asks again, then says what is wrong.
	_guests = config.guests or not config.error.is_empty()
	if not config.error.is_empty():
		_config_server = ""
	# A server without Keycloak must not leave the last one's realm behind: it would offer "Save as account".
	Net.keycloak.configure(config.keycloak_issuer, config.keycloak_client_id)
	_apply_login_visibility()
	_name_label.visible = _guests
	_name_edit.visible = _guests
	_connect_button.visible = _guests
	_sign_in_button.visible = KeycloakLogin.is_supported() and config.has_keycloak()
	_register_button.visible = _sign_in_button.visible
	_or_label.visible = _guests and _sign_in_button.visible
	# Next to the guest button the account is the second choice.
	_sign_in_button.theme_type_variation = &"SecondaryButton" if _guests else &"PrimaryButton"
	if _guests:
		_show_status("")
	elif not config.has_keycloak():
		_show_status(NO_LOGIN)
	else:
		_show_status("")


## A signal connection rather than an await, so a screen freed meanwhile is not resumed.
func _retry_config() -> void:
	await _load_config(_server_edit.text.strip_edges())
	_resume_account()


## Back from the realm, or reloaded while signed in: connects with the account on its own, once.
## True when it took over the screen, so a stored guest session does not connect as well.
func _resume_account() -> bool:
	if not _sign_in_button.visible:
		return false
	if Net.keycloak.has_redirect():
		_set_busy(true)
		_show_status("Signing in...")
		var upgrading := Net.keycloak.take_upgrade_pending()
		var error: String = await Net.keycloak.complete_redirect()
		if not error.is_empty():
			_set_busy(false)
			_sign_in_button.text = "Try again"
			_show_status(error, true)
			return true
		if upgrading:
			await _finish_upgrade()
			return true
		_start_account()
		return true
	if _tried_stored_session or not Net.keycloak.is_signed_in():
		return false
	_tried_stored_session = true
	_start_account()
	return true


## The guest turned into an account at the realm; the player stays a guest when the server refuses the link.
func _finish_upgrade() -> void:
	_show_status("Saving your account...")
	var failure: String = await Net.resume_upgrade(_server_edit.text)
	if failure.is_empty():
		_show_status("Connecting...")
		return
	_set_busy(false)
	_show_status(failure, true)


func _on_sign_in() -> void:
	if Net.keycloak.is_signed_in():
		_start_account()
		return
	_open_realm("Opening the sign-in...", false)


func _on_register() -> void:
	_open_realm("Opening the sign-up...", true)


## The web page leaves for the realm; the desktop waits here for the system browser's answer.
func _open_realm(status: String, register: bool) -> void:
	_set_busy(true)
	_show_status(status)
	var failure: String = Net.keycloak.sign_in(register)
	if not failure.is_empty():
		_set_busy(false)
		_show_status(failure, true)
		return
	if not Net.keycloak.waits_in_app():
		return
	_show_status(WAITING_FOR_BROWSER)
	_cancel_button.visible = true
	var error: String = await Net.keycloak.await_redirect()
	_cancel_button.visible = false
	if error.is_empty():
		_start_account()
		return
	_set_busy(false)
	if error != DesktopBrowser.CANCELLED:
		_sign_in_button.text = "Try again"
	_show_status("" if error == DesktopBrowser.CANCELLED else error, true)


func _on_cancel_sign_in() -> void:
	Net.keycloak.cancel_sign_in()


func _start_account() -> void:
	_set_busy(true)
	_show_status("Connecting...")
	Net.start_account(_server_edit.text)


func _on_connect() -> void:
	var server := _server_edit.text.strip_edges()
	if server != _config_server:
		_set_busy(true)
		await _load_config(server)
		_set_busy(false)
		if not _guests:
			return
	var user_name := _name_edit.text.strip_edges()
	if user_name.is_empty():
		_show_status("Enter a name", true)
		return
	_set_busy(true)
	_show_status("Connecting...")
	Net.start(_server_edit.text, user_name)


func _on_failed(reason: String) -> void:
	_set_busy(false)
	_show_status(reason, true)
	# The server may have turned guests off since, or its config was not readable; ask again.
	if _guests:
		await _load_config(_server_edit.text.strip_edges())
		if _status_label.text.is_empty():
			_show_status(reason, true)


func _on_online(user: SiUser, running_lobby: Variant) -> void:
	_show_status("Rejoining the running game..." if running_lobby != null else "Welcome, %s" % user.name)


## The label stays hidden while empty so the frame has no blank strip.
func _show_status(text: String, is_error := false) -> void:
	_status_label.theme_type_variation = &"DangerLabel" if is_error else &"MutedLabel"
	_status_label.text = text
	_status_label.visible = not text.is_empty()


func _set_busy(busy: bool) -> void:
	_connect_button.disabled = busy
	_sign_in_button.disabled = busy
	_register_button.disabled = busy
	_server_edit.editable = not busy
	_name_edit.editable = not busy
