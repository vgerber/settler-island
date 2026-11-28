class_name TableAnchors
extends RefCounted
## World points of the table fixtures. Each is the sea under a screen anchor, given as a share of the fit area of the
## default camera (the layout map of doc/design/hud-drafts/crafted-table.md), so a fixture stands on the same part of
## the sea at any window size and does not follow the orbit.

## Fixtures stand this far above the sea hexes, clear of the swell of their surface.
const SEA_LIFT := 0.012
const SIGN_SHARE := Vector2(0.18, 0.22)
const BELL_SHARE := Vector2(0.925, 0.8)

var _rig: CameraRig


func _init(rig: CameraRig) -> void:
	_rig = rig


func sign_point() -> Vector3:
	return _ground(SIGN_SHARE)


func bell_point() -> Vector3:
	return _ground(BELL_SHARE)


func _ground(share: Vector2) -> Vector3:
	var area := _rig.fit_area()
	var point := _rig.default_ground_point(area.position + area.size * share)
	return Vector3(point.x, WaterArt.HEIGHT + SEA_LIFT, point.z)
