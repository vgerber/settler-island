extends Node
## Autoload `Net`: owns the one `SiClient`, the guest session and the Keycloak login. `start` gets (or
## reuses) a guest token, `start_account` a fresh Keycloak access token; both open the WebSocket and
## authenticate, and `online` follows the server's `Welcome`.

signal online(user: SiUser, running_lobby: Variant)
signal failed(reason: String)
## A guest's upgrade ended without an account: why, or "" when the player cancelled.
signal upgrade_stopped(reason: String)
## The upgraded account is online with the guest's games.
signal upgraded

const SESSION_PATH := "user://session.cfg"
const SESSION_SECTION := "session"
const GUESTS_DISABLED := ErrorText.GUESTS_DISABLED
const SIGNED_OUT := ErrorText.SIGNED_OUT
## How long a guest signing out waits for the server to confirm leaving the lobby.
const LEAVE_WAIT_SECONDS := 1.0

var client: SiClient = SiClient.new()
var user: SiUser = null
var server_http: String = ""
var user_name: String = ""
## The latest `LobbyState`; the game view has seats only, so the game screen takes player names from it.
var lobby: SiLobbyDetails = null
## The Keycloak login; configured by the connect screen from the server's config.
var keycloak := KeycloakLogin.new()

## Separate from the guest session client, whose failures end the connection; an upgrade failing leaves the guest online.
var upgrade_client: SiSessionClient = SiSessionClient.new()

var _session: SiSessionClient = SiSessionClient.new()
var _token: String = ""
## True while the token came from the session file; the server may have forgotten it since.
var _token_is_stored: bool = false
## True while a fresh token replaces a refused stored one on the still open socket.
var _reauthenticating: bool = false
var _authenticate_request: int = 0
## True from opening our socket until it closes or `stop`; a close outside that window belongs to a
## socket we gave up on and is not a failure.
var _socket_opened: bool = false
## True while the connection authenticates with a Keycloak access token instead of a guest token.
var _account: bool = false
## Counts connection attempts, so a token arriving after `stop` or a newer start is dropped.
var _attempt: int = 0
## True once the server said this session was taken over by a newer login; its close then explains itself.
var _taken_over: bool = false
## True from a finished upgrade until the account's welcome, which then tells the player.
var _announce_upgrade: bool = false


func _ready() -> void:
	add_child(client)
	add_child(_session)
	add_child(upgrade_client)
	add_child(keycloak)
	_session.guest_session_received.connect(_on_guest_session)
	_session.failed.connect(_on_session_failed)
	client.connected.connect(_on_connected)
	client.disconnected.connect(_on_disconnected)
	client.welcome_received.connect(_on_welcome)
	client.lobby_state_received.connect(func(message: SiServerMessageLobbyState) -> void: lobby = message.lobby)
	client.lobby_left_received.connect(func(_message: SiServerMessageLobbyLeft) -> void: lobby = null)
	client.error_received.connect(_on_error)


## Connects as the guest `name`, reusing the stored token when it was issued by this server for this name.
func start(new_server_http: String, new_user_name: String) -> void:
	server_http = new_server_http.strip_edges().trim_suffix("/")
	user_name = new_user_name.strip_edges()
	_reset_connection()
	_account = false
	_token = stored_token(server_http, user_name)
	_token_is_stored = not _token.is_empty()
	if _token_is_stored:
		_open_socket()
		return
	_session.request_guest_session(server_http, user_name)


## Connects with the signed-in Keycloak account; every call fetches a fresh access token first, so
## a reconnect after a long break does not send an expired one.
func start_account(new_server_http: String) -> void:
	server_http = new_server_http.strip_edges().trim_suffix("/")
	user_name = ""
	_reset_connection()
	_account = true
	_token_is_stored = false
	var attempt := _attempt
	var token: String = await keycloak.access_token()
	if attempt != _attempt:
		return
	if token.is_empty():
		_fail(ErrorText.SIGN_IN_EXPIRED)
		return
	_token = token
	_open_socket()


## Drops the connection and ends the sign-in: an account's Keycloak session (the web page leaves for the
## realm's logout), or a guest's stored token. The desktop goes back to the connect screen through `failed`.
func sign_out() -> void:
	if not is_signed_in_with_account():
		await _sign_out_guest()
		return
	_reset_connection()
	_account = false
	keycloak.sign_out()
	failed.emit(SIGNED_OUT)


