extends Node

const Catalog = preload("res://scripts/combat_catalog.gd")

const MobVisuals = preload("res://scripts/mob_visuals.gd")
const Background = preload("res://scripts/background_style.gd")
const Glyph = preload("res://scripts/glyph_meshes.gd")
const Pickups = preload("res://scripts/pickups.gd")
const FLOOR_KEYS := ["bg_lower","bg_core","bg_shell","bg_strut","wall_mask","floor","contact","wall_v","wall_h"]
# Solid glyphs that carry a neon wire outline as the mesh's second surface.
const WIRED_KEYS := ["square","chaser","ring","sniper","player_barrel","flanker","interceptor","pickup"]

const CHASER_INK := Color("f3637a")
const SNIPER_INK := Color("ffb95e")
const SHIELD_INK := Color("ad8fff")
const FLASH_INK := Color("fff4dd")

# Presentation-only orthographic XY scene: one world unit equals one screen pixel.
# +Z adds depth without moving the projected hit position. No 3D physics nodes.
var viewport := SubViewport.new()
var camera := Camera3D.new()
var stage := Node3D.new()
var batches: Dictionary = {}
var floor_batches = preload("res://scripts/floor_batches.gd").new()
var warm_frames := 3
var shown_tick := -1
var cached_floor := -1
var cached_discovery := 0
var active := true
var applied_pitch := -1.0
var pitch_slope := 0.0
var max_sync_ms := 0.0
var last_rebuild_ms := 0.0
var floor_entries: Dictionary = {}
var floor_updates: Dictionary = {}
var shown_rooms: Dictionary = {}
var floor_material: ShaderMaterial
var ripple_uniform := PackedVector4Array()
var ripple_widths := PackedFloat32Array()
var ripple_count := 0
var light := false
# Decorative depth leans sideways only while the camera looks straight down.
var slanted_materials: Array[ShaderMaterial] = []

func _ready() -> void:
	ripple_uniform.resize(8)
	ripple_widths.resize(8)
	ripple_widths.fill(1.0)
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	viewport.msaa_3d = Viewport.MSAA_2X
	add_child(viewport)
	viewport.add_child(stage)
	stage.add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.near = 0.1
	camera.far = 3000.0
	camera.current = true
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color("080e17")
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color("b3c8df")
	environment.environment.ambient_light_energy = 0.65
	stage.add_child(environment)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-25, -35, 0)
	light.light_energy = 1.0
	light.shadow_enabled = false
	stage.add_child(light)
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	make_batch("bg_lower",Background.wall_mesh())
	make_batch("bg_core",Background.wall_mesh())
	make_batch("bg_shell",Background.wall_mesh())
	make_batch("bg_strut",Background.line_mesh())
	make_batch("wall_mask", Background.wall_mesh())
	make_batch("floor", box)
	make_batch("contact", box)
	make_batch("wall_v", Background.line_mesh())
	make_batch("wall_h", Background.line_mesh())
	make_batch("square", Glyph.plate([Vector2(-1,-1),Vector2(1,-1),Vector2(1,1),Vector2(-1,1)],0.22))
	make_batch("player_barrel", beveled_square())
	make_batch("chaser", Glyph.plate([Vector2(1,1),Vector2(-1,0.76),Vector2(-1,-0.76),Vector2(1,-1)],0.22))
	make_batch("sniper", sniper_mesh())
	make_batch("flanker",MobVisuals.mesh(Catalog.Enemy.FLANKER))
	make_batch("interceptor",MobVisuals.mesh(Catalog.Enemy.INTERCEPTOR))
	make_batch("boss_base", Glyph.annulus(0.55,4))
	make_batch("boss_armor", Glyph.plate([Vector2(-1,-0.7),Vector2(0.6,-1),Vector2(1,-0.6),Vector2(1,0.6),Vector2(0.6,1),Vector2(-1,0.7)],-0.12))
	make_batch("boss_barrel", beveled_square())
	make_batch("boss_core", Glyph.boss_core())
	make_batch("triad_body", Glyph.annulus(0.46,24))
	# Triad Battery: gantry frames (a) and sliding turret carriages (b).
	make_batch("triad_gantry", preload("res://scripts/triad_visuals.gd").gantry_mesh())
	make_batch("triad_carriage", preload("res://scripts/triad_visuals.gd").carriage_mesh())
	# Iron Citadel: tracks, truss frame, the housing that seats the core, and gun heads.
	make_batch("citadel_chassis", preload("res://scripts/citadel_visuals.gd").chassis_mesh())
	make_batch("citadel_frame", preload("res://scripts/citadel_visuals.gd").frame_mesh())
	make_batch("citadel_keep", preload("res://scripts/citadel_visuals.gd").housing_mesh())
	make_batch("citadel_brace", preload("res://scripts/citadel_visuals.gd").brace_mesh())
	make_batch("citadel_gun", preload("res://scripts/citadel_visuals.gd").gun_mesh())
	# Abyss Wyrm: skull, body drums and blade tail.
	make_batch("wyrm_head", preload("res://scripts/wyrm_visuals.gd").head_mesh())
	make_batch("wyrm_segment", preload("res://scripts/wyrm_visuals.gd").segment_mesh())
	make_batch("wyrm_tail", preload("res://scripts/wyrm_visuals.gd").tail_mesh())
	make_batch("wyrm_plate", preload("res://scripts/wyrm_visuals.gd").plate_mesh())
	make_batch("pit", preload("res://scripts/wyrm_visuals.gd").pit_mesh())
	make_batch("ring", Glyph.annulus(5.0/12.0,48,true))
	make_batch("actor_core", Glyph.boss_core())
	make_batch("pickup", Glyph.crystal())
	sync(get_parent())

