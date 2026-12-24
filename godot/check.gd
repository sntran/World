extends SceneTree
## The check of the add-on world_meshopt (plan 0023, R5):
##
##     godot --headless --path godot --import
##     godot --headless --path godot -s check.gd
##
## It opens the two files of test/js/fixtures/meshopt, one of them
## compressed (World.CompressTest writes them), and compares the meshes,
## the shapes, the bones, the clip and the copies. Then it gives streams
## that are not correct. The exit code is 1 when a check fails.

const FILES := "../test/js/fixtures/meshopt/"

var _failed := false


func _init() -> void:
	# With no add-on, Godot refuses the file and does not show it wrong.
	_check(_open("thing.meshopt.glb") == null, "with no add-on, Godot refuses the compressed file (the errors above)")
	GLTFDocument.register_gltf_document_extension(GltfMeshopt.new(), true)
	var plain := _open("thing.glb")
	var small := _open("thing.meshopt.glb")
	_check(small != null, "with the add-on, Godot opens the compressed file")
	if small != null:
		_meshes(plain, small)
		_clips(plain, small)
		_copies(plain, small)
	_streams()
	quit(1 if _failed else 0)


func _check(ok: bool, text: String) -> void:
	print("%s: %s" % ["ok" if ok else "FAILED", text])
	_failed = _failed or not ok


func _open(name: String) -> GLTFState:
	var state := GLTFState.new()
	var path := ProjectSettings.globalize_path("res://").path_join(FILES + name)
	return state if GLTFDocument.new().append_from_file(path, state) == OK else null


func _meshes(plain: GLTFState, small: GLTFState) -> void:
	# The most that a number of each list can move (docs/format.md).
	var most := {
		Mesh.ARRAY_VERTEX: 1.0e-4,
		Mesh.ARRAY_NORMAL: 0.006,
		Mesh.ARRAY_COLOR: 2.0e-5,
		Mesh.ARRAY_TEX_UV: 1.0e-4,
		Mesh.ARRAY_WEIGHTS: 0.008,
	}
	_check(plain.meshes.size() == small.meshes.size() and not plain.meshes.is_empty(), "the same number of meshes")
	for m in plain.meshes.size():
		var a := plain.meshes[m].mesh
		var b := small.meshes[m].mesh
		for s in a.get_surface_count():
			var x := a.get_surface_arrays(s)
			var y := b.get_surface_arrays(s)
			for kind in most:
				if x[kind] != null:
					_check(_far(x[kind], y[kind]) <= most[kind], "mesh %d: the list %d" % [m, kind])
			_check(_triangles(x[Mesh.ARRAY_INDEX]) == _triangles(y[Mesh.ARRAY_INDEX]), "mesh %d: the triangles" % m)
			for shape in a.get_blend_shape_count():
				var u := a.get_surface_blend_shape_arrays(s, shape)
				var v := b.get_surface_blend_shape_arrays(s, shape)
				_check(_far(u[Mesh.ARRAY_VERTEX], v[Mesh.ARRAY_VERTEX]) < 1.0e-4, "mesh %d: the shape %d" % [m, shape])


# The largest distance between two elements of two lists.
func _far(a: Variant, b: Variant) -> float:
	if a.size() != b.size():
		return INF
	var most := 0.0
	for i in a.size():
		var d: Variant = a[i] - b[i]
		if d is Color:
			most = maxf(most, maxf(absf(d.r), maxf(absf(d.g), absf(d.b))))
		else:
			most = maxf(most, absf(d) if d is float else d.length())
	return most


# Each triangle from its lowest corner: the side of it stays.
func _triangles(list: PackedInt32Array) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	for i in range(0, list.size(), 3):
		var t := [list[i], list[i + 1], list[i + 2]]
		var k := t.find(t.min())
		out.append(Vector3i(t[k], t[(k + 1) % 3], t[(k + 2) % 3]))
	return out


func _clips(plain: GLTFState, small: GLTFState) -> void:
	var clips := [plain, small].map(func(state: GLTFState) -> Animation:
		var scene := GLTFDocument.new().generate_scene(state)
		var player: AnimationPlayer = scene.find_children("*", "AnimationPlayer", true, false)[0]
		var clip := player.get_animation(player.get_animation_list()[0])
		scene.free()
		return clip)
	var turned := 0.0
	for track in clips[0].get_track_count():
		if clips[0].track_get_type(track) != Animation.TYPE_ROTATION_3D:
			continue
		var other: int = clips[1].find_track(clips[0].track_get_path(track), Animation.TYPE_ROTATION_3D)
		for i in 11:
			var a: Quaternion = clips[0].rotation_track_interpolate(track, 0.1 * i)
			var b: Quaternion = clips[1].rotation_track_interpolate(other, 0.1 * i)
			_check(absf(a.dot(b)) > 0.99999, "the turn of a bone at %.1f s" % (0.1 * i))
			turned = maxf(turned, a.get_angle())
	_check(turned > 0.4, "the bone turns")


# The places of the copies (EXT_mesh_gpu_instancing): the numbers of the file.
func _copies(plain: GLTFState, small: GLTFState) -> void:
	for state: GLTFState in [plain, small]:
		var node: Dictionary = state.json["nodes"].filter(func(n: Dictionary) -> bool: return n["name"] == "wall")[0]
		var list: Dictionary = node["extensions"]["EXT_mesh_gpu_instancing"]["attributes"]
		var accessor: GLTFAccessor = state.accessors[int(list["TRANSLATION"])]
		var view: GLTFBufferView = state.buffer_views[accessor.buffer_view]
		var places := view.load_buffer_view_data(state).to_float32_array()
		_check(places.size() == 120 and absf(places[3 * 39 + 1] - 0.28) < 1.0e-4, "the places of the 40 copies")


func _streams() -> void:
	var file := FileAccess.get_file_as_bytes(ProjectSettings.globalize_path("res://").path_join(FILES + "thing.meshopt.glb"))
	var size := file.decode_u32(12)
	var json: Dictionary = JSON.parse_string(file.slice(20, 20 + size).get_string_from_utf8())
	var data := file.slice(28 + size)
	var modes := {}
	for view: Dictionary in json["bufferViews"]:
		var x: Dictionary = view.get("extensions", {}).get(GltfMeshopt.NAME, {})
		if x.is_empty() or modes.has(x["mode"]):
			continue
		modes[x["mode"]] = true
		var stream := data.slice(int(x["byteOffset"]), int(x["byteOffset"] + x["byteLength"]))
		var length := int(x["count"] * x["byteStride"])
		var read := func(bytes: PackedByteArray, filter := "NONE") -> int:
			return GltfMeshopt.decode(bytes, int(x["count"]), int(x["byteStride"]), x["mode"], filter).size()
		_check(read.call(stream) == length, "a stream of the mode %s" % x["mode"])
		_check(read.call(stream.slice(1)) == 0, "a stream with another first byte is refused")
		for part in [0.3, 0.7, 0.99]:
			var cut := stream.slice(0, int(part * stream.size()))
			_check(read.call(cut) == 0, "a stream of the mode %s with its first %d %% is refused" % [x["mode"], 100 * part])
		_check(read.call(PackedByteArray()) == 0, "a stream with no byte is refused")
	_check(modes.size() == 3, "the fixture has the three modes")
	_check(GltfMeshopt.decode(PackedByteArray([1]), 1, 4, "OTHER").is_empty(), "a mode that is not known is refused")
