class_name DesktopBrowser
extends KeycloakLogin.Browser
## The desktop side of the Keycloak login (RFC 8252): the realm opens in the system browser and
## comes back to a one-shot listener on 127.0.0.1, which answers the tab with a small page once the
## code is traded. Tokens live in a file in `user://` that only the owner may read where the OS
## has Unix permissions; on Windows the per-user profile folder of `user://` guards it.

const CALLBACK_PATH := "/callback"
const STORAGE_PATH := "user://auth/keycloak.cfg"
const STORAGE_SECTION := "keycloak"
const TIMEOUT_SECONDS := 300.0
const TIMED_OUT := "The browser did not answer within 5 minutes; press Sign in to try again."
const CANCELLED := "Sign-in cancelled."
## A request head larger than this is not a browser's redirect, bytes.
const MAX_REQUEST_BYTES := 8192
## A connection that sends no complete request in this time is dropped, milliseconds.
const PEER_TIMEOUT_MILLISECONDS := 10000
const MAX_PEERS := 8
const FILE_OWNER_ONLY := FileAccess.UNIX_READ_OWNER | FileAccess.UNIX_WRITE_OWNER
const FOLDER_OWNER_ONLY := FILE_OWNER_ONLY | FileAccess.UNIX_EXECUTE_OWNER

## Opens a URL in the system browser and returns its `Error`; tests replace it.
var open_url: Callable = OS.shell_open
var storage_path := STORAGE_PATH
var timeout_seconds := TIMEOUT_SECONDS
## 0 asks the OS for a free port.
var listen_port := 0

var _server: TCPServer = null
var _port := 0
var _search := ""
## Connections still sending their request: `{"peer": StreamPeerTCP, "bytes": PackedByteArray, "since": msec}`.
var _peers: Array[Dictionary] = []
## The connection that brought the redirect; it gets its page once the code is traded.
var _redirect_peer: StreamPeerTCP = null


func origin() -> String:
	return "http://127.0.0.1:%d" % _port


func pathname() -> String:
	return CALLBACK_PATH


func search() -> String:
	return _search


## The answer is taken once: the cleaned address drops it, as on the web.
func replace_state(url: String) -> void:
	_search = "?" + url.get_slice("?", 1) if url.contains("?") else ""


func assign(url: String) -> Error:
	return open_url.call(url)


func waits_in_app() -> bool:
	return true


func listen() -> String:
	stop_listening()
	_server = TCPServer.new()
	var error := _server.listen(listen_port, "127.0.0.1")
	if error != OK:
		_server = null
		push_warning("DesktopBrowser: cannot listen on 127.0.0.1 (%d)" % error)
		return "Could not prepare the sign-in. Try again."
	_port = _server.get_local_port()
	_search = ""
	return ""


## Serves the listener until the realm's redirect arrives (""), `cancel` closes it, or the timeout.
func wait_for_redirect() -> String:
	var tree := Engine.get_main_loop() as SceneTree
	var deadline := Time.get_ticks_msec() + int(timeout_seconds * 1000.0)
	while _server != null:
		if Time.get_ticks_msec() > deadline:
			stop_listening()
			return TIMED_OUT
		if _serve():
			return ""
		await tree.process_frame
	return CANCELLED


## Shows the browser tab how the sign-in ended and closes its connection.
func answer_redirect(error: String) -> void:
	if _redirect_peer == null:
		return
	var page := success_page() if error.is_empty() else failure_page(error)
	_respond(_redirect_peer, "200 OK", "text/html; charset=utf-8", page)
	_redirect_peer = null


func cancel() -> void:
	stop_listening()


func stop_listening() -> void:
	if _server != null:
		_server.stop()
		_server = null
	for pending in _peers:
		(pending["peer"] as StreamPeerTCP).disconnect_from_host()
	_peers.clear()


## Accepts and reads connections; true once the realm's redirect arrived, which closes the listener.
func _serve() -> bool:
	while _server.is_connection_available() and _peers.size() < MAX_PEERS:
		_peers.append({"peer": _server.take_connection(), "bytes": PackedByteArray(), "since": Time.get_ticks_msec()})
	for pending in _peers.duplicate():
		var target := _read_request(pending)
		if target.is_empty():
			continue
		_peers.erase(pending)
		if _take_redirect(pending["peer"], target):
			return true
	return false


## The request target once the head is complete; "" while it is still arriving. Broken and idle
## connections are answered or dropped here.
func _read_request(pending: Dictionary) -> String:
	var peer: StreamPeerTCP = pending["peer"]
	peer.poll()
	var idle := Time.get_ticks_msec() - int(pending["since"]) > PEER_TIMEOUT_MILLISECONDS
	if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED or idle:
		_drop(pending)
		return ""
	var available := peer.get_available_bytes()
	# Packed arrays are values: the dictionary entry is replaced, not appended to in place.
	if available > 0:
		pending["bytes"] = (pending["bytes"] as PackedByteArray) + (peer.get_data(available)[1] as PackedByteArray)
	var bytes: PackedByteArray = pending["bytes"]
	var head := bytes.get_string_from_ascii()
	if not head.contains("\r\n\r\n") and not head.contains("\n\n") and bytes.size() <= MAX_REQUEST_BYTES:
		return ""
	var target := request_target(head)
	if target.is_empty():
		_respond(peer, "400 Bad Request", "text/plain", "Bad request")
		_drop(pending)
	return target