## Leaves a lobby we sit in first, so the seat is released instead of held for a guest who cannot come back.
func _sign_out_guest() -> void:
	if lobby != null:
		client.send_leave_lobby()
		await _wait_for_lobby_left()
	_reset_connection()
	_forget_token()
	failed.emit(SIGNED_OUT)


## The server's `LobbyLeft` or a short timeout, whichever comes first.
func _wait_for_lobby_left() -> void:
	var timer := get_tree().create_timer(LEAVE_WAIT_SECONDS)
	while lobby != null and timer.time_left > 0.0:
		await get_tree().process_frame


## True for an online guest on a server with Keycloak, where the guest can keep their games as an account.
func can_upgrade() -> bool:
	if not is_online() or user.kind != SiUserKind.GUEST or _account:
		return false
	return KeycloakLogin.is_supported() and not keycloak.issuer.is_empty()


## Signs in at the realm (its registration page first), then links the guest to that account. The web page
## leaves and `resume_upgrade` finishes on its return; the desktop waits for the system browser here.
func upgrade_guest() -> void:
	var web := not keycloak.waits_in_app()
	if web:
		keycloak.mark_upgrade_pending()
	var failure: String = keycloak.sign_in(true)
	if not failure.is_empty():
		keycloak.take_upgrade_pending()
		upgrade_stopped.emit(failure)
		return
	if web:
		return
	var error: String = await keycloak.await_redirect()
	if error == DesktopBrowser.CANCELLED:
		upgrade_stopped.emit("")
		return
	if not error.is_empty():
		upgrade_stopped.emit(error)
		return
	var upgrade_failure := await finish_upgrade(stored_token(server_http, user_name))
	if not upgrade_failure.is_empty():
		upgrade_stopped.emit(upgrade_failure)


## Back from the realm on the web: the guest is the one stored for `server`. Returns "" or why not.
func resume_upgrade(server: String) -> String:
	var login := last_login()
	server_http = server.strip_edges().trim_suffix("/")
	user_name = str(login.get("name", ""))
	return await finish_upgrade(stored_token(server_http, user_name))


## Links the guest of `guest_token` to the signed-in account and continues as that account. Returns "" or why not;
## a refused upgrade also drops the account's tokens, so the guest stays the player.
func finish_upgrade(guest_token: String) -> String:
	if guest_token.is_empty():
		keycloak.forget_tokens()
		return ErrorText.UPGRADE_LOST
	var account_token: String = await keycloak.access_token()
	if account_token.is_empty():
		return ErrorText.SIGN_IN_EXPIRED
	var failure := await _request_upgrade(guest_token, account_token)
	if not failure.is_empty():
		keycloak.forget_tokens()
		return failure
	_forget_token()
	_announce_upgrade = true
	start_account(server_http)
	return ""


func _request_upgrade(guest_token: String, account_token: String) -> String:
	var outcome := {}
	var on_done := func(_upgraded: SiUpgraded) -> void: outcome["failure"] = ""
	var on_failed := func(_reason: String, error: SiHttpError) -> void:
		outcome["failure"] = ErrorText.SERVER_UNREACHABLE if error == null else ErrorText.sentence(error.code)
	upgrade_client.upgraded_received.connect(on_done)
	upgrade_client.failed.connect(on_failed)
	var sent := upgrade_client.request_upgrade(server_http, guest_token, account_token)
	while sent == OK and not outcome.has("failure"):
		await get_tree().process_frame
	upgrade_client.upgraded_received.disconnect(on_done)
	upgrade_client.failed.disconnect(on_failed)
	return str(outcome.get("failure", ErrorText.SERVER_UNREACHABLE))


func is_signed_in_with_account() -> bool:
	return KeycloakLogin.is_supported() and keycloak.is_signed_in()


func stop() -> void:
	_reset_connection()


func is_online() -> bool:
	return user != null


## The last server and name used, for prefilling the connect screen.
func last_login() -> Dictionary:
	var config := ConfigFile.new()
	if config.load(SESSION_PATH) != OK:
		return {}
	return {
		"server": str(config.get_value(SESSION_SECTION, "server", "")),
		"name": str(config.get_value(SESSION_SECTION, "name", "")),
	}


