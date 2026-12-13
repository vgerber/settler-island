class_name KeycloakLogin
extends Node
## Keycloak sign-in: authorization code flow with PKCE S256. On the web `sign_in` leaves the page
## for the realm and back on the game URL `complete_redirect` trades the code; the refresh token lives
## in `sessionStorage`, so a reload stays signed in. On the desktop (`DesktopBrowser`) the system
## browser comes back to a loopback listener, `await_redirect` trades the code, and the tokens live in
## a file in `user://`. `access_token` refreshes.

const VERIFIER_KEY := "settler_island.pkce_verifier"
const STATE_KEY := "settler_island.pkce_state"
const REDIRECT_KEY := "settler_island.redirect_uri"
const REFRESH_KEY := "settler_island.refresh_token"
const ID_TOKEN_KEY := "settler_island.id_token"
## Set while the web page is away at the realm to turn a guest into an account, so its return finishes the upgrade.
const UPGRADE_KEY := "settler_island.upgrade_pending"
## Query parameters the realm adds to the redirect; the cleaned URL drops them.
const REDIRECT_PARAMETERS: PackedStringArray = ["code", "state", "session_state", "iss", "error", "error_description", "error_uri"]
## An access token this close to its expiry is refreshed before use, seconds.
const EXPIRY_MARGIN_SECONDS := 30.0
const RANDOM_BYTES := 32
## Shown when the code could not be traded for tokens; the sign-in is not retried on its own.
const AUTH_PATH := "/protocol/openid-connect/auth?"
const REGISTRATION_PATH := "/protocol/openid-connect/registrations?"
const EXCHANGE_FAILED := "Signing in did not work. Press Sign in to try again."

## The page's location, storage and navigation: `WebBrowser` on the web, `DesktopBrowser` elsewhere.
class Browser:
	extends RefCounted

	func origin() -> String:
		return ""

	func pathname() -> String:
		return ""

	func search() -> String:
		return ""

	func storage_get(_key: String) -> String:
		return ""

	func storage_set(_key: String, _value: String) -> void:
		pass

	func storage_remove(_key: String) -> void:
		pass

	func assign(_url: String) -> Error:
		return OK

	func replace_state(_url: String) -> void:
		pass

	## True when the realm's answer comes back to this running game rather than to a new page load.
	func waits_in_app() -> bool:
		return false

	## Prepares to receive the realm's answer before `origin` is read; "" or why it cannot.
	func listen() -> String:
		return ""

	func wait_for_redirect() -> String:
		return ""

	func answer_redirect(_error: String) -> void:
		pass

	func cancel() -> void:
		pass


class WebBrowser:
	extends Browser

	func origin() -> String:
		return str(JavaScriptBridge.eval("window.location.origin"))

	func pathname() -> String:
		return str(JavaScriptBridge.eval("window.location.pathname"))

	func search() -> String:
		return str(JavaScriptBridge.eval("window.location.search"))

	func storage_get(key: String) -> String:
		var value: Variant = JavaScriptBridge.eval("window.sessionStorage.getItem(%s)" % JSON.stringify(key))
		return "" if value == null else str(value)

	func storage_set(key: String, value: String) -> void:
		JavaScriptBridge.eval("window.sessionStorage.setItem(%s, %s)" % [JSON.stringify(key), JSON.stringify(value)])

	func storage_remove(key: String) -> void:
		JavaScriptBridge.eval("window.sessionStorage.removeItem(%s)" % JSON.stringify(key))

	func assign(url: String) -> Error:
		JavaScriptBridge.eval("window.location.assign(%s)" % JSON.stringify(url))
		return OK

	func replace_state(url: String) -> void:
		JavaScriptBridge.eval("window.history.replaceState(null, '', %s)" % JSON.stringify(url))


var browser: Browser = WebBrowser.new() if OS.has_feature("web") else DesktopBrowser.new()
## Posts a form to a URL and returns the JSON reply, or `{"error": reason}`; tests replace it.
var post_form: Callable
var issuer: String = ""
var client_id: String = ""

var _access_token: String = ""
## Unix time at which `_access_token` expires.
var _access_expires_at: float = 0.0


func _init() -> void:
	post_form = _post_form


## The web page leaves for the realm and comes back; a desktop build opens the system browser.
static func is_supported() -> bool:
	return OS.has_feature("web") or OS.has_feature("pc")


func configure(new_issuer: String, new_client_id: String) -> void:
	issuer = new_issuer.trim_suffix("/")
	client_id = new_client_id


func is_signed_in() -> bool:
	return not browser.storage_get(REFRESH_KEY).is_empty()


## True when the page was opened by the realm's redirect back to the game.
func has_redirect() -> bool:
	var query := parse_query(browser.search())
	return query.has("state") and (query.has("code") or query.has("error"))


