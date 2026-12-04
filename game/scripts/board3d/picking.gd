class_name Picking
extends RefCounted
## Analytic picking: no colliders. A target is hit when the pixel lies inside its projected outline (the shape the
## marker draws, see `TargetShapes`); where outlines overlap the target whose centre is nearest wins.

var _rig: CameraRig


func _init(rig: CameraRig) -> void:
	_rig = rig


## The pixel of a target, in the board's local pixels.
func screen_point(target: BoardTarget) -> Vector2:
	return _rig.project(surface_point(target.point))


## The target under `pixel`; `outlines` maps each candidate to its outline polygon on the table.
func pick(candidates: Array[BoardTarget], pixel: Vector2, outlines: Dictionary) -> BoardTarget:
	var best: BoardTarget = null
	var best_distance := INF
	for target in candidates:
		var distance := pixel.distance_to(screen_point(target))
		if distance < best_distance and hits(target, pixel, outlines[target]):
			best = target
			best_distance = distance
	return best


## Whether `pixel` is inside the outline of `target` as the camera sees it, including the rim of a piece.
func hits(target: BoardTarget, pixel: Vector2, outline: PackedVector2Array) -> bool:
	var projected := PackedVector2Array()
	for corner in TargetShapes.pick_area(target, outline):
		projected.append(_rig.project(surface_point(corner)))
	return Geometry2D.is_point_in_polygon(pixel, projected)


static func surface_point(point: Vector2) -> Vector3:
	return Vector3(point.x, BoardArt.SURFACE_HEIGHT, point.y)