func stored_token(for_server: String, for_name: String) -> String:
	var config := ConfigFile.new()
	if config.load(SESSION_PATH) != OK:
		return ""
	var same_login: bool = config.get_value(SESSION_SECTION, "server", "") == for_server \
		and config.get_value(SESSION_SECTION, "name", "") == for_name
	if not same_login:
		return ""
	return str(config.get_value(SESSION_SECTION, "token", ""))


func _store_token() -> void:
	var config := ConfigFile.new()
	config.set_value(SESSION_SECTION, "server", server_http)
	config.set_value(SESSION_SECTION, "name", user_name)
	config.set_value(SESSION_SECTION, "token", _token)
	var error := config.save(SESSION_PATH)
	if error != OK:
		push_warning("Net: could not save the session (%d)" % error)


## Keeps server and name so the connect screen stays prefilled, but a start no longer finds a token to reuse.
func _forget_token() -> void:
	_token = ""
	_token_is_stored = false
	var config := ConfigFile.new()
	config.set_value(SESSION_SECTION, "server", server_http)
	config.set_value(SESSION_SECTION, "name", user_name)
	var error := config.save(SESSION_PATH)
	if error != OK:
		push_warning("Net: could not forget the session (%d)" % error)


func _on_guest_session(session: SiGuestSession) -> void:
	_token = session.token
	_token_is_stored = false
	_store_token()
	if _reauthenticating:
		_reauthenticating = false
		_authenticate_request = client.send_authenticate(_token)
		return
	_open_socket()


## A refusal by the server (a name that is too long) gets its code's sentence; anything else is trouble reaching it.
func _on_session_failed(reason: String, error: SiHttpError) -> void:
	push_warning("Net: guest session failed: %s" % reason)
	if error != null:
		_fail(ErrorText.sentence(error.code))
		return
	_fail(ErrorText.SERVER_UNREACHABLE)


func _open_socket() -> void:
	_socket_opened = true
	var url := websocket_url(server_http)
	var error := client.connect_to_url(url)
	if error != OK:
		push_warning("Net: cannot open %s (%d)" % [url, error])
		_fail(ErrorText.SERVER_UNREACHABLE)


## The WebSocket address under the server's base, which may carry a path such as `/games/x`.
static func websocket_url(base_http: String) -> String:
	var base := base_http.trim_suffix("/")
	if base.begins_with("https://"):
		base = "wss://" + base.trim_prefix("https://")
	elif base.begins_with("http://"):
		base = "ws://" + base.trim_prefix("http://")
	return base + SiLimits.WEBSOCKET_ROUTE


func _on_connected() -> void:
	_authenticate_request = client.send_authenticate(_token)


func _on_disconnected(code: int, reason: String) -> void:
	var was_online := user != null
	user = null
	_authenticate_request = 0
	if not _socket_opened:
		return
	_socket_opened = false
	push_warning("Net: socket closed (%d %s)" % [code, reason])
	if _taken_over:
		_fail(ErrorText.sentence(SiErrorCodeTakenOver.new()))
		return
	_fail(ErrorText.CONNECTION_LOST if was_online else ErrorText.SERVER_UNREACHABLE)


func _on_welcome(message: SiServerMessageWelcome) -> void:
	_authenticate_request = 0
	user = message.user
	online.emit(user, message.running_lobby)
	if _announce_upgrade:
		_announce_upgrade = false
		upgraded.emit()


func _on_error(message: SiServerMessageError) -> void:
	if message.code is SiErrorCodeTakenOver:
		_taken_over = true
		return
	if message.request_id == null or message.request_id != _authenticate_request:
		return
	_authenticate_request = 0
	# A stored token can outlive the server's secret; a fresh guest session replaces it.
	if message.code is SiErrorCodeInvalidToken and _token_is_stored and not _account:
		_token_is_stored = false
		_reauthenticating = true
		_session.request_guest_session(server_http, user_name)
		return
	push_warning("Net: login refused: %s" % message.message)
	_fail(ErrorText.sentence(message.code))


## The single failure exit: no socket or flag survives it, so the next `start` begins clean.
func _fail(reason: String) -> void:
	_announce_upgrade = false
	_reset_connection()
	failed.emit(reason)


## Clears the flags before closing so the close's own `disconnected` is not taken for a failure.
func _reset_connection() -> void:
	_attempt += 1
	_taken_over = false
	user = null
	_socket_opened = false
	_reauthenticating = false
	_authenticate_request = 0
	client.close()