static func is_wired(key: String) -> bool:
	return key in WIRED_KEYS or key.begins_with("boss_") or key.begins_with("triad_") or key.begins_with("citadel_") or key.begins_with("wyrm_")

func make_batch(key: String, mesh: Mesh) -> void:
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = MultiMesh.new()
	instance.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	instance.multimesh.use_colors = true
	instance.multimesh.use_custom_data = key not in FLOOR_KEYS
	var material := body_material(key)
	# Transparent batches sort as layers, not by their aggregate AABB center.
	# Camera pitch must never move glass flooring in front of combat glyphs.
	material.render_priority = {"bg_lower":-50,"bg_core":-40,"bg_shell":-35,"bg_strut":-30,"floor":-20,"wall_v":-10,"wall_h":-10,"contact":0,"actor_core":0}.get(key,10)
	if is_wired(key):
		# Body and outline share one instance list, so each glyph uploads once.
		var wired := ArrayMesh.new()
		wired.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,mesh.surface_get_arrays(0))
		wired.surface_set_material(0,material)
		preload("res://scripts/glyph_wire.gd").add_surface(wired,mesh)
		wired.surface_set_material(1,wire_material(key))
		instance.multimesh.mesh = wired
	else:
		instance.material_override = material
		instance.multimesh.mesh = mesh
	if key in FLOOR_KEYS:
		# The view rectangle already culls these; skip the engine's bounds scan.
		instance.multimesh.custom_aabb = AABB(Vector3.ONE*-100000,Vector3.ONE*200000)
		floor_batches.add(key,instance.multimesh)
	else: instance.multimesh.instance_count = 128
	stage.add_child(instance)
	batches[key] = instance.multimesh

func body_material(key: String) -> Material:
	var shaded := ShaderMaterial.new()
	match key:
		"floor":
			shaded.shader = preload("res://scripts/background_floor.gdshader")
			floor_material = shaded
			return shaded
		"bg_lower","bg_core","bg_shell":
			shaded.shader = preload("res://scripts/background_glass.gdshader")
			shaded.set_shader_parameter("front_shell",key == "bg_shell")
			slanted_materials.append(shaded)
			return shaded
		"bg_strut","wall_v","wall_h":
			shaded.shader = preload("res://scripts/background_edge.gdshader")
			shaded.set_shader_parameter("boundary",key != "bg_strut")
			slanted_materials.append(shaded)
			return shaded
		"sniper":
			shaded.shader = preload("res://scripts/triangular_iris.gdshader")
			return shaded
		"ring":
			shaded.shader = preload("res://scripts/sniper_iris.gdshader")
			return shaded
	if is_wired(key):
		shaded.shader = preload("res://scripts/glyph_surface.gdshader")
		return shaded
	# Room masks, floor contacts, pits and mob cores are flat unlit colour.
	var flat := StandardMaterial3D.new()
	flat.vertex_color_use_as_albedo = true
	flat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return flat

