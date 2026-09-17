extends SceneTree

var failures = []
var game
var ui


func _initialize():
	call_deferred("_run")


func _run():
	game = root.get_node("GameState")
	ui = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(ui)
	await _settle()
	ui.play_guide.close_help()
	_check(ui.board_view.tile_buttons.size() == 48, "48 board buttons missing")
	ui.roll_button.pressed.emit()
	var next_tile = game.map_tiles[game.players[0]["position"]]["neighbors"][0]
	ui.board_view.tile_buttons[next_tile].pressed.emit()
	_check(game.players[0]["position"] == next_tile, "tile button did not move player")
	if game.phase == "move":
		ui.hold_button.pressed.emit()
	_check(game.phase == "action", "hold button did not end movement")
	ui.target_selector.select(1)
	ui.target_selector.item_selected.emit(1)
	_check(ui._selected_target_index() == 2, "card target did not update")
	game.log = [{"category": "tech", "round": 1, "message": "研究完成"}, {"category": "battle", "round": 2, "message": "攻占港口"}, "旧版文字战报"]
	var report = ui.battle_log
	report.reset_filters()
	_check(report.filtered_entries.size() == 3, "history omitted legacy strings")
	report.category_selector.select(7)
	report.category_selector.item_selected.emit(7)
	_check(report.filtered_entries.size() == 1 and report.detail.text.contains("研究完成"), "tech filter failed")
	report.reset_filters()
	report.round_selector.select(3)
	report.round_selector.item_selected.emit(3)
	_check(report.filtered_entries.size() == 1 and report.detail.text.contains("攻占港口"), "round filter failed")
	report.search.text = "无匹配"
	report.search.text_changed.emit(report.search.text)
	_check(report.filtered_entries.is_empty(), "empty search state failed")
	report.reset_filters()
	var loader = root.get_node("ConfigLoader")
	loader.configs["map"] = JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/map_m0.json"))
	game._build_map()
	game.players[0]["position"] = 0
	game.players[1]["position"] = 8
	game.players[2]["position"] = 16
	game.selected_tile_index = 0
	game.phase = "roll"
	_check(game.save_game(), "legacy-sized save failed")
	ui._on_new_game_pressed()
	ui._on_load_pressed()
	await _settle()
	_check(ui.board_view.tile_buttons.size() == 24, "loading a 24-tile save left stale buttons")
	_check(ui.board_view.grid.get_child_count() == 24, "legacy grid child count mismatch")
	ui._on_new_game_pressed()
	await _settle()
	_check(ui.board_view.tile_buttons.size() == 48, "new game did not restore 48 tiles")
	for dimensions in [Vector2i(1280, 720), Vector2i(1024, 768)]:
		root.content_scale_size = Vector2i.ZERO
		root.size = dimensions
		await _settle()
		for tab in range(3):
			ui.tabs.current_tab = tab
			await _settle()
			_check(ui.tabs.get_global_rect().end.x <= dimensions.x + 1, "sidebar overflow at %s" % dimensions)
			_check(ui.tabs.get_global_rect().end.y <= dimensions.y + 1, "sidebar vertical overflow at %s" % dimensions)
			_check(ui.board_view.grid.size.x <= ui.board_view.scroll.size.x + 1, "board horizontal overflow at %s" % dimensions)
			if DisplayServer.get_name() != "headless":
				await RenderingServer.frame_post_draw
				var shot = root.get_texture().get_image()
				var path = "res://.godot_user/ui_%dx%d_tab%d.png" % [dimensions.x, dimensions.y, tab]
				_check(shot.save_png(path) == OK, "screenshot export failed")
	if failures.is_empty():
		print("M1 UI test passed: movement, selectors, history filters, legacy map load, two viewport sizes.")
		quit(0)
	else:
		for failure in failures:
			push_error(failure)
		quit(1)


func _settle():
	for i in range(6):
		await process_frame


func _check(condition, message):
	if not condition:
		failures.append(message)
