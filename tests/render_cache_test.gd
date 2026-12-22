extends SceneTree
var failures := 0
func _initialize() -> void: call_deferred("run")
func check(ok: bool, message: String) -> void:
	if not ok:
		push_error("FAIL: "+message)
		failures += 1
# Colours of the whole floor, not only the chunks near the camera.
func colors(view) -> Dictionary:
	var result := {}
	for key in view.floor_entries:
		var grid: Dictionary = view.floor_batches.chunks[key]
		for chunk in grid: result[[key,chunk]] = grid[chunk].duplicate()
	return result
# Adding zero turns -0.0 into 0.0, which would otherwise be a different key.
func mark(t: Transform3D) -> Array:
	return [t.basis.x+Vector3.ZERO,t.basis.y+Vector3.ZERO,t.basis.z+Vector3.ZERO,t.origin+Vector3.ZERO]
# Every entry whose chunk is in the window, and nothing else, reaches the GPU.
func check_window(view, message: String) -> void:
	for key in view.floor_entries:
		var expected := {}
		for item in view.floor_entries[key]:
			if view.floor_batches.window.has_point(item.chunk): expected[mark(item.transform)] = expected.get(mark(item.transform),0)+1
		var mesh: MultiMesh = view.batches[key]
		for i in range(mesh.visible_instance_count):
			var shown := mark(mesh.get_instance_transform(i))
			expected[shown] = expected.get(shown,0)-1
		check(expected.values().all(func(n): return n == 0),message+": "+key)
func run() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	game.depth_view.set_process(false)
	game.start_run()
	for seed_value in [19045,12,37,88]:
		game.rng.seed = seed_value
		game.new_floor()
		game.depth_view.sync(game)
		for room in range(1,game.rooms.size()):
			game.discovered[room] = true
			game.depth_view.refresh_discovery(game)
			var updated := colors(game.depth_view)
			game.depth_view.rebuild_floor(game)
			check(updated == colors(game.depth_view),"incremental colors match full rebuild for every batch")
		for room in game.rooms.size():
			game.camera_pos = game.center(game.rooms[room].get_center())
			game.depth_view.sync(game)
			check_window(game.depth_view,"camera window shows exactly its floor chunks")
		game.discovered = {0:true}
		game.depth_view.refresh_discovery(game)
		var reset := colors(game.depth_view)
		game.depth_view.rebuild_floor(game)
		check(reset == colors(game.depth_view),"retry discovery colors match full rebuild")
		for origin in [game.player,game.entrances[1][0]]:
			for radius in [0.0,1.0,3.7,25.0,61.0,99.9,game.SHOCK_RADIUS]:
				var outline: PackedVector2Array = game.world_view.shock_outline(game,origin,radius)
				for i in range(97):
					var expected: Vector2 = game.attack_end(origin,Vector2.from_angle(i*TAU/96),radius)
					check(outline[i].distance_to(expected)<0.01,"cached shockwave preserves clipped partial samples")
	game.free()
	# Let the audio thread release the title track before the leak check at exit.
	for i in range(3): await process_frame
	if failures == 0: print("PASS: incremental background colors, camera-window floor batches, retry reset, cached shockwave clipping parity")
	quit(1 if failures else 0)
