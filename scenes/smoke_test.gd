extends Node2D
## Headless smoke test scene.
## Run: godot --headless --path . scenes/smoke_test.tscn --quit-after 60
## Boots its own Game instance (independent of project autoloads), then plays turns.

var game

func _ready() -> void:
	var gm := preload("res://scripts/game.gd").new()
	add_child(gm)
	game = gm
	game.init_game(42)
	gm.state_changed.connect(func(): pass)
	_start()

func _start() -> void:
	print("=== SMOKE TEST START ===")
	var loops := 0
	while loops < 5200 and game.turn_number < 12 and not game.game_over:
		loops += 1
		await get_tree().process_frame
		if game.current_player().is_human and not game.ui_locked:
			print("frame ", loops, ": human turn ", game.turn_number)
			# p1 capture skipped
			game.human_end_turn()
			await get_tree().create_timer(0.05).timeout
	print("=== SMOKE TEST DONE ===")
	print("Turn: ", game.turn_number, "  over=", game.game_over, "  winner=", game.winner_id)
	print("  Your bank=", game.players[0].prod_bank, " cities=", game.players[0].cities.size(), " techs=", game.players[0].techs)
	for p in game.players:
		print("  ", p.name, "  cities=", p.cities.size(), "  units=", p.units.size(),
			"  techs=", p.techs, "  culture=", p.culture, "  science=", p.science_stored,
			"  bank=", p.prod_bank)
	print("=== LOGS (newest 6) ===")
	for i in range(min(6, game.log_messages.size())):
		print("  ", game.log_messages[i])
	get_tree().quit()
