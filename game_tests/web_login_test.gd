extends SceneTree
## Runs inside a copy of the game project: the web build's server base from the page address, the
## WebSocket URL under a path, the server config with its fallback for old servers, and the
## Keycloak PKCE login against a fake browser and token endpoint.
## Usage: godot --headless --path <copy of game> -s web_login_test.gd

const NetScript := preload("res://scripts/net.gd")
const ISSUER := "https://auth.example.org/realms/game"
const CLIENT := "settlers-island"
const PAGE := "https://example.org/games/settlers-island/"

var _failures: PackedStringArray = []


## The page's location and `sessionStorage` in memory; `assigned` and `replaced` record navigation.
class FakeBrowser:
	extends KeycloakLogin.Browser

	var page_origin := "https://example.org"
	var page_path := "/games/settlers-island/"
	var page_search := ""
	var storage := {}
	var assigned := ""
	var replaced := ""

	func origin() -> String:
		return page_origin

	func pathname() -> String:
		return page_path

	func search() -> String:
		return page_search

	func storage_get(key: String) -> String:
		return str(storage.get(key, ""))

	func storage_set(key: String, value: String) -> void:
		storage[key] = value

	func storage_remove(key: String) -> void:
		storage.erase(key)

	func assign(url: String) -> Error:
		assigned = url
		return OK

	func replace_state(url: String) -> void:
		replaced = url


## Answers token requests from a queue and records them.
class FakeTokenEndpoint:
	extends RefCounted

	var requests: Array[Dictionary] = []
	var replies: Array[Dictionary] = []

	func post(url: String, form: Dictionary) -> Dictionary:
		requests.append({"url": url, "form": form})
		return replies.pop_front() if not replies.is_empty() else {"error": "no reply queued"}


func _initialize() -> void:
	_check_server_base()
	_check_websocket_url()
	_check_server_config()
	_check_server_field()
	_check_pkce()
	_check_redirect_parsing()
	await _check_login_flow()
	await _check_register_flow()
	await _check_refused_state()
	await _check_failed_exchange()
	await _check_refresh()
	_check_sign_out()
	SiTestSupport.finish(self, 0 if _failures.is_empty() else 1, "WEB_LOGIN_OK" if _failures.is_empty() else "WEB_LOGIN_FAILED " + "; ".join(_failures))


func _check_server_base() -> void:
	var cases := [
		["https://example.org", "/games/settlers-island/", "", "https://example.org/games/settlers-island"],
		["https://example.org", "/games/settlers-island/index.html", "", "https://example.org/games/settlers-island"],
		["https://example.org", "/games/settlers-island", "?code=a&state=b", "https://example.org/games/settlers-island"],
		["http://127.0.0.1:8260", "/index.html", "", "http://127.0.0.1:8260"],
		["http://127.0.0.1:8260", "/", "", "http://127.0.0.1:8260"],
		["http://127.0.0.1:8260", "/index.html", "?server=http%3A%2F%2F127.0.0.1%3A8253%2F", "http://127.0.0.1:8253"],
		["https://example.org", "/games/settlers-island/", "?x=1&server=https://other.org/api-base", "https://other.org/api-base"],
	]
	for row in cases:
		var got := ServerConfig.server_from_location(row[0], row[1], row[2])
		_expect(got == row[3], "base of %s%s%s is %s, got %s" % [row[0], row[1], row[2], row[3], got])


func _check_websocket_url() -> void:
	_expect(NetScript.websocket_url("https://example.org/games/settlers-island") == "wss://example.org/games/settlers-island/api/v1/ws", "https with a path keeps the path")
	_expect(NetScript.websocket_url("http://127.0.0.1:8253/") == "ws://127.0.0.1:8253/api/v1/ws", "http without a path")


