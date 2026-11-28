class_name OwnSupply
extends Node3D
## The own supply rack on the 3D table: it holds exactly the roads, settlements and cities the seat still has, and a
## row of it is the build control. Under each row its cost stands as mini cards; one the hand cannot pay is a red
## outline instead of the card. Clicking a row arms that build kind (`build_requested`); the armed row stays lifted.

signal build_requested(kind: Script)

const KINDS: Array[String] = ["road", "settlement", "city"]
static var build_actions := {"road": SiActionBuildRoad, "settlement": SiActionBuildSettlement, "city": SiActionBuildCity}
const COST_KEYS := {"road": "Road", "settlement": "Settlement", "city": "City"}
const ROW_PICK_RADIUS := 0.4
## The cost cards are drawn larger and wider apart than the art's default so they read at the rack's scale.
const COST_CARD_SCALE := 0.36
const COST_CARD_PITCH := 0.14
const OUTLINE_WIDTH := 0.025
const OUTLINE_HEIGHT := 0.004

static var _outline_mesh: ArrayMesh = null

var _controls: TableControls
var _rows: Dictionary[String, TableControl] = {}
var _costs := Node3D.new()
var _seat := 0
var _left := {"road": 0, "settlement": 0, "city": 0}


func _init(controls: TableControls) -> void:
	_controls = controls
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
	for kind in KINDS:
		_build_row(kind)


## Shows the pieces `public` still has, the cost cards `own`'s hand pays, and which rows can be armed now.
func show_supply(public: SiPublicPlayerView, own: SiOwnView, buildable: Dictionary[String, bool], armed: Script) -> void:
	_seat = public.seat
	_left = {"road": public.roads_left, "settlement": public.settlements_left, "city": public.cities_left}
	var hand: Array[int] = [0, 0, 0, 0, 0] if own == null else own.hand
	for child in _costs.get_children():
		_costs.remove_child(child)
		child.queue_free()
	for kind in KINDS:
		_fill_row(kind)
		_show_cost(kind, hand)
		var row := _rows[kind]
		row.enabled = buildable.get(kind, false)
		row.selected = build_actions[kind] == armed


func row_control(kind: String) -> TableControl:
	return _rows[kind]


## The pieces standing in the rack for `kind`, as the slot indices they fill.
func piece_slots(kind: String) -> Array[int]:
	var slots: Array[int] = []
	var total: int = OwnSideArt.RACK_ROWS[kind]["count"]
	for index in range(total - int(_left[kind]), total):
		slots.append(index)
	return slots


## A row's control stands at its block's centre; the pieces lift with it on hover.
func _build_row(kind: String) -> void:
	var control := TableControl.new()
	control.name = "Row%s" % COST_KEYS[kind]
	control.label = COST_KEYS[kind]
	control.sends_action = false
	var centre := Vector3(OwnSideArt.RACK_ROWS[kind]["x"], OwnSideArt.RACK_BASE_HEIGHT, OwnSideArt.RACK_ROWS_CENTRE_Z)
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
	var mesh: Mesh = {"road": PieceArt.road(), "settlement": PieceArt.settlement(), "city": PieceArt.city()}[kind]
	for index in piece_slots(kind):
		var piece := MeshInstance3D.new()
		piece.mesh = mesh
		piece.material_override = ClayMaterials.piece(_seat)
		piece.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * OwnSideArt.SUPPLY_PIECE_SCALE), OwnSideArt.supply_slot(kind, index) - control.position)
		control.visual.add_child(piece)


## The cost of `kind` standing on its ledge: a card for every one the hand pays, a red outline for each it lacks.
func _show_cost(kind: String, hand: Array[int]) -> void:
	var cost: Array = SiLimits.COSTS[COST_KEYS[kind]]
	var wanted: Array[int] = []
	for resource in cost.size():
		for repeat in int(cost[resource]):
			wanted.append(resource)
	var ledge := OwnSideArt.supply_ledge(kind)
	var turn := Basis(Vector3.RIGHT, OwnSideArt.COST_CARD_LEAN).scaled_local(Vector3.ONE * COST_CARD_SCALE)
	var paid: Array[int] = [0, 0, 0, 0, 0]
	for index in wanted.size():
		var resource := wanted[index]
		var foot := ledge + Vector3((index - (wanted.size() - 1) * 0.5) * COST_CARD_PITCH, 0.0, 0.0)
		var covered: bool = paid[resource] < hand[resource]
		paid[resource] += 1
		var instance := MeshInstance3D.new()
		instance.mesh = CardArt.resource_card(SiResource.VALUES[resource]) if covered else _outline()
		instance.material_override = ClayMaterials.stock()
		instance.transform = Transform3D(turn, foot)
		_costs.add_child(instance)


## A thin red frame of a card's size, standing where the missing card would.
static func _outline() -> ArrayMesh:
	if _outline_mesh != null:
		return _outline_mesh
	var builder := ClayBuilder.new()
	var half := CardArt.HALF
	for side in [-1.0, 1.0]:
		builder.add_box(Transform3D(Basis.IDENTITY, Vector3(side * (half.x - OUTLINE_WIDTH * 0.5), OUTLINE_HEIGHT, 0.0)), Vector3(OUTLINE_WIDTH * 0.5, OUTLINE_HEIGHT, half.y), Palette.DANGER, 0.9)
		builder.add_box(Transform3D(Basis.IDENTITY, Vector3(0.0, OUTLINE_HEIGHT, side * (half.y - OUTLINE_WIDTH * 0.5))), Vector3(half.x - OUTLINE_WIDTH, OUTLINE_HEIGHT, OUTLINE_WIDTH * 0.5), Palette.DANGER, 0.9)
	_outline_mesh = builder.to_mesh()
	return _outline_mesh
