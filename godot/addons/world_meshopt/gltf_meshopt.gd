@tool
class_name GltfMeshopt
extends GLTFDocumentExtension
## Imports a GLB with the glTF extension EXT_meshopt_compression.
##
## World makes such a file with the key "compress": "meshopt" of an order
## (docs/format.md, "A compressed file"). gltfpack makes them too, with
## the option -cc. Godot 4.8 does not read the extension.
##
## This class undoes each compressed list before Godot reads the buffers
## of the file. From there, Godot sees a file with no compression. The
## numbers of 8 and 16 bits of KHR_mesh_quantization need no work: Godot
## reads them, but it refuses a file that asks for an extension with a
## name that it does not know.
##
## The editor plugin (plugin.gd) registers this class for the import.
## Code that loads a GLB at run time registers it one time:
##
##     GLTFDocument.register_gltf_document_extension(GltfMeshopt.new(), true)
##
## The streams: https://github.com/KhronosGroup/glTF/tree/main/extensions/2.0/Vendor/EXT_meshopt_compression

const NAME := "EXT_meshopt_compression"
const QUANTIZATION := "KHR_mesh_quantization"

# The bytes of a stream after its data: the first element of the
# attributes (32 bytes or more), the table of the triangles, and four
# bytes of nothing for the indices.
const TABLE := 16


func _get_supported_extensions() -> PackedStringArray:
	return PackedStringArray([NAME, QUANTIZATION])


func _import_preflight(state: GLTFState, extensions: PackedStringArray) -> Error:
	if not extensions.has(NAME):
		return OK
	var json: Dictionary = state.json
	var views: Array = json.get("bufferViews", [])
	var source := state.glb_data
	var bytes := PackedByteArray()
	for i in views.size():
		var view: Dictionary = views[i]
		var data := _view(source, view)
		if data.is_empty():
			push_error("%s: the buffer view %d is not correct. (This add-on reads GLB files.)" % [NAME, i])
			return ERR_INVALID_DATA
		view = view.duplicate(true)
		view["buffer"] = 0
		view["byteOffset"] = bytes.size()
		view["byteLength"] = data.size()
		if view.has("extensions"):
			view["extensions"].erase(NAME)
		views[i] = view
		bytes.append_array(data)
		# Each list starts at a multiple of 4 bytes.
		bytes.resize((bytes.size() + 3) & ~3)
	json["bufferViews"] = views
	json["buffers"] = [{"byteLength": bytes.size()}]
	state.json = json
	state.glb_data = bytes
	return OK


# The bytes of a buffer view of the file, with its compression undone.
# Empty when it is not correct.
static func _view(source: PackedByteArray, view: Dictionary) -> PackedByteArray:
	var extension: Dictionary = view.get("extensions", {}).get(NAME, {})
	var place := view if extension.is_empty() else extension
	var from := int(place.get("byteOffset", 0))
	var to := from + int(place.get("byteLength", 0))
	if int(place.get("buffer", 0)) != 0 or to > source.size():
		return PackedByteArray()
	var stream := source.slice(from, to)
	if extension.is_empty():
		return stream
	return decode(
		stream,
		int(extension["count"]),
		int(extension["byteStride"]),
		extension["mode"],
		extension.get("filter", "NONE")
	)


## The bytes of `count` elements of `stride` bytes, from a stream of the
## extension. Empty when the stream is not correct.
static func decode(stream: PackedByteArray, count: int, stride: int, mode: String, filter := "NONE") -> PackedByteArray:
	match mode:
		"ATTRIBUTES":
			var out := _attributes(stream, count, stride)
			return out if out.is_empty() else _filter(out, count, stride, filter)
		"TRIANGLES":
			return _numbers(_triangles(stream, count), stride)
		"INDICES":
			return _numbers(_sequence(stream, count), stride)
	return PackedByteArray()


# --- The attributes ------------------------------------------------------------