func _check_server_config() -> void:
	var old_server := ServerConfig.parse(HTTPRequest.RESULT_SUCCESS, 404, "not found".to_utf8_buffer())
	_expect(old_server.error.is_empty() and old_server.guests and not old_server.has_keycloak(), "a 404 means guests and no Keycloak")
	var body := JSON.stringify({"guests": false, "keycloak": {"issuer": ISSUER + "/", "client_id": CLIENT}})
	var accounts := ServerConfig.parse(HTTPRequest.RESULT_SUCCESS, 200, body.to_utf8_buffer())
	_expect(accounts.error.is_empty() and not accounts.guests, "guests off is read")
	_expect(accounts.keycloak_issuer == ISSUER and accounts.keycloak_client_id == CLIENT, "the Keycloak issuer and client are read")
	var guests_only := ServerConfig.parse(HTTPRequest.RESULT_SUCCESS, 200, JSON.stringify({"guests": true, "keycloak": null}).to_utf8_buffer())
	_expect(guests_only.guests and not guests_only.has_keycloak(), "a null keycloak means no sign-in")
	_expect(not ServerConfig.parse(HTTPRequest.RESULT_SUCCESS, 500, PackedByteArray()).error.is_empty(), "a server error is an error")
	_expect(not ServerConfig.parse(HTTPRequest.RESULT_SUCCESS, 200, "[]".to_utf8_buffer()).error.is_empty(), "a body without guests is an error")
	_expect(not ServerConfig.parse(HTTPRequest.RESULT_CANT_CONNECT, 0, PackedByteArray()).error.is_empty(), "no connection is an error")


func _check_server_field() -> void:
	_expect(not ServerConfig.shows_server_field(true, ""), "a web page on its own server hides the Server field")
	_expect(not ServerConfig.shows_server_field(true, "?x=1"), "other parameters keep it hidden")
	_expect(ServerConfig.shows_server_field(true, "?server=http%3A%2F%2F127.0.0.1%3A8253"), "a server parameter shows the field")
	_expect(ServerConfig.shows_server_field(false, ""), "desktop builds keep the field")


