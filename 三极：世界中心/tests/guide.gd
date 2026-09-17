extends SceneTree

var ui
var game
var failures = []


func _initialize():
	call_deferred("_run")


func _run():
	root.gui_embed_subwindows = true
	game = root.get_node("GameState")
	ui = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(ui)
	await _settle()
	var guide = ui.play_guide
	guide.close_help()
	game.start_new_game(14)
	guide.settings.set_value("guide", "intro_seen", false)
	guide.show_intro_if_needed()
	_check(guide.help_dialog.visible, "first launch must show help")
	_check(guide.previous_button.disabled, "first page must disable previous")
	guide.close_help()
	guide.show_intro_if_needed()
	_check(not guide.help_dialog.visible, "dismissed intro must not show automatically again")
	_check(guide.hint["command"] == "roll", "first guided action must roll")
	guide.primary_button.pressed.emit()
	_check(game.phase == "move" and guide.hint["command"] == "move", "roll must lead to a route suggestion")
	guide.primary_button.pressed.emit()
	_check(game.players[0]["position"] == 1, "first suggested destination must be the affordable commercial tile")
	_check(guide.hint["command"] == "hold", "arrival must suggest stopping before buying")
	guide.primary_button.pressed.emit()
	_check(game.phase == "action" and guide.hint["command"] == "buy", "stop must lead to buying")
	guide.primary_button.pressed.emit()
	_check(game.map_tiles[1]["owner"] == 0, "guided purchase did not acquire the tile")
	_check(guide.hint["command"] == "end", "purchase must lead to end-turn prompt")
	guide.primary_button.pressed.emit()
	_check(game.turn_number == 2 and game.is_human_turn() and game.phase == "roll", "guided first turn must return from AI to human")
	game.select_tile(38)
	_check(ui.selected_label.text.contains("尚未到达"), "inspection must be distinguished from actual position")
	_check(guide.description.text.contains(game.map_tiles[game.players[0]["position"]]["name"]), "guide must describe actual position after inspection")
	game.players[0]["position"] = 2
	game.phase = "action"
	game.action_points = 3
	game.players[0]["resources"]["money"] = 0
	game.changed.emit()
	_check(guide.hint["command"] != "buy" and ui.buy_button.disabled, "cannot suggest or enable unaffordable buying")
	_check(ui.buy_button.tooltip_text.contains("资金不足"), "buy tooltip must explain the shortage")
	game.players[0]["position"] = 38
	game.players[0]["resources"]["money"] = 2000
	game.changed.emit()
	_check(guide.hint["title"].contains("竞标") and ui.buy_button.disabled, "world centers need auction instructions, not buying")
	game.map_tiles[38]["owner"] = 0
	game.changed.emit()
	_check(ui.upgrade_button.disabled, "world centers without upgrade data must not enable upgrades")
	ui.hints_toggle.button_pressed = false
	_check(not guide.visible, "hint toggle did not hide guidance")
	ui.help_button.pressed.emit()
	_check(guide.help_dialog.visible, "help must remain accessible with hints disabled")
	guide.close_help()
	ui.hints_toggle.button_pressed = true
	game.start_new_game(14)
	for dimensions in [Vector2i(1280, 720), Vector2i(1024, 768)]:
		root.content_scale_size = Vector2i.ZERO
		root.size = dimensions
		await _settle()
		_check(guide.primary_button.get_global_rect().end.x <= dimensions.x, "guide button overflows viewport")
		_check(guide.description.get_global_rect().end.y <= ui.board_view.get_global_rect().position.y, "guide overlaps board")
		await _capture("guide_%dx%d" % [dimensions.x, dimensions.y])
		guide.open_help()
		for page in range(guide.HELP_PAGES.size()):
			guide.page = page
			guide._show_help_page()
			await _settle()
			_check(guide.help_dialog.size.x <= dimensions.x and guide.help_dialog.size.y <= dimensions.y, "help dialog overflows viewport")
			await _capture("help_%dx%d_page%d" % [dimensions.x, dimensions.y, page])
		_check(guide.next_button.disabled, "last page must disable next")
		guide.close_help()
	if failures.is_empty():
		print("Guide test passed: first-turn walkthrough, help pages, preference, contextual hints and viewport layout.")
		quit(0)
	else:
		for failure in failures:
			push_error(failure)
		quit(1)


func _settle():
	for i in range(6):
		await process_frame


func _capture(filename):
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		_check(root.get_texture().get_image().save_png("res://.godot_user/%s.png" % filename) == OK, "screenshot save failed")


func _check(condition, message):
	if not condition:
		failures.append(message)
