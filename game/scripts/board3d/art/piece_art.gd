class_name PieceArt
extends RefCounted
## Road, settlement and city as faceted clay, modelled in Blender (`tools/blender/pieces.blend`, read through
## `ModelLibrary`) in neutral light grey with baked AO so one mesh serves every seat: `ClayMaterials.piece(seat)`
## tints it (and sets the rim colour of the outline rule). Origin at the base centre, resting on y = 0. Pieces are
## small enough to sit on a tile corner or edge without covering the chip.
## The road lies along local x, `ROAD_LENGTH` long (0.19 to 0.81 of a hex side, clear of the houses); the board
## turns it with `Basis(Vector3.UP, atan2(-edge_direction.y, edge_direction.x))` for a 2D direction.
## Houses face the camera (+z) with the ridge along x; a city is a hall with a tower on its +x side and a
## smaller house on its -x side, on a stone base plate.

const LIBRARY := "pieces"
const ROAD_LENGTH := 0.62
const ROAD_RADIUS := 0.065
const ROAD_HEIGHT := 0.09


static func road() -> ArrayMesh:
	return ModelLibrary.mesh(LIBRARY, "road")


static func settlement() -> ArrayMesh:
	return ModelLibrary.mesh(LIBRARY, "settlement")


static func city() -> ArrayMesh:
	return ModelLibrary.mesh(LIBRARY, "city")
