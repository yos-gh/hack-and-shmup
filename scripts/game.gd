extends Node2D

const Catalog = preload("res://scripts/combat_catalog.gd")
const SHIELD_TURN_SCALE := 0.5

const LanceTrace = preload("res://scripts/lance_trace.gd")

const Queries = preload("res://scripts/floor_queries.gd")

const TILE := 32.0
const SPEED := 245.0
const PLAYER_HIT_RADIUS := 5.0
# Enemy timing stays at floor-one values; only population and HP scale.
var ENEMY_MOVE_SPEED: float:
	get: return Catalog.ENEMIES[Catalog.Enemy.CHASER].move_speed
var ENEMY_BULLET_SPEED: float:
	get: return Catalog.ENEMIES[Catalog.Enemy.SNIPER].bullet_speed
var ENEMY_SHOT_INTERVAL: float:
	get: return Catalog.ENEMIES[Catalog.Enemy.SNIPER].shot_interval
const ENEMY_BUCKET_SIZE := 64.0
const BULLET_HIT_RADIUS := 14.0
const IDLE_UPDATE_PHASES := 6
# No mob body reaches 30px from its centre (a shield corner plus the hit radius
# is under 22px), so distant mobs skip the exact contact test.
const CONTACT_RANGE_SQUARED := 900.0
var KILL_TIME_BONUS: Array:
	get: return Catalog.ENEMIES.values().map(func(definition): return definition.time_bonus)
var enemy_buckets: Dictionary = {}
var patrol_elapsed: Dictionary = {}
var simulation_tick := 0
var goal_room := 0
var corridor_cells: Dictionary = {}
var room_links: Array[Vector2i] = []
var sound: Node
var audio_on := true
# LIGHT display drops the bloom and 3D MSAA for slower GPUs; FULL at every start.
var light_display := false
var screen_fx: CanvasLayer
var menus: CanvasLayer
var SUB_NAMES: Array:
	get: return Catalog.WEAPONS.map(func(definition): return definition.title)
var SUB_COOLDOWNS: Array:
	get: return [session.run.sub_cooldown(0),session.run.sub_cooldown(1),session.run.sub_cooldown(2)]
const ENTRY_CLEARANCE := 96.0
var entrances: Dictionary = {}

var SHOCK_RADIUS: float:
	get: return session.run.sub_reach(1)
var LANCE_WIDTH: float:
	get: return session.run.lance_width()
var initial_enemies: Array[Dictionary]:
	get: return session.floor_snapshot.enemies
	set(value): session.floor_snapshot.enemies = value
var effects: Array[Dictionary] = []
var damage_labels: Array[Dictionary] = []
var room_shapes: Array[int] = []
var pending_respawn: bool:
	get: return session.pending_respawn
	set(value): session.pending_respawn = value
var death_reason := ""
var timeout_banner := 0.0
var time_limit := 0.0
var time_left := 0.0
var route_seconds := 0.0
var floor_start_kills: int:
	get: return session.floor_snapshot.kills
	set(value): session.floor_snapshot.kills = value
var floor_number: int:
	get: return session.run.floor_number
	set(value): session.run.floor_number = value
var deaths: int:
	get: return session.run.deaths
	set(value): session.run.deaths = value
var kills: int:
	get: return session.run.kills
	set(value): session.run.kills = value
var cells: Dictionary = {}
var floor_revision := 0
var depth_view: Node
var depth_enabled := false
var view_comparison := false
# Debug builds only: F8 makes the player ignore hits (see PlayerInput).
var debug_invincible := false
var view_pitch_degrees := 25.0
var rooms: Array[Rect2i] = []
var discovered: Dictionary = {}
var enemies: Array[Dictionary] = []
var bullets: Array[Dictionary] = []
var particles: Array[Dictionary] = []
var flow: Dictionary = {}
var player := Vector2.ZERO
var spawn_point := Vector2.ZERO
var stairs := Vector2.ZERO
var camera_pos := Vector2.ZERO
var main_cd := 0.0
var sub_cd := 0.0
var sub_cd_total := 0.0
var grace := 0.0
var flow_cd := 0.0
var sub_weapon: int:
	get: return session.run.sub_weapon
	set(value): session.run.sub_weapon = value
var power: float:
	get: return session.run.power
	set(value): session.run.power = value
var fire_rate: float:
	get: return session.run.fire_rate
	set(value): session.run.fire_rate = value
var move_bonus: float:
	get: return session.run.move_bonus
	set(value): session.run.move_bonus = value
var choosing: bool:
	get: return session.choosing
	set(value): session.choosing = value
var paused: bool:
	get: return session.paused
	set(value): session.paused = value
var title_screen: bool:
	get: return session.title_screen
	set(value): session.title_screen = value
var best_cleared: int:
	get: return session.best_cleared
	set(value): session.best_cleared = value
var hit_flash := 0.0
var hit_banner := 0.0
var fire_armed: bool:
	get: return session.fire_armed
	set(value): session.fire_armed = value
var choices: Array[int]:
	get: return session.run.choices
	set(value): session.run.choices = value
