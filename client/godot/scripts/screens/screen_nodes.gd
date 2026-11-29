class_name ScreenNodes
## Names the controls a screen builds in code the way a scene would, so `%Name` lookups and `find_child` reach them.


## Call once the nodes are in the tree below `screen`.
static func name_all(screen: Node, named: Dictionary) -> void:
	for node_name in named:
		var node: Node = named[node_name]
		node.name = node_name
		node.owner = screen
		node.unique_name_in_owner = true
