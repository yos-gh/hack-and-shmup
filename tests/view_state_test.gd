extends SceneTree

const Scenario = preload("res://tools/dev_scenario.gd")
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func snapshot(game) -> PackedByteArray:
	return var_to_bytes([Scenario.digest(game), game.effects_rng.state, game.particles,
		game.effects, game.damage_labels, game.discovered, game.camera_pos,
		game.time_left, game.main_cd, game.sub_cd, game.grace, game.choices,
		game.choosing, game.title_screen, game.replay_input])

func check(ok: bool, message: String) -> void:
	if not ok:
		push_error("FAIL: " + message)
		failures += 1

func run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("View state test requires a display renderer")
		quit(2)
		return
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	game.set_process_unhandled_input(false)
	for scenario in ["normal19", "triad45"]:
		Scenario.configure(game, scenario, 19045, 0)
		for frame in range(120):
			Scenario.input_frame(game, frame)
			game._physics_process(1.0 / 60.0)
		for state in range(7):
			game.sub_weapon = state % 3
			game.paused = state == 3
			game.choosing = state == 4
			game.choices.assign([0, 1, 2])
			game.title_screen = state >= 5
			game.practice.selecting = state == 6
			var before := snapshot(game)
			game.queue_redraw()
			await process_frame
			await RenderingServer.frame_post_draw
			check(snapshot(game) == before, "render leaves simulation and effects unchanged: %s/%d" % [scenario, state])
	# The last scene still has its sparks batched; none may linger once they are gone.
	game.title_screen = false
	game.practice.selecting = false
	for count in [1, 0]:
		game.particles.clear()
		if count == 1: game.particles.append({"p":game.player,"v":Vector2.ZERO,"life":0.3,"color":Color.WHITE})
		game.queue_redraw()
		await process_frame
		await RenderingServer.frame_post_draw
		check(game.world_view.particle_batch.visible_instance_count == count, "spark batch shows exactly the live sparks")
	game.free()
	# Let the audio thread let go of its clips before the leak check at exit.
	await create_timer(0.1).timeout
	if failures == 0: print("PASS: world, HUD and menu rendering is read-only")
	quit(1 if failures else 0)