var banner := 4.0
var pickups = preload("res://scripts/pickups.gd").new()
var boss_supply: Array[Dictionary] = []
var rng := RandomNumberGenerator.new()
var effects_rng := RandomNumberGenerator.new()
# Development replay input. Empty uses the normal keyboard and mouse.
var replay_input: Dictionary = {}
var floor_generator = preload("res://scripts/floor_generator.gd").new()
var session = preload("res://scripts/game_session.gd").new()
var combat_events = preload("res://scripts/combat_events.gd").new()
var combat_feedback = preload("res://scripts/combat_feedback.gd").new()
var mobs = preload("res://scripts/mob_behavior.gd").new()
var controls = preload("res://scripts/player_input.gd").new()
var world_view = preload("res://scripts/world_view.gd").new()
var hud = preload("res://scripts/game_hud.gd").new()
var font: Font = preload("res://assets/fonts/Rajdhani-SemiBold.ttf")
var body_font: Font = preload("res://assets/fonts/Barlow-Regular.ttf")
var presentation = preload("res://scripts/presentation.gd").new()
var boss = preload("res://scripts/boss.gd").new()
var boss_floor := false
var stairs_unlocked := true
var boss_max_hp := 0.0
var boss_variant := 0
var practice = preload("res://scripts/boss_practice.gd").new()
var sound_mode = preload("res://scripts/sound_mode.gd").new()
var password_entry = preload("res://scripts/password_entry.gd").new()

func _ready() -> void:
	Input.joy_connection_changed.connect(controls.joy_connection_changed.bind(self))
	sound = preload("res://scripts/sound.gd").new()
	add_child(sound)
	combat_events.enemy_hit.connect(sound.hear_hit)
	combat_events.boss_destroyed.connect(sound.hear_boss_destroyed)
	menus = preload("res://scripts/game_menus.gd").new()
	add_child(menus)
	menus.setup(self)
	screen_fx = preload("res://scripts/screen_fx.gd").new()
	add_child(screen_fx)
	screen_fx.setup(self)
	combat_feedback.bind_to(self)
	presentation.bind_to(self)
	rng.randomize()
	effects_rng.randomize()
	new_floor()
	set_depth_view(true)
	add_child(preload("res://scripts/cursor_view.gd").new())

# tile/center/walkable/attack_open run thousands of times a frame with a full
# crowd, so the live Game computes them inline (same results as FloorQueries).
#
# Most tiles sit inside a room, with all eight neighbours alike. Those answers
# are remembered per tile, so a body or a shot path well inside open floor needs
# one lookup instead of a corner test or a sample every few pixels.
enum Openness { BLOCKED, EDGE, INNER }
var openness: Dictionary = {}      # tile -> Openness for attacks
var roomy_tiles: Dictionary = {}   # tile -> all nine tiles are floor
var openness_cells: Dictionary = {}
var openness_rooms: Dictionary = {}
var openness_size := Vector2i(-1,-1)
# A point in an INNER tile stays on known tiles for a full tile in any direction.
const INNER_REACH := 31.9

# Floors never change shape in play and rooms are only ever added, so identity
# and size show every change.
func refresh_openness() -> void:
	if openness_size.x == cells.size() and openness_size.y == discovered.size() and is_same(openness_cells,cells) and is_same(openness_rooms,discovered): return
	if openness_size.x != cells.size() or not is_same(openness_cells,cells): roomy_tiles.clear()
	openness.clear()
	openness_cells = cells
	openness_rooms = discovered
	openness_size = Vector2i(cells.size(),discovered.size())

func classify_openness(cell: Vector2i) -> int:
	var open_tiles := 0
	for y in range(cell.y-1,cell.y+2):
		for x in range(cell.x-1,cell.x+2):
			var id: int = cells.get(Vector2i(x,y),-2)
			if id == -1 or (id >= 0 and discovered.has(id)): open_tiles += 1
	var own: int = cells.get(cell,-2)
	var result := Openness.BLOCKED
	if own == -1 or (own >= 0 and discovered.has(own)): result = Openness.INNER if open_tiles == 9 else Openness.EDGE
	openness[cell] = result
	return result

func classify_roomy(cell: Vector2i) -> bool:
	var result := true
	for y in range(cell.y-1,cell.y+2):
		for x in range(cell.x-1,cell.x+2):
			if not cells.has(Vector2i(x,y)): result = false
	roomy_tiles[cell] = result
	return result

func tile(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x/TILE),floori(p.y/TILE))

func center(p: Vector2i) -> Vector2:
	return Vector2(p)*TILE+Vector2(TILE*0.5,TILE*0.5)

func new_floor(boss_choice: int = -1) -> void:
	var settings = preload("res://scripts/floor_settings.gd").new()
	settings.depth = floor_number
	settings.move_bonus = move_bonus
	settings.power = power
	settings.fire_rate = fire_rate
	settings.recharge = session.run.recharge
	settings.physics_ticks = float(Engine.physics_ticks_per_second)
	settings.boss_choice = boss_choice
	settings.previous_boss = session.run.last_boss
	session.run.floor_state = rng.state
	session.run.floor_previous_boss = session.run.last_boss
	session.run.floor_kills = kills
	var generated = floor_generator.generate_from_state(settings,rng.state)
	floor_revision += 1
	cells = generated.cells
	rooms = generated.rooms
	room_shapes = generated.room_shapes
	entrances = generated.entrances
	enemies = generated.enemies
	room_links = generated.room_links
	corridor_cells = generated.corridor_cells
	flow = generated.flow
	spawn_point = generated.spawn_point
	stairs = generated.stairs
	goal_room = generated.goal_room
	boss_floor = generated.boss_floor
	if boss_floor:
		boss_variant = generated.boss_variant
		session.run.last_boss = boss_variant
		boss_max_hp = generated.boss_max_hp
	route_seconds = generated.route_seconds
	time_limit = generated.time_limit
	boss_supply = generated.boss_supply
	rng.state = generated.rng.state
	session.floor_snapshot.capture(self)
	restart_attempt()

