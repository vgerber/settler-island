class_name CardToken3D
extends Node3D
## One pooled flying card: the `CardArt` mesh of the card it carries, the same mesh the stacks on the table are made
## of. A card whose identity the viewer may not know (`set_resource(-1)`, `set_development("")`) only ever shows its
## back; `reveal(false)` shows the back of a known card while it comes from or goes to a hidden stack.

var in_use := false
var _face := -1
var _development := ""
var _is_development := false
var _body := MeshInstance3D.new()


func _init() -> void:
	visible = false
	_body.material_override = ClayMaterials.stock()
	add_child(_body)


## A resource card of resource index `face`, -1 for one nobody knows.
func set_resource(face: int) -> void:
	_face = face
	_is_development = false
	reveal(true)


## A development card, "" for one nobody knows.
func set_development(card: String) -> void:
	_development = card
	_is_development = true
	reveal(true)


## Face up (as far as the card is known) or back up.
func reveal(shown: bool) -> void:
	if _is_development:
		_body.mesh = CardArt.development_card(_development) if shown and _development != "" else CardArt.dev_back()
		return
	_body.mesh = CardArt.resource_card(SiResource.VALUES[_face]) if shown and _face >= 0 else CardArt.card_back()


func release() -> void:
	visible = false
	in_use = false
	transform = Transform3D.IDENTITY
