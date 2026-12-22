extends RefCounted
## Repeated 2D marks drawn as instances: put a baked mesh wherever it is needed,
## then draw every copy with one MultiMesh command per mesh.
const FIRST_CAPACITY := 32
# A mesh used by two flushes in one frame needs two instance lists.
var pages: Dictionary = {}
var used: Dictionary = {}
var pending: Dictionary = {}

func begin_frame() -> void:
	used.clear()
	pending.clear()

func put(mesh: ArrayMesh, pose: Transform2D, ink: Color = Color.WHITE) -> void:
	var batch: MultiMesh
	var index := 0
	if pending.has(mesh):
		index = pending[mesh]
		batch = pages[mesh][used[mesh]]
		if index >= batch.instance_count: grow(batch)
	else:
		used[mesh] = used.get(mesh,-1)+1
		if not pages.has(mesh): pages[mesh] = []
		if pages[mesh].size() <= used[mesh]: pages[mesh].append(create(mesh))
		batch = pages[mesh][used[mesh]]
	batch.set_instance_transform_2d(index,pose)
	batch.set_instance_color(index,ink)
	pending[mesh] = index+1

func draw(game) -> void:
	for mesh in pending:
		var batch: MultiMesh = pages[mesh][used[mesh]]
		if batch.visible_instance_count != pending[mesh]: batch.visible_instance_count = pending[mesh]
		game.draw_multimesh(batch,null)
	pending.clear()

static func create(mesh: ArrayMesh) -> MultiMesh:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_2D
	batch.use_colors = true
	batch.mesh = mesh
	batch.instance_count = FIRST_CAPACITY
	return batch

# Changing the capacity clears the instances already placed, so carry them over.
static func grow(batch: MultiMesh) -> void:
	var kept := batch.buffer
	batch.instance_count *= 2
	kept.resize(kept.size()*2)
	batch.buffer = kept