func enemy_health(kind: int, depth: int) -> float:
	return Queries.enemy_health(self,kind,depth)

func enemy_touches_player(e: Dictionary) -> bool:
	if e.get("arrival",0.0) > 0: return false
	if e.kind == Catalog.Enemy.BOSS: return boss.controller(boss_variant).touches(e,player,PLAYER_HIT_RADIUS)
	if e.p.distance_squared_to(player) > CONTACT_RANGE_SQUARED: return false
	if e.kind == Catalog.Enemy.SNIPER: return e.p.distance_to(player) < PLAYER_HIT_RADIUS + 12.0
	var half_size := 12.0 if e.kind == Catalog.Enemy.SHIELD else 10.0
	var nearest: Vector2 = player.clamp(e.p-Vector2.ONE*half_size,e.p+Vector2.ONE*half_size)
	return nearest.distance_to(player) < PLAYER_HIT_RADIUS

func update_awareness(e: Dictionary, room_id: int, delta: float) -> void:
	if e.active:
		if e.charge <= 0 and e.get("stun", 0.0) <= 0:
			if e.kind == Catalog.Enemy.SHIELD:
				e.dir = Vector2.from_angle(rotate_toward(e.dir.angle(),e.p.angle_to_point(player),e.turn_speed*SHIELD_TURN_SCALE*delta))
			else: e.dir = e.p.direction_to(player)
		return
	if e.room == room_id: e.searching = true
	if not e.searching: return
	e.notice = maxf(0,e.notice-delta)
	# An interceptor remembers entry even if the player exits before eye contact.
	if e.kind == Catalog.Enemy.INTERCEPTOR and e.notice <= 0 and room_id != e.room:
		e.active = true
		return
	var target_angle: float = e.p.angle_to_point(player)
	var turn_scale: float = SHIELD_TURN_SCALE if e.kind == Catalog.Enemy.SHIELD else 1.0
	var angle: float = rotate_toward(e.dir.angle(),target_angle,e.turn_speed*turn_scale*delta)
	e.dir = Vector2.from_angle(angle)
	if e.notice <= 0 and absf(angle_difference(angle,target_angle)) < 0.2 and attack_reaches(e.p,player):
		e.active = true
		if e.kind in [Catalog.Enemy.SNIPER,Catalog.Enemy.SHIELD]: e.cd = maxf(e.cd,Catalog.ENEMIES[e.kind].activation_delay)

func entry_safe(p: Vector2, room_id: int) -> bool:
	if cells.get(Vector2i(floori(p.x/TILE),floori(p.y/TILE)),-1) != room_id: return false
	for entrance in entrances.get(room_id,[]):
		if p.distance_to(entrance) < ENTRY_CLEARANCE: return false
	return walkable(p)

func room_contains(p: Vector2i, r: Rect2i, shape: int) -> bool:
	return Queries.room_contains(self,p,r,shape)

func restart_attempt() -> void:
	session.restart_attempt(self)

func attack_open(p: Vector2) -> bool:
	var id: int = cells.get(Vector2i(floori(p.x/TILE),floori(p.y/TILE)),-2)
	return id == -1 or (id >= 0 and discovered.has(id))

# The last open sample of a ray sampled every 4px, up to `distance`.
func attack_end(origin: Vector2, direction: Vector2, distance: float) -> Vector2:
	refresh_openness()
	var last := ceili(distance / 4.0)
	# Seven samples ahead of an INNER tile cannot leave its neighbours.
	var stride := 7 if direction.length_squared() < 1.001 else 0
	var reached := 0
	var i := 1
	while i <= last:
		var next := origin + direction * minf(i * 4.0, distance)
		var cell := Vector2i(floori(next.x/TILE),floori(next.y/TILE))
		var kind: int = openness.get(cell,-1)
		if kind < 0: kind = classify_openness(cell)
		if kind == Openness.BLOCKED: break
		reached = i
		if kind == Openness.INNER: reached = mini(i+stride,last)
		i = reached+1
	return origin if reached == 0 else origin + direction * minf(reached * 4.0, distance)

func attack_reaches(origin: Vector2, target: Vector2) -> bool:
	return attack_end(origin, origin.direction_to(target), origin.distance_to(target)).distance_to(target) < 1.0

