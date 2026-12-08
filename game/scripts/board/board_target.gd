class_name BoardTarget
extends RefCounted
## One click target of the board: the legal action it sends and where it sits, in hex units. A SHIP target is a ship
## that may move: clicking it picks the ship (its action is one of its moves), and the moves' target edges follow.

enum Kind { CORNER, EDGE, TILE, SHIP }

## Every action variant that can be a board target; the default filter of a board.
static var all_scripts: Array[Script] = [
	SiActionPlaceSettlement, SiActionBuildSettlement, SiActionBuildCity,
	SiActionPlaceRoad, SiActionBuildRoad, SiActionMoveRobber,
	SiActionBuildShip, SiActionMoveShip, SiActionMoveCorsair,
	SiActionPlaceLandmark, SiActionFloodCity, SiActionMoveWatchfire,
]
## The Tide and Watchfires actions the HUD arms in the Main phase, one kind at a time.
static var armed_tide_scripts: Array[Script] = [
	SiActionBuildWatchfire, SiActionRaiseWatchfire, SiActionLightWatchfire, SiActionMoveWatchfire,
	SiActionChaseRobber, SiActionBuildWall,
]

var action: SiAction
var kind: Kind
var point: Vector2
## Every legal action of this spot: the corsair's tile lists one move per possible victim.
var choices: Array[SiAction] = []
## The step of a pick in several clicks (`SteppedPicks`), `[kind, id]`; empty for a one-click target.
var step: Array = []
## Whether a click sends `choices[0]`; a step that does not finish its action only picks.
var sends := true
## The progress card's target this spot answers for the HUD (`Board3D.show_progress_options`); null otherwise.
var progress_target: SiProgressTarget = null


func _init(target_action: SiAction, target_kind: Kind, target_point: Vector2) -> void:
	action = target_action
	kind = target_kind
	point = target_point
	choices = [target_action]
