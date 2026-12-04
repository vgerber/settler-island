class_name BankRack
extends Node3D
## The bank on the table: a walnut rack with one pile of real resource cards per bay and the development deck, each
## pile as high as the bank's count and with a count chip behind or in front of it. A pile is a `TableControl`;
## whether it can be clicked depends on what the table asks for (a pick, a trade), so `TableBank` enables it.

const CARD_JITTER := 0.006
const PILE_PICK_RADIUS := 0.2
const PILE_PICK_HEIGHT := 0.1
const CHIP_GAP := 0.36
## The chips are drawn large enough that a two-number count at CHIP_TEXT_HEIGHT sits inside them (13 px at 1280x720).
const CHIP_SCALE := 2.2
const CHIP_TEXT_HEIGHT := 0.12
## Idle sway of the pile cards in radians; the heaps are still, a breath only.
const PILE_SWAY := 0.012

## One bay: `cards` are the meshes of the heap, as many as the bank holds.
class Pile:
	extends TableControl

	var resource := ""
	var cards: Array[MeshInstance3D] = []
	var count_label: Label3D = null
	var chip := Node3D.new()
	var seen := false

var piles: Array[Pile] = []

var _life: CardLife


func _init(controls: TableControls, card_life := CardLife.new()) -> void:
	_life = card_life
	name = "BankRack"
	var body := MeshInstance3D.new()
	body.mesh = BankArt.bank_rack()
	body.material_override = ClayMaterials.terrain()
	add_child(body)
	var shadow := BlobShadow.create(1.0, 0.4)
	shadow.scale = Vector3(BankArt.RACK_HALF_WIDTH * 2.4, 1.0, BankArt.RACK_HALF_DEPTH * 2.4)
	add_child(shadow)
	for index in BankArt.BAY_COUNT:
		var pile := _build_pile(index)
		piles.append(pile)
		_life.watch(pile.visual, PILE_SWAY, pile)
		_life.watch_chip(pile.chip)
		controls.add(pile)
		add_child(pile)


## The pile of `resource`, or the development deck for "".
func pile_of(resource: String) -> Pile:
	return piles[SiResource.VALUES.find(resource) if not resource.is_empty() else SiResource.VALUES.size()]


## Where the next card of the pile lands: on top of the heap.
func pile_top(resource: String) -> Vector3:
	var pile := pile_of(resource)
	var base := BankArt.pile_point(piles.find(pile))
	return to_global(base + Vector3(0.0, pile.cards.size() * CardArt.THICKNESS, 0.0))


## Makes every heap as high as the bank's count: `bank` per resource, `deck` development cards.
func show_counts(bank: Array[int], deck: int) -> void:
	for index in piles.size():
		var count := deck if index == SiResource.VALUES.size() else (bank[index] if index < bank.size() else 0)
		_set_height(piles[index], count)


## Shows the count chip of `hovered` only (null: none); a pile is hovered even while it cannot be clicked.
func show_count_of(hovered: Pile) -> void:
	for pile in piles:
		pile.chip.visible = pile == hovered


func _build_pile(index: int) -> Pile:
	var pile := Pile.new()
	pile.resource = BankArt.bay_resource(index)
	pile.name = "Pile%d" % index
	pile.label = "Development deck" if pile.resource.is_empty() else "Bank %s" % pile.resource
	pile.position = BankArt.bay_centre(index)
	pile.pick_radius = PILE_PICK_RADIUS * BankAnchors.BANK_SCALE
	pile.pick_offset = Vector3(0.0, BankArt.BAY_FLOOR + PILE_PICK_HEIGHT, 0.0)
	pile.set_rim_radius(BankArt.BAY_HALF_X)
	# The heap stays on the table when the pile cannot be clicked.
	pile.set_lid(Node3D.new())
	var side := -1.0 if pile.position.z < 0.0 else 1.0
	var chip := Transform3D(Basis(Vector3.RIGHT, SeatStationArt.PLATE_TILT).scaled(Vector3.ONE * CHIP_SCALE), Vector3(pile.position.x, 0.0, pile.position.z + side * (BankArt.BAY_HALF_Z + CHIP_GAP)))
	var chip_mesh := MeshInstance3D.new()
	chip_mesh.mesh = SeatStationArt.dev_count_chip() if pile.resource.is_empty() else SeatStationArt.count_chip()
	chip_mesh.material_override = ClayMaterials.stock()
	chip_mesh.transform = chip
	pile.chip.name = "Chip%d" % index
	# A count shows only while the mouse is over its stack.
	pile.chip.visible = false
	add_child(pile.chip)
	pile.chip.add_child(chip_mesh)
	var label_transform := Transform3D(chip.basis * SeatStationArt.label_basis(), chip.origin + chip.basis.y * (SeatStationArt.CHIP_TOP + 0.003))
	pile.count_label = TableText.label("0", CHIP_TEXT_HEIGHT, label_transform, SeatStationArt.INK)
	pile.chip.add_child(pile.count_label)
	return pile


func _set_height(pile: Pile, count: int) -> void:
	pile.count_label.text = str(count)
	var before := pile.cards.size()
	if pile.seen and count != before:
		_life.kick(pile.visual, 0.8)
		_life.kick(pile.chip)
	pile.seen = true
	var mesh: Mesh = CardArt.dev_back() if pile.resource.is_empty() else CardArt.resource_card(pile.resource)
	while pile.cards.size() < count:
		var card := MeshInstance3D.new()
		var layer := pile.cards.size()
		card.mesh = mesh
		card.material_override = ClayMaterials.stock()
		card.transform = Transform3D(Basis(Vector3.UP, 0.05 * sin(layer * 2.3)), Vector3(CARD_JITTER * sin(layer * 1.7), BankArt.BAY_FLOOR + layer * CardArt.THICKNESS, 0.0))
		pile.visual.add_child(card)
		pile.cards.append(card)
	while pile.cards.size() > count:
		pile.cards.pop_back().queue_free()
	if count > before and count - before < 4 and not pile.cards.is_empty():
		_life.enter(pile.cards.back(), Vector3(0.0, 0.012, 0.0))
