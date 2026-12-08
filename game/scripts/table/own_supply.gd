class_name OwnSupply
extends Node3D
## The own supply rack on the 3D table: it holds exactly the roads, settlements and cities the seat still has, and a
## row of it is the build control. Under each row its cost stands as mini cards, one per resource with its count; one
## the hand cannot pay is greyed out in place. Clicking a row arms that build kind (`build_requested`);
## the armed row stays lifted. On a map with sea a ship dock joins the rack's left end with a ship row of its own.

signal build_requested(kind: Script)

const KINDS: Array[String] = ["road", "settlement", "city"]
const SHIP := "ship"
static var build_actions := {"road": SiActionBuildRoad, "settlement": SiActionBuildSettlement, "city": SiActionBuildCity, SHIP: SiActionBuildShip}
const COST_KEYS := {"road": "Road", "settlement": "Settlement", "city": "City", SHIP: "Ship"}
const ROW_PICK_RADIUS := 0.4
## The cost cards are drawn larger and wider apart than the art's default so they read at the rack's scale.
const COST_CARD_SCALE := 0.5
const COST_CARD_PITCH := 0.2
## Count on a cost card, in card space (the card is 0.36 by 0.5 there).
const COUNT_HEIGHT := 0.23
const COUNT_OFFSET := Vector3(0.04, 0.03, 0.17)

## Idle sway of the cost cards in radians.
const COST_SWAY := 0.03

var _controls: TableControls
var _life: CardLife
var _rows: Dictionary[String, TableControl] = {}
var _costs := Node3D.new()
var _seat := 0
var _left := {"road": 0, "settlement": 0, "city": 0, SHIP: 0}
## Whether the ship dock and its row are shown (a map with sea).
var _with_ships := false
var _dock: MeshInstance3D = null
## What the pieces and cost cards were last built from; an unchanged rack keeps its nodes (a rebuilt one blinks).
var _built := 0
## Per kind, the cost card nodes by resource index: a hand change only regreys them.
var _cost_cards: Dictionary = {}


func _init(controls: TableControls, card_life := CardLife.new()) -> void:
	_controls = controls
	_life = card_life
	name = "OwnSupply"
	scale = Vector3.ONE * TableAnchors.RACK_SCALE
	var rack := MeshInstance3D.new()
	rack.mesh = OwnSideArt.supply_rack()
	rack.material_override = ClayMaterials.terrain()
	add_child(rack)
	var shadow := BlobShadow.create(1.0, 0.4)
	shadow.scale = Vector3(OwnSideArt.RACK_HALF_WIDTH * 2.4, 1.0, OwnSideArt.RACK_HALF_DEPTH * 2.4)
	add_child(shadow)
	_costs.name = "Costs"
	add_child(_costs)
	_life.watch(_costs, COST_SWAY)
	for kind in KINDS:
		_build_row(kind)


## Shows the pieces `public` still has, the cost cards `own`'s hand pays, and which rows can be armed now; `with_ships`
## adds the ship dock (maps with sea).
func show_supply(public: SiPublicPlayerView, own: SiOwnView, buildable: Dictionary[String, bool], armed: Script, with_ships := false) -> void:
	_seat = public.seat
	_left = {"road": public.roads_left, "settlement": public.settlements_left, "city": public.cities_left, SHIP: public.ships_left}
	_show_dock(with_ships)
	var hand: Array[int] = [0, 0, 0, 0, 0] if own == null else own.hand
	var built := hash([_seat, _left, _with_ships])
	var rebuild := built != _built
	_built = built
	if rebuild:
		for child in _costs.get_children():
			_costs.remove_child(child)
			child.queue_free()
	for kind in kinds():
		if rebuild:
			_fill_row(kind)
			_show_cost(kind)
		_grey_missing(kind, hand)
		var row := _rows[kind]
		row.enabled = buildable.get(kind, false)
		row.selected = build_actions[kind] == armed


## The seat on the move (this one, on its turn) has livelier cost cards.
func set_active(active: bool) -> void:
	_life.set_lively(_costs, 1.8 if active else 1.0)


func row_control(kind: String) -> TableControl:
	return _rows.get(kind)


## The rows shown: the ship row too on a map with sea.
func kinds() -> Array[String]:
	var shown := KINDS.duplicate()
	if _with_ships:
		shown.append(SHIP)
	return shown


