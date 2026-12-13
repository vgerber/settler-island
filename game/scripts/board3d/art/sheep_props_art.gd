class_name SheepPropsArt
extends RefCounted
## Props of a sheep tile: grazing sheep, a fence, bushes, rocks and flowers, modelled in Blender
## (`tools/blender/props_sheep.blend`, `ModelLibrary` library `props_sheep`). Placed by `TerrainPropsArt` helpers, seeded per tile.

const LIBRARY := "props_sheep"
const FENCE_POSTS := 4
const FENCE_SPACING := 0.14
const FENCE_DISTANCE := 0.62
const FENCE_ROOM := 0.07


static func add(result: ClayBuilder, generator: RandomNumberGenerator, taken: Array[Vector3]) -> void:
	_add_fence(result, generator, taken)
	for index in generator.randi_range(4, 5):
		var spot := TerrainPropsArt.claim(SiResource.SHEEP, generator, taken, 0.17)
		if spot.is_finite():
			TerrainPropsArt.add_variant(result, LIBRARY, "sheep_", generator, spot, generator.randf_range(0.8, 1.0))
	_add_scatter(result, generator, taken, "bush_", 3, 0.08)
	_add_scatter(result, generator, taken, "rock_", 2, 0.06)
	_add_scatter(result, generator, taken, "flower_", 6, 0.05)


## A fence run of posts and rails along a chord at the back of the tile: segments, then an end post. It is turned until
## no post stands in the robber's or the Pedlar's room.
static func _add_fence(result: ClayBuilder, generator: RandomNumberGenerator, taken: Array[Vector3]) -> void:
	var centre_angle := generator.randf_range(PI * 1.1, PI * 1.9)
	for attempt in TerrainPropsArt.PLACEMENT_TRIES:
		if _fence_posts(centre_angle).all(func(post: Vector2) -> bool: return TerrainPropsArt.is_free(post, FENCE_ROOM, taken)):
			break
		centre_angle = generator.randf_range(PI * 1.1, PI * 1.9)
	var heading := centre_angle + PI * 0.5
	var posts := _fence_posts(centre_angle)
	for index in posts.size():
		var spot := posts[index]
		taken.append(Vector3(spot.x, FENCE_ROOM, spot.y))
		var prefix := "fence_segment_" if index < FENCE_POSTS - 1 else "fence_post"
		TerrainPropsArt.add_variant(result, LIBRARY, prefix, generator, TerrainPropsArt.ground_at(SiResource.SHEEP, spot.x, spot.y), 1.0, -heading)


static func _fence_posts(centre_angle: float) -> Array[Vector2]:
	var along := Vector2.from_angle(centre_angle + PI * 0.5)
	var middle := Vector2.from_angle(centre_angle) * FENCE_DISTANCE
	var posts: Array[Vector2] = []
	for index in FENCE_POSTS:
		posts.append(middle + along * (index - (FENCE_POSTS - 1) * 0.5) * FENCE_SPACING)
	return posts


static func _add_scatter(result: ClayBuilder, generator: RandomNumberGenerator, taken: Array[Vector3], prefix: String, count: int, room: float) -> void:
	for index in count:
		var spot := TerrainPropsArt.claim(SiResource.SHEEP, generator, taken, room)
		if spot.is_finite():
			TerrainPropsArt.add_variant(result, LIBRARY, prefix, generator, spot, generator.randf_range(0.85, 1.15))
