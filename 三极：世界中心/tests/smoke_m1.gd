extends "res://tests/smoke_m0.gd"

var failures = []


func _run():
	game_state = root.get_node("GameState")
	_test_hold_streak()
	_test_log_history()
	for seed_value in [14, 73, 209]:
		game_state.start_new_game(seed_value)
		_check(game_state.map_tiles.size() == 48, "new match must contain 48 tiles")
		var steps = 0
		while game_state.winner_text == "" and steps < MAX_STEPS:
			steps += 1
			match game_state.phase:
				"roll": game_state.roll_dice()
				"move": _auto_move_human()
				"action": _auto_take_action()
				_: game_state.end_turn()
		_check(game_state.winner_text != "", "seed %d did not finish" % seed_value)
		_check(game_state.turn_number <= 61, "standard match exceeded 60 rounds")
		for player in game_state.players:
			for amount in player["resources"].values():
				_check(amount >= 0, "negative resource balance")
		print("M1 seed %d: round %d, %s" % [seed_value, game_state.turn_number, game_state.winner_text])
	_test_save_roundtrip()
	if failures.is_empty():
		print("M1 smoke test passed: 3 complete matches, victory timing, history, save roundtrip.")
		quit(0)
	else:
		for failure in failures:
			push_error(failure)
		quit(1)


func _test_hold_streak():
	game_state.start_new_game(1)
	var human = game_state.players[0]
	human["resources"]["money"] = 30000
	human["military"] = 2000
	game_state._update_all_progress()
	for i in range(8):
		game_state._check_victory()
	_check(human["center_hold"] == 0, "actions must not advance the hold streak")
	game_state._check_victory(1)
	_check(human["center_hold"] == 0, "enemy turns must not advance the human streak")
	for i in range(3):
		game_state._finish_current_turn()
		_check(human["center_hold"] == i + 1, "hold streak must advance once per own turn")
		_check(game_state.winner_text == "", "dual-center victory triggered too early")
		game_state._start_turn()
	human["military"] = 0
	game_state._update_all_progress()
	game_state._check_victory()
	_check(human["center_hold"] == 0, "losing a center must reset the streak")
	human["military"] = 2000
	for i in range(4):
		game_state._finish_current_turn()
		if i < 3:
			game_state._start_turn()
	_check(game_state.winner_text.contains("双中心胜利"), "four own turns must trigger victory")


func _test_log_history():
	game_state.start_new_game(2)
	for i in range(160):
		game_state._add_log("history-%d" % i, "tech")
	_check(game_state.log.size() > 120, "history must retain early records")
	_check(game_state.log[-1].get("round") == 1, "history must include its round")


func _test_save_roundtrip():
	game_state.start_new_game(3)
	game_state.roll_dice()
	var saved_tiles = game_state.map_tiles.duplicate(true)
	var saved_move = game_state.remaining_move
	_check(game_state.save_game(), "save failed")
	game_state.start_new_game(4)
	_check(game_state.load_game(), "load failed")
	_check(game_state.map_tiles == saved_tiles, "map changed after save/load")
	_check(game_state.remaining_move == saved_move and game_state.phase == "move", "movement state was not restored")
	_check(game_state.log[0].has("round"), "history round lost after save/load")


func _check(condition, message):
	if not condition:
		failures.append(message)