func fire_sub(aim: Vector2) -> void:
	var definition = Catalog.WEAPONS[sub_weapon]
	sound.play_sfx(definition.sound)
	combat_events.weapon_fired.emit(player,aim,sub_weapon)
	sub_cd_total = session.run.sub_cooldown(sub_weapon)
	match sub_weapon:
		0:
			var muzzle: Array[Vector2] = []
			for i in range(definition.pellets):
				var direction := aim.rotated((i - (definition.pellets-1)*0.5) * definition.spread)
				emit_shot(player,direction,definition.speed,power*definition.damage,false,session.run.sub_reach(sub_weapon))
				bullets[-1]["scatter_visual"] = true
				if i % 3 == 0: muzzle.append(attack_end(player,direction,26))
			effects.append({"kind":3,"p":player,"tips":muzzle,"life":0.08})
			sub_cd = sub_cd_total
		1:
			# The reach is a computed property; read it once for the whole floor.
			var radius := SHOCK_RADIUS
			for e in enemies:
				if e.has("plates"):
					if boss.orb_absorbs_area(self,player,radius): continue
					boss.controller(boss_variant).shock(self,e,power*definition.damage)
					continue
				var body_radius: float = enemy_bullet_radius(e) if e.kind == Catalog.Enemy.BOSS else 0.0
				if e.p.distance_to(player) <= radius + body_radius and attack_reaches(player, e.p):
					hurt_enemy(e, power * definition.damage, player.direction_to(e.p), definition.knockback)
			bullets = bullets.filter(func(b: Dictionary) -> bool: return not (b.hostile and not b.get("energy_orb",false) and b.p.distance_to(player) <= radius and attack_reaches(player, b.p)))
			effects.append({"kind": 0, "p": player, "end": player, "life": 0.4})
			sub_cd = sub_cd_total
		2:
			var direction := aim.normalized()
			var rays := LanceTrace.lanes(self,player,direction)
			for e in enemies:
				if e.has("plates"):
					if boss.orb_absorbs_lance(self,rays): continue
					boss.controller(boss_variant).lance(self,e,rays,direction,power*definition.damage)
					continue
				if LanceTrace.hits(self,e,rays,direction):
					hurt_enemy(e,power*definition.damage,direction,definition.knockback)
			effects.append({"kind":1,"p":player,"rays":rays,"life":0.28})
			sub_cd = sub_cd_total

func connect_rooms(a: int, b: int) -> void:
	Queries.connect_rooms(self,a,b)

func walkable(p: Vector2, radius: float = 10.0) -> bool:
	# Same single-precision corner sums as FloorQueries.walkable.
	var lo := p-Vector2(radius,radius)
	var hi := p+Vector2(radius,radius)
	var left := floori(lo.x/TILE)
	var right := floori(hi.x/TILE)
	var top := floori(lo.y/TILE)
	var bottom := floori(hi.y/TILE)
	return cells.has(Vector2i(left,top)) and cells.has(Vector2i(right,top)) and cells.has(Vector2i(left,bottom)) and cells.has(Vector2i(right,bottom))

func slide(p: Vector2, motion: Vector2, radius: float = 10.0) -> Vector2:
	if motion == Vector2.ZERO: return p
	refresh_openness()
	if absf(motion.x)+radius < INNER_REACH and absf(motion.y)+radius < INNER_REACH:
		var cell := Vector2i(floori(p.x/TILE),floori(p.y/TILE))
		var roomy = roomy_tiles.get(cell)
		if roomy == null: roomy = classify_roomy(cell)
		if roomy: return p+motion
	var next := p
	if walkable(next + Vector2(motion.x, 0), radius): next.x += motion.x
	if walkable(next + Vector2(0, motion.y), radius): next.y += motion.y
	return next

func build_flow() -> void:
	Queries.build_flow(self)

func enemy_bucket(p: Vector2) -> Vector2i:
	return Vector2i(floor(p.x / ENEMY_BUCKET_SIZE), floor(p.y / ENEMY_BUCKET_SIZE))

func enemy_bullet_radius(e: Dictionary) -> float:
	if e.get("submerged",false) or e.get("guarded",false): return 0.0
	return boss.controller(boss_variant).CORE if e.get("kind",0) == Catalog.Enemy.BOSS else BULLET_HIT_RADIUS

# Only mobs whose hit circle can meet `area` (this tick's shot paths) are listed.
func rebuild_enemy_buckets(area: Rect2 = Rect2(-1e6,-1e6,2e6,2e6)) -> void:
	enemy_buckets.clear()
	area = area.grow(BULLET_HIT_RADIUS+1.0)
	# Insert in enemy order, including every bucket touched by the hit radius.
	# A bullet needs one lookup; overlapping targets keep their original priority.
	for e in enemies:
		# bullet_target only accepts targets in open cells, and neither positions
		# nor discovered rooms change while bullets fly, so sleeping mobs in
		# unopened rooms never need a bucket.
		var p: Vector2 = e.p
		var is_boss: bool = e.kind == Catalog.Enemy.BOSS
		if not is_boss and (not area.has_point(p) or not attack_open(p)): continue
		var reach := Vector2.ONE * (enemy_bullet_radius(e) if is_boss else BULLET_HIT_RADIUS)
		if e.hp <= 0: continue
		var lo := enemy_bucket(p - reach)
		var hi := enemy_bucket(p + reach)
		for y in range(lo.y, hi.y + 1):
			for x in range(lo.x, hi.x + 1):
				var key := Vector2i(x, y)
				var bucket = enemy_buckets.get(key)
				if bucket == null: enemy_buckets[key] = [e]
				else: bucket.append(e)

func bullet_target(p: Vector2) -> Dictionary:
	for e in enemy_buckets.get(enemy_bucket(p), []):
		if e.hp > 0 and p.distance_squared_to(e.p) < pow(enemy_bullet_radius(e),2) and attack_open(e.p):
			return e
	return {}

# Sound is a simple ON/OFF toggle (M, the AUDIO button); it starts ON.
func cycle_audio() -> void:
	audio_on = not audio_on
	sound.set_audio_on(audio_on)
	queue_redraw()

func audio_button_rect() -> Rect2:
	return Rect2(get_viewport_rect().size.x-390,22,172,42)