func _check_pkce() -> void:
	# RFC 7636, appendix B.
	var challenge := KeycloakLogin.challenge_for("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")
	_expect(challenge == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM", "the RFC 7636 challenge, got %s" % challenge)
	var token := KeycloakLogin.random_token()
	_expect(token.length() == 43 and token != KeycloakLogin.random_token(), "a random token is 43 fresh characters")
	var url_safe := RegEx.create_from_string("^[A-Za-z0-9_-]+$")
	_expect(url_safe.search(token) != null, "a random token is URL-safe: %s" % token)
	var url := KeycloakLogin.authorize_url(ISSUER, CLIENT, PAGE + "?server=a b", "CHALLENGE", "STATE")
	var expected := ISSUER + "/protocol/openid-connect/auth?client_id=settlers-island" \
		+ "&redirect_uri=https%3A%2F%2Fexample.org%2Fgames%2Fsettlers-island%2F%3Fserver%3Da%20b" \
		+ "&response_type=code&scope=openid&code_challenge=CHALLENGE&code_challenge_method=S256&state=STATE"
	_expect(url == expected, "the authorize URL, got %s" % url)


func _check_redirect_parsing() -> void:
	var good := KeycloakLogin.parse_redirect("?state=abc&session_state=x&iss=https%3A%2F%2Fauth&code=c0de.1", "abc")
	_expect(good.get("code") == "c0de.1", "the code of a matching state")
	_expect(KeycloakLogin.parse_redirect("?state=other&code=c", "abc").has("error"), "another state is refused")
	_expect(KeycloakLogin.parse_redirect("?state=abc&code=c", "").has("error"), "no stored state is refused")
	var denied := KeycloakLogin.parse_redirect("?error=access_denied&error_description=no+way&state=abc", "abc")
	_expect(str(denied.get("error", "")).contains("no way"), "the realm's error is shown: %s" % denied)
	var cleaned := KeycloakLogin.page_url("https://example.org", "/games/settlers-island/", "?server=s&state=a&code=b&session_state=c&iss=d")
	_expect(cleaned == "https://example.org/games/settlers-island/?server=s", "the cleaned URL keeps server only, got %s" % cleaned)


func _new_login() -> Array:
	var login := KeycloakLogin.new()
	var browser := FakeBrowser.new()
	var endpoint := FakeTokenEndpoint.new()
	login.browser = browser
	login.post_form = endpoint.post
	login.configure(ISSUER + "/", CLIENT)
	return [login, browser, endpoint]


func _check_login_flow() -> void:
	var parts := _new_login()
	var login: KeycloakLogin = parts[0]
	var browser: FakeBrowser = parts[1]
	var endpoint: FakeTokenEndpoint = parts[2]
	browser.page_search = "?server=https://api.example.org"
	_expect(not login.is_signed_in() and not login.has_redirect(), "a fresh page is signed out")
	login.sign_in()
	var verifier: String = browser.storage.get(KeycloakLogin.VERIFIER_KEY, "")
	var state: String = browser.storage.get(KeycloakLogin.STATE_KEY, "")
	var redirect_uri: String = browser.storage.get(KeycloakLogin.REDIRECT_KEY, "")
	_expect(redirect_uri == PAGE + "?server=https://api.example.org", "the redirect comes back to the game URL, got %s" % redirect_uri)
	_expect(browser.assigned == KeycloakLogin.authorize_url(ISSUER, CLIENT, redirect_uri, KeycloakLogin.challenge_for(verifier), state), "sign-in goes to the authorize URL of the stored verifier")
	browser.page_search = "?server=https://api.example.org&state=%s&session_state=s&iss=i&code=the-code" % state
	_expect(login.has_redirect(), "the redirect is recognised")
	endpoint.replies.append({"access_token": "access-1", "expires_in": 300, "refresh_token": "refresh-1", "id_token": "id-1"})
	var error: String = await login.complete_redirect()
	_expect(error.is_empty(), "the code exchange succeeds: %s" % error)
	_expect(endpoint.requests.size() == 1, "one token request")
	if endpoint.requests.size() == 1:
		var request: Dictionary = endpoint.requests[0]
		var form: Dictionary = request["form"]
		_expect(request["url"] == ISSUER + "/protocol/openid-connect/token", "the token endpoint")
		_expect(form == {"grant_type": "authorization_code", "code": "the-code", "code_verifier": verifier, "redirect_uri": redirect_uri, "client_id": CLIENT}, "the code exchange form: %s" % form)
	_expect(browser.replaced == PAGE + "?server=https://api.example.org", "the URL is cleaned, got %s" % browser.replaced)
	_expect(login.is_signed_in() and not browser.storage.has(KeycloakLogin.VERIFIER_KEY) and not browser.storage.has(KeycloakLogin.STATE_KEY), "signed in, the verifier and state are gone")
	var token: String = await login.access_token()
	_expect(token == "access-1" and endpoint.requests.size() == 1, "a fresh access token is used without a refresh")
	login.free()


func _check_register_flow() -> void:
	var parts := _new_login()
	var login: KeycloakLogin = parts[0]
	var browser: FakeBrowser = parts[1]
	var endpoint: FakeTokenEndpoint = parts[2]
	login.sign_in(true)
	var verifier: String = browser.storage.get(KeycloakLogin.VERIFIER_KEY, "")
	var state: String = browser.storage.get(KeycloakLogin.STATE_KEY, "")
	var redirect_uri: String = browser.storage.get(KeycloakLogin.REDIRECT_KEY, "")
	var expected := KeycloakLogin.authorize_url(ISSUER, CLIENT, redirect_uri, KeycloakLogin.challenge_for(verifier), state).replace("/auth?", "/registrations?")
	_expect(browser.assigned.begins_with(ISSUER + "/protocol/openid-connect/registrations?"), "register goes to the registrations endpoint, got %s" % browser.assigned)
	_expect(browser.assigned == expected, "register carries the same PKCE parameters as sign-in, got %s" % browser.assigned)
	_expect(state.length() == 43 and verifier.length() == 43, "register stores a fresh verifier and state")
	browser.page_search = "?state=%s&session_state=s&code=new-code" % state
	endpoint.replies.append({"access_token": "access-r", "expires_in": 300, "refresh_token": "refresh-r"})
	var error: String = await login.complete_redirect()
	_expect(error.is_empty() and login.is_signed_in(), "the redirect after registering signs in: %s" % error)
	_expect(endpoint.requests.size() == 1 and endpoint.requests[0]["form"]["code_verifier"] == verifier, "the registration code is traded with the stored verifier")
	login.free()


func _check_refused_state() -> void:
	var parts := _new_login()
	var login: KeycloakLogin = parts[0]
	var browser: FakeBrowser = parts[1]
	var endpoint: FakeTokenEndpoint = parts[2]
	login.sign_in()
	browser.page_search = "?state=forged&code=stolen"
	endpoint.replies.append({"access_token": "access-1", "expires_in": 300, "refresh_token": "refresh-1"})
	var error: String = await login.complete_redirect()
	_expect(not error.is_empty() and endpoint.requests.is_empty(), "a foreign state sends no token request")
	_expect(not login.is_signed_in() and browser.replaced == PAGE, "a foreign state signs nobody in and still cleans the URL")
	login.free()


func _check_failed_exchange() -> void:
	var parts := _new_login()
	var login: KeycloakLogin = parts[0]
	var browser: FakeBrowser = parts[1]
	var endpoint: FakeTokenEndpoint = parts[2]
	login.sign_in()
	var state := str(KeycloakLogin.parse_query(browser.assigned.get_slice("?", 1)).get("state", ""))
	browser.page_search = "?state=%s&code=used&session_state=s" % state
	endpoint.replies.append({"error": "invalid_grant", "error_description": "Code not valid"})
	var error: String = await login.complete_redirect()
	_expect(error.begins_with("Signing in failed (Code not valid)") and error.ends_with("try again."), "a refused code is explained plainly, got %s" % error)
	_expect(browser.replaced == PAGE and not login.is_signed_in(), "a refused code cleans the URL and signs nobody in")
	_expect(not browser.storage.has(KeycloakLogin.STATE_KEY) and not browser.storage.has(KeycloakLogin.VERIFIER_KEY), "a refused code leaves nothing to replay")
	browser.page_search = ""
	var assigned_before := browser.assigned
	var replay: String = await login.complete_redirect()
	_expect(not replay.is_empty() and endpoint.requests.size() == 1 and browser.assigned == assigned_before, "a replay sends no token request and starts no sign-in")
	login.free()


func _check_refresh() -> void:
	var parts := _new_login()
	var login: KeycloakLogin = parts[0]
	var browser: FakeBrowser = parts[1]
	var endpoint: FakeTokenEndpoint = parts[2]
	# A reload: only the refresh token survived in sessionStorage.
	browser.storage[KeycloakLogin.REFRESH_KEY] = "refresh-1"
	endpoint.replies.append({"access_token": "access-2", "expires_in": 10, "refresh_token": "refresh-2"})
	endpoint.replies.append({"access_token": "access-3", "expires_in": 300, "refresh_token": "refresh-3"})
	var first: String = await login.access_token()
	_expect(first == "access-2", "a reload refreshes, got %s" % first)
	_expect(endpoint.requests.size() == 1 and endpoint.requests[0]["form"] == {"grant_type": "refresh_token", "refresh_token": "refresh-1", "client_id": CLIENT}, "the refresh form")
	var second: String = await login.access_token()
	_expect(second == "access-3" and browser.storage[KeycloakLogin.REFRESH_KEY] == "refresh-3", "a token within the margin of its expiry is refreshed and the new refresh token kept")
	endpoint.replies.append({"error": "invalid_grant", "error_description": "Session not active"})
	login._access_expires_at = 0.0
	var third: String = await login.access_token()
	_expect(third.is_empty() and not login.is_signed_in(), "a refused refresh signs out")
	login.free()


func _check_sign_out() -> void:
	var parts := _new_login()
	var login: KeycloakLogin = parts[0]
	var browser: FakeBrowser = parts[1]
	browser.storage[KeycloakLogin.REFRESH_KEY] = "refresh-1"
	browser.storage[KeycloakLogin.ID_TOKEN_KEY] = "id-1"
	login.sign_out()
	_expect(browser.storage.is_empty(), "sign-out clears the storage")
	var expected := ISSUER + "/protocol/openid-connect/logout?client_id=settlers-island&post_logout_redirect_uri=https%3A%2F%2Fexample.org%2Fgames%2Fsettlers-island%2F&id_token_hint=id-1"
	_expect(browser.assigned == expected, "sign-out goes to the realm's logout, got %s" % browser.assigned)
	login.free()


func _expect(condition: bool, what: String) -> void:
	if not condition:
		_failures.append(what)
