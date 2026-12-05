class_name ServerConfig
extends RefCounted
## Where the server is and what it allows at login, from `GET /api/v1/config` (`SiServerConfig`). A
## server without the route predates the guest switch and takes guests; `SiSessionClient.request_config`
## cannot tell that 404 from other failures, so this reads the reply itself.

var guests: bool = true
## Empty while the server has no Keycloak login.
var keycloak_issuer: String = ""
var keycloak_client_id: String = ""
## Why the config could not be read; empty on success.
var error: String = ""


## On the web: the `server` query parameter, else the page's origin and path without `index.html`
## and the trailing slash, so the game finds its API under whatever path serves it.
static func server_from_location(origin: String, pathname: String, search: String) -> String:
	var from_query := str(KeycloakLogin.parse_query(search).get("server", "")).strip_edges()
	if not from_query.is_empty():
		return from_query.trim_suffix("/")
	return (origin + pathname.trim_suffix("index.html")).trim_suffix("/")


## The Server field is for desktop builds and for a web page pointed elsewhere with `server=`; a web
## page talks to the server that hosts it.
static func shows_server_field(web: bool, search: String) -> bool:
	return not web or KeycloakLogin.parse_query(search).has("server")


## Reads the config of the server at `base_url`; `parent` holds the request while it runs.
static func fetch(parent: Node, base_url: String) -> ServerConfig:
	var http := HTTPRequest.new()
	parent.add_child(http)
	var url := base_url.strip_edges().trim_suffix("/") + SiLimits.CONFIG_ROUTE
	var request_error := http.request(url)
	if request_error != OK:
		http.queue_free()
		return failure("cannot send the request to %s (%d)" % [url, request_error])
	var reply: Array = await http.request_completed
	http.queue_free()
	return parse(reply[0], reply[1], reply[3])


## The config from an `HTTPRequest` result, status and body.
static func parse(result: int, status: int, body: PackedByteArray) -> ServerConfig:
	if result != HTTPRequest.RESULT_SUCCESS:
		return failure("cannot reach the server (result %d)" % result)
	if status == HTTPClient.RESPONSE_NOT_FOUND:
		return ServerConfig.new()
	if status != HTTPClient.RESPONSE_OK:
		return failure("the server answered status %d" % status)
	var data: Variant = JSON.parse_string(body.get_string_from_utf8())
	if not data is Dictionary or not data.get("guests") is bool:
		return failure("the server's config is not readable")
	if data.get("keycloak") != null and not data["keycloak"] is Dictionary:
		return failure("the server's config is not readable")
	var decoded := SiServerConfig.from_dict(data)
	var config := ServerConfig.new()
	config.guests = decoded.guests
	if decoded.keycloak != null:
		config.keycloak_issuer = decoded.keycloak.issuer.trim_suffix("/")
		config.keycloak_client_id = decoded.keycloak.client_id
	return config


static func failure(reason: String) -> ServerConfig:
	var config := ServerConfig.new()
	config.error = reason
	return config


func has_keycloak() -> bool:
	return not keycloak_issuer.is_empty() and not keycloak_client_id.is_empty()
