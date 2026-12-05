extends SceneTree
## Runs inside a copy of the game project: the desktop Keycloak login with its loopback listener,
## driven by real HTTP requests sent to it as the system browser would, a fake token endpoint and an
## opener that records the URL instead of starting a browser; and the token file in `user://`.
## Usage: godot --headless --path <copy of game> -s desktop_login_test.gd

const ISSUER := "https://auth.example.org/realms/game"
const CLIENT := "settlers-island"
const STORAGE := "user://desktop_login_test/keycloak.cfg"
## How long a test request waits for the listener's answer, milliseconds.
const REQUEST_TIMEOUT_MILLISECONDS := 5000

var _failures: PackedStringArray = []


## Answers token requests from a queue and records them.
class FakeTokenEndpoint:
	extends RefCounted

	var requests: Array[Dictionary] = []
	var replies: Array[Dictionary] = []

	func post(url: String, form: Dictionary) -> Dictionary:
		requests.append({"url": url, "form": form})
		return replies.pop_front() if not replies.is_empty() else {"error": "no reply queued"}


## Records the URLs the login would open in the system browser.
class FakeOpener:
	extends RefCounted

	var opened: PackedStringArray = []
	var result := OK

	func open(url: String) -> Error:
		opened.append(url)
		return result


## One raw HTTP request to the loopback listener; `response` holds the answer once `done`.
class LoopbackRequest:
	extends RefCounted

	var done := false
	var connected := false
	var response := ""

	func send(port: int, raw: String) -> void:
		var peer := StreamPeerTCP.new()
		var tree := Engine.get_main_loop() as SceneTree
		var deadline := Time.get_ticks_msec() + REQUEST_TIMEOUT_MILLISECONDS
		if peer.connect_to_host("127.0.0.1", port) != OK:
			done = true
			return
		var sent := false
		var bytes := PackedByteArray()
		while Time.get_ticks_msec() < deadline:
			peer.poll()
			var status := peer.get_status()
			if status == StreamPeerTCP.STATUS_ERROR or (status == StreamPeerTCP.STATUS_NONE and not sent):
				break
			if status == StreamPeerTCP.STATUS_CONNECTED and not sent:
				connected = true
				sent = peer.put_data(raw.to_utf8_buffer()) == OK
			if status == StreamPeerTCP.STATUS_CONNECTED and peer.get_available_bytes() > 0:
				bytes.append_array(peer.get_data(peer.get_available_bytes())[1])
			if sent and status == StreamPeerTCP.STATUS_NONE:
				break
			await tree.process_frame
		response = bytes.get_string_from_utf8()
		done = true


func _initialize() -> void:
	await _check_success()
	await _check_access_denied()
	await _check_state_mismatch()
	await _check_stray_requests()
	await _check_timeout()
	await _check_cancel()
	_check_bind_failure()
	await _check_opener_failure()
	_check_token_storage()
	_check_sign_out()
	SiTestSupport.finish(self, 0 if _failures.is_empty() else 1, "DESKTOP_LOGIN_OK" if _failures.is_empty() else "DESKTOP_LOGIN_FAILED " + "; ".join(_failures))


func _new_login() -> Array:
	var login := KeycloakLogin.new()
	var browser := DesktopBrowser.new()
	var endpoint := FakeTokenEndpoint.new()
	var opener := FakeOpener.new()
	browser.storage_path = STORAGE
	browser.open_url = opener.open
	login.browser = browser
	login.post_form = endpoint.post
	login.configure(ISSUER + "/", CLIENT)
	_clear_storage()
	return [login, browser, endpoint, opener]


## The redirect URI and state of the authorize URL the login opened.
func _authorize_query(opener: FakeOpener) -> Dictionary:
	if opener.opened.is_empty():
		return {}
	return KeycloakLogin.parse_query(opener.opened[0].get_slice("?", 1))


func _port_of(redirect_uri: String) -> int:
	return int(redirect_uri.trim_prefix("http://127.0.0.1:").get_slice("/", 0))


func _request(port: int, target: String) -> LoopbackRequest:
	var request := LoopbackRequest.new()
	request.send(port, "GET %s HTTP/1.1\r\nHost: 127.0.0.1:%d\r\nAccept: text/html\r\n\r\n" % [target, port])
	return request


func _finished(request: LoopbackRequest) -> void:
	while not request.done:
		await process_frame


