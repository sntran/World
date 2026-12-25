# World meshopt import

An add-on for Godot 4. It imports the GLB files that World makes with
`"compress": "meshopt"`, and those of other tools with the glTF
extension `EXT_meshopt_compression` (`gltfpack -cc`).

1. Copy this folder to `addons/world_meshopt` of your project.
2. In Project, Project Settings, Plugins, set "World meshopt import" to on.
3. Put the GLB files in the project. Godot imports them as other GLB files.

The game does not need the add-on for a scene that the editor imported.
A game that opens a GLB at run time registers the class one time:

```gdscript
GLTFDocument.register_gltf_document_extension(GltfMeshopt.new(), true)
```

The add-on undoes the compression in GDScript. A street with 122,574
points opens in 1.0 s, and in 0.25 s with no compression. The file in
`.godot/imported` has the size of a model with no compression: the
compression makes the download and the repository smaller, not the
exported game.

A file with KTX2 images (`"images": "ktx2"`) or with copies
(`EXT_mesh_gpu_instancing`) needs an add-on for that extension too.

The check: `godot/check.gd` in the repository of World.
