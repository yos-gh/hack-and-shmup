extends SceneTree
## A miss resets the floor at once, then the camera scrolls back to the start
## while play waits: no floor time, protection or random state is spent.
const Scenario = preload("res://tools/dev_scenario.gd")
const STEP := 1.0/60
var failures := 0
func _initialize() -> void: call_deferred("run")
func check(ok: bool, message: String) -> void:
	if not ok:
		push_error("FAIL: " + message)
		failures += 1
func state(game) -> PackedByteArray:
	return var_to_bytes([Scenario.digest(game),game.time_left,game.grace,game.simulation_tick,game.discovered])
func miss_at(game, point: Vector2) -> void:
	game.player = point
	game.camera_pos = point
	game.grace = 0
	game.die()
	game._physics_process(STEP)
func run() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	for depth in [12,15]:
		Scenario.configure_floor(game,depth,19045,1,1 if depth == 15 else -1)
		check(game.camera_pos == game.spawn_point and game.session.rewind_left == 0,"a new floor cuts straight to its start")
		# Held input must neither move nor fire until the camera lands.
		game.fire_armed = true
		game.replay_input = {"movement":Vector2.RIGHT,"aim":Vector2.RIGHT,"primary":true,"secondary":true}
		game.sound.update_music(game)
		var track: String = game.sound.music_key
		var fell: Vector2 = game.stairs
		miss_at(game,fell)
		check(game.player == game.spawn_point and game.enemies == game.initial_enemies and not game.pending_respawn,"the floor resets before the scroll")
		check(game.camera_pos == fell,"the scroll starts where the player fell")
		var waiting := state(game)
		var frames := 0
		var distance: float = fell.distance_to(game.player)
		while game.session.rewind_left > 0 and frames < 120:
			game._physics_process(STEP)
			frames += 1
			var left: float = game.camera_pos.distance_to(game.player)
			check(left < distance,"the camera only ever closes in")
			distance = left
			check(state(game) == waiting,"play, timer, protection and randomness wait for the camera")
		check(frames > 5 and frames <= 24,"the scroll is visible but under 0.4 seconds")
		check(game.camera_pos == game.player,"the camera lands on the player")
		check(game.sound.music_key == track,"the track carries on through the scroll")
		game._physics_process(STEP)
		check(game.player != game.spawn_point and game.simulation_tick == 1,"play resumes on the next tick")
		# Pausing holds the scroll; leaving or changing floor drops it.
		miss_at(game,fell)
		game._physics_process(STEP)
		var held: Vector2 = game.camera_pos
		game.paused = true
		game._physics_process(STEP)
		check(game.camera_pos == held and game.session.rewind_left > 0,"pause holds the scroll")
		game.paused = false
		game.new_floor(1 if depth == 15 else -1)
		check(game.session.rewind_left == 0 and game.camera_pos == game.spawn_point,"a new floor drops the scroll")
		miss_at(game,game.stairs)
		game.return_to_title()
		check(game.session.rewind_left == 0,"the title drops the scroll")
	Scenario.configure_floor(game,12,19045,1)
	miss_at(game,game.spawn_point+Vector2(20,0))
	check(game.session.rewind_left == 0 and game.camera_pos == game.player,"a miss at the start retries without a wait")
	game.free()
	if failures == 0: print("PASS: miss rewind scroll, held play, landing, pause, music and cuts elsewhere")
	quit(1 if failures else 0)