# Each byte of an element is a column of its own. A value is the
# difference to the element before it. 16 of them have 0, 2, 4 or 8 bits
# each. A block has 256 elements or 8192 bytes at the most.
static func _attributes(stream: PackedByteArray, count: int, stride: int) -> PackedByteArray:
	var end := stream.size() - maxi(stride, 32)
	if end < 1 or stream[0] != 0xA0:
		return PackedByteArray()
	var out := PackedByteArray()
	out.resize(count * stride)
	var last := stream.slice(stream.size() - stride)
	@warning_ignore("integer_division")
	var most := mini((8192 / stride) & ~15, 256)
	var at := 1
	var start := 0
	# (The 16 differences of a group.)
	var group := PackedByteArray()
	group.resize(16)
	while start < count:
		var size := mini(count - start, most)
		var groups := (size + 15) >> 4
		for k in stride:
			var head := at
			at += (groups + 3) >> 2
			if at > end:
				return PackedByteArray()
			var value := last[k]
			var to := start * stride + k
			for g in groups:
				var left := mini(size - 16 * g, 16)
				var bits := (stream[head + (g >> 2)] >> (2 * (g & 3))) & 3
				if bits == 0:
					# All the elements of the group have the same byte.
					if value != 0:
						for i in left:
							out[to + i * stride] = value
					to += left * stride
					continue
				# (A group has 24 bytes at the most, and the end of the stream has 32 or more.)
				if at > end:
					return PackedByteArray()
				if bits == 3:
					for i in 16:
						group[i] = stream[at + i]
					at += 16
				elif bits == 2:
					var more := at + 8
					for i in 8:
						var two := stream[at + i]
						var a := two >> 4
						var b := two & 15
						if a == 15:
							a = stream[more]
							more += 1
						if b == 15:
							b = stream[more]
							more += 1
						group[2 * i] = a
						group[2 * i + 1] = b
					at = more
				else:
					var more := at + 4
					for i in 16:
						var v := (stream[at + (i >> 2)] >> (6 - 2 * (i & 3))) & 3
						if v == 3:
							v = stream[more]
							more += 1
						group[i] = v
					at = more
				for i in left:
					var v := group[i]
					value = (value + ((v >> 1) ^ -(v & 1))) & 255
					out[to] = value
					to += stride
			last[k] = value
		start += size
	return out if at == end else PackedByteArray()


# --- The triangles ----------------------------------------------------------------

# The place in a stream: a number of 7 bits in each byte, the lowest first.
class Reader:
	var bytes: PackedByteArray
	var at: int
	var last := 0

	func _init(from: PackedByteArray, start: int) -> void:
		bytes = from
		at = start

	func byte() -> int:
		at += 1
		return bytes[at - 1] if at <= bytes.size() else 0

	func number() -> int:
		var value := 0
		var shift := 0
		var next := 128
		while next > 127 and shift < 35:
			next = byte()
			value |= (next & 127) << shift
			shift += 7
		return value

	# The next index: its difference to the one before it.
	func index() -> int:
		var v := number()
		last += (v >> 1) ^ -(v & 1)
		return last


static func _triangles(stream: PackedByteArray, count: int) -> PackedInt32Array:
	@warning_ignore("integer_division")
	var triangles := count / 3
	var end := stream.size() - TABLE
	if count % 3 != 0 or end < 1 + triangles or stream[0] != 0xE1:
		return PackedInt32Array()
	var out := PackedInt32Array()
	out.resize(count)
	var reader := Reader.new(stream, 1 + triangles)
	# The last 16 edges and the last 16 points.
	var edges_a := PackedInt32Array()
	var edges_b := PackedInt32Array()
	var points := PackedInt32Array()
	edges_a.resize(16)
	edges_b.resize(16)
	points.resize(16)
	var edge := 0
	var point := 0
	var next := 0
	for i in triangles:
		var code := stream[1 + i]
		var a := 0
		var b := 0
		var c := 0
		if code < 0xF0:
			# A triangle on one of the last edges.
			var e := (edge - 1 - (code >> 4)) & 15
			a = edges_a[e]
			b = edges_b[e]
			var k := code & 15
			if k > 0 and k < 13:
				c = points[(point - 1 - k) & 15]
			else:
				if k == 0:
					c = next
					next += 1
				elif k == 15:
					c = reader.index()
				else:
					c = reader.last + (1 if k == 14 else -1)
					reader.last = c
				points[point] = c
				point = (point + 1) & 15
		else:
			# A triangle with no edge of the last ones.
			var pair := 0
			if code < 0xFE:
				pair = stream[end + (code & 15)]
			else:
				pair = reader.byte()
				if pair == 0:
					next = 0
			var kb := pair >> 4
			var kc := pair & 15
			if code != 0xFF:
				a = next
				next += 1
			if kb == 0:
				b = next
				next += 1
			elif kb < 15:
				b = points[(point - kb) & 15]
			if kc == 0:
				c = next
				next += 1
			elif kc < 15:
				c = points[(point - kc) & 15]
			if code == 0xFF:
				a = reader.index()
			if kb == 15:
				b = reader.index()
			if kc == 15:
				c = reader.index()
			points[point] = a
			point = (point + 1) & 15
			if kb == 0 or kb == 15:
				points[point] = b
				point = (point + 1) & 15
			if kc == 0 or kc == 15:
				points[point] = c
				point = (point + 1) & 15
			edges_a[edge] = b
			edges_b[edge] = a
			edge = (edge + 1) & 15
		edges_a[edge] = c
		edges_b[edge] = b
		edge = (edge + 1) & 15
		edges_a[edge] = a
		edges_b[edge] = c
		edge = (edge + 1) & 15
		out[3 * i] = a
		out[3 * i + 1] = b
		out[3 * i + 2] = c
	return out if reader.at == end else PackedInt32Array()


