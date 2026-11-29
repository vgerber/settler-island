class_name OwnHand
extends Node3D
## The own hand on the 3D table: the walnut tray with one stack of `CardArt` cards per resource (count chip on top)
## and the development cards fanned in its right section. A discard is chosen on the tray: a click on a stack lifts
## one card of it; "Discard" sends the choice once it is the owed one, "Put back" drops it. Playable development
## cards are clickable. Stacks stand at `slot_pose`, which `TableAnchors.hand_card` uses, so a flight to a stack ends
## where the card lies.

signal play_requested(card: String)
signal discard_chosen(action: SiAction)
## A stack was clicked while the trade mat is open: add one card of that resource (index) to the offer.
signal give_requested(resource_index: int)

## The tray slot of the development cards (0 to 4 are the resources).
const DEV_SLOT := 5
const LAYER_PITCH := 0.035
const LAYER_SHIFT := 0.008
## Cards drawn per stack; a bigger stack is told by its chip.
const MAX_LAYERS := 6
const SELECT_LIFT := 0.1
## Idle sway of the hand cards in radians, and what a card chosen for a discard or give leans by and starts from.
const SWAY_TILT := 0.03
const SELECT_ROLL := 0.1
const SELECT_ENTRY := 0.07
## The seat on the move sways this much more.
const ACTIVE_LIVELINESS := 1.8
const STACK_PICK_RADIUS := 0.2
const FAN_PITCH := 0.22
const FAN_REACH := 0.56
const FRESH_SETBACK := 0.06
## The count chips are drawn larger than the gallery's so their digits read.
const CHIP_SCALE := 1.4
const CHIP_TEXT_HEIGHT := 0.085
const CHIP_CORNER := Vector3(CardArt.HALF.x - 0.02, 0.03, -CardArt.HALF.y - 0.05)
const TOKEN_TEXT_SIZE := 0.13
const TOKEN_POSITIONS: Array[Vector3] = [Vector3(-0.55, 0.0, -0.62), Vector3(0.55, 0.0, -0.62)]
const TOKEN_PICK_RADIUS := 0.32
## The trade token stands at the tray's left end, outside the cheek, drawn larger than the art.
const TRADE_SCALE := 2.6
const TRADE_PICK_RADIUS := 0.18
const TRADE_POSITION := Vector3(-OwnSideArt.HAND_HALF_WIDTH - 0.8, 0.0, -0.15)
## Dev cards whose click opens a picker instead of sending an action.
const PICKER_CARDS: Array[String] = [SiDevelopmentCard.YEAR_OF_PLENTY, SiDevelopmentCard.MONOPOLY]

## Opens and closes the trade mat; `TableBank` enables it while trading is legal.
var trade_control := TableControl.new()

var _controls: TableControls
var _life: CardLife
var _stacks: Array[TableControl] = []
var _stack_chips: Array[Node3D] = []
var _dev_controls: Dictionary[String, TableControl] = {}
var _fresh := Node3D.new()
var _dev_chip := Node3D.new()
var _confirm: TableControl = null
var _clear: TableControl = null
var _hand: Array[int] = [0, 0, 0, 0, 0]
var _chosen: Array[int] = [0, 0, 0, 0, 0]
var _owed: Array[SiAction] = []
var _required := 0
var _giving: Array[bool] = [false, false, false, false, false]
## What each stack and the development fan were last built from; an unchanged one keeps its nodes, because a rebuilt
## one is blank for a frame and the whole tray blinked on every refresh.
var _stack_built: Array[Array] = [[], [], [], [], []]
var _development_built := 0


func _init(controls: TableControls, card_life := CardLife.new()) -> void:
	_controls = controls
	_life = card_life
	name = "OwnHand"
	scale = Vector3.ONE * TableAnchors.HAND_SCALE
	var tray := MeshInstance3D.new()
	tray.mesh = OwnSideArt.hand_tray()
	tray.material_override = ClayMaterials.terrain()
	add_child(tray)
	var shadow := BlobShadow.create(1.0, 0.4)
	shadow.scale = Vector3(OwnSideArt.HAND_HALF_WIDTH * 2.4, 1.0, 0.96)
	add_child(shadow)
	for slot in SiResource.VALUES.size():
		_build_stack(slot)
	for card in SiDevelopmentCard.VALUES:
		_build_dev_control(card)
	_fresh.name = "FreshCards"
	add_child(_fresh)
	_dev_chip.name = "DevCount"
	add_child(_dev_chip)
	_life.watch(_fresh, SWAY_TILT)
	_life.watch_chip(_dev_chip)
	_confirm = _build_token("Discard", TOKEN_POSITIONS[1], true)
	_clear = _build_token("Put back", TOKEN_POSITIONS[0], false)
	_confirm.activated.connect(_send_discard)
	_clear.activated.connect(_put_back)
	_build_trade_token()