## The ship dock and its row appear on a map with sea and stay away on the classic island.
func _show_dock(with_ships: bool) -> void:
	_with_ships = with_ships
	if with_ships and _dock == null:
		_dock = MeshInstance3D.new()
		_dock.name = "ShipDock"
		_dock.mesh = OwnSideArt.ship_dock()
		_dock.material_override = ClayMaterials.terrain()
		add_child(_dock)
		_build_row(SHIP)
	if _dock == null:
		return
	_dock.visible = with_ships
	_rows[SHIP].visible = with_ships
	if not with_ships:
		_rows[SHIP].enabled = false


## The pieces standing in the rack for `kind`, as the slot indices they fill.
func piece_slots(kind: String) -> Array[int]:
	var slots: Array[int] = []
	var total: int = OwnSideArt.row_of(kind)["count"]
	for index in range(total - int(_left[kind]), total):
		slots.append(index)
	return slots


## A row's control stands at its block's centre; the pieces lift with it on hover.
func _build_row(kind: String) -> void:
	var control := TableControl.new()
	control.name = "Row%s" % COST_KEYS[kind]
	control.label = COST_KEYS[kind]
	control.sends_action = false
	var centre := Vector3(OwnSideArt.row_of(kind)["x"], OwnSideArt.RACK_BASE_HEIGHT, OwnSideArt.RACK_ROWS_CENTRE_Z)
	control.position = centre
	control.pick_radius = ROW_PICK_RADIUS * scale.x
	control.pick_offset = Vector3(0.0, 0.05, 0.0)
	control.set_lid(Node3D.new())
	control.set_rim_radius(ROW_PICK_RADIUS)
	control.activated.connect(build_requested.emit.bind(build_actions[kind]))
	_controls.add(control)
	add_child(control)
	_rows[kind] = control


func _fill_row(kind: String) -> void:
	var control := _rows[kind]
	for child in control.visual.get_children():
		control.visual.remove_child(child)
		child.queue_free()
	var mesh: Mesh = {"road": PieceArt.road(), "settlement": PieceArt.settlement(), "city": PieceArt.city(), SHIP: ShipArt.ship_stowed()}[kind]
	for index in piece_slots(kind):
		var piece := MeshInstance3D.new()
		piece.mesh = mesh
		piece.material_override = ClayMaterials.piece(_seat)
		piece.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * OwnSideArt.SUPPLY_PIECE_SCALE), OwnSideArt.supply_slot(kind, index) - control.position)
		control.visual.add_child(piece)


## The cost of `kind` standing on its ledge: one card per resource, a count on it when it is needed more than once.
func _show_cost(kind: String) -> void:
	var cost: Array = SiLimits.COSTS[COST_KEYS[kind]]
	var needed: Array[int] = []
	for resource in cost.size():
		if int(cost[resource]) > 0:
			needed.append(resource)
	# The card's centre is its pivot, so it is lifted until its lower edge rests on the ledge.
	var ledge := OwnSideArt.supply_ledge(kind) + Vector3(0.0, COST_CARD_SCALE * CardArt.HALF.y * sin(OwnSideArt.COST_CARD_LEAN), 0.0)
	var turn := Basis(Vector3.RIGHT, OwnSideArt.COST_CARD_LEAN).scaled_local(Vector3.ONE * COST_CARD_SCALE)
	_cost_cards[kind] = {}
	for index in needed.size():
		var resource := needed[index]
		var amount := int(cost[resource])
		var instance := MeshInstance3D.new()
		instance.name = "Cost%s%d" % [COST_KEYS[kind], resource]
		instance.mesh = CardArt.resource_card(SiResource.VALUES[resource])
		instance.transform = Transform3D(turn, ledge + Vector3((index - (needed.size() - 1) * 0.5) * COST_CARD_PITCH, 0.0, 0.0))
		if amount > 1:
			instance.add_child(_count_label(amount))
		_costs.add_child(instance)
		_cost_cards[kind][resource] = instance


## A card the hand cannot cover is greyed out (material and count), the others keep their colours; no node is rebuilt.
func _grey_missing(kind: String, hand: Array[int]) -> void:
	var cost: Array = SiLimits.COSTS[COST_KEYS[kind]]
	for resource: int in _cost_cards[kind]:
		var covered := hand[resource] >= int(cost[resource])
		var card := _cost_cards[kind][resource] as MeshInstance3D
		card.material_override = ClayMaterials.stock() if covered else ClayMaterials.stock_greyed()
		for child in card.get_children():
			(child as Label3D).modulate = Palette.INK if covered else Palette.INK.lerp(Color.GRAY, 0.25)


## The count lies on the lower right of the card, in the card's own (scaled) space.
func _count_label(amount: int) -> Label3D:
	var flat := Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), COUNT_OFFSET)
	return TableText.label("\u00d7%d" % amount, COUNT_HEIGHT, flat, Palette.INK)
