extends SceneTree

const MAX_STEPS = 500

var game_state


func _initialize():
	call_deferred("_run")


func _run():
	game_state = root.get_node_or_null("GameState")
	if game_state == null:
		push_error("M0 smoke test failed: GameState autoload was not found.")
		quit(1)
		return
	game_state.start_new_game()
	var steps = 0
	while game_state.winner_text == "" and steps < MAX_STEPS:
		steps += 1
		if not game_state.is_human_turn():
			continue
		match game_state.phase:
			"roll":
				game_state.roll_dice()
			"move":
				_auto_move_human()
			"action":
				_auto_take_action()
			_:
				game_state.end_turn()

	if game_state.winner_text == "":
		push_error("M0 smoke test failed: no winner after %d steps." % MAX_STEPS)
		quit(1)
		return

	print("M0 smoke test passed: %s" % game_state.winner_text)
	quit(0)


func _auto_move_human():
	var guard = 0
	while game_state.phase == "move" and game_state.remaining_move > 0 and guard < 20:
		guard += 1
		var player = game_state.players[0]
		var tile = game_state.map_tiles[player["position"]]
		var next_tile = _choose_next_tile(tile["neighbors"])
		game_state.move_to_tile(next_tile)
	if game_state.phase == "move":
		game_state.hold_remaining_move()


func _choose_next_tile(neighbors):
	for tile_index in neighbors:
		var tile = game_state.map_tiles[tile_index]
		if tile["owner"] == -1:
			return tile_index
	return neighbors[0]


func _auto_take_action():
	var guard = 0
	while game_state.phase == "action" and game_state.action_points > 0 and guard < 5:
		guard += 1
		var before_points = game_state.action_points
		var player = game_state.players[0]
		var tile = game_state.map_tiles[player["position"]]
		var tags = game_state.tile_defs[tile["type"]].get("tags", [])

		if not tags.has("special") and not tags.has("world_core") and tile["owner"] == -1:
			game_state.buy_current_tile()
		elif tile["owner"] == 0 and tile["level"] < 3:
			game_state.upgrade_current_tile()
		elif (tags.has("auction") or tags.has("world_core")) and game_state.action_points > 0:
			game_state.run_auction_from_current_tile()
		elif tile["owner"] > 0:
			game_state.attack_current_tile()
		else:
			_start_first_available_research()

		if player["hand"].size() > 0 and player["cards_played"] < 3:
			game_state.play_card(0, 1)

		if game_state.action_points == before_points:
			break
	game_state.end_turn()


func _start_first_available_research():
	var techs = game_state.get_available_techs(0)
	for tech in techs:
		if game_state.can_start_research(0, tech["id"]):
			game_state.start_research(tech["id"])
			return