## The pose of card number `layer` (0 the lowest) of tray slot `slot`, in tray space.
static func slot_pose(slot: int, layer: int) -> Transform3D:
	return OwnSideArt.hand_slot(slot) * _layer_pose(layer)


## The cards the hand shows now: the counts of `own`, the discard owed (legal discard actions, none outside a
## discard) and which development cards can be played.
func show_hand(own: SiOwnView, discards: Array[SiAction], playable: Dictionary[String, bool]) -> void:
	var hand: Array[int] = [0, 0, 0, 0, 0] if own == null else own.hand
	if hand != _hand or discards.is_empty():
		_chosen = [0, 0, 0, 0, 0]
	_hand = hand.duplicate()
	_owed = discards
	_required = 0 if discards.is_empty() else HudText.total((discards[0] as SiActionDiscard).resources)
	_show_stacks()
	_show_development(own, playable)
	_show_discard_tokens()


## Which stacks the open trade mat takes a card from; set by the mat on every change.
func set_giving(rooms: Array[bool]) -> void:
	_giving = rooms
	_show_stacks()


## The matching legal discard of exactly the chosen cards, or null while the choice is not the owed one.
func matching() -> SiAction:
	for action in _owed:
		if (action as SiActionDiscard).resources == _chosen:
			return action
	return null


func chosen_cards() -> Array[int]:
	return _chosen


func stack_control(resource: String) -> TableControl:
	return _stacks[SiResource.VALUES.find(resource)]


func dev_control(card: String) -> TableControl:
	return _dev_controls[card]


## The confirm and the put-back token of a discard.
func discard_control(confirm: bool) -> TableControl:
	return _confirm if confirm else _clear


static func _layer_pose(layer: int) -> Transform3D:
	var shown := mini(layer, MAX_LAYERS - 1)
	return Transform3D(Basis.IDENTITY, Vector3(LAYER_SHIFT * shown, CardArt.STACK_STEP * shown, -LAYER_PITCH * shown))


## The resource stack control: its origin is the slot, so its lift follows the slope.
func _build_stack(slot: int) -> void:
	var control := TableControl.new()
	var resource: String = SiResource.VALUES[slot]
	control.name = "Stack%s" % resource
	control.label = resource
	control.sends_action = false
	control.transform = OwnSideArt.hand_slot(slot)
	control.pick_radius = STACK_PICK_RADIUS * scale.x
	control.pick_offset = Vector3(0.0, 0.03, -LAYER_PITCH * 2.0)
	control.set_lid(Node3D.new())
	control.set_rim_radius(0.2)
	control.activated.connect(_choose.bind(slot))
	_controls.add(control)
	add_child(control)
	_stacks.append(control)
	_life.watch(control.visual, SWAY_TILT, control)
	_life.glow(control)
	var chip := Node3D.new()
	chip.name = "Count%s" % resource
	add_child(chip)
	_life.watch_chip(chip)
	_stack_chips.append(chip)


func _build_dev_control(card: String) -> void:
	var control := TableControl.new()
	control.name = "Dev%s" % card
	control.label = "Play %s" % HudText.card_name(card)
	control.sends_action = not PICKER_CARDS.has(card)
	control.pick_radius = STACK_PICK_RADIUS * scale.x
	control.set_lid(Node3D.new())
	control.set_rim_radius(0.2)
	control.activated.connect(play_requested.emit.bind(card))
	_controls.add(control)
	add_child(control)
	_dev_controls[card] = control
	_life.watch(control.visual, SWAY_TILT, control)
	_life.glow(control)


func _build_token(text: String, position: Vector3, sends: bool) -> TableControl:
	var control := TableControl.new()
	control.name = "Token%s" % text.replace(" ", "")
	control.label = text
	control.sends_action = sends
	control.position = position
	control.pick_radius = TOKEN_PICK_RADIUS * scale.x
	control.visual.add_child(TableText.plate(text, TOKEN_TEXT_SIZE))
	control.set_rim_radius(0.3)
	_controls.add(control)
	add_child(control)
	return control


