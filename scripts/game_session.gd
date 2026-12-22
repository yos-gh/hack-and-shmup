extends RefCounted

# Session flags and transitions; combat remains owned by Game.
var run = preload("res://scripts/run_state.gd").new()
var best_cleared := 0
var floor_snapshot = preload("res://scripts/floor_snapshot.gd").new()
var title_screen := true
var paused := false
var choosing := false
var pending_respawn := false
var fire_armed := false
# After a miss the floor is already reset, and the camera races back from where
# the player fell to the start. Play is held until it lands, so the scroll costs
# neither floor time nor protection and cannot disturb a seeded opening.
const REWIND_SPEED := 7000.0
const REWIND_SHORTEST := 0.14
const REWIND_LONGEST := 0.38
const REWIND_IGNORE := 48.0
var rewind_from := Vector2.ZERO
var rewind_time := 0.0
var rewind_left := 0.0

func retry(game) -> void:
	var fell_at: Vector2 = game.camera_pos
	restart_attempt(game)
	var distance: float = fell_at.distance_to(game.player)
	if distance < REWIND_IGNORE: return
	rewind_from = fell_at
	rewind_time = clampf(distance/REWIND_SPEED,REWIND_SHORTEST,REWIND_LONGEST)
	rewind_left = rewind_time
	game.camera_pos = fell_at


# True while the camera is still on its way and play must wait.
func advance_rewind(game, delta: float) -> bool:
	if rewind_left <= 0: return false
	rewind_left = maxf(0.0,rewind_left-delta)
	# Eased at both ends: a glimpse of the miss, then a soft stop on the player.
	game.camera_pos = rewind_from.lerp(game.player,smoothstep(0.0,1.0,1.0-rewind_left/rewind_time))
	return true


func restart_attempt(game) -> void:
	rewind_left = 0.0
	game.sound.stop_boss_destruction()
	game.presentation.reset()
	game.boss.reset()
	game.mobs.reset()
	game.pickups.reset()
	game.sound.enemy_audio.reset()
	game.sound.stop_boss_beam()
	game.stairs_unlocked = not game.boss_floor
	floor_snapshot.restore(game)
	game.enemy_buckets.clear()
	game.patrol_elapsed.clear()
	game.simulation_tick = 0
	game.bullets.clear()
	game.particles.clear()
	game.effects.clear()
	game.damage_labels.clear()
	game.discovered.clear()
	game.discovered[0] = true
	game.hud.minimap.reset(game)
	game.camera_pos = game.player
	game.main_cd = 0.0
	game.sub_cd = 0.0
	game.sub_cd_total = 0.0
	game.sound.reset_time_warning()
	game.grace = 1.0
	game.flow_cd = 0.0
	game.pending_respawn = false
	game.banner = 3.0
	game.combat_events.scene_changed.emit("arrival")
	game.choosing = false


func start_run(game) -> void:
	game.replay_input.clear()
	game.practice.active = false
	game.practice.selecting = false
	game.sound_mode.selecting = false
	game.password_entry.selecting = false
	run.reset()
	game.title_screen = false
	game.paused = false
	game.fire_armed = false
	game.timeout_banner = 0
	game.hit_banner = 0
	game.hit_flash = 0
	game.sound.set_paused(false)
	game.new_floor()


# Rebuild the floor a resume password describes, exactly as it first began.
func resume_run(game, data: Dictionary) -> void:
	start_run(game)
	run.floor_number = data.floor_number
	preload("res://scripts/run_password.gd").apply_counts(run,data.upgrade_counts)
	run.sub_weapon = data.sub_weapon
	run.deaths = data.deaths
	run.kills = data.kills
	run.last_boss = data.previous_boss
	best_cleared = maxi(best_cleared,data.floor_number-1)
	game.rng.state = data.floor_state
	game.new_floor()


func return_to_title(game) -> void:
	game.sound.stop_boss_destruction()
	game.boss.reset()
	game.mobs.reset()
	game.pickups.reset()
	game.sound.enemy_audio.reset()
	game.sound.stop_boss_beam()
	game.bullets.clear()
	game.particles.clear()
	game.effects.clear()
	game.damage_labels.clear()
	game.practice.active = false
	game.practice.selecting = false
	game.sound_mode.selecting = false
	game.password_entry.selecting = false
	game.title_screen = true
	rewind_left = 0.0
	game.paused = false
	game.choosing = false
	game.pending_respawn = false
	game.sound.set_paused(false)
	game.presentation.reset()
	game.combat_events.scene_changed.emit("title")
	game.queue_redraw()


func die(game, reason: String = "HIT") -> void:
	if game.pending_respawn or ((game.grace > 0 or game.pickups.invincible() or game.debug_invincible) and reason != "TIME UP"): return
	game.deaths += 1
	game.death_reason = reason
	game.pending_respawn = true
	game.sound.stop_boss_beam()
	game.combat_events.player_died.emit(reason)
	game.queue_redraw()