func wire_material(key: String) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = preload("res://scripts/glyph_wire.gdshader")
	material.set_shader_parameter("opening_mode",1 if key == "ring" else (2 if key == "sniper" else 0))
	material.render_priority = 12
	return material

func beveled_square(top_ratio: Vector2 = Vector2(0.73,0.73)) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var corners := [Vector2(-1,-1), Vector2(1,-1), Vector2(1,1), Vector2(-1,1)]
	for i in range(4):
		var a: Vector2 = corners[i]
		var b: Vector2 = corners[(i+1)%4]
		var top_a := Vector3(a.x*top_ratio.x, a.y*top_ratio.y, 1)
		var top_b := Vector3(b.x*top_ratio.x, b.y*top_ratio.y, 1)
		triangle(surface, Vector3(0,0,1), top_a, top_b, Vector3.BACK)
		var low_a := Vector3(a.x, a.y, 0)
		var low_b := Vector3(b.x, b.y, 0)
		var normal := Vector3(a.x+b.x, a.y+b.y, 0.8).normalized()
		triangle(surface, low_a, low_b, top_b, normal)
		triangle(surface, low_a, top_b, top_a, normal)
	return surface.commit()

func triangle(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, normal: Vector3) -> void:
	# Godot front faces use clockwise winding; normals point toward the camera.
	for point in [a,c,b]:
		surface.set_normal(normal)
		surface.add_vertex(point)

func sniper_mesh() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Sample rays against an isosceles outline and a circular inner contour.
	# Include the exact three corners as well as regular circle samples.
	var corners := [Vector2(1.3,0),Vector2(-0.8,0.9),Vector2(-0.8,-0.9)]
	var angles: Array[float] = []
	for i in range(48): angles.append(TAU*i/48.0)
	for corner in corners:
		var angle: float = fposmod(corner.angle(),TAU)
		if not angles.has(angle): angles.append(angle)
	angles.sort()
	for i in range(angles.size()):
		var a := Vector2.from_angle(angles[i])
		var b := Vector2.from_angle(angles[(i+1)%angles.size()])
		var oa := sniper_outline(a,corners)
		var ob := sniper_outline(b,corners)
		var outer_a := Vector3(oa.x*0.94,oa.y*0.94,0.75+oa.x*0.22)
		var outer_b := Vector3(ob.x*0.94,ob.y*0.94,0.75+ob.x*0.22)
		var inner_a := Vector3(a.x*5.0/12.0,a.y*5.0/12.0,0.75+a.x*5.0/12.0*0.22)
		var inner_b := Vector3(b.x*5.0/12.0,b.y*5.0/12.0,0.75+b.x*5.0/12.0*0.22)
		for face in [[outer_a,outer_b,inner_b],[outer_a,inner_b,inner_a]]:
			for point in [face[0],face[2],face[1]]:
				surface.set_color(Color(0.82,0.86,0.91))
				surface.set_normal(Vector3(-0.22,0,1).normalized())
				surface.set_uv(Vector2(1 if Vector2(point.x,point.y).length() < 0.5 else 0,0))
				surface.add_vertex(point)
		var rim_a := Vector3(oa.x,oa.y,0.45+oa.x*0.22)
		var rim_b := Vector3(ob.x,ob.y,0.45+ob.x*0.22)
		surface.set_uv(Vector2.ZERO)
		surface.set_color(Color.WHITE)
		var bevel_normal := (rim_b-rim_a).cross(outer_a-rim_a).normalized()
		triangle(surface,rim_a,rim_b,outer_b,bevel_normal)
		triangle(surface,rim_a,outer_b,outer_a,bevel_normal)
		for contour in [[rim_a,rim_b,0.0],[inner_b,inner_a,1.0]]:
			var start: Vector3 = contour[0]
			var end: Vector3 = contour[1]
			var low_start := Vector3(start.x,start.y,0)
			var low_end := Vector3(end.x,end.y,0)
			surface.set_color(Color(0.35,0.48,0.58))
			surface.set_uv(Vector2(contour[2],0))
			var normal := (low_end-low_start).cross(end-low_start).normalized()
			triangle(surface, low_start, low_end, end, normal)
			triangle(surface, low_start, end, start, normal)
		for face in [[rim_a,inner_b,rim_b],[rim_a,inner_a,inner_b]]:
			for point in [face[0],face[2],face[1]]:
				surface.set_normal(Vector3.FORWARD)
				surface.set_color(Color(0.25,0.32,0.4))
				surface.set_uv(Vector2(1 if Vector2(point.x,point.y).length() < 0.5 else 0,0))
				surface.add_vertex(Vector3(point.x,point.y,0))
	return surface.commit()

