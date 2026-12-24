@tool
extends EditorPlugin
## Registers GltfMeshopt for the import of the glTF files in the editor.

var _extension: GltfMeshopt


func _enter_tree() -> void:
	_extension = GltfMeshopt.new()
	GLTFDocument.register_gltf_document_extension(_extension, true)


func _exit_tree() -> void:
	GLTFDocument.unregister_gltf_document_extension(_extension)
	_extension = null
