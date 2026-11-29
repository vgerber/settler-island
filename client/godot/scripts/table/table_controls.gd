class_name TableControls
extends RefCounted
## The registry of the table's controls and their analytic picking, like `Picking` for board targets: a control is
## hit when the pixel lies within its projected pick radius (at least `MIN_PIXELS`, the touch minimum) and the
## nearest one wins. Only clickable controls (shown and enabled) take part.

const MIN_PIXELS := 20.0

var _rig: CameraRig
var _controls: Array[TableControl] = []
## While a menu is held up only its controls can be clicked (and no board target); empty when none is.
var _modal: Array[TableControl] = []


func _init(rig: CameraRig) -> void:
	_rig = rig


func add(control: TableControl) -> void:
	_controls.append(control)


func set_modal(controls: Array[TableControl]) -> void:
	_modal = controls


func is_modal() -> bool:
	return not _modal.is_empty()


## The clickable controls in registration order.
func clickable() -> Array[TableControl]:
	var found: Array[TableControl] = []
	for control in _modal if is_modal() else _controls:
		if control.is_clickable():
			found.append(control)
	return found


func screen_point(control: TableControl) -> Vector2:
	return _rig.project(control.pick_point())


## The control under `pixel` (control-local pixels of the board), null when there is none.
func pick(pixel: Vector2) -> TableControl:
	var best: TableControl = null
	var best_distance := INF
	for control in clickable():
		var distance := pixel.distance_to(screen_point(control))
		if distance <= radius_pixels(control) and distance < best_distance:
			best = control
			best_distance = distance
	return best


## A shown control whose lid says it is disabled right now, under `pixel`: a click on it gets the refusal sound.
func pick_disabled(pixel: Vector2) -> TableControl:
	for control in _modal if is_modal() else _controls:
		if control.shows_disabled() and pixel.distance_to(screen_point(control)) <= radius_pixels(control):
			return control
	return null


## The pick radius as seen from the camera, never below the touch minimum.
func radius_pixels(control: TableControl) -> float:
	var centre := control.pick_point()
	var right := _rig.camera.global_basis.x * Vector3(1.0, 0.0, 1.0)
	var projected := _rig.project(centre).distance_to(_rig.project(centre + right.normalized() * control.pick_radius))
	return maxf(projected, MIN_PIXELS)


## The nearest of `candidates` whose pick disc holds `pixel`, whether or not it can be clicked now.
func nearest_hit(candidates: Array, pixel: Vector2) -> TableControl:
	var best: TableControl = null
	var best_distance := INF
	for control: TableControl in candidates:
		var distance := pixel.distance_to(screen_point(control))
		if distance <= radius_pixels(control) and distance < best_distance:
			best = control
			best_distance = distance
	return best
