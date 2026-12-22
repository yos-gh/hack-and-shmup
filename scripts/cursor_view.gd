extends Node2D
## The mouse cursor alone follows the display's own rate; the scene beneath it
## redraws once per simulation tick.
var shown: Array = []

func _process(_delta: float) -> void:
	var game = get_parent()
	var next: Array = []
	if not game.title_screen and (not game.controls.using_gamepad or game.replay_input.has("cursor")):
		next = [game.controls.pointer(game),game.presentation.clock]
	if next == shown: return
	shown = next
	queue_redraw()

func _draw() -> void:
	if not shown.is_empty(): get_parent().hud.draw_cursor(self,shown[0],shown[1])