func _check_success() -> void:
	var parts := _new_login()
	var login: KeycloakLogin = parts[0]
	var endpoint: FakeTokenEndpoint = parts[2]
	var opener: FakeOpener = parts[3]
	var failure := login.sign_in()
	_expect(failure.is_empty() and login.waits_in_app(), "the desktop sign-in starts and waits in the app: %s" % failure)
	var query := _authorize_query(opener)
	var redirect_uri := str(query.get("redirect_uri", ""))
	var port := _port_of(redirect_uri)
	_expect(opener.opened.size() == 1 and opener.opened[0].begins_with(ISSUER + "/protocol/openid-connect/auth?"), "the system browser gets the authorize URL: %s" % opener.opened)
	_expect(redirect_uri == "http://127.0.0.1:%d/callback" % port and port > 0, "the redirect is the loopback callback, got %s" % redirect_uri)
	endpoint.replies.append({"access_token": "access-1", "expires_in": 300, "refresh_token": "refresh-1", "id_token": "id-1"})
	var request := _request(port, "/callback?state=%s&session_state=s&iss=i&code=the-code" % query.get("state", ""))
	var error: String = await login.await_redirect()
	await _finished(request)
	_expect(error.is_empty(), "the loopback answer signs in: %s" % error)
	_expect(endpoint.requests.size() == 1 and endpoint.requests[0]["form"].get("code") == "the-code" and endpoint.requests[0]["form"].get("redirect_uri") == redirect_uri, "the code is traded with the loopback redirect: %s" % [endpoint.requests])
	_expect(request.response.begins_with("HTTP/1.1 200") and request.response.contains("Signed in"), "the browser tab says signed in, got %s" % request.response.left(200))
	_expect(login.is_signed_in() and not login.has_redirect(), "signed in, and the answer is not taken twice")
	var late := _request(port, "/callback?state=x&code=y")
	await _finished(late)
	_expect(not late.connected or late.response.is_empty(), "the listener is closed after the answer")
	login.free()


func _check_access_denied() -> void:
	var parts := _new_login()
	var login: KeycloakLogin = parts[0]
	var endpoint: FakeTokenEndpoint = parts[2]
	var opener: FakeOpener = parts[3]
	login.sign_in()
	var query := _authorize_query(opener)
	var request := _request(_port_of(str(query.get("redirect_uri", ""))), "/callback?error=access_denied&error_description=User+said+no&state=%s" % query.get("state", ""))
	var error: String = await login.await_redirect()
	await _finished(request)
	_expect(error.contains("User said no") and endpoint.requests.is_empty(), "a refused sign-in is explained and trades nothing: %s" % error)
	_expect(request.response.begins_with("HTTP/1.1 200") and request.response.contains("User said no") and not request.response.contains("Signed in"), "the browser tab shows the refusal, got %s" % request.response.left(200))
	_expect(not login.is_signed_in(), "a refused sign-in signs nobody in")
	login.free()


func _check_state_mismatch() -> void:
	var parts := _new_login()
	var login: KeycloakLogin = parts[0]
	var endpoint: FakeTokenEndpoint = parts[2]
	var opener: FakeOpener = parts[3]
	login.sign_in()
	var query := _authorize_query(opener)
	endpoint.replies.append({"access_token": "access-1", "expires_in": 300, "refresh_token": "refresh-1"})
	var request := _request(_port_of(str(query.get("redirect_uri", ""))), "/callback?state=forged&code=stolen")
	var error: String = await login.await_redirect()
	await _finished(request)
	_expect(not error.is_empty() and endpoint.requests.is_empty() and not login.is_signed_in(), "a foreign state trades nothing: %s" % error)
	_expect(not request.response.contains("Signed in") and request.response.contains("Sign in"), "the browser tab says to sign in again, got %s" % request.response.left(200))
	login.free()


## A favicon request and a malformed one get their own answer; the real answer still signs in.
func _check_stray_requests() -> void:
	var parts := _new_login()
	var login: KeycloakLogin = parts[0]
	var endpoint: FakeTokenEndpoint = parts[2]
	var opener: FakeOpener = parts[3]
	login.sign_in()
	var query := _authorize_query(opener)
	var port := _port_of(str(query.get("redirect_uri", "")))
	endpoint.replies.append({"access_token": "access-1", "expires_in": 300, "refresh_token": "refresh-1"})
	var waiting: Array[String] = []
	var wait_for_answer := func() -> void: waiting.append(await login.await_redirect())
	wait_for_answer.call()
	var favicon := _request(port, "/favicon.ico")
	await _finished(favicon)
	var malformed := LoopbackRequest.new()
	malformed.send(port, "\u0001\u0002 nonsense\r\n\r\n")
	await _finished(malformed)
	var no_code := _request(port, "/callback")
	await _finished(no_code)
	_expect(favicon.response.begins_with("HTTP/1.1 404"), "a favicon request gets 404, got %s" % favicon.response.left(80))
	_expect(malformed.response.begins_with("HTTP/1.1 400"), "a malformed request gets 400, got %s" % malformed.response.left(80))
	_expect(no_code.response.begins_with("HTTP/1.1 400"), "a callback without an answer gets 400, got %s" % no_code.response.left(80))
	_expect(waiting.is_empty() and endpoint.requests.is_empty(), "stray requests do not end the wait")
	var request := _request(port, "/callback?state=%s&code=the-code" % query.get("state", ""))
	await _finished(request)
	while waiting.is_empty():
		await process_frame
	_expect(waiting[0].is_empty() and login.is_signed_in(), "the real answer after stray ones signs in: %s" % waiting[0])
	login.free()