# Display is FULL or LIGHT (L, the DISPLAY button); it is not saved.
func toggle_display() -> void:
	light_display = not light_display
	screen_fx.set_light(light_display)
	if depth_view != null: depth_view.set_light(light_display)
	queue_redraw()

func display_button_rect() -> Rect2:
	return Rect2(get_viewport_rect().size.x-578,22,172,42)

func start_run() -> void:
	session.start_run(self)

func return_to_title() -> void:
	session.return_to_title(self)

func _unhandled_input(event: InputEvent) -> void:
	controls.handle_event(self,event)

func _notification(what: int) -> void:
	# The Web build hears keys only on its canvas, so a key released after the
	# canvas lost focus never sends its keyup and stays held. Drop held input on
	# any focus loss; the player presses again after resuming.
	if what != NOTIFICATION_APPLICATION_FOCUS_OUT and what != NOTIFICATION_WM_WINDOW_FOCUS_OUT: return
	Input.flush_buffered_events()
	for action in InputMap.get_actions():
		if Input.is_action_pressed(action): Input.action_release(action)
	if not is_node_ready(): return
	fire_armed = false
	if not title_screen and not choosing:
		paused = true
		sound.set_paused(true)
	queue_redraw()

func upgrade(index: int) -> void:
	if not choosing or index < 0 or index >= choices.size() or not session.run.can_upgrade(choices[index]): return
	apply_upgrade(choices[index])
	sound.play_sfx("select")
	floor_number += 1
	new_floor()

func apply_upgrade(kind: int) -> void:
	session.run.apply_upgrade(kind)

func shield_velocity(e: Dictionary, delta: float, toward: Vector2) -> Vector2:
	return mobs.shield_velocity(self,e,delta,toward)

func enemy_attack_cue(key: String, position: Vector2, flash: bool = true) -> void:
	sound.enemy_audio.request(self,key,position)
	combat_events.actor_fired.emit(position,key)
	if flash and attack_open(position):
		var count := 0
		for effect in effects:
			if effect.kind == 4: count += 1
		if count < 64: effects.append({"kind":4,"p":position,"life":0.16})

func emit_shot(p: Vector2, direction: Vector2, speed: float, damage: float, hostile: bool, distance: float = 10000.0) -> void:
	if not hostile and distance == Catalog.PRIMARY.reach: combat_events.weapon_fired.emit(p,direction,-1)
	bullets.append({"p": p, "v": direction * speed, "damage": damage, "hostile": hostile, "life": distance / speed})

func burst(p: Vector2, color: Color, count: int = 8) -> void:
	for i in range(count):
		particles.append({"p": p, "v": Vector2.from_angle(effects_rng.randf() * TAU) * effects_rng.randf_range(30, 180), "life": 0.35, "color": color})

func hurt_enemy(e: Dictionary, damage: float, direction: Vector2, knockback: float = 180.0, armor_checked: bool = false) -> void:
	if e.hp <= 0: return
	if e.kind == Catalog.Enemy.BOSS and not armor_checked and boss.controller(boss_variant).block_damage(self,e,damage,direction): return
	if e.kind != Catalog.Enemy.BOSS: e.push += direction * knockback
	if e.kind == Catalog.Enemy.SHIELD and direction.dot(e.dir) < -0.35:
		combat_events.enemy_hit.emit(e.p,0.0,true,false)
		return
	# A multi-form boss cannot be pushed past the end of its current form.
	if e.has("hp_floor"):
		damage = minf(damage,maxf(0.0,e.hp-e.hp_floor))
		if damage <= 0:
			combat_events.enemy_hit.emit(e.p,0.0,true,false)
			return
	e.hp -= damage
	var killed: bool = e.hp <= 0
	if killed and not boss_floor and Catalog.is_mob(e.kind):
		time_left += Catalog.ENEMIES[e.kind].time_bonus
	combat_events.enemy_hit.emit(e.p,damage,false,killed)
	if killed and e.kind == Catalog.Enemy.BOSS:
		if boss.controller(boss_variant).has_method("on_destroyed"): boss.controller(boss_variant).on_destroyed(self,e)
		combat_events.boss_destroyed.emit(e.p,boss.COLORS[boss_variant])


func die(reason: String = "HIT") -> void:
	session.die(self, reason)