## Answers a request that is not the redirect and keeps waiting; takes the redirect and closes the listener.
func _take_redirect(peer: StreamPeerTCP, target: String) -> bool:
	if target.get_slice("?", 0) != CALLBACK_PATH:
		_respond(peer, "404 Not Found", "text/plain", "Not found")
		return false
	var query_text := "?" + target.get_slice("?", 1) if target.contains("?") else ""
	var query := KeycloakLogin.parse_query(query_text)
	if not query.has("state") or not (query.has("code") or query.has("error")):
		_respond(peer, "400 Bad Request", "text/plain", "This address only takes the sign-in answer.")
		return false
	_search = query_text
	_redirect_peer = peer
	stop_listening()
	return true


func _drop(pending: Dictionary) -> void:
	(pending["peer"] as StreamPeerTCP).disconnect_from_host()
	_peers.erase(pending)


func _respond(peer: StreamPeerTCP, status: String, content_type: String, body: String) -> void:
	var bytes := body.to_utf8_buffer()
	var head := "HTTP/1.1 %s\r\nContent-Type: %s\r\nContent-Length: %d\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n" % [status, content_type, bytes.size()]
	# A browser that closed the tab meanwhile cannot be told anything; the game shows the outcome too.
	var _ignored := peer.put_data(head.to_utf8_buffer() + bytes)
	peer.disconnect_from_host()


## The target of a `GET` request line such as `GET /callback?code=x HTTP/1.1`; "" for anything else.
static func request_target(head: String) -> String:
	var parts := head.get_slice("\n", 0).strip_edges().split(" ")
	if parts.size() != 3 or parts[0] != "GET" or not parts[1].begins_with("/") or not parts[2].begins_with("HTTP/"):
		return ""
	return parts[1]


static func success_page() -> String:
	return _page("Signed in", "You can close this tab and return to Settler Island.")


static func failure_page(error: String) -> String:
	return _page("Sign in did not work", error.xml_escape() + "<br>Return to Settler Island and press Sign in to try again.")


## A self-contained page in the colours of the game's sign-in card; the empty icon stops a favicon request.
static func _page(title: String, message: String) -> String:
	return """<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><title>Settler Island - %s</title>
<link rel="icon" href="data:,"><meta name="viewport" content="width=device-width, initial-scale=1">
<style>body{margin:0;min-height:100vh;display:flex;align-items:center;justify-content:center;background:#2A1F19;
font-family:system-ui,sans-serif;color:#2E241C}.card{max-width:28rem;margin:1rem;padding:2rem 2.5rem;background:#F4EBD6;
border:4px solid #5A3E2A;border-radius:14px;box-shadow:0 10px 30px rgba(0,0,0,.45);text-align:center}
.band{margin:-2rem -2.5rem 1.5rem;padding:.9rem;background:#5A3E2A;color:#FFE7A6;font:700 1.6rem Georgia,serif;
border-radius:9px 9px 0 0}h1{font:700 1.3rem Georgia,serif;margin:0 0 .6rem}p{margin:0;color:#6E5A44;line-height:1.5}
</style></head><body><div class="card"><div class="band">Settler Island</div><h1>%s</h1><p>%s</p></div></body></html>
""" % [title, title, message]


func storage_get(key: String) -> String:
	return str(_load_storage().get_value(STORAGE_SECTION, key, ""))


func storage_set(key: String, value: String) -> void:
	var config := _load_storage()
	config.set_value(STORAGE_SECTION, key, value)
	_save_storage(config)


func storage_remove(key: String) -> void:
	var config := _load_storage()
	if not config.has_section_key(STORAGE_SECTION, key):
		return
	config.erase_section_key(STORAGE_SECTION, key)
	_save_storage(config)


func _load_storage() -> ConfigFile:
	var config := ConfigFile.new()
	if FileAccess.file_exists(storage_path) and config.load(storage_path) != OK:
		push_warning("DesktopBrowser: cannot read %s" % storage_path)
	return config


## Writes the tokens into an owner-only folder first, so the file is never readable by others even
## before its own permissions are set. An empty store deletes the file.
func _save_storage(config: ConfigFile) -> void:
	if not config.has_section(STORAGE_SECTION):
		if FileAccess.file_exists(storage_path) and DirAccess.remove_absolute(storage_path) != OK:
			push_warning("DesktopBrowser: cannot delete %s" % storage_path)
		return
	var folder := storage_path.get_base_dir()
	DirAccess.make_dir_recursive_absolute(folder)
	_restrict(folder, FOLDER_OWNER_ONLY)
	var error := config.save(storage_path)
	if error != OK:
		push_warning("DesktopBrowser: cannot save %s (%d)" % [storage_path, error])
		return
	_restrict(storage_path, FILE_OWNER_ONLY)


## Windows has no Unix permissions; there the folder of `user://` is private to the user already.
static func _restrict(path: String, permissions: int) -> void:
	if not OS.get_name() in ["Linux", "macOS", "FreeBSD", "NetBSD", "OpenBSD", "BSD"]:
		return
	var error := FileAccess.set_unix_permissions(path, permissions)
	if error != OK:
		push_warning("DesktopBrowser: cannot restrict %s (%d)" % [path, error])