func sniper_outline(direction: Vector2, corners: Array) -> Vector2:
	for i in range(corners.size()):
		var a: Vector2 = corners[i]
		var edge: Vector2 = corners[(i+1)%corners.size()]-a
		var denominator := direction.cross(edge)
		if absf(denominator) < 0.00001: continue
		var distance := a.cross(edge)/denominator
		var along := a.cross(direction)/denominator
		if distance > 0 and along >= -0.00001 and along <= 1.00001:
			return direction*distance
	return direction

func chaser_heading(game, enemy: Dictionary) -> Vector2:
	if not enemy.active: return enemy.dir
	var cell: Vector2i = game.tile(enemy.p)
	var target: Vector2 = game.player if cell == game.tile(game.player) else game.center(game.flow.get(cell, cell))
	var direction: Vector2 = target-enemy.p
	return direction.normalized() if direction.length_squared() > 0.001 else enemy.dir

# Lighter wire for large secondary structure; primary silhouettes keep 1.0.
static func weight(item: Dictionary, line: float) -> Dictionary:
	item["line"] = line
	return item

func boss_part(enemy: Dictionary, facing: Vector2, offset: Vector2, size: Vector3, color: Color, height: float) -> Dictionary:
	return chaser_entry(enemy.p+offset.rotated(facing.angle()),facing,size,color,height)

func sync_bosses(game) -> void:
	var parts := {"boss_base":[],"boss_armor":[],"boss_barrel":[],"boss_core":[],"triad_body":[],"triad_gantry":[],"triad_carriage":[],"citadel_chassis":[],"citadel_frame":[],"citadel_brace":[],"citadel_keep":[],"citadel_gun":[],"wyrm_head":[],"wyrm_segment":[],"wyrm_tail":[],"wyrm_plate":[],"pit":[]}
	if game.boss_floor:
		for enemy in game.enemies:
			if enemy.kind != Catalog.Enemy.BOSS or enemy.hp <= 0 or not game.attack_open(enemy.p): continue
			game.boss.controller(game.boss_variant).draw_depth(self,game,enemy,parts)
	for key in parts: upload(key,parts[key])

func chaser_entry(point: Vector2, heading: Vector2, scale_value: Vector3, color: Color, height: float) -> Dictionary:
	return {"transform":glyph_transform(point,heading,scale_value,height),"color":color,"warning":0.0}

# Local +X points along the heading, +Z toward the camera.
func glyph_transform(point: Vector2, heading: Vector2, scale_value: Vector3, height: float) -> Transform3D:
	var axis := heading.normalized() if heading != Vector2.ZERO else Vector2.RIGHT
	return Transform3D(Vector3(axis.x,-axis.y,0)*scale_value.x,Vector3(axis.y,axis.x,0)*scale_value.y,Vector3(0,0,scale_value.z),lifted_point(point,height))

# Keep raised actor origins over their tactical anchors; mesh thickness remains 3D.
func lifted_point(point: Vector2, height: float) -> Vector3:
	return Vector3(point.x,-point.y-pitch_slope*maxf(height,0.0),height)

func project_point(point: Vector2, height: float = 0.0) -> Vector3:
	return Vector3(point.x, -point.y, height)

func entry(point: Vector2, scale_value: Vector3, color: Color, height: float = 0.0, ring: bool = false, warning: float = 0.0) -> Dictionary:
	var basis := Basis(Vector3.RIGHT, PI/2) if ring else Basis.IDENTITY
	return {"transform": Transform3D(basis.scaled(scale_value), lifted_point(point,height)), "color": color, "warning": warning}

func upload(key: String, entries: Array) -> void:
	if key in FLOOR_KEYS:
		floor_entries[key] = entries
		floor_batches.store(key,entries)
		return
	begin(key,entries.size())
	for item in entries: put(key,item.transform,item.color,item.warning,item.get("line",0.0))
	finish(key)

# Direct glyph writes: begin with the most instances the batch may need, put each
# one, then finish. No per-instance dictionaries for crowds.
var written: Dictionary = {}
var glyph_clock := 0.0