func _physics_process(delta: float) -> void:
	sound.set_paused(paused)
	sound.update_music(self)
	if not paused: presentation.advance(self,delta)
	if title_screen or paused or choosing:
		queue_redraw()
		return
	if pending_respawn:
		session.retry(self)
		queue_redraw()
		return
	hit_flash = maxf(0,hit_flash-delta)
	hit_banner = maxf(0,hit_banner-delta)
	var primary: bool = controls.primary(self)
	var secondary: bool = controls.secondary(self)
	if not primary and not secondary: fire_armed = true
	timeout_banner = maxf(0, timeout_banner - delta)
	if session.advance_rewind(self,delta):
		queue_redraw()
		return
	if not boss_floor:
		time_left = maxf(0, time_left - delta)
		sound.update_time_warning(time_left)
		if time_left <= 0:
			die("TIME UP")
			return
	for entry in damage_labels: entry.p.y -= 34.0 * delta
	damage_labels = age(damage_labels,delta)
	effects = age(effects,delta)
	main_cd -= delta
	if sub_cd > 0:
		sub_cd = maxf(0, sub_cd - delta)
		if sub_cd == 0 and sub_cd_total >= 0.5: sound.play_sfx("ready")
	grace = maxf(0, grace - delta)
	banner -= delta
	var movement: Vector2 = controls.movement(self)
	var previous_player := player
	player = preload("res://scripts/player_motion.gd").move(self,player, movement.normalized() * (SPEED + move_bonus) * pickups.speed_scale() * delta, PLAYER_HIT_RADIUS)
	presentation.track_motion(self,previous_player,player,delta)
	pickups.advance(self,delta)
	camera_pos = camera_pos.lerp(player, 1.0 - exp(-12 * delta))
	var room_id: int = cells.get(tile(player), -1)
	if room_id >= 0:
		if not discovered.has(room_id): combat_events.room_entered.emit(room_id,player)
		discovered[room_id] = true
	hud.minimap.observe(self)
	var aim: Vector2 = controls.aim(self)
	if fire_armed and primary and main_cd <= 0:
		var shot_aim: Vector2 = aim.rotated(rng.randf_range(-Catalog.PRIMARY.spread, Catalog.PRIMARY.spread))
		emit_shot(player, shot_aim, Catalog.PRIMARY.speed, power*Catalog.PRIMARY.damage, false, Catalog.PRIMARY.reach)
		if pickups.spread():
			for side in [-1.0, 1.0]:
				emit_shot(player, shot_aim.rotated(side*pickups.SPREAD_ANGLE), Catalog.PRIMARY.speed, power*Catalog.PRIMARY.damage, false, Catalog.PRIMARY.reach)
		sound.play_sfx(Catalog.PRIMARY.sound)
		main_cd = Catalog.PRIMARY.cooldown / fire_rate
	if fire_armed and secondary and sub_cd <= 0:
		fire_sub(aim)
	flow_cd -= delta
	if flow_cd <= 0 and flow.get(tile(player), Vector2i(-999999, -999999)) != tile(player):
		build_flow()
		flow_cd = 0.22
	simulation_tick += 1
	for i in range(1, rooms.size()):
		patrol_elapsed[i] = patrol_elapsed.get(i, 0.0) + delta
	mobs.begin_frame()
	if not advance_enemies(delta,room_id,player-previous_player): return
	for i in range(1, rooms.size()):
		if discovered.has(i) or (simulation_tick + i) % IDLE_UPDATE_PHASES == 0:
			patrol_elapsed[i] = 0.0
	if not advance_bullets(delta): return
	remove_fallen()
	if boss_floor and not stairs_unlocked and boss.remaining(self) == 0:
		stairs_unlocked = true
		combat_events.stairs_opened.emit(stairs)
		enemies.clear()
		boss.reset()
		sound.stop_boss_beam()
		bullets = bullets.filter(func(b: Dictionary) -> bool: return not b.hostile)
		banner = 3.0
	if boss_floor:
		boss.advance_attacks(self,delta)
		if pending_respawn: return
	particles = advance_particles(delta)
	if stairs_unlocked and player.distance_to(stairs) < 24:
		if practice.active:
			practice.open(self)
			return
		session.run.roll_choices(rng)
		sound.play_sfx("clear")
		best_cleared = maxi(best_cleared, floor_number)
		choosing = true
		combat_events.scene_changed.emit("cards")
	queue_redraw()

# Mob and boss behaviour, motion and contact. False once the player has fallen:
# the rest of that tick must not run.
func advance_enemies(delta: float, room_id: int, player_motion: Vector2) -> bool:
	for e in enemies:
		if e.hp <= 0: continue
		var kind: int = e.kind
		var was_active: bool = e.active
		var enemy_delta := delta
		# Unseen patrols run at 10 Hz, staggered by room. Entered rooms and
		# pursuing enemies retain full-rate reactions, motion and collisions.
		if not was_active and not e.searching and not discovered.has(e.room) and e.push == Vector2.ZERO:
			if (simulation_tick + e.room) % IDLE_UPDATE_PHASES != 0: continue
			enemy_delta = patrol_elapsed.get(e.room, delta)
		# Only shields and bosses charge, stagger or turn slowly once alert.
		if was_active and kind != Catalog.Enemy.SHIELD and kind != Catalog.Enemy.BOSS:
			e.dir = e.p.direction_to(player)
		else:
			update_awareness(e, room_id, delta)
			if not was_active and e.active: combat_events.actor_alerted.emit(e.p,e.dir)
		var active: bool = e.active
		var velocity := Vector2.ZERO
		if active:
			e.cd -= delta
			if kind == Catalog.Enemy.BOSS:
				velocity = boss.enemy_velocity(self,e,delta,(player - e.p).normalized())
			else:
				velocity = mobs.velocity(self,e,delta,player_motion)
		elif not e.searching and kind != Catalog.Enemy.BOSS:
			velocity = e.dir * Catalog.ENEMIES[kind].patrol_speed
		# An interceptor's warp moves it and clears its push inside velocity().
		var push: Vector2 = e.push
		var motion := (velocity + push) * enemy_delta
		if motion != Vector2.ZERO:
			var next_position := slide(e.p, motion)
			# Unalerted patrols must not drift back into the entrance buffer.
			if active or entry_safe(next_position, e.room): e.p = next_position
		if push != Vector2.ZERO: e.push = push.move_toward(Vector2.ZERO, 600 * delta)
		if (kind == Catalog.Enemy.BOSS or e.p.distance_squared_to(player) <= CONTACT_RANGE_SQUARED) and enemy_touches_player(e):
			die()
			if pending_respawn: return false
	return true

