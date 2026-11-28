class_name DieArt
extends RefCounted
## One die: an ivory clay cube with chamfered edges and a round-ish (8-sided) ink pip for every point on all six faces, modelled in
## Blender (`tools/blender/dice.blend`, read through `ModelLibrary`). Origin at the centre, so the die rests at
## y = `HALF` over the surface. Opposite faces add up to 7. The motion agent lands a die on value `v` by
## using `orientation(v, yaw)`: it maps the local normal `FACE_NORMALS[v]` onto world +y (up) for any yaw, so
## the top face shows `v`. Both tables are the single source; the headless test checks them against the pips.

const LIBRARY := "dice"
const HALF := 0.14
## How far below the surface the test still looks for pip vertices. A pip is a flat octagon lying 0.003 over its face
## (a real dimple with 8 sides would cost over 390 triangles, the die budget is 300).
const PIP_DEPTH := 0.018
## Vertices one pip contributes to the mesh: an octagon of six triangles, all in the pip colour.
const PIP_VERTICES := 18

## Local outward normal of the face that shows each value.
const FACE_NORMALS := {
	1: Vector3.UP,
	6: Vector3.DOWN,
	2: Vector3.BACK,
	5: Vector3.FORWARD,
	3: Vector3.RIGHT,
	4: Vector3.LEFT,
}

## Rotation that turns the face of each value to the top (the die at rest, before the yaw about +y).
const FACE_TO_TOP := {
	1: Basis.IDENTITY,
	6: Basis(Vector3(1, 0, 0), Vector3(0, -1, 0), Vector3(0, 0, -1)),
	2: Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0)),
	5: Basis(Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, -1, 0)),
	3: Basis(Vector3(0, 1, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1)),
	4: Basis(Vector3(0, -1, 0), Vector3(1, 0, 0), Vector3(0, 0, 1)),
}

## Colour tolerance of a pip: the model stores colours as linear bytes, which are coarse for dark colours.
const PIP_TOLERANCE := 0.03


## Orientation of a die at rest showing `value` on top, turned by `yaw` radians about +y.
static func orientation(value: int, yaw: float) -> Basis:
	return Basis(Vector3.UP, yaw) * FACE_TO_TOP[value]


static func die() -> ArrayMesh:
	return ModelLibrary.mesh(LIBRARY, "die")


static func builder() -> ClayBuilder:
	return ModelLibrary.builder(LIBRARY, "die")


## Whether `color` is the colour of a pip (the test counts pip vertices per face).
static func is_pip_color(color: Color) -> bool:
	var ink := ClayPalette.mute(Palette.INK)
	return absf(color.r - ink.r) < PIP_TOLERANCE and absf(color.g - ink.g) < PIP_TOLERANCE and absf(color.b - ink.b) < PIP_TOLERANCE