## Opens the realm's login, or its registration page with `register`; either comes back to the
## redirect URI with a code. Returns "" or why the sign-in could not start.
func sign_in(register: bool = false) -> String:
	var failure := browser.listen()
	if not failure.is_empty():
		return failure
	var verifier := random_token()
	var state := random_token()
	var redirect_uri := page_url(browser.origin(), browser.pathname(), browser.search())
	browser.storage_set(VERIFIER_KEY, verifier)
	browser.storage_set(STATE_KEY, state)
	browser.storage_set(REDIRECT_KEY, redirect_uri)
	var url := authorize_url(issuer, client_id, redirect_uri, challenge_for(verifier), state)
	var error := browser.assign(url.replace(AUTH_PATH, REGISTRATION_PATH) if register else url)
	if error == OK:
		return ""
	browser.cancel()
	push_warning("KeycloakLogin: cannot open the browser (%d)" % error)
	return "Could not open your browser. Open the sign-in page yourself, or try again."


## True on the desktop, where `await_redirect` follows `sign_in`; the web page leaves instead.
func waits_in_app() -> bool:
	return browser.waits_in_app()


## Waits for the browser's answer to `sign_in` and trades its code; "" when signed in, else why not,
## such as `DesktopBrowser.CANCELLED`. The browser tab is told the outcome.
func await_redirect() -> String:
	var failure: String = await browser.wait_for_redirect()
	if not failure.is_empty():
		return failure
	var error: String = await complete_redirect()
	browser.answer_redirect(error)
	return error


func cancel_sign_in() -> void:
	browser.cancel()


## Trades the redirect's code for tokens and cleans the URL; returns "" or why it failed.
func complete_redirect() -> String:
	var expected_state := browser.storage_get(STATE_KEY)
	var verifier := browser.storage_get(VERIFIER_KEY)
	var redirect_uri := browser.storage_get(REDIRECT_KEY)
	for key in [STATE_KEY, VERIFIER_KEY, REDIRECT_KEY]:
		browser.storage_remove(key)
	var search := browser.search()
	browser.replace_state(page_url(browser.origin(), browser.pathname(), search))
	var redirect := parse_redirect(search, expected_state)
	if redirect.has("error"):
		return str(redirect["error"])
	if verifier.is_empty() or redirect_uri.is_empty():
		return "The sign-in was started in another tab; sign in again."
	var form := {
		"grant_type": "authorization_code",
		"code": redirect["code"],
		"code_verifier": verifier,
		"redirect_uri": redirect_uri,
		"client_id": client_id,
	}
	var failure := await _request_tokens(form)
	if failure.is_empty():
		return ""
	push_warning("KeycloakLogin: exchange failed: %s" % failure)
	return EXCHANGE_FAILED


## A valid access token, refreshed when it is about to expire; "" when the session is gone.
func access_token() -> String:
	if not _access_token.is_empty() and Time.get_unix_time_from_system() < _access_expires_at - EXPIRY_MARGIN_SECONDS:
		return _access_token
	var refresh_token := browser.storage_get(REFRESH_KEY)
	if refresh_token.is_empty():
		return ""
	var form := {"grant_type": "refresh_token", "refresh_token": refresh_token, "client_id": client_id}
	var error := await _request_tokens(form)
	if not error.is_empty():
		push_warning("KeycloakLogin: refresh failed: %s" % error)
		return ""
	return _access_token


## Forgets the tokens and ends the realm session. The web page comes back to the game; the desktop
## leaves the realm's own "logged out" page in the system browser, as no listener waits for it.
func sign_out() -> void:
	var id_token := browser.storage_get(ID_TOKEN_KEY)
	forget_tokens()
	var back := "" if browser.waits_in_app() else page_url(browser.origin(), browser.pathname(), browser.search())
	var error := browser.assign(logout_url(issuer, client_id, back, id_token))
	if error != OK:
		push_warning("KeycloakLogin: cannot open the logout page (%d)" % error)


## Drops the tokens without leaving the page, for an account that must not stay signed in.
func forget_tokens() -> void:
	for key in [REFRESH_KEY, ID_TOKEN_KEY, VERIFIER_KEY, STATE_KEY, REDIRECT_KEY, UPGRADE_KEY]:
		browser.storage_remove(key)
	_access_token = ""
	_access_expires_at = 0.0


func mark_upgrade_pending() -> void:
	browser.storage_set(UPGRADE_KEY, "1")


## True once for the return of a sign-in that started as an upgrade; reading it clears it.
func take_upgrade_pending() -> bool:
	var pending := not browser.storage_get(UPGRADE_KEY).is_empty()
	browser.storage_remove(UPGRADE_KEY)
	return pending