# The area this tick's player shots can cross.
func shot_area(delta: float) -> Rect2:
	var area := Rect2()
	var found := false
	for b in bullets:
		if b.hostile: continue
		var from: Vector2 = b.p
		if not found:
			area = Rect2(from,Vector2.ZERO)
			found = true
		area = area.expand(from).expand(from+b.v*delta)
	return area if found else Rect2(player,Vector2.ZERO)

# Shots move in steps of at most 7px. False once the player has fallen.
func advance_bullets(delta: float) -> bool:
	rebuild_enemy_buckets(shot_area(delta))
	# Boss energy orbs absorb player shots; list them once, not per shot step.
	var orbs: Array[Dictionary] = []
	if boss_floor:
		for b in bullets:
			if b.get("energy_orb",false): orbs.append(b)
	refresh_openness()
	var controller = boss.controller(boss_variant) if boss_floor else null
	# On a boss floor nothing outside the boss itself stops a player shot in the open.
	var boss_zone := Rect2()
	if boss_floor and orbs.is_empty():
		for e in enemies: boss_zone = boss_zone.merge(controller.shot_zone(e)) if boss_zone.has_area() else controller.shot_zone(e)
	var expired := false
	for b in bullets:
		b.life -= delta
		var is_orb := not orbs.is_empty() and b.has("energy_orb")
		if is_orb: advance_orb(b,delta)
		if b.get("homing_time",0.0) > 0:
			var heading: float = rotate_toward(b.v.angle(),b.p.angle_to_point(player)+b.get("homing_offset",0.0),b.get("turn_rate",1.1)*minf(delta,b.homing_time))
			b.v = Vector2.from_angle(heading)*b.v.length()
			b.homing_time = maxf(0.0,b.homing_time-delta)
		var travel: Vector2 = b.v * delta
		var distance := travel.length()
		var steps := maxi(1, int(ceil(distance / 7)))
		var step_motion := travel / steps
		var p: Vector2 = b.p
		var hostile: bool = b.hostile
		var danger := PLAYER_HIT_RADIUS + (22.0 if is_orb else 2.0)
		# No target within reach this tick: only motion and walls are left.
		var clear: bool = p.distance_to(player) > distance+danger+1.0 if hostile else (boss_floor and orbs.is_empty() and not boss_zone.grow(distance+1.0).has_point(p))
		if clear and distance < INNER_REACH:
			var cell := Vector2i(floori(p.x/TILE),floori(p.y/TILE))
			var kind: int = openness.get(cell,-1)
			if kind < 0: kind = classify_openness(cell)
			if kind == Openness.INNER:
				for step in range(steps): p += step_motion
				b.p = p
				if b.life <= 0: expired = true
				continue
		for step in range(steps):
			p += step_motion
			b.p = p
			if not attack_open(p):
				b.life = 0
				break
			if hostile:
				if not pickups.invincible() and p.distance_to(player) < danger:
					die()
					if pending_respawn: return false
					b.life = 0
					break
			else:
				if absorbed_by_orb(p,orbs) or (boss_floor and controller.intercept_bullet(self,b)):
					b.life = 0
					break
				var target := bullet_target(p)
				if not target.is_empty():
					hurt_enemy(target, b.damage, b.v.normalized(),180.0,true)
					b.life = 0
			if b.life <= 0: break
		if b.life <= 0: expired = true
	if expired: bullets = bullets.filter(func(b: Dictionary) -> bool: return b.life > 0)
	return true

func advance_orb(b: Dictionary, delta: float) -> void:
	b.orb_age += delta
	b.orb_flash = maxf(0.0,b.orb_flash-delta)
	if b.orb_phase == "charge":
		var expansion: float = clampf(b.orb_age/1.05,0.0,1.0)
		b.orb_radius = lerpf(18.0,50.0,expansion*expansion*(3.0-2.0*expansion))
		if b.orb_age >= 1.05:
			enemy_attack_cue("boss_release",b.p)
			b.orb_phase = "flight"
			b.orb_age = 0.0
			b.v = b.p.direction_to(player)*125.0*b.orb_speed_scale
	else:
		var speed: float = minf(b.v.length()+165.0*b.orb_speed_scale*delta,340.0*b.orb_speed_scale)
		var angle: float = b.v.angle()
		if b.orb_age < 0.8: angle = rotate_toward(angle,b.p.angle_to_point(player),0.8*delta)
		b.v = Vector2.from_angle(angle)*speed

func absorbed_by_orb(p: Vector2, orbs: Array[Dictionary]) -> bool:
	for orb in orbs:
		if orb.life <= 0 or p.distance_to(orb.p) > orb.orb_radius+2.0: continue
		orb.orb_flash = 0.15
		sound.play_sfx("armor")
		return true
	return false

func remove_fallen() -> void:
	var fallen := false
	for e in enemies:
		if e.hp > 0: continue
		fallen = true
		kills += 1
		burst(e.p, Color("ff647c"), 12)
		pickups.drop_from(e)
	if fallen: enemies = enemies.filter(func(e: Dictionary) -> bool: return e.hp > 0)

