class_name TableHud
extends Node3D
## The 3D counterpart of `Hud`, built of meshes standing on the table: the prompt sign says what to do, the own hand
## tray holds the cards and the supply rack builds (Roll and End turn are on the own status card). It follows the
## `EventPlayer` and reads only it, never `Net`; `HudLegal` and `HudText` decide what is enabled and said, as in the 2D HUD. The 2D HUD still arms build kinds, so it tells the armed kind here.

const SIGN_LONG_TEXT := 26
const SIGN_LONGER_TEXT := 44
const SIGN_TEXT_HEIGHTS: Array[float] = [0.2, 0.15, 0.115]
## The fixtures are drawn larger than the art's units so their text reads from the default camera (layout map of
## doc/design/hud-drafts/crafted-table.md: the sign is about 470 px wide at 1600x900).
const SIGN_SCALE := 1.45

## A row of the supply rack was clicked: arm or disarm that build kind; the 2D HUD owns the armed kind.
signal build_requested(kind: Script)
## A development card of the hand was clicked.
signal play_requested(card: String)

var sign_node := Node3D.new()
var hand: OwnHand = null
var supply: OwnSupply = null

var stations: SeatStations = null
var bank: TableBank
var menus: TableMenus
## What is in the air; the hand, the rack and the stations show their counts after the flights.
var holds := CountHolds.new()

var _player: EventPlayer = null
var _legal: HudLegal = null
var _names := SeatNames.new()
var _armed: Script = null
var _tab := MeshInstance3D.new()
var _sign_label: Label3D = null
var _refresh_queued := false


func _init(controls: TableControls, seat_stations: SeatStations, rig: CameraRig) -> void:
	stations = seat_stations
	name = "TableHud"
	add_child(stations)
	_build_sign()
	hand = OwnHand.new(controls)
	hand.play_requested.connect(play_requested.emit)
	hand.discard_chosen.connect(_player_act)
	add_child(hand)
	supply = OwnSupply.new(controls)
	supply.build_requested.connect(build_requested.emit)
	add_child(supply)
	bank = TableBank.new(controls)
	add_child(bank)
	menus = TableMenus.new(controls, rig)
	add_child(menus)
	hand.give_requested.connect(bank.mat.add_give)
	bank.mat.refreshed.connect(_offer_giving)


## Stands the fixtures on the sea at the anchors; called again whenever the layout changes.
func place(anchors: BankAnchors, board_bounds: Rect2) -> void:
	sign_node.position = anchors.sign_point()
	hand.position = anchors.hand_point()
	supply.position = anchors.rack_point()
	stations.refresh()
	bank.place(anchors, stations.anchors, board_bounds)
	menus.place(anchors)


## Shows the counts `count_holds` lets through and redraws whenever it changes.
func use_holds(count_holds: CountHolds) -> void:
	holds = count_holds
	stations.holds = count_holds
	bank.holds = count_holds
	count_holds.changed.connect(bank.refresh)
	count_holds.changed.connect(_queue_refresh)


## Follows `event_player`; `seat_names` are the names the prompt uses.
func bind(event_player: EventPlayer, seat_names: SeatNames) -> void:
	_player = event_player
	_names = seat_names
	_legal = HudLegal.new(_player)
	_player.committed.connect(_queue_refresh)
	bank.bind(_player, seat_names)
	_queue_refresh()


func show_names(seat_names: SeatNames) -> void:
	_names = seat_names
	bank.show_names(seat_names)
	_queue_refresh()


## The build kind the 2D HUD armed (an action variant), null when none.
func set_armed(script: Script) -> void:
	_armed = script
	_queue_refresh()


func prompt_text() -> String:
	return _sign_label.text


func _build_sign() -> void:
	sign_node.name = "PromptSign"
	sign_node.scale = Vector3.ONE * SIGN_SCALE
	var board := MeshInstance3D.new()
	board.mesh = OwnSideArt.prompt_sign()
	board.material_override = ClayMaterials.terrain()
	sign_node.add_child(board)
	_tab.mesh = OwnSideArt.prompt_sign_tab()
	sign_node.add_child(_tab)
	var shadow := BlobShadow.create(1.0, 0.4)
	shadow.scale = Vector3(2.9, 1.0, 1.2)
	sign_node.add_child(shadow)
	_sign_label = TableText.label("", SIGN_TEXT_HEIGHTS[0], OwnSideArt.sign_text())
	_sign_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sign_node.add_child(_sign_label)
	add_child(sign_node)


func _queue_refresh() -> void:
	if _player == null or _refresh_queued:
		return
	_refresh_queued = true
	_refresh.call_deferred()


func _refresh() -> void:
	_refresh_queued = false
	_show_prompt(HudText.prompt_line(_player, _names, _armed))
	_tab.material_override = ClayMaterials.piece(_player.shown_view.current)
	stations.show_view(_player.shown_view)
	_refresh_own_side()


func _refresh_own_side() -> void:
	var view := _player.shown_view
	var playable: Dictionary[String, bool] = {}
	for card: String in HudDevRow.play_actions:
		playable[card] = _legal.has(HudDevRow.play_actions[card])
	var own := holds.shown_own(view.own, view)
	hand.show_hand(own, _player.legal_of(SiActionDiscard), playable)
	var buildable: Dictionary[String, bool] = {}
	for kind in OwnSupply.KINDS:
		buildable[kind] = view.phase is SiPhaseMain and _legal.has(OwnSupply.build_actions[kind])
	supply.show_supply(holds.shown_public(view.players[_player.seat], view), own, buildable, _armed)


## Long prompts get a smaller letter height and wrap onto two lines inside the text field.
func _show_prompt(text: String) -> void:
	var size_step := 0
	if text.length() > SIGN_LONGER_TEXT:
		size_step = 2
	elif text.length() > SIGN_LONG_TEXT:
		size_step = 1
	_sign_label.pixel_size = SIGN_TEXT_HEIGHTS[size_step] / TableText.FONT_SIZE
	_sign_label.width = OwnSideArt.SIGN_TEXT_WIDTH / _sign_label.pixel_size
	_sign_label.text = text


func _offer_giving() -> void:
	hand.set_giving(bank.mat.giving_rooms())


func _player_act(action: SiAction) -> void:
	_player.act(action)

