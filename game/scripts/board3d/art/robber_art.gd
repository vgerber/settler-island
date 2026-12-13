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
## Radius of the base as modelled (see the AABB of the model); `scale_on` shrinks it on ore.
const BASE_RADIUS := 0.2755
## The scale on an ore mountain (the model base is 0.2755 wide in radius; the ledge is 0.21 wide).
const ORE_SCALE := 0.6
## Where it stands on the ledge, left of the ledge's middle so its base stays clear of the plateau.
const ORE_SPOT := Vector2(-0.6, 0.05)


static func robber() -> ArrayMesh:
	return ModelLibrary.mesh(LIBRARY, "robber")


## The robber's scale on a tile of `terrain`: an ore mountain's ledge is a quarter of the base's width, so the figure
## stands smaller there and its base fits between the plateau and the drop (`HexSlabArt.robber_lift`).
static func scale_on(terrain: String, flat := false) -> float:
	return ORE_SCALE if terrain == SiResource.ORE and not flat else 1.0


## Where the robber stands on a tile of `terrain`, relative to the tile's centre.
static func spot_on(terrain: String, flat := false) -> Vector2:
	return ORE_SPOT if terrain == SiResource.ORE and not flat else BoardArt.ROBBER_OFFSET
