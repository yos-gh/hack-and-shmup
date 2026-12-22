extends SceneTree

# Alt+Enter is Godot 4.8's own fullscreen toggle. Its Enter must not reach the
# menus: no start, no card pick, no resume, no password submit.
var failures := 0
func _initialize() -> void: call_deferred("run")
func check(ok: bool, message: String) -> void:
	if not ok:
		push_error("FAIL: " + message)
		failures += 1
func key(code: int, pressed := true, alt := false, echo := false) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = pressed
	event.alt_pressed = alt
	event.echo = echo
	Input.parse_input_event(event)
	Input.flush_buffered_events()
# Alt is let go before Enter, so the key repeats and rises without Alt.
func alt_enter(code := KEY_ENTER) -> void:
	key(KEY_ALT,true,true)
	key(code,true,true)
	key(code,true,true,true)
	key(KEY_ALT,false)
	key(code,true,false,true)
	key(code,false)
# Reading root.mode would refresh the copy the engine toggle relies on.
func fullscreen() -> bool:
	return DisplayServer.window_get_mode() in [DisplayServer.WINDOW_MODE_FULLSCREEN,DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]
func settle() -> void:
	for i in range(10): await process_frame
func run() -> void:
	check(root.fullscreen_shortcut_enabled,"the engine shortcut stays on")
	var binding: InputEventKey = InputMap.action_get_events("ui_toggle_fullscreen")[0]
	check(binding.keycode == KEY_ENTER and binding.alt_pressed,"the engine default Alt+Enter is kept")
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	var menus = game.menus
	menus.sync()
	await settle()
	check(not fullscreen(),"starts windowed")

	alt_enter()
	await settle()
	check(fullscreen(),"Alt+Enter enters fullscreen once")
	check(game.title_screen,"Alt+Enter does not start from the title")
	menus.sync()
	check(menus._buttons()[3].text == "WINDOWED","the fullscreen button follows the shortcut")
	menus._buttons()[0].grab_focus()
	alt_enter()
	await settle()
	check(not fullscreen(),"Alt+Enter returns to the window")
	check(game.title_screen,"Alt+Enter does not press the focused START button")
	alt_enter(KEY_KP_ENTER)
	check(game.title_screen,"Alt+keypad Enter does not start")

	game.toggle_fullscreen()
	await settle()
	check(fullscreen(),"the button enters fullscreen")
	alt_enter()
	await settle()
	check(not fullscreen(),"the shortcut leaves the button's fullscreen on the first press")

	# A browser leaves fullscreen on Esc behind the Window's back.
	alt_enter()
	await settle()
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	await settle()
	alt_enter()
	await settle()
	check(fullscreen(),"the shortcut works at once after an outside exit")
	alt_enter()
	await settle()

	game.password_entry.open(game)
	menus.sync()
	menus._password_field().grab_focus()
	alt_enter()
	check(game.password_entry.selecting and game.password_entry.error.is_empty(),"Alt+Enter does not submit the password")
	key(KEY_ENTER)
	key(KEY_ENTER,false)
	check(not game.password_entry.error.is_empty(),"plain Enter still submits the password")
	game.password_entry.close(game)

	game.practice.open(game)
	menus.sync()
	alt_enter()
	check(game.practice.selecting,"Alt+Enter does not start boss practice")
	game.return_to_title()
	menus.sync()

	key(KEY_ENTER)
	key(KEY_ENTER,false)
	check(not game.title_screen,"plain Enter still starts")
	game.choosing = true
	game.choices.assign([0,1,2])
	menus.sync()
	menus.cards[0].grab_focus()
	alt_enter()
	check(game.choosing,"Alt+Enter does not pick the focused card")
	game.choosing = false
	game.paused = true
	menus.sync()
	menus._buttons()[0].grab_focus()
	alt_enter()
	check(game.paused,"Alt+Enter does not press RESUME")
	key(KEY_ENTER)
	key(KEY_ENTER,false)
	check(not game.paused,"plain Enter still presses RESUME")
	root.mode = Window.MODE_WINDOWED
	game.free()
	# Let the audio thread let go of its clips before the leak check at exit.
	await create_timer(0.1).timeout
	if failures == 0: print("PASS: Alt+Enter only toggles fullscreen")
	quit(1 if failures else 0)
