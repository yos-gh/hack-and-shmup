extends RefCounted
## Every bullet except energy orbs, drawn as one MultiMesh per look: field pearls
## (Halo, Citadel, Bastion, Triad and Wyrm patterns), aimed hostile needles and
## the player's shots. A frame only places transforms; the strokes are baked.
const Catalog = preload("res://scripts/combat_catalog.gd")
const Shape = preload("res://scripts/shape_mesh.gd")
enum Look { PEARL_BLUE, PEARL_ROSE, PEARL_AMBER, PRESSURE, GUIDED, NEEDLE, SHOT, SCATTER }
const TONES := [Color("8abaff"),Color("ff91b1"),Color("ffb95e")]
const PRESSURE_INK := Color("ff788e")
const GUIDED_INK := Color("d996ed")
const NEEDLE_INK := Color("ffb95e")
const RIM := Color("101323")
const CENTER := Color("fff7ed")
const SEGMENTS := 32
const HALO := 11.0
const SCATTER_TAIL := 22.0
var batches: Array[MultiMesh] = []
var visible_counts := PackedInt32Array()
var orbs: Array[Dictionary] = []

func prepare() -> void:
	if not batches.is_empty(): return
	for mesh in [pearl_mesh(TONES[0]),pearl_mesh(TONES[1]),pearl_mesh(TONES[2]),
		needle_mesh(PRESSURE_INK,false),needle_mesh(GUIDED_INK,true),needle_mesh(NEEDLE_INK,false),
		shot_mesh(),scatter_mesh()]:
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_2D
		batch.mesh = mesh
		batch.instance_count = 1024 if batches.size() < TONES.size() else 256
		batch.visible_instance_count = 0
		batches.append(batch)
	visible_counts.resize(batches.size())

func sync(game, view: Rect2) -> void:
	prepare()
	visible_counts.fill(0)
	orbs.clear()
	var cells: Dictionary = game.cells
	var discovered: Dictionary = game.discovered
	# A guided plume trails 37px behind its bullet, past the view's 32px margin.
	var bounds := view.grow(8)
	# Only presentation is culled. Off-screen bullets keep their normal motion,
	# wall collision, lifetime and shockwave interaction in the game simulation.
	for bullet in game.bullets:
		var p: Vector2 = bullet.p
		if not bounds.has_point(p) and not bullet.has("energy_orb"): continue
		var room: int = cells.get(Vector2i((p/game.TILE).floor()),-1)
		if room >= 0 and not discovered.has(room): continue
		var look: int = Look.NEEDLE
		var pose := Transform2D(Vector2.RIGHT,Vector2.DOWN,p)
		if not bullet.hostile:
			var heading: Vector2 = bullet.v.normalized()
			look = Look.SHOT
			if bullet.has("scatter_visual"):
				# Walls clip the tracer, never the shot itself.
				look = Look.SCATTER
				pose = Transform2D(heading*p.distance_to(game.attack_end(p,-heading,SCATTER_TAIL))/SCATTER_TAIL,heading.orthogonal(),p)
			else: pose = Transform2D(heading,heading.orthogonal(),p)
		else:
			match Catalog.projectile_shape(bullet):
				"energy":
					orbs.append(bullet)
					continue
				"pearl":
					look = clampi(bullet.get("tone",2),0,TONES.size()-1)
				var shape:
					if shape == "seeker": look = Look.GUIDED
					elif bullet.get("pressure",false): look = Look.PRESSURE
					var heading: Vector2 = bullet.v.normalized()
					pose = Transform2D(heading,heading.orthogonal(),p)
		var index: int = visible_counts[look]
		var batch: MultiMesh = batches[look]
		if index >= batch.instance_count:
			# Expanding a MultiMesh clears its transforms, so grow before uploading.
			batch.instance_count = maxi(game.bullets.size(),batch.instance_count*2)
			sync(game,view)
			return
		batch.set_instance_transform_2d(index,pose)
		visible_counts[look] = index+1
	for look in range(batches.size()):
		if batches[look].visible_instance_count != visible_counts[look]: batches[look].visible_instance_count = visible_counts[look]

# Player shots go down first so hostile fire always stays readable above them.
func draw(game, view: Rect2) -> void:
	sync(game,view)
	for look in [Look.SHOT,Look.SCATTER,Look.PEARL_BLUE,Look.PEARL_ROSE,Look.PEARL_AMBER,Look.NEEDLE,Look.GUIDED,Look.PRESSURE]:
		if visible_counts[look] > 0: game.draw_multimesh(batches[look],null)

static func pearl_mesh(tone: Color) -> ArrayMesh:
	var shape := Shape.new()
	for ring in [[7.0,4.7,RIM],[4.7,1.8,tone],[1.8,0.0,CENTER]]:
		add_ring(shape,ring[0],ring[1],ring[2],ring[2],SEGMENTS)
	return shape.commit()

# Hostile shots keep a dark keyline, then a warm danger halo and hot core.
# Local +X is the flight direction and the bullet's position is the origin.
static func needle_mesh(ink: Color, guided: bool) -> ArrayMesh:
	var shape := Shape.new()
	var tail := Vector2(-12,0)
	if guided:
		# Guided seekers leave a fading exhaust plume.
		for k in range(3): shape.draw_line(Vector2(-10-k*9,0),Vector2(-19-k*9,0),Color(ink,0.32-k*0.09),5.0-k,true)
	# The stops of WorldView's soft glow texture as vertex colours.
	add_ring(shape,HALO*0.25,0,Color(ink,0.105),Color(ink,0.30),16)
	add_ring(shape,HALO,HALO*0.25,Color(ink,0),Color(ink,0.105),16)
	shape.draw_line(tail,Vector2.ZERO,Color("151520"),6,true)
	shape.draw_line(tail,Vector2.ZERO,ink,4,true)
	shape.draw_line(Vector2(-5,0),Vector2.ZERO,Color("fff6e6"),2,true)
	if guided: shape.draw_polyline(PackedVector2Array([Vector2(-12,5),Vector2(-5,0),Vector2(-12,-5)]),ink,2,true)
	return shape.commit()

static func shot_mesh() -> ArrayMesh:
	var shape := Shape.new()
	shape.draw_line(Vector2(-18,0),Vector2.ZERO,Color(0.35,1,0.82,0.18),5,true)
	shape.draw_line(Vector2(-11.7,0),Vector2.ZERO,Color(0.5,1,0.86,0.6),2.2,true)
	shape.draw_line(Vector2(-6,0),Vector2.ZERO,Color("f4fffb"),1.6,true)
	return shape.commit()

static func scatter_mesh() -> ArrayMesh:
	var shape := Shape.new()
	shape.draw_line(Vector2(-SCATTER_TAIL,0),Vector2.ZERO,Color(0.45,1,0.86,0.22),6,true)
	shape.draw_line(Vector2(-SCATTER_TAIL*0.7,0),Vector2.ZERO,Color(0.55,1,0.88,0.7),2.5,true)
	shape.draw_line(Vector2(-SCATTER_TAIL*0.3,0),Vector2.ZERO,Color("f2fffb"),1.5,true)
	return shape.commit()

static func add_ring(shape, outer: float, inner: float, outer_ink: Color, inner_ink: Color, segments: int) -> void:
	for i in range(segments):
		var a := Vector2.from_angle(i*TAU/segments)
		var b := Vector2.from_angle((i+1)*TAU/segments)
		shape.quad([a*outer,b*outer,b*inner,a*inner] as Array[Vector2],[outer_ink,outer_ink,inner_ink,inner_ink] as Array[Color])