func _build_trade_token() -> void:
	trade_control.name = "TradeToken"
	trade_control.label = "Trade"
	trade_control.sends_action = false
	trade_control.position = TRADE_POSITION
	trade_control.scale = Vector3.ONE * TRADE_SCALE
	trade_control.pick_radius = TRADE_PICK_RADIUS * TRADE_SCALE * scale.x
	trade_control.pick_offset = Vector3(0.0, BankArt.TOKEN_HEIGHT, 0.0)
	trade_control.visual.add_child(_trade_face(Palette.CREAM, ClayMaterials.terrain()))
	# The disabled token stays on the tray, dimmed with its caption, so the tray does not jump.
	var lid := _trade_face(Palette.CREAM.darkened(0.5), ClayMaterials.dimmed_terrain())
	trade_control.set_lid(lid, true)
	trade_control.set_rim_radius(BankArt.TOKEN_RADIUS + 0.03)
	var shadow := BlobShadow.create(1.0, 0.4)
	shadow.scale = Vector3(0.4, 1.0, 0.4)
	trade_control.add_child(shadow)
	_controls.add(trade_control)
	add_child(trade_control)


## The token with its caption, in one node so both hide and dim together.
func _trade_face(caption_color: Color, material: Material) -> Node3D:
	var face := Node3D.new()
	var body := MeshInstance3D.new()
	body.mesh = BankArt.trade_token()
	body.material_override = material
	face.add_child(body)
	face.add_child(TableText.label("Trade", 0.09, Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0.0, 0.002, 0.16)), caption_color))
	return face


func _show_stacks() -> void:
	for slot in _stacks.size():
		var count := _hand[slot]
		var control := _stacks[slot]
		var built: Array = [count, _chosen[slot]]
		if built != _stack_built[slot]:
			var previous := _stack_built[slot]
			_stack_built[slot] = built
			_fit_stack(control, SiResource.VALUES[slot], count, _chosen[slot])
			if previous.is_empty() or count != previous[0]:
				_show_chip(_stack_chips[slot], OwnSideArt.hand_slot(slot), count, SeatStationArt.count_chip())
			_react(slot, previous)
		control.visible = count > 0
		var discarding := _required > 0 and _chosen[slot] < count and HudText.total(_chosen) < _required
		control.enabled = discarding or (_required == 0 and _giving[slot])


## Grows or shrinks the stack at its top and puts every card at its pose; a card chosen or put back only moves, so no
## node is re-created (a new node is blank for a frame, and a selection made the tray blink).
func _fit_stack(control: TableControl, resource: String, count: int, lifted: int) -> void:
	var shown := mini(count, MAX_LAYERS)
	while control.visual.get_child_count() > shown:
		var top := control.visual.get_child(control.visual.get_child_count() - 1)
		control.visual.remove_child(top)
		top.queue_free()
	for layer in range(control.visual.get_child_count(), shown):
		control.visual.add_child(_card(CardArt.resource_card(resource), Transform3D.IDENTITY))
	for layer in shown:
		var pose := _layer_pose(layer)
		if layer >= shown - lifted:
			pose.origin.y += SELECT_LIFT
			pose.basis = pose.basis * Basis(Vector3.BACK, -SELECT_ROLL)
		var card := control.visual.get_child(layer) as Node3D
		if card.transform != pose and CardLife.rest_of(card) != pose:
			card.transform = pose


## The stack of `slot` answers a change from the `previous` build: the stack wobbles (harder once its extra cards
## only join the heap) and the chip pops; a card chosen for a discard rises and one put back settles.
func _react(slot: int, previous: Array) -> void:
	if previous.is_empty():
		return
	var cards := _stacks[slot].visual.get_children()
	var count := _hand[slot]
	if count != previous[0]:
		var overflow: bool = count > MAX_LAYERS and previous[0] >= MAX_LAYERS
		_life.kick(_stacks[slot].visual, 1.8 if overflow else (1.0 if count > previous[0] else 0.6))
		_life.kick(_stack_chips[slot], 1.0)
	var change: int = _chosen[slot] - previous[1]
	for index in absi(change):
		if index < cards.size():
			_life.enter(cards[cards.size() - 1 - index] as Node3D, Vector3(0.0, -SELECT_ENTRY * signf(change), 0.0))


## The seat on the move (this one, on its turn) has livelier cards.
func set_active(active: bool) -> void:
	var factor := ACTIVE_LIVELINESS if active else 1.0
	for control in _stacks:
		_life.set_lively(control.visual, factor)
	for control in _dev_controls.values():
		_life.set_lively(control.visual, factor)
	_life.set_lively(_fresh, factor)


## The world points of the count chips of the five resource stacks, where they stand whatever the counts; the trade
## panel keeps clear of them.
func chip_points() -> Array[Vector3]:
	var points: Array[Vector3] = []
	for slot in SiResource.VALUES.size():
		points.append(to_global(slot_pose(slot, MAX_LAYERS - 1) * CHIP_CORNER))
	return points