func _check_timeout() -> void:
	var parts := _new_login()
	var login: KeycloakLogin = parts[0]
	var browser: DesktopBrowser = parts[1]
	var opener: FakeOpener = parts[3]
	browser.timeout_seconds = 0.3
	login.sign_in()
	var port := _port_of(str(_authorize_query(opener).get("redirect_uri", "")))
	var started := Time.get_ticks_msec()
	var error: String = await login.await_redirect()
	_expect(error == DesktopBrowser.TIMED_OUT and Time.get_ticks_msec() - started < 3000, "a silent browser times out: %s" % error)
	var late := _request(port, "/callback?state=x&code=y")
	await _finished(late)
	_expect(not late.connected or late.response.is_empty(), "the listener is closed after a timeout")
	login.free()


func _check_cancel() -> void:
	var parts := _new_login()
	var login: KeycloakLogin = parts[0]
	var endpoint: FakeTokenEndpoint = parts[2]
	var opener: FakeOpener = parts[3]
	login.sign_in()
	var query := _authorize_query(opener)
	var port := _port_of(str(query.get("redirect_uri", "")))
	create_timer(0.1).timeout.connect(login.cancel_sign_in)
	var error: String = await login.await_redirect()
	_expect(error == DesktopBrowser.CANCELLED, "Cancel ends the wait: %s" % error)
	var late := _request(port, "/callback?state=%s&code=c" % query.get("state", ""))
	await _finished(late)
	_expect((not late.connected or late.response.is_empty()) and endpoint.requests.is_empty(), "the listener is closed after Cancel")
	login.free()


func _check_bind_failure() -> void:
	var parts := _new_login()
	var login: KeycloakLogin = parts[0]
	var browser: DesktopBrowser = parts[1]
	var opener: FakeOpener = parts[3]
	var occupied := TCPServer.new()
	occupied.listen(0, "127.0.0.1")
	browser.listen_port = occupied.get_local_port()
	var failure := login.sign_in()
	_expect(not failure.is_empty() and opener.opened.is_empty(), "a taken port is reported and opens no browser: %s" % failure)
	occupied.stop()
	login.free()


func _check_opener_failure() -> void:
	var parts := _new_login()
	var login: KeycloakLogin = parts[0]
	var opener: FakeOpener = parts[3]
	opener.result = ERR_CANT_OPEN
	var failure := login.sign_in()
	var port := _port_of(str(_authorize_query(opener).get("redirect_uri", "")))
	var late := _request(port, "/callback?state=x&code=y")
	await _finished(late)
	_expect(not failure.is_empty() and (not late.connected or late.response.is_empty()), "a browser that cannot be opened is reported and the listener closed: %s" % failure)
	login.free()


func _check_token_storage() -> void:
	_clear_storage()
	var first := DesktopBrowser.new()
	first.storage_path = STORAGE
	first.storage_set(KeycloakLogin.REFRESH_KEY, "refresh-1")
	first.storage_set(KeycloakLogin.ID_TOKEN_KEY, "id-1")
	var second := DesktopBrowser.new()
	second.storage_path = STORAGE
	_expect(second.storage_get(KeycloakLogin.REFRESH_KEY) == "refresh-1" and second.storage_get(KeycloakLogin.ID_TOKEN_KEY) == "id-1", "the tokens survive a restart")
	if OS.get_name() in ["Linux", "macOS"]:
		var owner_only := FileAccess.UNIX_READ_OWNER | FileAccess.UNIX_WRITE_OWNER
		var permissions := FileAccess.get_unix_permissions(STORAGE)
		_expect(permissions == owner_only, "the token file is owner-only, got %o" % permissions)
	second.storage_remove(KeycloakLogin.REFRESH_KEY)
	second.storage_remove(KeycloakLogin.ID_TOKEN_KEY)
	_expect(first.storage_get(KeycloakLogin.REFRESH_KEY).is_empty() and not FileAccess.file_exists(STORAGE), "removing every token deletes the file")


func _check_sign_out() -> void:
	var parts := _new_login()
	var login: KeycloakLogin = parts[0]
	var browser: DesktopBrowser = parts[1]
	var opener: FakeOpener = parts[3]
	browser.storage_set(KeycloakLogin.REFRESH_KEY, "refresh-1")
	browser.storage_set(KeycloakLogin.ID_TOKEN_KEY, "id-1")
	login.sign_out()
	_expect(not login.is_signed_in() and not FileAccess.file_exists(STORAGE), "sign-out deletes the token file")
	var expected := ISSUER + "/protocol/openid-connect/logout?client_id=settlers-island&id_token_hint=id-1"
	_expect(opener.opened.size() == 1 and opener.opened[0] == expected, "sign-out opens the realm's logout without a redirect back, got %s" % opener.opened)
	login.free()


func _clear_storage() -> void:
	if FileAccess.file_exists(STORAGE):
		DirAccess.remove_absolute(STORAGE)


func _expect(condition: bool, what: String) -> void:
	if not condition:
		_failures.append(what)