func begin(key: String, most: int) -> void:
	var mesh: MultiMesh = batches[key]
	if mesh.instance_count < most: mesh.instance_count = maxi(most,mesh.instance_count*2)
	written[key] = 0

func put(key: String, transform: Transform3D, color: Color, warning: float = 0.0, line: float = 0.0) -> void:
	var mesh: MultiMesh = batches[key]
	var index: int = written[key]
	mesh.set_instance_transform(index,transform)
	mesh.set_instance_color(index,color)
	mesh.set_instance_custom_data(index,Color(warning,glyph_clock,line,0))
	written[key] = index+1

func finish(key: String) -> void:
	var mesh: MultiMesh = batches[key]
	var count: int = written[key]
	if count == 0 and warm_frames > 0 and get_parent().title_screen:
		# Compile every glyph pipeline behind the title, not during the first fight.
		# The engine draws, and so compiles, only what has a size and is in view: a
		# speck far below one pixel, in the middle of the screen.
		count = 1
		mesh.set_instance_transform(0,Transform3D(Basis.from_scale(Vector3.ONE*0.001),project_point(get_parent().view_origin())))
		mesh.set_instance_color(0,Color.TRANSPARENT)
	if mesh.visible_instance_count != count: mesh.visible_instance_count = count

func set_light(value: bool) -> void:
	light = value
	viewport.msaa_3d = Viewport.MSAA_DISABLED if light else Viewport.MSAA_2X

func set_active(value: bool) -> void:
	active = value
	set_process(value)
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE if value else SubViewport.UPDATE_DISABLED
	if value: sync(get_parent())

# The scene only changes in physics ticks. On a faster display the frames between
# two ticks show the finished 3D image and 2D commands again.
func _process(_delta: float) -> void:
	var tick := Engine.get_physics_frames()
	if not active or tick == shown_tick: return
	shown_tick = tick
	refresh()

func refresh() -> void:
	warm_frames = maxi(0,warm_frames-1)
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	sync(get_parent())

func sync(game) -> void:
	var started := Time.get_ticks_usec()
	var screen: Vector2 = game.get_viewport_rect().size
	viewport.size = Vector2i(screen)
	camera.size = screen.y
	var pitch := deg_to_rad(game.view_pitch_degrees)
	pitch_slope = tan(pitch)
	glyph_clock = game.presentation.clock
	camera.rotation = Vector3(pitch,0,0)
	camera.position = project_point(game.view_origin())+Vector3(0,-sin(pitch),cos(pitch))*1500
	if game.title_screen: camera.position.x += sin(game.presentation.clock*0.12)*70
	if applied_pitch != game.view_pitch_degrees:
		applied_pitch = game.view_pitch_degrees
		for material in slanted_materials: material.set_shader_parameter("depth_slant",Vector2(0.45,-0.30) if pitch == 0 else Vector2.ZERO)
	sync_floor_motion(game)
	var discovery: int = hash(game.discovered)
	if cached_floor != game.floor_revision:
		rebuild_floor(game)
		cached_floor = game.floor_revision
		cached_discovery = discovery
	elif cached_discovery != discovery:
		refresh_discovery(game)
		cached_discovery = discovery
	# Deck panels sink to -176 and lean with the pitch or the straight-down slant.
	var visible_size: Vector2 = screen/game.view_scale()
	var origin := Vector2(camera.position.x,game.view_origin().y)
	floor_batches.show(Rect2(origin-visible_size*0.5,visible_size).grow(64.0+180.0*maxf(pitch_slope,0.45)))
	sync_mobs(game,Rect2(origin-visible_size*0.5,visible_size).grow(64))
	sync_player(game)
	sync_pickups(game,Rect2(origin-visible_size*0.5,visible_size).grow(64))
	sync_bosses(game)
	game.queue_redraw()
	max_sync_ms = maxf(max_sync_ms, (Time.get_ticks_usec()-started)/1000.0)

