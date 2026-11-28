class_name AwardBadges
extends MotionLayer
## The longest road and largest army plaques: when an award changes hands the plaque flies from where it lay (the
## place beside the old holder's plate, or its socket on the award board) to the place of the new holder (or back to
## its socket). While it flies no holder and no socket shows it, and the points of both seats change when it lands.

const FLIGHT_SECONDS := 0.6
const APEX := 0.8
const SPIN_TURNS := 1.0
## Points an award is worth.
const AWARD_POINTS := 2

var _plaques: Dictionary[String, MeshInstance3D] = {}
var _flying: Array[String] = []
var _held: Dictionary[String, Array] = {}
var _paths: Array[Dictionary] = []


func _init() -> void:
	name = "AwardBadges"
	for kind in [SeatStationArt.LONGEST_ROAD, SeatStationArt.LARGEST_ARMY]:
		var plaque := MeshInstance3D.new()
		plaque.mesh = SeatStationArt.award_plaque(kind)
		plaque.material_override = ClayMaterials.terrain()
		plaque.visible = false
		add_child(plaque)
		_plaques[kind] = plaque


## Badges in the air now, for tests.
func badges_in_air() -> int:
	return _flying.size()


## Start and end point of every award flight since the last `finish_all`, for tests.
func flown_paths() -> Array[Dictionary]:
	return _paths


func finish_all() -> void:
	super.finish_all()
	for kind in _flying.duplicate():
		_land(kind)
	_paths.clear()


func road(event: SiEventLongestRoadChanged) -> void:
	_fly(SeatStationArt.LONGEST_ROAD, player.shown_view.longest_road, event.holder)


func army(event: SiEventLargestArmyChanged) -> void:
	_fly(SeatStationArt.LARGEST_ARMY, player.shown_view.largest_army, event.holder)


func _fly(kind: String, previous: Variant, holder: Variant) -> void:
	if previous == holder or _flying.has(kind):
		return
	var from := ends.award(previous, kind)["pose"] as Transform3D
	var to := ends.award(holder, kind)["pose"] as Transform3D
	var view := player.shown_view
	var holds: Array[Dictionary] = []
	if holder != null:
		holds.append(ends.holds.add(CountHolds.points_key(int(holder)), AWARD_POINTS, view))
	if previous != null:
		holds.append(ends.holds.add(CountHolds.points_key(int(previous)), -AWARD_POINTS, view))
	_held[kind] = holds
	_flying.append(kind)
	_paths.append({"from": from.origin, "to": to.origin})
	ends.holds.fly_award(kind)
	var badge := _plaques[kind]
	badge.visible = true
	var tween := _tween()
	tween.tween_method(_move.bind(badge, from, to), 0.0, 1.0, FLIGHT_SECONDS)
	tween.tween_callback(player.play_sound.bind(_landing_cue(previous, holder)))
	tween.tween_callback(_land.bind(kind))


## The own seat hears its gain or its loss; others hear the badge arrive, or leave for its socket.
func _landing_cue(previous: Variant, holder: Variant) -> StringName:
	if holder != null and int(holder) == player.seat:
		return &"sfx_award_gain"
	if previous != null and int(previous) == player.seat:
		return &"sfx_award_loss"
	return &"sfx_award_gain" if holder != null else &"sfx_award_loss"


func _move(progress: float, badge: MeshInstance3D, from: Transform3D, to: Transform3D) -> void:
	var flat := from.origin.lerp(to.origin, smoothstep(0.0, 1.0, progress))
	var size := lerpf(from.basis.get_scale().x, to.basis.get_scale().x, progress)
	var basis := Basis(Vector3.UP, TAU * SPIN_TURNS * progress).scaled(Vector3.ONE * size)
	badge.transform = Transform3D(basis, Vector3(flat.x, flat.y + APEX * sin(progress * PI), flat.z))


func _land(kind: String) -> void:
	_plaques[kind].visible = false
	_flying.erase(kind)
	for hold: Dictionary in _held.get(kind, []):
		ends.holds.release(hold)
	_held.erase(kind)
	ends.holds.land_award(kind)
