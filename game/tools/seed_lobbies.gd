extends SceneTree
## Fills a local server's lobby list for trying the lobby browser: six lobbies (locked, running with bots, waiting with
## one to three people, other rules, turn times and points), each from its own guests. A waiting lobby closes when its
## people disconnect, so the guests stay connected until Ctrl-C (or the optional number of seconds). The server needs
## guests on and room for about ten guest sessions at once (SETTLER_SESSION_BURST=20). Locked lobbies use "fish".
## Usage: godot --headless --path game -s tools/seed_lobbies.gd -- http://127.0.0.1:<port> [seconds]

const PASSWORD := "fish"
const KEEPALIVE_MS := 60_000
const PLANS := [
	{"owner": "Ada", "name": "Ada's table", "seats": 4, "bots": 1, "humans": ["Gus"]},
	{"owner": "Bram", "name": "Friday night", "seats": 3, "locked": true, "turn": 120, "humans": ["Hana"]},
	{"owner": "Cleo", "name": "Harbour league", "seats": 4, "bots": 3, "start": true, "points": 12,
		"rules": ["even_dice", "harbour_master"], "away": "WaitForPlayer"},
	{"owner": "Dario", "name": "The longest lobby name we allow", "seats": 4, "turn": 60, "difficulty": "Random",
		"rules": ["newcomer_shelter"], "humans": ["Ines", "Jon"]},
	{"owner": "Eda", "name": "Quick three", "seats": 3, "bots": 2, "points": 6},
	{"owner": "Finn", "name": "Locked and running", "seats": 3, "bots": 2, "locked": true, "start": true},
]

var _base := ""
var _end := -1
var _session := SiSessionClient.new()
var _clients: Array[SiClient] = []
var _next_keepalive := 0


func _init() -> void:
	var arguments := OS.get_cmdline_user_args()
	if arguments.is_empty():
		printerr("usage: -s tools/seed_lobbies.gd -- <server url> [seconds]")
		quit(1)
		return
	_base = arguments[0]
	if arguments.size() > 1:
		_end = Time.get_ticks_msec() + int(arguments[1]) * 1000
	root.add_child.call_deferred(_session)
	_session.failed.connect(func(reason: String, _error: SiHttpError) -> void: _fail("guest session: %s" % reason))
	_seed.call_deferred()


func _process(_delta: float) -> bool:
	_keep_alive()
	return _end >= 0 and Time.get_ticks_msec() > _end


## The server closes a connection that sends nothing for five minutes, so every guest asks for one lobby each minute.
func _keep_alive() -> void:
	if Time.get_ticks_msec() < _next_keepalive:
		return
	_next_keepalive = Time.get_ticks_msec() + KEEPALIVE_MS
	for client: SiClient in _clients:
		client.send_list_lobbies(0, 1)


func _seed() -> void:
	for plan: Dictionary in PLANS:
		await _open(plan)
		print("seeded %s" % plan["name"])
	print("SEEDED %d lobbies; Ctrl-C closes them" % PLANS.size())


func _open(plan: Dictionary) -> void:
	var owner := await _welcomed(plan["owner"])
	var rules := SiRuleOptions.new()
	for key: String in plan.get("rules", []):
		rules.set(key, true)
	var password: Variant = PASSWORD if plan.get("locked", false) else null
	owner.send_create_lobby(plan["name"], plan["seats"], plan.get("away", SiAwayPolicy.BOT_TAKES_OVER),
		plan.get("difficulty", SiDifficulty.HEURISTIC), password, plan.get("points", 10), rules, null, plan.get("turn", 0))
	var state: SiServerMessageLobbyState = await owner.lobby_state_received
	for bot in plan.get("bots", 0):
		owner.send_add_bot(plan.get("difficulty", SiDifficulty.HEURISTIC))
		await owner.lobby_state_received
	for guest_name: String in plan.get("humans", []):
		var guest := await _welcomed(guest_name)
		guest.send_join_lobby(state.lobby.info.id, password)
		await guest.lobby_state_received
	if plan.get("start", false):
		owner.send_start_game()
		await owner.game_started_received


## A guest connected and welcomed; it stays in the tree, so its connection stays open.
func _welcomed(guest_name: String) -> SiClient:
	_session.request_guest_session(_base, guest_name)
	var session: SiGuestSession = await _session.guest_session_received
	var client := SiClient.new()
	root.add_child(client)
	client.error_received.connect(func(message: SiServerMessageError) -> void: _fail("%s: %s" % [guest_name, message.message]))
	client.disconnected.connect(func(code: int, reason: String) -> void: _fail("%s disconnected %d %s" % [guest_name, code, reason]))
	client.connect_to_url(_base.replace("http://", "ws://") + SiLimits.WEBSOCKET_ROUTE)
	await client.connected
	client.send_authenticate(session.token)
	await client.welcome_received
	_clients.append(client)
	return client


func _fail(reason: String) -> void:
	printerr("seed_lobbies: %s" % reason)
	quit(1)
