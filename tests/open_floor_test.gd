extends SceneTree
## The per-tile openness memo answers exactly like sampling the floor directly.
var failures := 0
func _initialize() -> void: call_deferred("run")
func check(ok: bool, message: String) -> void:
	if not ok:
		push_error("FAIL: "+message)
		failures += 1

func sampled_end(game, origin: Vector2, direction: Vector2, distance: float) -> Vector2:
	var end := origin
	for i in range(1,ceili(distance/4.0)+1):
		var next := origin+direction*minf(i*4.0,distance)
		if not game.attack_open(next): break
		end = next
	return end

func cornered_slide(game, p: Vector2, motion: Vector2, radius: float) -> Vector2:
	var next := p
	if game.walkable(next+Vector2(motion.x,0),radius): next.x += motion.x
	if game.walkable(next+Vector2(0,motion.y),radius): next.y += motion.y
	return next

func run() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	game.depth_view.set_process(false)
	game.start_run()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for floor_seed in [19045,12,37]:
		game.rng.seed = floor_seed
		game.new_floor()
		var cells: Array = game.cells.keys()
		# Opening rooms mid-floor must refresh the memo.
		for room in range(0,game.rooms.size(),3):
			game.discovered[room] = true
			for k in range(400):
				var p: Vector2 = game.center(cells[rng.randi()%cells.size()])+Vector2(rng.randf_range(-16,16),rng.randf_range(-16,16))
				var direction := Vector2.from_angle(rng.randf()*TAU)
				var distance := rng.randf_range(0,420)
				check(game.attack_end(p,direction,distance) == sampled_end(game,p,direction,distance),"remembered tiles keep every ray end")
				var motion := direction*rng.randf_range(0,14)
				check(game.slide(p,motion,10.0) == cornered_slide(game,p,motion,10.0),"remembered tiles keep every wall slide")
	game.free()
	if failures == 0: print("PASS: remembered floor openness matches direct sampling")
	quit(1 if failures else 0)
