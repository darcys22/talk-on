class_name ImportedAssets
extends RefCounted
## Original Blender-authored glTF scenes. Authoring sources live in art_source/.

static var _scenes: Dictionary = {}


static func make(model: String) -> Node3D:
	if not _scenes.has(model):
		var path := "res://assets/models/%s.glb" % model
		if not ResourceLoader.exists(path):
			push_error("Missing authored model: " + path)
			return Node3D.new()
		_scenes[model] = load(path)
	return (_scenes[model] as PackedScene).instantiate() as Node3D


static func first_mesh(root: Node) -> MeshInstance3D:
	if root is MeshInstance3D:
		return root as MeshInstance3D
	for child in root.get_children():
		var found := first_mesh(child)
		if found != null:
			return found
	return null


static func relative_transform(node: Node3D, root: Node3D) -> Transform3D:
	var result := node.transform
	var parent := node.get_parent()
	while parent != null and parent != root:
		if parent is Node3D:
			result = parent.transform * result
		parent = parent.get_parent()
	return result
