extends SceneTree
var failures := 0
func _initialize() -> void: call_deferred("run")
func check(ok: bool, message: String) -> void:
	if not ok:
		push_error("FAIL: "+message)
		failures += 1
func run() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	game.depth_view.set_process(false)
	game.practice.variant = 2
	game.practice.depth = 50
	game.practice.start(game)
	game.discovered[1] = true
	var e: Dictionary = game.enemies[0]
	game.player = e.p+Vector2(-400,0)
	game.camera_pos = game.player
	var sound = game.sound
	var audio = sound.enemy_audio
	audio.set_process(false)
	audio.reset()
	game.boss.triad.start_laser(game.boss,game,e,false)
	check(audio.pending.has("triad_charge"),"charge sound starts at the laser warning")
	game.boss.advance_lasers(game,0.1)
	check(not sound.boss_beam_active and not sound.boss_beam.playing,"no sustained sound before discharge")
	audio._process(0.1)
	check(audio.voices[0].stream == sound.clips.triad_charge and audio.voices[0].playing,"charge owns protected warning voice")
	for i in range(50): audio.request(game,"siege_fire",game.player)
	audio._process(0.1)
	check(audio.voices[0].stream == sound.clips.triad_charge,"ordinary fire cannot steal the charge cue")
	var beam: Dictionary = game.boss.lasers[0]
	beam.warning = 0.01
	game.boss.advance_lasers(game,0.02)
	check(audio.pending.has("boss_release") and sound.boss_beam_active,"discharge transient and sustain begin at firing")
	check(sound.boss_beam.playing and sound.boss_beam.stream.loop_mode == AudioStreamWAV.LOOP_FORWARD,"one dedicated loop voice is active")
	check(sound.boss_beam.stream.loop_end == 48000 and sound.boss_beam.stream.format == AudioStreamWAV.FORMAT_16_BITS,"loop spans exactly one uncompressed stereo second")
	# A 2D voice joins the mixer on the next physics frame. Losing window focus
	# meanwhile pauses the game, so start from a known state.
	for i in range(3): await physics_frame
	sound.set_paused(false)
	sound.set_paused(true)
	check(sound.boss_beam.stream_paused,"pause suspends the loop")
	sound.set_paused(false)
	check(not sound.boss_beam.stream_paused,"resume restores the beam voice")
	sound.set_audio_on(false)
	check(not sound.boss_beam.playing and not sound.boss_beam_active,"OFF stops sustained audio immediately")
	sound.set_audio_on(true)
	game.boss.advance_lasers(game,0.01)
	check(sound.boss_beam.playing,"turning sound back on restores an active beam")
	beam.duration = 0.01
	game.boss.advance_lasers(game,0.02)
	sound._process(0.5)
	check(not sound.boss_beam.playing,"beam end releases and stops its voice")
	game.boss.triad.start_laser(game.boss,game,e,false)
	game.boss.lasers[0].warning = 0
	game.boss.advance_lasers(game,0.01)
	game.restart_attempt()
	check(not sound.boss_beam.playing and not sound.boss_beam_active,"retry clears sustained audio")
	e = game.enemies[0]
	game.discovered[1] = true
	game.player = e.p+Vector2(-400,0)
	game.boss.triad.start_laser(game.boss,game,e,false)
	game.boss.lasers[0].warning = 0
	game.boss.advance_lasers(game,0.01)
	game.grace = 0
	game.die()
	check(not sound.boss_beam.playing,"death stops the loop before retry")
	game.practice.variant = 1
	game.practice.start(game)
	game.discovered[1] = true
	e = game.enemies[0]
	game.player = e.p+Vector2(-310,0)
	game.camera_pos = game.player
	audio.reset()
	game.boss.bastion.launch_orb(game,e)
	check(audio.pending.has("boss_orb_charge"),"large energy orb has a charge cue")
	audio.reset()
	game.boss.bastion.launch_missile(game,e,false)
	check(audio.pending.has("boss_mark"),"missile landing marker has an advance cue")
	# A real lethal hit must reach the reserved voice even during saturated fire.
	for voice in sound.voices: voice.stop()
	for i in range(16): sound.play_sfx("shot")
	game.hurt_enemy(e,e.hp+1,Vector2.RIGHT,0,true)
	check(sound.voices[0].stream == sound.clips.boss_destroy and sound.voices[0].playing,"a boss kill owns the protected explosion voice")
	check(not sound.boss_beam.playing and audio.pending.is_empty(),"explosion clears boss attack audio")
	sound.play_sfx("shot")
	check(sound.voices[0].stream == sound.clips.boss_destroy,"gunfire cannot replace explosion")
	await create_timer(0.06).timeout
	var playback: float = sound.voices[0].get_playback_position()
	game.hurt_enemy(e,1,Vector2.RIGHT,0,true)
	check(sound.voices[0].get_playback_position() >= playback,"dead boss cannot restart explosion")
	game.restart_attempt()
	check(not sound.voices[0].playing,"retry clears explosion tail")
	sound.play_sfx("boss_destroy")
	sound.set_paused(true)
	check(sound.voices[0].stream_paused,"pause suspends explosion")
	sound.set_paused(false)
	check(not sound.voices[0].stream_paused,"resume restores explosion")
	sound.set_audio_on(false)
	sound.play_sfx("boss_destroy")
	check(not sound.voices[0].playing,"OFF stops and suppresses explosion")
	sound.set_audio_on(true)
	sound.play_sfx("boss_destroy")
	sound.play_sfx("death")
	check(sound.voices[0].stream == sound.clips.death,"death retains higher priority")
	sound.voices[0].stop()
	sound.play_sfx("boss_destroy")
	game.return_to_title()
	check(not sound.voices[0].playing,"title clears explosion tail")
	game.free()
	# Let the audio thread let go of its clips before the leak check at exit.
	await create_timer(0.1).timeout
	if failures == 0: print("PASS: boss telegraphs, boss explosion and pause/mute/retry/death lifecycle")
	quit(1 if failures else 0)