# Short-lived marks: count their life down and drop the expired ones.
func age(items: Array[Dictionary], delta: float) -> Array[Dictionary]:
	var expired := false
	for item in items:
		item.life -= delta
		if item.life <= 0: expired = true
	return items.filter(func(item: Dictionary) -> bool: return item.life > 0) if expired else items

func advance_particles(delta: float) -> Array[Dictionary]:
	for p in particles: p.p += p.v * delta
	return age(particles,delta)

func label_at(p: Vector2, value: String, size: int = 18, color: Color = Color.WHITE) -> void:
	hud.label_at(self, p, value, size, color)

func attack_warning(e: Dictionary) -> float:
	if not e.active or e.charge > 0 or e.get("stun",0.0) > 0 or e.kind == Catalog.Enemy.CHASER: return 0.0
	if e.kind == Catalog.Enemy.BOSS: return boss.warning(e)
	var duration: float = Catalog.ENEMIES[e.kind].warning_duration
	return clampf(1.0-e.cd/duration,0.0,1.0) if duration > 0 else 0.0

func _draw() -> void:
	var screen := get_viewport_rect().size
	if title_screen:
		world_view.draw_particles(self)
		hud.draw_title(self, screen)
		return
	world_view.draw(self, screen)
	hud.draw(self, screen)

# One presentation transform for the 3D camera, 2D attacks and pointer input.
# Quantization affects rendering only, never simulation positions or camera follow.
func view_scale() -> Vector2:
	return Vector2(1,cos(deg_to_rad(view_pitch_degrees))) if depth_enabled else Vector2.ONE

func view_origin() -> Vector2:
	if not depth_enabled: return camera_pos
	var scale_value := view_scale()
	return (camera_pos*scale_value*4.0).round()/4.0/scale_value

func world_to_screen(point: Vector2) -> Vector2:
	return (point-view_origin())*view_scale()+get_viewport_rect().size*0.5

func screen_to_world(point: Vector2) -> Vector2:
	return (point-get_viewport_rect().size*0.5)/view_scale()+view_origin()

func world_transform() -> Transform2D:
	var scale_value := view_scale()
	return Transform2D(Vector2(scale_value.x,0),Vector2(0,scale_value.y),world_to_screen(Vector2.ZERO))

func set_view_pitch(degrees: float) -> void:
	view_pitch_degrees = clampf(degrees,0,40)
	if depth_view != null and depth_enabled: depth_view.sync(self)
	queue_redraw()

func set_depth_view(enabled: bool) -> void:
	if enabled and depth_view == null:
		depth_view = preload("res://scripts/depth_view.gd").new()
		add_child(depth_view)
		depth_view.set_light(light_display)
	depth_enabled = enabled
	if depth_view != null: depth_view.set_active(enabled)
	queue_redraw()



# Pause pushes the stats down to make room for the resume password.
const PAUSE_STATS_SHIFT := 52.0

func menu_origin_y(screen: Vector2, is_pause: bool) -> float:
	var top := -65.0 if is_pause else -165.0
	# Include both rows of player stats when centering the complete menu.
	var bottom := 362.0+PAUSE_STATS_SHIFT if is_pause else 362.0
	return (screen.y - top - bottom) * 0.5

func upgrade_card_rect(screen: Vector2, index: int) -> Rect2:
	var width := minf(290.0,(screen.x-88.0)/3.0)
	var total := width*3+40
	return Rect2((screen.x-total)*0.5+index*(width+20), menu_origin_y(screen, false)-40,width,190)

func player_stats() -> Array[Dictionary]:
	return [
		{"name":"DAMAGE", "value":"%.2fx" % power, "detail":"%+.0f%%" % ((power - 1.0) * 100.0)},
		{"name":"FIRE RATE", "value":"%.2fx" % fire_rate, "detail":"+%.0f%%" % ((fire_rate - 1.0) * 100.0)},
		{"name":"MOVE SPEED", "value":"%.0f" % (SPEED + move_bonus), "detail":"%+.0f" % move_bonus},
		{"name":"SCATTER RANGE", "value":"%.2fx" % (1.0+session.run.expansion), "detail":"+%.0f%% / MAX +50%%" % (session.run.expansion*100)},
		{"name":"SHOCK RADIUS", "value":"%.2fx" % (1.0+session.run.expansion*0.5), "detail":"+%.0f%% / MAX +25%%" % (session.run.expansion*50)},
		{"name":"LANCE WIDTH", "value":"%.2fx" % session.run.lance_width_multiplier(), "detail":"+%.0f%% / MAX +100%%" % ((session.run.lance_width_multiplier()-1.0)*100)},
		{"name":"SUB RECHARGE", "value":"%.2fx" % (1.0+session.run.recharge), "detail":"+%.0f%% / MAX +50%%" % (session.run.recharge*100)}
	]

func centered_title_label(screen: Vector2, y: float, value: String, size: int, color: Color = Color.WHITE) -> void:
	hud.centered_title_label(self, screen, y, value, size, color)

func fullscreen_button_rect() -> Rect2:
	return Rect2(get_viewport_rect().size.x-202,22,180,42)

func toggle_fullscreen() -> void:
	# Set it through the Window: the engine's Alt+Enter toggle reads the mode
	# stored there and would miss a direct DisplayServer change.
	var window := get_window()
	window.mode = Window.MODE_WINDOWED if window.mode in [Window.MODE_FULLSCREEN,Window.MODE_EXCLUSIVE_FULLSCREEN] else Window.MODE_FULLSCREEN
	queue_redraw()
