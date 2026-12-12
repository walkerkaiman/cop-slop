@tool
extends EditorScenePostImport
## Godot 4.7 imports COLOR_0 but leaves it disabled on textured glTF surfaces.
## Multiply the shared atlas by linear paint tints and vertex contact shading.
func _post_import(scene: Node) -> Object:
	for instance in scene.find_children("*", "MeshInstance3D", true, false):
		var material := instance.mesh.surface_get_material(0) as StandardMaterial3D
		material.vertex_color_use_as_albedo = true
		material.vertex_color_is_srgb = false
		material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return scene
