extends SceneTree
## Runs inside a copy of the game project with its `Net` autoload and no server: "Save as account" shows only for an
## online guest of a server with Keycloak; a finished sign-in sends the guest and account tokens to the upgrade route,
## then forgets the guest token and continues as the account; a refused upgrade keeps the guest and drops the account;
## the web page marks the upgrade as pending before it leaves for the realm.
## Usage: godot --headless --path <copy of game> -s guest_upgrade_test.gd

const SERVER := "http://127.0.0.1:1"
const GUEST_TOKEN := "guest.token.signature"
const ISSUER := "https://auth.example.org/realms/game"

var _failures: PackedStringArray = []
var _net: Node


## Records the upgrade request and answers it as the server would.
class FakeUpgradeClient:
	extends SiSessionClient

	var requests: Array[Dictionary] = []
	var refusal: SiErrorCode = null

	func request_upgrade(base_url: String, guest_token: String, account_token: String) -> Error:
		requests.append({"url": base_url, "guest": guest_token, "account": account_token})
		if refusal == null:
			upgraded_received.emit.call_deferred(SiUpgraded.from_dict({"user": {"id": "u1", "name": "Ada", "kind": "Account"}}))
			return OK
		failed.emit.call_deferred("refused", SiHttpError.from_dict({"code": {"type": "AccountAlreadyLinked"}, "message": "linked"}))
		return OK


## `sessionStorage` in memory; `assigned` records where the page went.
class FakeBrowser:
	extends KeycloakLogin.Browser

	var storage := {}
	var assigned := ""

	func origin() -> String:
		return "https://example.org"

	func pathname() -> String:
		return "/games/settlers-island/"

	func storage_get(key: String) -> String:
		return str(storage.get(key, ""))

	func storage_set(key: String, value: String) -> void:
		storage[key] = value

	func storage_remove(key: String) -> void:
		storage.erase(key)

	func assign(url: String) -> Error:
		assigned = url
		return OK


func _initialize() -> void:
	_net = root.get_node("Net")
	_run.call_deferred()


func _run() -> void:
	await _check_button()
	await _check_upgrade()
	await _check_refused_upgrade()
	_check_pending_marker()
	SiTestSupport.finish(self, 0 if _failures.is_empty() else 1, "GUEST_UPGRADE_OK" if _failures.is_empty() else "GUEST_UPGRADE_FAILED " + "; ".join(_failures))


func _expect(condition: bool, what: String) -> void:
	if not condition:
		_failures.append(what)


func _user(kind: String) -> SiUser:
	return SiUser.from_dict({"id": "u1", "name": "Ada", "kind": kind})


func _shows_button() -> bool:
	# Loaded at run time: the menu names the `Net` autoload, which a `-s` script cannot see while it compiles.
	var menu: Node = load("res://scripts/screens/menu_column.gd").new()
	root.add_child(menu)
	menu.add_quit_button()
	var shown: bool = menu.find_child("UpgradeButton", true, false) != null
	menu.free()
	return shown


func _check_button() -> void:
	_net.keycloak.configure(ISSUER, "settlers-island")
	_net.user = _user("Guest")
	_expect(_shows_button(), "an online guest of a Keycloak server sees the button")
	_net.user = _user("Account")
	_expect(not _shows_button(), "an account does not see the button")
	_net.user = null
	_expect(not _shows_button(), "an offline player does not see the button")
	_net.user = _user("Guest")
	_net.keycloak.configure("", "")
	_expect(not _shows_button(), "a server without Keycloak offers no button")
	_net.user = null


## A signed-in account whose refresh answers with `access-1`.
func _sign_in_account() -> void:
	var browser := FakeBrowser.new()
	browser.storage[KeycloakLogin.REFRESH_KEY] = "refresh-1"
	_net.keycloak.browser = browser
	_net.keycloak.post_form = func(_url: String, _form: Dictionary) -> Dictionary: return {"access_token": "access-1", "expires_in": 300}
	_net.keycloak.configure(ISSUER, "settlers-island")


func _store_guest() -> void:
	_net.server_http = SERVER
	_net.user_name = "Ada"
	_net.set("_token", GUEST_TOKEN)
	_net.call("_store_token")


func _check_upgrade() -> void:
	var client := FakeUpgradeClient.new()
	_net.upgrade_client = client
	_sign_in_account()
	_store_guest()
	var failure: String = await _net.finish_upgrade(GUEST_TOKEN)
	_expect(failure.is_empty(), "the upgrade succeeds: %s" % failure)
	_expect(client.requests == [{"url": SERVER, "guest": GUEST_TOKEN, "account": "access-1"}], "the upgrade carries both tokens: %s" % [client.requests])
	_expect(_net.stored_token(SERVER, "Ada").is_empty(), "the guest token is forgotten")
	_expect(_net.get("_account") == true, "the player continues as the account")
	_net.stop()
	client.free()


func _check_refused_upgrade() -> void:
	var client := FakeUpgradeClient.new()
	client.refusal = SiErrorCodeAccountAlreadyLinked.new()
	_net.upgrade_client = client
	_sign_in_account()
	_store_guest()
	var failure: String = await _net.finish_upgrade(GUEST_TOKEN)
	_expect(failure == ErrorText.sentence(client.refusal), "a linked account says so: %s" % failure)
	_expect(_net.stored_token(SERVER, "Ada") == GUEST_TOKEN, "the guest keeps the token")
	_expect(not _net.keycloak.is_signed_in(), "the refused account is not kept signed in")
	client.free()


func _check_pending_marker() -> void:
	var browser := FakeBrowser.new()
	_net.keycloak.browser = browser
	_net.keycloak.configure(ISSUER, "settlers-island")
	_net.user = _user("Guest")
	_net.upgrade_guest()
	_expect(browser.assigned.contains("/registrations?"), "the page leaves for the registration: %s" % browser.assigned)
	_expect(_net.keycloak.take_upgrade_pending(), "the upgrade is pending while the page is away")
	_expect(not _net.keycloak.take_upgrade_pending(), "reading the marker clears it")
	_net.user = null