func _request_tokens(form: Dictionary) -> String:
	var reply: Dictionary = await post_form.call(issuer + "/protocol/openid-connect/token", form)
	if reply.has("error"):
		# A refused refresh token cannot recover; the player signs in again.
		browser.storage_remove(REFRESH_KEY)
		return str(reply.get("error_description", reply["error"]))
	var access := str(reply.get("access_token", ""))
	if access.is_empty():
		return "The sign-in did not work. Press Sign in to try again."
	_access_token = access
	_access_expires_at = Time.get_unix_time_from_system() + float(reply.get("expires_in", 0))
	if reply.has("refresh_token"):
		browser.storage_set(REFRESH_KEY, str(reply["refresh_token"]))
	if reply.has("id_token"):
		browser.storage_set(ID_TOKEN_KEY, str(reply["id_token"]))
	return ""


func _post_form(url: String, form: Dictionary) -> Dictionary:
	var http := HTTPRequest.new()
	add_child(http)
	var headers: PackedStringArray = ["Content-Type: application/x-www-form-urlencoded"]
	var request_error := http.request(url, headers, HTTPClient.METHOD_POST, form_encode(form))
	if request_error != OK:
		http.queue_free()
		return {"error": "cannot send the request to %s (%d)" % [url, request_error]}
	var reply: Array = await http.request_completed
	http.queue_free()
	if reply[0] != HTTPRequest.RESULT_SUCCESS:
		return {"error": "cannot reach the sign-in server (result %d)" % reply[0]}
	var data: Variant = JSON.parse_string((reply[3] as PackedByteArray).get_string_from_utf8())
	if not data is Dictionary:
		return {"error": "the sign-in server answered status %d" % reply[1]}
	return data


## A URL-safe random string of `RANDOM_BYTES` bytes, for the verifier and the state.
static func random_token() -> String:
	return base64url(Crypto.new().generate_random_bytes(RANDOM_BYTES))


## The S256 code challenge of RFC 7636: base64url of the verifier's SHA-256.
static func challenge_for(verifier: String) -> String:
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_SHA256)
	hashing.update(verifier.to_ascii_buffer())
	return base64url(hashing.finish())


static func base64url(bytes: PackedByteArray) -> String:
	return Marshalls.raw_to_base64(bytes).replace("+", "-").replace("/", "_").rstrip("=")


static func authorize_url(realm_issuer: String, client: String, redirect_uri: String, challenge: String, state: String) -> String:
	return realm_issuer + AUTH_PATH + form_encode({
		"client_id": client,
		"redirect_uri": redirect_uri,
		"response_type": "code",
		"scope": "openid",
		"code_challenge": challenge,
		"code_challenge_method": "S256",
		"state": state,
	})


## Without `redirect_uri` the realm shows its own page; with `id_token` it asks no confirmation.
static func logout_url(realm_issuer: String, client: String, redirect_uri: String, id_token: String) -> String:
	var parameters := {"client_id": client}
	if not redirect_uri.is_empty():
		parameters["post_logout_redirect_uri"] = redirect_uri
	if not id_token.is_empty():
		parameters["id_token_hint"] = id_token
	return realm_issuer + "/protocol/openid-connect/logout?" + form_encode(parameters)


## The code of the realm's redirect as `{"code": ...}`, or `{"error": reason}` when it carries an
## error or a state other than the one this tab sent.
static func parse_redirect(search: String, expected_state: String) -> Dictionary:
	var query := parse_query(search)
	if expected_state.is_empty() or str(query.get("state", "")) != expected_state:
		return {"error": "The sign-in answer does not belong to this tab; sign in again."}
	if query.has("error"):
		return {"error": "Sign-in refused: %s" % query.get("error_description", query["error"])}
	if str(query.get("code", "")).is_empty():
		return {"error": "The sign-in answer has no code."}
	return {"code": query["code"]}


## The page URL without the realm's redirect parameters; other parameters such as `server` stay.
static func page_url(page_origin: String, page_path: String, search: String) -> String:
	var kept: PackedStringArray = []
	for pair in search.trim_prefix("?").split("&", false):
		if not pair.get_slice("=", 0).uri_decode() in REDIRECT_PARAMETERS:
			kept.append(pair)
	var url := page_origin + page_path
	return url if kept.is_empty() else url + "?" + "&".join(kept)


static func parse_query(search: String) -> Dictionary:
	var query := {}
	for pair in search.trim_prefix("?").split("&", false):
		var separator := pair.find("=")
		if separator < 0:
			query[pair.uri_decode()] = ""
			continue
		query[pair.left(separator).uri_decode()] = pair.substr(separator + 1).replace("+", " ").uri_decode()
	return query


static func form_encode(parameters: Dictionary) -> String:
	var pairs: PackedStringArray = []
	for key in parameters:
		pairs.append("%s=%s" % [str(key).uri_encode(), str(parameters[key]).uri_encode()])
	return "&".join(pairs)