func sync_mobs(game, bounds: Rect2) -> void:
	var population: int = game.enemies.size()
	for key in ["actor_core","sniper","flanker","interceptor"]: begin(key,population)
	for key in ["square","chaser"]: begin(key,population*2)
	for enemy in game.enemies:
		var p: Vector2 = enemy.p
		if not bounds.has_point(p) or enemy.hp <= 0 or not Catalog.is_mob(enemy.kind) or not game.attack_open(p): continue
		var warning: float = game.attack_warning(enemy)
		var facing: Vector2 = enemy.dir
		var ink := SHIELD_INK
		var core := p
		match enemy.kind:
			Catalog.Enemy.CHASER:
				ink = CHASER_INK
				var heading := chaser_heading(game,enemy)
				put("chaser",glyph_transform(p,heading,Vector3(11,11,2),1),Color("582536"))
				put("chaser",glyph_transform(p,heading,Vector3(10.56,10.56,5),3),CHASER_INK)
			Catalog.Enemy.SNIPER:
				ink = SNIPER_INK
				core = p-facing*8
				var heading: Vector2 = (game.player-p).normalized() if enemy.active else facing
				put("sniper",glyph_transform(p,heading,Vector3(10.8,10.8,7),3),SNIPER_INK.lerp(FLASH_INK,maxf(warning,game.boss.shot_flash(game,p))),warning)
			Catalog.Enemy.FLANKER, Catalog.Enemy.INTERCEPTOR:
				ink = MobVisuals.ink(enemy.kind)
				put("flanker" if enemy.kind == Catalog.Enemy.FLANKER else "interceptor",glyph_transform(p,facing,Vector3(12,12,5),3),ink)
			_:
				# A quiet chassis and raised inset plate retain the original footprint.
				var radius: float = 12.0-warning*2.0
				var color := SHIELD_INK.lerp(FLASH_INK,warning)
				put("square",glyph_transform(p,facing,Vector3(radius,radius,2),1),color.darkened(0.65))
				put("square",glyph_transform(p,facing,Vector3(radius*0.88,radius*0.88,5),4),color)
		put("actor_core",glyph_transform(core,facing,Vector3(2.6,2.6,3),5),ink.lerp(Color.WHITE,warning*0.7))
	for key in ["actor_core","sniper","flanker","interceptor","square","chaser"]: finish(key)

func sync_player(game) -> void:
	begin("ring",1)
	begin("player_barrel",4)
	if game.grace <= 0 or fmod(game.grace, 0.16) < 0.1:
		var hull := Color("63f5ce")
		if game.pickups.invincible() and not game.pickups.fading(Pickups.Kind.PHASE):
			hull = hull.lerp(Pickups.COLORS[Pickups.Kind.PHASE],0.55+0.25*sin(glyph_clock*9.0))
		put("ring",entry(game.player,Vector3(12,12,7),hull,7,true).transform,hull)
		var aim: Vector2 = game.controls.aim(game)
		for side in [-1.0,1.0]:
			put("player_barrel",glyph_transform(game.player+aim*14+aim.orthogonal()*side*3.5,aim,Vector3(5,1.25,2),7),Color("3ba88f"))
		if game.pickups.spread():
			# Two splayed side barrels show the three-way fan.
			var ink: Color = Pickups.COLORS[Pickups.Kind.SPREAD]
			for side in [-1.0,1.0]:
				var splay: Vector2 = aim.rotated(side*Pickups.SPREAD_ANGLE*2.0)
				put("player_barrel",glyph_transform(game.player+splay*13+aim.orthogonal()*side*7.0,splay,Vector3(4,1.1,2),7),ink.darkened(0.25))
	finish("ring")
	finish("player_barrel")

func sync_pickups(game, bounds: Rect2) -> void:
	begin("pickup",game.pickups.items.size())
	for item in game.pickups.items:
		if not bounds.has_point(item.p) or not item_visible(game,item): continue
		var spin: float = glyph_clock*1.8+item.p.x*0.02
		var lift: float = 8.0+sin(glyph_clock*3.0+item.p.y*0.05)*2.5
		put("pickup",glyph_transform(item.p,Vector2.from_angle(spin),Vector3(10,10,19),lift),Pickups.COLORS[item.kind])
	finish("pickup")

# Each ring's front and fade for this frame; the shader only shades its band.
func sync_floor_motion(game) -> void:
	var fx = game.presentation
	var count: int = fx.ripples.size()
	if count != ripple_count:
		ripple_count = count
		floor_material.set_shader_parameter("ripple_count",count)
	if count == 0: return
	for i in range(count):
		var ring: Vector4 = fx.ripples[i]
		var age: float = maxf(fx.clock-ring.z,0.0)
		var fade: float = maxf(1.0-age/1.6,0.0)
		ripple_uniform[i] = Vector4(ring.x,-ring.y,age*(260.0+140.0*ring.w),fade*fade*ring.w)
		ripple_widths[i] = 26.0+10.0*ring.w
	floor_material.set_shader_parameter("ripples",ripple_uniform)
	floor_material.set_shader_parameter("ripple_widths",ripple_widths)

