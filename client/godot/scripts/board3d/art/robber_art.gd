class_name RobberArt
extends RefCounted
## The robber: a hooded, cloaked figure with a staff on a round base, modelled in Blender
## (`tools/blender/robber.blend`, read through `ModelLibrary`) in dark clay with a pale hem, belt and eyes so it reads
## on dark terrain. Origin at the base centre; stands about 0.62 tall, a head above a city, the face looks toward
## +z (the camera).
## `ClayMaterials.robber()` gives it a cream rim.

const LIBRARY := "robber"
## The figure is modelled 0.43 tall and scaled up so it stands out among the pieces around its tile; the model
## already carries the scale.
const SIZE := 1.45
const HEIGHT := 0.43 * SIZE


static func robber() -> ArrayMesh:
	return ModelLibrary.mesh(LIBRARY, "robber")
