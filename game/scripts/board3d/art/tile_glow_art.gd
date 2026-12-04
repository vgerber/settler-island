class_name TileGlowArt
extends RefCounted
## The light on a tile after a roll: a flat hexagon above the slab, bright at the rim and fading toward the middle.
## Vertex alpha shapes it, the material colour tints it and its alpha fades the whole glow in and out.

const SEGMENTS := 36
const LIFT := 0.07
const RIM_INSET := 0.03
const FADE_INSET := 0.26
const RIM_ALPHA := 1.0
const FILL_ALPHA := 0.3

static var _mesh: ArrayMesh = null


static func glow() -> ArrayMesh:
	if _mesh == null:
		_mesh = _build()
	return _mesh


## A glow that adds light on the tile (producing) or one that darkens it (blocked).
static func material(color: Color, additive: bool) -> StandardMaterial3D:
	var result := StandardMaterial3D.new()
	result.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	result.vertex_color_use_as_albedo = true
	result.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	result.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if additive else BaseMaterial3D.BLEND_MODE_MIX
	result.cull_mode = BaseMaterial3D.CULL_DISABLED
	result.albedo_color = Color(color, 0.0)
	return result


static func _build() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var middle := Vector3(0.0, LIFT + HexSlabArt.HEIGHT, 0.0)
	for segment in SEGMENTS:
		var first := TAU * segment / SEGMENTS
		var second := TAU * (segment + 1) / SEGMENTS
		var rim_first := _point(first, RIM_INSET)
		var rim_second := _point(second, RIM_INSET)
		var fade_first := _point(first, FADE_INSET)
		var fade_second := _point(second, FADE_INSET)
		_triangle(tool, [rim_first, rim_second, fade_second], [RIM_ALPHA, RIM_ALPHA, FILL_ALPHA])
		_triangle(tool, [rim_first, fade_second, fade_first], [RIM_ALPHA, FILL_ALPHA, FILL_ALPHA])
		_triangle(tool, [middle, fade_first, fade_second], [FILL_ALPHA, FILL_ALPHA, FILL_ALPHA])
	return tool.commit()


static func _point(angle: float, inset: float) -> Vector3:
	var reach := HexSlabArt.hex_outline(angle, inset)
	return Vector3(cos(angle) * reach, LIFT + HexSlabArt.HEIGHT, sin(angle) * reach)


static func _triangle(tool: SurfaceTool, points: Array[Vector3], alphas: Array[float]) -> void:
	for index in 3:
		tool.set_color(Color(1.0, 1.0, 1.0, alphas[index]))
		tool.add_vertex(points[index])