## The count chip at the top corner of a full-height stack lying at slot pose `slot`, so every chip sits on one line
## whatever its stack holds; hidden for an empty one.
func _show_chip(holder: Node3D, slot: Transform3D, count: int, mesh: Mesh, shift := 0.0) -> void:
	_clear_children(holder)
	holder.visible = count > 0
	if count == 0:
		return
	var layer := MAX_LAYERS - 1
	var corner := CHIP_CORNER + Vector3(shift, 0.0, 0.0)
	var pose := slot * _layer_pose(layer) * Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * CHIP_SCALE), corner)
	var chip := MeshInstance3D.new()
	chip.mesh = mesh
	chip.material_override = ClayMaterials.stock()
	chip.transform = pose
	holder.add_child(chip)
	var lifted := Transform3D(pose.basis * SeatStationArt.label_basis(), pose.origin + pose.basis.y * (SeatStationArt.CHIP_TOP * CHIP_SCALE + 0.003))
	holder.add_child(TableText.label(str(count), CHIP_TEXT_HEIGHT * CHIP_SCALE, lifted, Palette.INK))


func _show_development(own: SiOwnView, playable: Dictionary[String, bool]) -> void:
	var kept: Array[String] = [] if own == null else own.development_cards
	var fresh: Array[String] = [] if own == null else own.new_development_cards
	var built := hash([kept, fresh, playable])
	if built == _development_built:
		return
	var changed := _development_built != 0
	_development_built = built
	_clear_children(_fresh)
	var entries: Array[Array] = []
	for card in SiDevelopmentCard.VALUES:
		for is_fresh in [false, true]:
			var count := (fresh if is_fresh else kept).count(card)
			if count > 0:
				entries.append([card, is_fresh, count])
	var total := 0
	for entry in entries:
		total += entry[2]
	for card in SiDevelopmentCard.VALUES:
		_dev_controls[card].visible = false
	var lifted := 0
	for index in entries.size():
		_place_development(entries[index], index, entries.size(), playable, lifted)
		lifted += mini(entries[index][2], MAX_LAYERS)
	_show_chip(_dev_chip, OwnSideArt.hand_slot(DEV_SLOT), total, SeatStationArt.dev_count_chip(), FAN_REACH * 0.5)
	if changed:
		_life.kick(_dev_chip)


## The fanned stacks overlap, so each one lies above all the cards of the stacks before it (`lifted` layers): at one
## height two overlapping cards share a plane and z-fight.
func _place_development(entry: Array, index: int, entry_count: int, playable: Dictionary[String, bool], lifted: int) -> void:
	var card: String = entry[0]
	var is_fresh: bool = entry[1]
	var count: int = entry[2]
	var pitch := minf(FAN_PITCH, FAN_REACH / maxf(1.0, entry_count - 1.0))
	var fan := Transform3D(Basis.IDENTITY, Vector3((index - (entry_count - 1) * 0.5) * pitch, lifted * CardArt.STACK_STEP, FRESH_SETBACK if is_fresh else 0.0))
	var base := OwnSideArt.hand_slot(DEV_SLOT) * fan
	if is_fresh:
		for layer in mini(count, MAX_LAYERS):
			_fresh.add_child(_card(CardArt.development_card(card), base * _layer_pose(layer)))
		return
	var control := _dev_controls[card]
	_clear_children(control.visual)
	control.transform = base
	control.visible = true
	control.enabled = playable.get(card, false)
	for layer in mini(count, MAX_LAYERS):
		control.visual.add_child(_card(CardArt.development_card(card), _layer_pose(layer)))


func _show_discard_tokens() -> void:
	_confirm.visible = _required > 0 and matching() != null
	_clear.visible = _required > 0 and HudText.total(_chosen) > 0


func _choose(slot: int) -> void:
	if _required == 0:
		give_requested.emit(slot)
		return
	if _chosen[slot] >= _hand[slot] or HudText.total(_chosen) >= _required:
		return
	_chosen[slot] += 1
	_show_stacks()
	_show_discard_tokens()


func _put_back() -> void:
	_chosen = [0, 0, 0, 0, 0]
	_show_stacks()
	_show_discard_tokens()


func _send_discard() -> void:
	var action := matching()
	if action != null:
		discard_chosen.emit(action)


func _card(mesh: Mesh, pose: Transform3D) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = ClayMaterials.stock()
	instance.transform = pose
	return instance


func _clear_children(parent: Node3D) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()