# --- The indices --------------------------------------------------------------------

# Each number is the difference to one of the two numbers before it.
static func _sequence(stream: PackedByteArray, count: int) -> PackedInt32Array:
	if stream.size() < 5 + count or stream[0] != 0xD1:
		return PackedInt32Array()
	var out := PackedInt32Array()
	out.resize(count)
	var reader := Reader.new(stream, 1)
	var last: Array[int] = [0, 0]
	for i in count:
		var v := reader.number()
		var which := v & 1
		v >>= 1
		last[which] += (v >> 1) ^ -(v & 1)
		out[i] = last[which]
	return out if reader.at == stream.size() - 4 else PackedInt32Array()


# The bytes of a list of indices with 2 or 4 bytes each.
static func _numbers(list: PackedInt32Array, stride: int) -> PackedByteArray:
	if stride == 4:
		return list.to_byte_array()
	var out := PackedByteArray()
	out.resize(2 * list.size())
	for i in list.size():
		out.encode_u16(2 * i, list[i])
	return out


# --- The filters ----------------------------------------------------------------------

static func _filter(bytes: PackedByteArray, count: int, stride: int, filter: String) -> PackedByteArray:
	match filter:
		"NONE":
			return bytes
		"EXPONENTIAL":
			return _exponential(bytes)
		"OCTAHEDRAL":
			return _octahedral(bytes, count, stride)
		"QUATERNION":
			return _quaternion(bytes, count)
	return PackedByteArray()


# A float from a whole number of 24 bits and a power of 2 of 8 bits.
static func _exponential(bytes: PackedByteArray) -> PackedByteArray:
	var words := bytes.to_int32_array()
	var out := PackedFloat32Array()
	out.resize(words.size())
	var power := 0
	var step := 1.0
	for i in words.size():
		var word := words[i]
		if word >> 24 != power:
			power = word >> 24
			step = pow(2.0, power)
		out[i] = (((word & 0xFFFFFF) ^ 0x800000) - 0x800000) * step
	return out.to_byte_array()


# A unit vector from two numbers of an octahedron, with 8 or 16 bits for
# each number. The fourth number (the sign of a tangent) stays.
static func _octahedral(bytes: PackedByteArray, count: int, stride: int) -> PackedByteArray:
	var wide := stride == 8
	var most := 32767.0 if wide else 127.0
	for i in count:
		var at := i * stride
		var x: float = bytes.decode_s16(at) if wide else bytes.decode_s8(at)
		var y: float = bytes.decode_s16(at + 2) if wide else bytes.decode_s8(at + 1)
		var one: float = bytes.decode_s16(at + 4) if wide else bytes.decode_s8(at + 2)
		var z := one - absf(x) - absf(y)
		var t := minf(z, 0.0)
		x += t if x >= 0.0 else -t
		y += t if y >= 0.0 else -t
		var scale := most / sqrt(x * x + y * y + z * z)
		if wide:
			bytes.encode_s16(at, roundi(x * scale))
			bytes.encode_s16(at + 2, roundi(y * scale))
			bytes.encode_s16(at + 4, roundi(z * scale))
		else:
			bytes.encode_s8(at, roundi(x * scale))
			bytes.encode_s8(at + 1, roundi(y * scale))
			bytes.encode_s8(at + 2, roundi(z * scale))
	return bytes


# A turn from its three smaller numbers. The last two bits of the fourth
# number tell which number is not there.
static func _quaternion(bytes: PackedByteArray, count: int) -> PackedByteArray:
	for i in count:
		var at := i * 8
		var w := bytes.decode_s16(at + 6)
		var scale := 1.0 / (sqrt(2.0) * (w | 3))
		var x := bytes.decode_s16(at) * scale
		var y := bytes.decode_s16(at + 2) * scale
		var z := bytes.decode_s16(at + 4) * scale
		var most := sqrt(maxf(1.0 - x * x - y * y - z * z, 0.0))
		var k := w & 3
		bytes.encode_s16(at + 2 * k, roundi(most * 32767.0))
		bytes.encode_s16(at + 2 * ((k + 1) & 3), roundi(x * 32767.0))
		bytes.encode_s16(at + 2 * ((k + 2) & 3), roundi(y * 32767.0))
		bytes.encode_s16(at + 2 * ((k + 3) & 3), roundi(z * 32767.0))
	return bytes
