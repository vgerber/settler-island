class_name ModelLibrary
extends RefCounted
## The board kit's models, modelled and painted in Blender (`tools/blender/<library>.blend`) and exported to
## `assets/models/<library>.glb` by `tools/blender/export_models.py`: one named node per model, one colour per face.
## A missing library or model is logged and answered with an empty mesh, never a crash.

const DIRECTORY := "res://assets/models/"

## library -> model -> {"points": PackedVector3Array, "colors": PackedColorArray}; points wind counter-clockwise
## around the outward side, three per triangle, colours one per triangle in sRGB.
static var _libraries: Dictionary = {}
static var _meshes: Dictionary = {}


## The model as a flat-shaded mesh, built once.
static func mesh(library: String, model: String) -> ArrayMesh:
	var key := "%s/%s" % [library, model]
	if not _meshes.has(key):
		_meshes[key] = builder(library, model).to_mesh()
	return _meshes[key]


## The model as a builder, for code that merges models into one mesh; `offset` moves it.
static func builder(library: String, model: String, offset := Vector3.ZERO) -> ClayBuilder:
	var result := ClayBuilder.new()
	var entry := _entry(library, model)
	if entry.is_empty():
		return result
	var points: PackedVector3Array = entry["points"]
	if offset != Vector3.ZERO:
		points = points.duplicate()
		for index in points.size():
			points[index] += offset
	result.add_facets(points, entry["colors"], false)
	return result


## The model turned, scaled and moved by `placement` (uniform scale), for props scattered over a tile.
static func placed(library: String, model: String, placement: Transform3D) -> ClayBuilder:
	var result := ClayBuilder.new()
	var entry := _entry(library, model)
	if entry.is_empty():
		return result
	var points: PackedVector3Array = entry["points"]
	result.add_facets(placement * points, entry["colors"], false)
	return result


## The names of a library's models that start with `prefix` (`pine_` gives `pine_a`, `pine_b`, ...), sorted.
static func models(library: String, prefix: String) -> PackedStringArray:
	var result := PackedStringArray()
	for model: String in _library(library):
		if model.begins_with(prefix):
			result.append(model)
	result.sort()
	return result


## The model's triangles, three points each, counter-clockwise around the outward side.
static func triangles(library: String, model: String) -> PackedVector3Array:
	var entry := _entry(library, model)
	return entry["points"] if not entry.is_empty() else PackedVector3Array()


static func _entry(library: String, model: String) -> Dictionary:
	var found: Dictionary = _library(library)
	if not found.has(model):
		push_error("model library %s has no model %s" % [library, model])
		return {}
	return found[model]


static func _library(library: String) -> Dictionary:
	if not _libraries.has(library):
		_libraries[library] = _read(library)
	return _libraries[library]


static func _read(library: String) -> Dictionary:
	var path := "%s%s.glb" % [DIRECTORY, library]
	var scene := load(path) as PackedScene
	if scene == null:
		push_error("model library %s is missing" % path)
		return {}
	var root := scene.instantiate()
	var result := {}
	for found in root.find_children("*", "MeshInstance3D", true, false):
		result[found.name] = _read_model(found as MeshInstance3D)
	root.free()
	return result


static func _read_model(node: MeshInstance3D) -> Dictionary:
	var placement := _placement(node)
	var points := PackedVector3Array()
	var colors := PackedColorArray()
	for surface in node.mesh.get_surface_count():
		var arrays := node.mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var vertex_colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for first in range(0, indices.size(), 3):
			# Godot imports glTF faces clockwise; the builder wants the outward side counter-clockwise.
			for corner in [0, 2, 1]:
				points.append(placement * vertices[indices[first + corner]])
			colors.append(_face_color(vertex_colors, indices[first]))
	return {"points": points, "colors": colors}


## glTF stores vertex colours linear; the kit's colours are sRGB like the palette. An unpainted face is magenta.
static func _face_color(vertex_colors: PackedColorArray, index: int) -> Color:
	if index >= vertex_colors.size():
		return Color.MAGENTA
	return vertex_colors[index].linear_to_srgb()


## The node's transform within the scene, which is not in a tree when this runs.
static func _placement(node: Node3D) -> Transform3D:
	var placement := node.transform
	var parent := node.get_parent()
	while parent is Node3D:
		placement = (parent as Node3D).transform * placement
		parent = parent.get_parent()
	return placement