func refresh_discovery(game) -> void:
	var started := Time.get_ticks_usec()
	for owner in floor_updates:
		if game.discovered.has(owner) == shown_rooms.has(owner): continue
		for update in floor_updates[owner]:
			var item: Dictionary = update.item
			var known := false
			for id in item.owners:
				if id == -1 or game.discovered.has(id):
					known = true
					break
			var ink: Color = item.light if known else item.dark
			if ink == item.color: continue
			floor_batches.recolor(update.key,item,ink)
	shown_rooms = game.discovered.duplicate()
	last_rebuild_ms = (Time.get_ticks_usec()-started)/1000.0

func rebuild_floor(game) -> void:
	floor_entries.clear()
	var started := Time.get_ticks_usec()
	var floors: Array = []
	var contacts: Array = []
	var vertical_walls: Array = []
	var horizontal_walls: Array = []
	var pillars: Dictionary = {}
	var palette := Background.palette(game)
	var outer: Color = palette[0]
	var floor_ink := Background.with_lightness(Color("101923").lerp(outer,0.04),0.19)
	floor_material.set_shader_parameter("grid_color",Background.with_lightness(outer.lerp(Color("63f5ce"),0.35),0.70))
	for cell in game.cells:
		var known: bool = game.cells[cell] == -1 or game.discovered.has(game.cells[cell])
		var p: Vector2 = game.center(cell)
		# Nearly continuous floor; only a quiet seam every four cells.
		var shade := floor_ink
		if not known: shade = shade.darkened(0.38)
		shade.a = 0.50 if known else 0.65
		var seam_x := 0.7 if posmod(cell.x,4) == 0 else 0.0
		var seam_y := 0.7 if posmod(cell.y,4) == 0 else 0.0
		floors.append(Background.tracked(entry(p+Vector2(seam_x,seam_y)*0.5, Vector3(32-seam_x,32-seam_y,2), shade, -2),[game.cells[cell]],Color(floor_ink,0.50),Color(floor_ink.darkened(0.38),0.65)))
		for direction in [Vector2i.UP,Vector2i.DOWN,Vector2i.LEFT,Vector2i.RIGHT]:
			if game.cells.has(cell+direction): continue
			var solid: Vector2i = cell+direction
			pillars[solid] = known or pillars.get(solid,false)
			var wall_center: Vector2 = p+Vector2(direction)*16.65
			var contact_size := Vector3(2,32,0.1) if direction.x != 0 else Vector3(32,2,0.1)
			contacts.append(Background.tracked(entry(p+Vector2(direction)*15, contact_size, Color("101b28") if known else Color("0a111b"), -0.8),[game.cells[cell]],Color("101b28"),Color("0a111b")))
			var tangent := Vector2(-direction.y,direction.x)*16
			var target: Array = vertical_walls if direction.x != 0 else horizontal_walls
			target.append(Background.line_entry(project_point(wall_center-tangent),project_point(wall_center+tangent),outer.lerp(Color("9ffff0"),0.35).lightened(0.25)))
	Background.build(self,game,pillars,palette)
	upload("floor", floors)
	upload("contact", contacts)
	upload("wall_v", vertical_walls)
	upload("wall_h", horizontal_walls)
	floor_updates.clear()
	shown_rooms = game.discovered.duplicate()
	for key in floor_entries:
		var entries: Array = floor_entries[key]
		for item in entries:
			if not item.has("owners"): continue
			for owner in item.owners:
				if owner == -1: continue
				if not floor_updates.has(owner): floor_updates[owner] = []
				floor_updates[owner].append({"key":key,"item":item})
	last_rebuild_ms = (Time.get_ticks_usec()-started)/1000.0

static func item_visible(game, item: Dictionary) -> bool:
	if item.pull > 0: return true
	if item.life > 0 and item.life < Pickups.WARN_TIME and fmod(item.life,0.2) < 0.08: return false
	var room: int = game.cells.get(game.tile(item.p), -1)
	return room < 0 or game.discovered.has(room)
