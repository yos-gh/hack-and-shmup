extends RefCounted
## Uploads only the floor geometry around the camera. Every entry of the floor is
## kept in per-chunk MultiMesh buffers; a batch is joined from the chunks in view
## and rebuilt only when the camera reaches another chunk or a colour changes.
const CHUNK := 512.0
# 3D transform (12) and colour (4); the floor shaders read no custom data.
const STRIDE := 16
const COLOR_AT := 12
var meshes: Dictionary = {}
var chunks: Dictionary = {}
var window := Rect2i()
var dirty := true

func add(key: String, mesh: MultiMesh) -> void:
	meshes[key] = mesh
	chunks[key] = {}

func store(key: String, entries: Array) -> void:
	var grid: Dictionary = {}
	for item in entries:
		var t: Transform3D = item.transform
		var chunk := Vector2i((Vector2(t.origin.x,-t.origin.y)/CHUNK).floor())
		if not grid.has(chunk): grid[chunk] = PackedFloat32Array()
		var ink: Color = item.color
		item["chunk"] = chunk
		item["color_at"] = grid[chunk].size()+COLOR_AT
		grid[chunk].append_array(PackedFloat32Array([
			t.basis.x.x,t.basis.y.x,t.basis.z.x,t.origin.x,
			t.basis.x.y,t.basis.y.y,t.basis.z.y,t.origin.y,
			t.basis.x.z,t.basis.y.z,t.basis.z.z,t.origin.z,
			ink.r,ink.g,ink.b,ink.a]))
	chunks[key] = grid
	dirty = true

func recolor(key: String, item: Dictionary, ink: Color) -> void:
	item.color = ink
	var buffer: PackedFloat32Array = chunks[key][item.chunk]
	var at: int = item.color_at
	buffer[at] = ink.r
	buffer[at+1] = ink.g
	buffer[at+2] = ink.b
	buffer[at+3] = ink.a
	chunks[key][item.chunk] = buffer
	dirty = true

# `area` is the visible world rectangle, grown by the caller for depth offsets.
func show(area: Rect2) -> void:
	var first := Vector2i((area.position/CHUNK).floor())
	var last := Vector2i((area.end/CHUNK).floor())
	var next := Rect2i(first,last-first+Vector2i.ONE)
	if next == window and not dirty: return
	window = next
	dirty = false
	for key in meshes: join(meshes[key],chunks[key])

func join(mesh: MultiMesh, grid: Dictionary) -> void:
	var buffer := PackedFloat32Array()
	for y in range(window.position.y,window.end.y):
		for x in range(window.position.x,window.end.x):
			var chunk := Vector2i(x,y)
			if grid.has(chunk): buffer.append_array(grid[chunk])
	var count := buffer.size()/STRIDE
	# Growing reallocates the GPU buffer, so keep the largest size reached.
	if mesh.instance_count < count: mesh.instance_count = count
	mesh.visible_instance_count = count
	if count == 0: return
	buffer.resize(mesh.instance_count*STRIDE)
	mesh.buffer = buffer
