extends SceneTree

var ui
var sim
var failures = []


func _initialize():
	call_deferred("_run")


func _run():
	ui = load("res://scenes/rts/World.tscn").instantiate()
	root.add_child(ui)
	sim = ui.sim
	sim.set_process(false)
	await _settle()
	_check(ui.restart_dialog.visible and sim.paused and ui.mode_selector.selected == 0, "launch did not offer paused practice selection")
	_check(ui.map_selector.selected == 0, "large terrain map is not the launch default")
	ui.map_selector.select(1) # Existing coordinate fixtures exercise the retained classic map.
	ui.mode_selector.select(2)
	_click_button(ui.restart_dialog.get_ok_button())
	await _settle()
	_check(sim.match_mode == "standard" and not sim.paused and not ui.world.input_blocked, "mode picker failed to launch standard match")
	var world = ui.world
	_check(world.textures.size() == 16, "RTS visual assets failed to load")
	_click_world(Vector2(250, 560), MOUSE_BUTTON_LEFT)
	_check(world.selected_ids.has(4), "left-click did not select the worker")
	_click_world(Vector2(200, 335), MOUSE_BUTTON_RIGHT)
	_check(sim.entity_by_id(4)["order"] == "gather", "right-click did not issue a gathering order")
	world._box_select(Rect2(380, 375, 90, 90))
	_check(world.selected_ids.size() == 2, "drag selection did not select both troops")
	_click_world(Vector2(620, 320), MOUSE_BUTTON_RIGHT)
	_check(sim.entity_by_id(7)["order"] == "move", "right-click terrain did not move selected troops")
	world.select_workers()
	ui._refresh_ui()
	ui.build_barracks.pressed.emit()
	_check(world.placing == "barracks", "build command did not enter placement mode")
	_click_world(Vector2(430, 520), MOUSE_BUTTON_LEFT)
	_check(world.placing == "" and sim.entities.size() == 13, "left-click placement did not create a worksite")
	for i in range(180):
		sim.step(0.1)
	_click_world(Vector2(432, 528), MOUSE_BUTTON_LEFT)
	ui._refresh_ui()
	_check(not ui.train_soldier.disabled, "finished selected barracks did not enable training")
	ui.train_soldier.pressed.emit()
	_check(not sim.entity_by_id(13)["queue"].is_empty(), "training button did not enqueue a soldier")
	ui._toggle_pause()
	_check(sim.paused and ui.pause_button.text == "继续", "pause UI did not reflect simulation state")
	ui._toggle_pause()
	await _test_commands()
	sim.new_game()
	world.camera = Vector2(780, 480)
	world.select_workers()
	_click_world(Vector2(200, 335), MOUSE_BUTTON_RIGHT)
	for i in range(12):
		sim.step(0.1)
	for dimensions in [Vector2i(1280, 720), Vector2i(1024, 768)]:
		sim.new_game()
		world.camera = Vector2(400, 470)
		world.select_workers()
		sim.order_gather(world.selected_ids, 201)
		root.content_scale_size = Vector2i.ZERO
		root.size = dimensions
		await _settle()
		ui._refresh_ui()
		_check(world.get_global_rect().end.x <= dimensions.x + 1, "world exceeds viewport width")
		_check(ui.log_text.get_global_rect().end.x <= dimensions.x + 1, "RTS dock exceeds viewport width")
		_check(ui.log_text.get_global_rect().end.y <= dimensions.y + 1, "RTS dock exceeds viewport height")
		if DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			var shot = root.get_texture().get_image()
			_check(shot.save_png("res://.godot_user/rts_%dx%d.png" % [dimensions.x, dimensions.y]) == OK, "RTS screenshot failed")
			var center = Vector2i(world.get_global_rect().get_center())
			_check(shot.get_pixelv(center).a > 0.9, "RTS viewport rendered transparent")
			for i in range(15):
				sim.step(0.1)
			await _settle()
			await RenderingServer.frame_post_draw
			var moved = root.get_texture().get_image()
			var changed_pixels = 0
			var bounds = Rect2i(world.get_global_rect())
			for y in range(bounds.position.y, bounds.end.y, 5):
				for x in range(bounds.position.x, bounds.end.x, 5):
					if shot.get_pixel(x, y) != moved.get_pixel(x, y):
						changed_pixels += 1
			_check(changed_pixels > 10, "RTS world did not visibly animate after simulation advanced")
		await _test_traffic_ui(dimensions)
		await _test_economic_ui(dimensions)
		await _test_roster_ui(dimensions)
		await _test_fog_ui(dimensions)
		await _test_defense_ui(dimensions)
		await _test_siege_ui(dimensions)
		await _test_practice_ui(dimensions)
		await _test_nations_ui(dimensions)
		await _test_tech_ui(dimensions)
		await _test_frontier_ui(dimensions)
		await _test_agriculture_ui(dimensions)
		await _test_logistics_ui(dimensions)
		await _test_freebuild_ui(dimensions)
		await _test_worker_tasks_ui(dimensions)
		await _test_forestry_ui(dimensions)
	for player in ui.audio.players:
		player.stop()
	await create_timer(0.25).timeout
	if failures.is_empty():
		print("RTS UI test passed: selection, orders, construction, production, attack-move, rally, idle workers, keyboard/modal isolation, assets and two viewport sizes.")
		quit(0)
	else:
		for message in failures:
			push_error(message)
		quit(1)


func _test_frontier_ui(dimensions):
	sim.new_game()
	var world = ui.world
	world.camera = Vector2(350, 250)
	world.selected_ids = [4]
	var first_tree = sim.frontier.active_trees(sim).filter(func(t): return t["deposit_id"] == 301 and sim.fog.explored_point(sim, t["pos"]))[0]
	_click_world(first_tree["pos"] + Vector2(0, -10), MOUSE_BUTTON_RIGHT)
	_check(sim.entity_by_id(4)["order"] == "gather" and sim.entity_by_id(4)["target"] == 301, "forest right-click was swallowed by land clearing")
	world.selected_ids = [7]
	_click_world(Vector2(100, 170), MOUSE_BUTTON_RIGHT)
	_check(sim.entity_by_id(7)["order"] == "move", "frontier plot swallowed military move")
	world.selected_ids = [4]
	sim.resources[0]["wood"] = 0
	ui._refresh_ui()
	_check(ui.build_barracks.disabled and ui.build_barracks.tooltip_text.contains("木材还缺70"), "disabled construction lacks exact wood deficit")
	if DisplayServer.get_name() != "headless":
		await _settle()
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://.godot_user/rts_frontier_%dx%d.png" % [dimensions.x, dimensions.y])
	var market = sim._add_entity("market", 0, Vector2(480, 350))
	world.selected_ids = [market["id"]]
	sim.resources[0]["money"] = 0
	ui._refresh_ui()
	_check(ui.trade_buttons.size() == 6, "wood buy/sell buttons missing")
	_check(ui.trade_buttons["buy_wood"].disabled and ui.trade_buttons["buy_wood"].tooltip_text.contains("资金还缺50"), "trade hover lacks exact deficit")
	await _settle()
	for button in ui.trade_buttons.values():
		_check(button.visible and button.get_global_rect().end.y <= dimensions.y, "market buttons overflow viewport")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://.godot_user/rts_market_%dx%d.png" % [dimensions.x, dimensions.y])
	sim.new_game()


func _click_world(point, button, shift = false):
	var event = InputEventMouseButton.new()
	event.shift_pressed = shift
	event.button_index = button
	event.position = ui.world.to_screen(point)
	event.pressed = true
	ui.world._gui_input(event)
	event.pressed = false
	ui.world._gui_input(event)


func _test_commands():
	sim.new_game()
	var world = ui.world
	world.select_army()
	_key(KEY_F)
	_check(world.attack_moving, "F did not arm attack-move")
	_click_world(Vector2(650, 460), MOUSE_BUTTON_LEFT)
	_check(not world.attack_moving and sim.entity_by_id(7)["order"] == "attack_move", "attack-move click failed")
	_key(KEY_X)
	_check(sim.entity_by_id(7)["order"] == "idle" and sim.entity_by_id(7)["path"].is_empty(), "X did not stop selected unit")
	_key(KEY_F)
	_click_world(Vector2(650, 460), MOUSE_BUTTON_RIGHT)
	_check(not world.attack_moving and sim.entity_by_id(7)["order"] == "idle", "right click should cancel attack cursor without moving")
	_key(KEY_F)
	_key(KEY_ESCAPE)
	_check(not world.attack_moving, "Escape did not cancel attack cursor")
	_key(KEY_PERIOD)
	_check(world.selected_ids == [4], "idle-worker shortcut did not select first worker")
	_key(KEY_PERIOD)
	_check(world.selected_ids == [5], "idle-worker shortcut did not cycle")
	sim.order_gather([4, 5, 6], 201)
	ui._refresh_ui()
	_check(ui.idle_worker_button.disabled, "idle worker count did not reflect assignments")
	_click_world(Vector2(300, 470), MOUSE_BUTTON_LEFT)
	_click_world(Vector2(200, 335), MOUSE_BUTTON_RIGHT)
	_check(sim.entity_by_id(1).get("rally_deposit", -1) == 201, "HQ right-click did not set resource rally")
	_check(ui.pause_button.focus_mode == Control.FOCUS_NONE, "HUD button can steal space shortcut")
	_key(KEY_SPACE)
	_check(sim.paused and not ui.restart_dialog.visible, "space triggered a button instead of pausing")
	_key(KEY_SPACE)
	_check(not sim.paused, "space did not resume")
	ui._ask_restart()
	await _settle()
	_key(KEY_F)
	var modal_space = InputEventKey.new()
	modal_space.keycode = KEY_SPACE
	modal_space.pressed = true
	ui._input(modal_space)
	_check(sim.paused and ui.restart_dialog.visible and world.input_blocked, "global key leaked into restart dialog")
	ui.restart_dialog.hide()
	ui._restore_pause()
	ui._show_help()
	await _settle()
	_key(KEY_F)
	_check(sim.paused and not world.attack_moving and world.input_blocked, "help dialog leaked command input")
	ui.help_dialog.hide()
	ui._restore_pause()
	_check(not sim.paused and not world.input_blocked, "closing modal did not restore simulation/input")
	world.select_workers()
	ui._begin_build("barracks")
	world.cursor_over_map = true
	sim.entity_by_id(4)["pos"] = Vector2(744, 450)
	sim.fog.refresh(sim)
	world.pointer = world.to_screen(Vector2(825, 450))
	ui._refresh_ui()
	_check(ui.objective_label.text.contains("不能建在河道"), "invalid placement reason is not visible")
	_key(KEY_ESCAPE)
	world.cursor_over_map = false


func _key(code):
	var event = InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = true
	root.push_input(event)
	event.pressed = false
	root.push_input(event)


func _test_traffic_ui(dimensions):
	sim.new_game()
	var world = ui.world
	world.selected_ids = [1]
	var hq = sim.entity_by_id(1)
	# Display fixture: the traffic suite separately verifies a genuinely obstructed exit.
	hq["queue"] = [{"kind": "worker", "remaining": 0.0}]
	hq["spawn_blocked"] = true
	ui._refresh_ui()
	await _settle()
	_check(ui.selected_description.text.contains("出口拥堵"), "blocked production has no visible reason")
	_check(ui.selected_description.get_global_rect().end.y <= dimensions.y, "blocked production details overflow viewport")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		_check(root.get_texture().get_image().save_png("res://.godot_user/rts_blocked_%dx%d.png" % [dimensions.x, dimensions.y]) == OK, "blocked UI screenshot failed")
	world.selected_ids = [4]
	var worker = sim.entity_by_id(4)
	worker["order"] = "gather"
	worker["traffic_blocked"] = true
	worker["deliveries"] = 2
	ui._refresh_ui()
	_check(ui.selected_description.text.contains("受阻绕行") and ui.selected_description.text.contains("2 批资源"), "worker traffic/productivity feedback missing")
	sim.new_game()
	sim.entities = sim.entities.filter(func(e): return not sim.is_unit(e))
	var west = []
	var east = []
	for i in range(8):
		west.append(sim._add_entity("soldier", 0, Vector2(660 + (i % 4) * 24, 296 + int(i / 4) * 24))["id"])
		east.append(sim._add_entity("soldier", 0, Vector2(930 + (i % 4) * 24, 296 + int(i / 4) * 24))["id"])
	sim.order_move(west, Vector2(1050, 320))
	sim.order_move(east, Vector2(580, 320))
	for i in range(18):
		sim.step(0.1)
	world.camera = Vector2(820, 330)
	world.zoom = 1.1
	world.selected_ids = west
	ui._refresh_ui()
	await _settle()
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		_check(root.get_texture().get_image().save_png("res://.godot_user/rts_traffic_%dx%d.png" % [dimensions.x, dimensions.y]) == OK, "traffic UI screenshot failed")
	world.zoom = 0.8
	sim.new_game()
	world.camera = Vector2(780, 480)
	world.select_workers()
	sim.order_gather(world.selected_ids, 201)


func _settle():
	for i in range(8):
		await process_frame


func _test_economic_ui(dimensions):
	sim.new_game()
	var world = ui.world
	world.camera = Vector2(780, 480)
	sim.entity_by_id(7)["pos"] = sim.districts[0]["area"].get_center()
	_click_world(Vector2(530, 380), MOUSE_BUTTON_LEFT)
	ui._refresh_ui()
	_check(world.selected_district == 0 and not ui.purchase_button.disabled, "neutral property purchase not enabled on arrival")
	ui.purchase_button.pressed.emit()
	_check(sim.districts[0]["owner"] == 0 and ui.purchase_button.text == "升级地产", "purchase UI did not switch to upgrade")
	ui.purchase_button.pressed.emit()
	_check(sim.districts[0]["level"] == 2 and ui.selected_description.text.contains("基础 37"), "upgrade button or rent breakdown failed")
	ui.purchase_button.pressed.emit()
	_check(sim.districts[0]["level"] == 3 and ui.purchase_button.disabled, "max level should disable further investment")
	sim.districts[2]["owner"] = 1
	sim.districts[2]["level"] = 2
	sim.entity_by_id(7)["pos"] = sim.districts[2]["area"].get_center()
	sim.entity_by_id(9)["pos"] = sim.districts[0]["area"].get_center()
	sim.territory.step(sim, 8)
	_click_world(world._district_label_rect(sim.districts[2]).get_center(), MOUSE_BUTTON_LEFT)
	ui._refresh_ui()
	_check(world.selected_district == 2 and ui.purchase_button.text == "敌方地产" and ui.purchase_button.disabled, "enemy district allowed purchase")
	_check(ui.selected_description.text.contains("赛伦") and ui.selected_description.text.contains("占领中"), "enemy capture feedback missing")
	_check(ui.income_label.text.contains("停产 1 处") and ui.income_label.text.contains("地产 +0"), "income summary ignored blockade")
	await _settle()
	_check(ui.selected_description.get_global_rect().end.y <= dimensions.y, "economic detail overflowed viewport")
	_check(ui.log_text.get_global_rect().end.x <= dimensions.x + 1, "economic UI widened viewport")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		_check(root.get_texture().get_image().save_png("res://.godot_user/rts_economy_%dx%d.png" % [dimensions.x, dimensions.y]) == OK, "economic screenshot failed")
	sim.territory.step(sim, 7)
	ui._refresh_ui()
	_check(sim.districts[2]["owner"] == 0 and ui.purchase_button.text == "升级地产", "capture did not switch investment ownership UI")
	ui._show_help()
	await _settle()
	_check(ui.help_dialog.size.y <= dimensions.y and ui.help_dialog.size.x <= dimensions.x, "expanded gameplay help exceeds screen: %s vs %s" % [ui.help_dialog.size, dimensions])
	ui.help_dialog.hide()
	ui._restore_pause()
	sim.new_game()
	world.select_workers()
	sim.order_gather(world.selected_ids, 201)


func _check(condition, message):
	if not condition:
		print("UI check failed: " + message)
		failures.append(message)


func _click_button(button):
	# Popup controls can live in a separate canvas during headless/render tests.
	# Emit the public button signal after the test has selected the target.
	button.pressed.emit()


func _test_defense_ui(dimensions):
	sim.new_game()
	sim.ai_clock = -10000
	sim.ai_economy_clock = -10000
	sim.set_next_attack(INF)
	var world = ui.world
	world.camera = Vector2(400, 440)
	world.selected_ids = [6]
	ui._refresh_ui()
	await _settle()
	_check(not ui.build_tower.disabled, "tower button disabled for funded worker")
	_click_button(ui.build_tower)
	_check(world.placing == "tower", "tower button did not enter placement mode")
	_click_world(Vector2(432, 352), MOUSE_BUTTON_LEFT)
	var tower_id = sim.next_id - 1
	_check(sim.entity_by_id(tower_id).get("kind") == "tower" and world.placing == "", "tower placement click failed")
	for i in range(260):
		sim.step(0.1)
	var tower = sim.entity_by_id(tower_id)
	_check(tower["complete"], "UI tower not completed by actual worker")
	tower["hp"] = 520
	_click_world(tower["pos"], MOUSE_BUTTON_LEFT)
	ui._refresh_ui()
	_check(ui.selected_description.text.contains("自动警戒") and ui.selected_description.text.contains("维修"), "tower lacks defensive stats or repair hint")
	world.selected_ids = [6]
	_click_world(tower["pos"], MOUSE_BUTTON_RIGHT)
	_check(sim.entity_by_id(6)["order"] == "repair", "right-click damaged building failed to repair")
	for i in range(25):
		sim.step(0.1)
	_check(tower["hp"] > 520, "UI repair command did not restore HP")
	sim.resources[0]["industry"] = 0
	sim.step(0.1)
	ui._refresh_ui()
	await _settle()
	_check(ui.selected_description.text.contains("工业不足"), "repair starvation lacks visible feedback")
	_check(ui.selected_description.get_global_rect().end.y <= dimensions.y, "repair feedback overflows screen")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		_check(root.get_texture().get_image().save_png("res://.godot_user/rts_repair_%dx%d.png" % [dimensions.x, dimensions.y]) == OK, "repair screenshot failed")
	_key(KEY_X)
	_check(sim.entity_by_id(6)["order"] == "idle", "X failed to stop repairs")
	world.selected_ids = [tower_id]
	ui._refresh_ui()
	await _settle()
	_check(ui.log_text.get_global_rect().end.x <= dimensions.x + 1 and ui.build_tower.get_global_rect().end.y <= dimensions.y, "defense dock overflowed viewport")
	_check(world.textures["tower"].get_image().get_used_rect().has_area(), "tower sprite is blank")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		_check(root.get_texture().get_image().save_png("res://.godot_user/rts_tower_%dx%d.png" % [dimensions.x, dimensions.y]) == OK, "tower screenshot failed")
	sim.new_game()


func _test_fog_ui(dimensions):
	sim.new_game()
	var world = ui.world
	world.camera = Vector2(1120, 460)
	ui._refresh_ui()
	await _settle()
	var hidden = sim.entity_by_id(9)
	_check(world._entity_at(hidden["pos"]).is_empty(), "hidden enemy is hit-testable")
	world.selected_ids = [7]
	world._issue_order(hidden["pos"])
	_check(sim.entity_by_id(7)["order"] == "move", "right-click fog attacked an invisible unit")
	var dark_image
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		dark_image = root.get_texture().get_image()
		_check(dark_image.save_png("res://.godot_user/rts_fog_unknown_%dx%d.png" % [dimensions.x, dimensions.y]) == OK, "unknown fog screenshot failed")
		var sample = Vector2i(world.global_position + world.to_screen(Vector2(1200, 450)))
		var pixel = dark_image.get_pixelv(sample)
		_check(pixel.r < 0.15 and pixel.g < 0.15 and pixel.b < 0.15, "unexplored terrain not obscured")
		var mini_point = Vector2i(world.global_position + world._minimap_rect().position + hidden["pos"] / sim.world_size() * world._minimap_rect().size)
		var mini_pixel = dark_image.get_pixelv(mini_point)
		_check(not (mini_pixel.r > 0.7 and mini_pixel.g < 0.65), "minimap leaked hidden enemy marker")
		sim.order_move([9], Vector2(1200, 450), 1)
		await _settle()
		await RenderingServer.frame_post_draw
		var private_order = root.get_texture().get_image()
		var private_changes = 0
		for y in range(sample.y - 25, sample.y + 26):
			for x in range(sample.x - 25, sample.x + 26):
				if private_order.get_pixel(x, y) != dark_image.get_pixel(x, y):
					private_changes += 1
		_check(private_changes == 0, "enemy command marker revealed a hidden destination")
	sim.entity_by_id(7)["pos"] = Vector2(1110, 460)
	sim.order_stop([7])
	sim.fog.refresh(sim)
	ui._refresh_ui()
	await _settle()
	_check(world._entity_at(hidden["pos"]).get("id") == 9, "scouted enemy not selectable")
	_click_world(hidden["pos"], MOUSE_BUTTON_LEFT)
	_check(world.selected_ids == [9], "visible enemy click failed")
	sim.train(2, "worker", 1)
	world.selected_ids = [2]
	ui._refresh_ui()
	_check(not ui.selected_description.text.contains("训练队列"), "enemy production queue leaked into selection panel")
	world.selected_ids = [9]
	ui._refresh_ui()
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var revealed = root.get_texture().get_image()
		_check(revealed.save_png("res://.godot_user/rts_fog_visible_%dx%d.png" % [dimensions.x, dimensions.y]) == OK, "revealed screenshot failed")
		var changed = 0
		var bounds = Rect2i(world.get_global_rect())
		for y in range(bounds.position.y, bounds.end.y, 8):
			for x in range(bounds.position.x, bounds.end.x, 8):
				if revealed.get_pixel(x, y) != dark_image.get_pixel(x, y):
					changed += 1
		_check(changed > 100, "scouting did not visibly reveal the world")
	sim.entity_by_id(7)["pos"] = Vector2(410, 410)
	sim.fog.refresh(sim)
	world._process(0)
	ui._refresh_ui()
	await _settle()
	_check(not world.selected_ids.has(9) and world._entity_at(hidden["pos"]).is_empty(), "lost enemy selection persisted")
	_check(sim.fog.buildings[0].has(2), "explored HQ silhouette not remembered")
	world.selected_district = 2
	ui._refresh_ui()
	_check(ui.selected_description.text.contains("当前无视野") and not ui.selected_description.text.contains("每 10 秒实收"), "unseen district leaked live operating data")
	if DisplayServer.get_name() != "headless":
		await _settle()
		await RenderingServer.frame_post_draw
		_check(root.get_texture().get_image().save_png("res://.godot_user/rts_fog_memory_%dx%d.png" % [dimensions.x, dimensions.y]) == OK, "remembered fog screenshot failed")
	sim.new_game()


func _test_practice_ui(dimensions):
	sim.new_game()
	ui._ask_restart()
	await _settle()
	var resources = sim.resources.duplicate(true)
	ui.mode_selector.select(0)
	ui._refresh_mode_description()
	_check(sim.match_mode == "standard" and sim.resources == resources, "previewing mode changed current match")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		_check(root.get_texture().get_image().save_png("res://.godot_user/rts_modes_%dx%d.png" % [dimensions.x, dimensions.y]) == OK, "mode screenshot failed")
	_check(ui.restart_dialog.size.x <= dimensions.x and ui.restart_dialog.size.y <= dimensions.y, "mode picker exceeds viewport")
	_click_button(ui.restart_dialog.get_ok_button())
	await _settle()
	_check(sim.match_mode == "practice" and not sim.paused and sim.practice["step"] == 0, "practice confirmation failed")
	_check(ui.objective_label.text.contains("练习 1 / 9") and ui.clock_label.text.contains("新手练习"), "practice mode/progress missing")
	_click_button(ui.objective_button)
	_check(ui.world.selected_ids.size() == 1 and sim.entity_by_id(ui.world.selected_ids[0])["kind"] == "worker", "practice locator did not select one worker")
	_check(sim.entity_by_id(ui.world.selected_ids[0])["order"] == "idle", "practice locator issued an unwanted order")
	_check(ui.log_text.get_global_rect().end.x <= dimensions.x + 1 and ui.world.size.y >= 160, "practice dock overlaps map")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		_check(root.get_texture().get_image().save_png("res://.godot_user/rts_practice_%dx%d.png" % [dimensions.x, dimensions.y]) == OK, "practice screenshot failed")
	sim.practice["step"] = 5
	ui._refresh_ui()
	await _settle()
	_check(ui.objective_button.text == "开始演练", "practice wave lacked consent button")
	_click_button(ui.objective_button)
	_check(sim.practice["wave_started"], "practice wave button failed")
	ui._refresh_ui()
	_check(ui.objective_button.text == "回到防线", "practice wave button did not update")
	sim.save_game()
	ui._ask_restart()
	await _settle()
	ui.mode_selector.select(1)
	_click_button(ui.restart_dialog.get_cancel_button())
	await _settle()
	_check(sim.match_mode == "practice" and not sim.paused and not ui.world.input_blocked, "cancel lost current mode/pause state")
	ui._ask_restart()
	ui._load_from_picker("load")
	_check(sim.match_mode == "practice" and sim.practice["wave_started"] and sim.paused and not ui.restart_dialog.visible and not ui.world.input_blocked, "picker load failed mode/wave/pause restoration")
	sim.new_game()


func _test_nations_ui(dimensions):
	sim.new_game()
	ui._refresh_ui()
	_check(ui.income_label.text.contains("基础 +14") and ui.clock_label.text.contains("诺维亚"), "novia income label or clock nation missing")
	_check(ui.train_special.text.contains("雇佣兵"), "novia signature button label missing")
	ui._ask_restart()
	await _settle()
	ui.nation_selector.select(1)
	ui._refresh_mode_description()
	_check(ui.mode_description.text.contains("阿斯特拉") and ui.mode_description.text.contains("诺维亚"), "nation description lacked traits or opponent")
	_click_button(ui.restart_dialog.get_ok_button())
	await _settle()
	_check(sim.nations == ["astra", "novia"] and ui.clock_label.text.contains("阿斯特拉"), "nation pick failed to start astra match")
	_check(ui.income_label.text.contains("基础 +12"), "astra income label kept novia income")
	_check(ui.train_special.text.contains("重装卫士"), "astra signature button label missing")
	sim.new_game()


func _test_tech_ui(dimensions):
	sim.new_game()
	ui._refresh_ui()
	_click_button(ui.research_button)
	await _settle()
	_check(ui.research_dialog.visible and ui.research_status.text.contains("选择一项"), "research dialog did not open")
	_check(ui.research_buttons["logistics"].disabled and not ui.research_buttons["cartography"].disabled, "research panel tier gating wrong")
	sim.entity_by_id(1)["tier"] = 2
	ui._refresh_research_dialog()
	_check(not ui.research_buttons["logistics"].disabled, "tier two did not unlock research button")
	_click_button(ui.research_buttons["logistics"])
	await _settle()
	_check(sim.researching[0] == "logistics" and ui.research_status.text.contains("正在研发"), "research pick failed in panel")
	_check(ui.research_buttons["logistics"].disabled and ui.research_buttons["masonry"].disabled, "concurrent research not blocked in panel")
	for i in range(210):
		sim.step(0.1)
	ui._refresh_research_dialog()
	_check(sim.techs[0].has("logistics") and ui.research_buttons["logistics"].text.contains("已研发"), "research did not finish in panel")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		_check(root.get_texture().get_image().save_png("res://.godot_user/rts_tech_%dx%d.png" % [dimensions.x, dimensions.y]) == OK, "tech screenshot failed")
	_click_button(ui.research_close)
	await _settle()
	_check(not ui.world.input_blocked, "research dialog did not release map input")
	sim.new_game()


func _test_siege_ui(dimensions):
	sim.new_game()
	sim.ai_clock = -10000
	sim.ai_economy_clock = -10000
	sim.set_next_attack(INF)
	sim.entity_by_id(1)["tier"] = 2
	var world = ui.world
	world.camera = Vector2(500, 470)
	var b = sim._add_entity("barracks", 0, Vector2(430, 520))
	sim.rebuild_navigation()
	world.selected_ids = [b["id"]]
	ui._refresh_ui()
	await _settle()
	_check(ui.train_siege.visible and not ui.train_siege.disabled and not ui.develop_button.visible, "unlocked siege button not usable")
	_check(ui.train_siege.get_global_rect().end.y <= dimensions.y, "siege button exceeds viewport")
	_click_button(ui.train_siege)
	_check(b["queue"].size() == 1 and b["queue"][0]["kind"] == "siege", "siege UI click did not enqueue")
	for i in range(170):
		sim.step(0.1)
	var matching = sim.entities.filter(func(e): return e["kind"] == "siege")
	if matching.is_empty():
		_check(false, "siege UI production failed")
		return
	var siege = matching[0]
	world.select_army()
	_check(world.selected_ids.has(siege["id"]), "all-army selection omitted siege")
	siege["pos"] = Vector2(420, 820)
	var tower = sim._add_entity("tower", 1, Vector2(680, 820))
	sim.rebuild_navigation()
	world.camera = Vector2(550, 820)
	world.selected_ids = [siege["id"]]
	ui._refresh_ui()
	await _settle()
	_click_world(tower["pos"], MOUSE_BUTTON_RIGHT)
	_check(siege["target"] == tower["id"], "siege right-click tower failed")
	sim.step(0.1)
	ui._refresh_ui()
	await _settle()
	_check(tower["hp"] == 528 and siege["hp"] == 90, "UI siege shot did not use stand-off damage")
	_check(ui.selected_title.text.contains("投石车") and ui.selected_description.text.contains("对建筑"), "siege lacks identity/role")
	_check(world.textures["siege"].get_image().get_used_rect().has_area(), "siege sprite is blank")
	_check(ui.selected_description.get_global_rect().end.y <= dimensions.y and ui.log_text.get_global_rect().end.x <= dimensions.x + 1, "siege dock overflows")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		_check(root.get_texture().get_image().save_png("res://.godot_user/rts_siege_%dx%d.png" % [dimensions.x, dimensions.y]) == OK, "siege screenshot failed")
	_key(KEY_X)
	_check(siege["order"] == "idle", "siege UI stop failed")
	_key(KEY_F)
	_click_world(Vector2(440, 780), MOUSE_BUTTON_LEFT)
	_check(siege["order"] == "attack_move", "siege UI attack move failed")
	ui._show_help()
	await _settle()
	_check(ui.help_dialog.size.y <= dimensions.y and ui.help_dialog.size.x <= dimensions.x, "siege help exceeds viewport: %s vs %s" % [ui.help_dialog.size, dimensions])
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		_check(root.get_texture().get_image().save_png("res://.godot_user/rts_help_%dx%d.png" % [dimensions.x, dimensions.y]) == OK, "help screenshot failed")
	ui.help_dialog.hide()
	ui._restore_pause()
	sim.new_game()


func _test_roster_ui(dimensions):
	sim.new_game()
	sim.ai_clock = -10000
	sim.ai_economy_clock = -10000
	sim.set_next_attack(INF)
	var world = ui.world
	world.camera = Vector2(500, 470)
	var b = sim._add_entity("barracks", 0, Vector2(430, 520))
	sim.rebuild_navigation()
	world.selected_ids = [b["id"]]
	ui._refresh_ui()
	_check(ui.train_archer.disabled and ui.train_cavalry.disabled and ui.train_archer.tooltip_text.contains("二级"), "locked roster lacked visible prerequisite")
	_check(ui.train_siege.visible and ui.train_siege.disabled and ui.train_siege.tooltip_text.contains("二级") and not ui.develop_button.visible, "siege slot/prerequisite missing for barracks")
	_click_world(Vector2(300, 470), MOUSE_BUTTON_LEFT)
	ui._refresh_ui()
	await _settle()
	_check(not ui.develop_button.disabled, "HQ development button remained disabled")
	_click_button(ui.develop_button)
	ui._refresh_ui()
	_check(sim.entity_by_id(1).has("development_remaining") and ui.train_worker.disabled, "development button did not lock worker production")
	_check(ui.selected_description.text.contains("扩建剩余"), "HQ development progress not displayed")
	for i in range(260):
		sim.step(0.1)
	ui._refresh_ui()
	_check(ui.resource_label.text.contains("总部 2 级") and ui.develop_button.disabled, "completed HQ tier not displayed")
	_click_world(b["pos"], MOUSE_BUTTON_LEFT)
	sim.set_rally(b["id"], Vector2(600, 470))
	ui._refresh_ui()
	await _settle()
	_check(not ui.train_archer.disabled and not ui.train_cavalry.disabled, "unlocked roster buttons disabled")
	_click_button(ui.train_archer)
	_click_button(ui.train_cavalry)
	_check(b["queue"].size() == 2, "new training buttons did not enqueue both kinds")
	for i in range(250):
		sim.step(0.1)
	world.select_army()
	_check(world.selected_ids.size() == 4, "select-all army omitted new kinds")
	_key(KEY_F)
	_click_world(Vector2(650, 470), MOUSE_BUTTON_LEFT)
	var roster = sim.entities.filter(func(e): return e["team"] == 0 and e["kind"] in ["archer", "cavalry"])
	_check(roster.all(func(e): return e["order"] == "attack_move"), "UI attack move omitted new kinds")
	_key(KEY_X)
	for kind in ["archer", "cavalry"]:
		var matching = roster.filter(func(e): return e["kind"] == kind)
		if matching.is_empty():
			_check(false, "new unit failed UI production")
			continue
		world.selected_ids = [matching[0]["id"]]
		ui._refresh_ui()
		await _settle()
		_check(not ui.attack_move_button.disabled and ui.selected_description.text.contains("射程"), "new unit lacks commands or combat stats")
		_check(world.textures[kind].get_image().get_used_rect().has_area(), "new sprite is blank")
		_check(ui.log_text.get_global_rect().end.x <= dimensions.x + 1 and ui.develop_button.get_global_rect().end.y <= dimensions.y, "expanded roster dock overflows")
		_check(ui.selected_description.get_global_rect().end.y <= dimensions.y, "unit description overflows")
		if DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			_check(root.get_texture().get_image().save_png("res://.godot_user/rts_%s_%dx%d.png" % [kind, dimensions.x, dimensions.y]) == OK, "roster screenshot failed")
	sim.new_game()


func _test_agriculture_ui(dimensions):
	sim.new_game(14, "practice")
	var world = ui.world
	world.camera = Vector2(510, 480)
	world.selected_ids = [4]
	sim.entity_by_id(4)["pos"] = Vector2(620, 480)
	sim.fog.refresh(sim)
	ui._refresh_ui()
	await _settle()
	_check(not ui.clear_land_button.visible and ui.farm_button.visible and ui.repair_button.visible, "obsolete territorial clearing or missing worker commands")
	for button in [ui.farm_button, ui.repair_button]:
		_check(button.get_global_rect().end.x <= dimensions.x and button.get_global_rect().end.y <= dimensions.y, "worker command outside viewport")
	_click_button(ui.farm_button)
	_check(world.placing == "farm", "farm button failed to arm placement")
	_key(KEY_ESCAPE)
	_check(world.placing == "", "escape did not cancel farm mode")
	_click_button(ui.farm_button)
	_click_world(Vector2(640, 480), MOUSE_BUTTON_RIGHT)
	_check(world.placing == "" and sim.entity_by_id(4)["order"] == "idle", "right cancel issued an unintended command")
	_click_button(ui.farm_button)
	_click_world(Vector2(641.25, 481.5), MOUSE_BUTTON_LEFT)
	var plot = sim.land_plot_by_id(sim.frontier_plot_at(Vector2(641.25, 481.5)))
	_check(not plot.is_empty() and plot["area"].get_center().distance_to(Vector2(641.25, 481.5)) < 0.1, "free farm placement snapped or failed")
	for i in range(280):
		sim.step(0.1)
	var field = sim.deposit_by_id(plot.get("deposit_id", -1))
	_check(not field.is_empty(), "farm placement failed")
	if field.is_empty():
		return
	world.reset_selection()
	world.selected_deposit = field["id"]
	ui._refresh_ui()
	await _settle()
	_check(ui.selected_description.text.contains("生长") or ui.selected_description.text.contains("收获"), "selected crop lacks agricultural phase")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://.godot_user/rts_agriculture_%dx%d.png" % [dimensions.x, dimensions.y])
	world.selected_deposit = -1
	world.selected_ids = [4]
	sim.resources[0]["wood"] = 0
	ui._refresh_ui()
	await _settle()
	_check(ui.build_barracks.disabled, "missing wood did not disable construction")
	if DisplayServer.get_name() != "headless":
		var motion = InputEventMouseMotion.new()
		motion.position = ui.build_barracks.get_global_rect().get_center()
		motion.global_position = motion.position
		root.push_input(motion)
		await create_timer(1.1).timeout
		var tooltip_found = false
		for label in root.find_children("*", "Label", true, false):
			if label.text.contains("木材还缺70") and label.is_visible_in_tree():
				tooltip_found = true
		_check(tooltip_found, "actual disabled-button hover did not display exact wood deficit")
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://.godot_user/rts_shortage_%dx%d.png" % [dimensions.x, dimensions.y])
	sim.new_game()
func _test_logistics_ui(dimensions):
	sim.new_game(14, "practice")
	var world = ui.world
	world.camera = Vector2(450, 520)
	world.selected_ids = [4]
	ui._refresh_ui()
	await _settle()
	_check(ui.build_warehouse.visible and not ui.build_warehouse.disabled, "warehouse construction button missing")
	_check(ui.return_cargo_button.disabled and ui.return_cargo_button.tooltip_text.contains("未携带资源"), "empty worker delivery lacks disabled explanation")
	for button in [ui.build_warehouse, ui.return_cargo_button, ui.farm_button]:
		_check(button.get_global_rect().end.x <= dimensions.x and button.get_global_rect().end.y <= dimensions.y, "logistics command overflows viewport")
	_click_button(ui.build_warehouse)
	_check(world.placing == "warehouse", "warehouse button failed to arm placement")
	_click_world(Vector2(432, 528), MOUSE_BUTTON_LEFT)
	var stores = sim.entities.filter(func(e): return e["kind"] == "warehouse" and e["team"] == 0)
	if not _check_logistics_store(stores):
		return
	var store = stores[0]
	for i in range(180):
		sim.step(0.1)
	_check(store["complete"], "UI warehouse construction failed")
	world.selected_ids = [4]
	var worker = sim.entity_by_id(4)
	worker["cargo"] = 12
	worker["cargo_kind"] = "food"
	sim.order_gather([4], 201)
	ui._refresh_ui()
	await _settle()
	_check(not ui.return_cargo_button.disabled and ui.selected_description.text.contains("资源仓库"), "loaded worker lacks delivery command/destination")
	_check(ui.selected_description.get_visible_line_count() >= 3 and ui.selected_description.size.y >= 50, "unit details collapsed and hid cargo/destination")
	_click_button(ui.return_cargo_button)
	_check(worker["order"] == "deliver", "delivery button did not change worker order")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://.godot_user/rts_logistics_%dx%d.png" % [dimensions.x, dimensions.y])
	sim.step(0.1)
	_check(store.get("received_batches", 0) == 1 and worker["order"] == "gather", "UI delivery failed to credit and resume")
	_click_world(store["pos"], MOUSE_BUTTON_LEFT)
	ui._refresh_ui()
	_check(ui.selected_description.text.contains("已接收运货 1 次"), "warehouse selection lacks received count")
	worker["pos"] = Vector2(640, 480)
	worker["cargo"] = 9
	worker["cargo_kind"] = "wood"
	store["hp"] -= 20
	world.selected_ids = [4, 5]
	_click_world(store["pos"], MOUSE_BUTTON_RIGHT)
	_check(worker["order"] == "repair" and worker["cargo"] == 9 and sim.entity_by_id(5)["order"] == "repair", "damaged building did not prioritize repairs for carrying and empty workers")
	world.selected_ids = [4]
	sim.resources[0]["wood"] = 0
	ui._refresh_ui()
	await _settle()
	_check(ui.build_warehouse.disabled and ui.build_warehouse.tooltip_text.contains("木材还缺60"), "warehouse shortage tooltip not exact")
	if DisplayServer.get_name() != "headless":
		var motion = InputEventMouseMotion.new()
		motion.position = ui.build_warehouse.get_global_rect().get_center()
		motion.global_position = motion.position
		root.push_input(motion)
		await create_timer(1.1).timeout
		_check(root.find_children("*", "Label", true, false).any(func(label): return label.is_visible_in_tree() and label.text.contains("木材还缺60")), "actual disabled warehouse hover missing")
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://.godot_user/rts_warehouse_shortage_%dx%d.png" % [dimensions.x, dimensions.y])
	sim.new_game()

func _check_logistics_store(stores):
	_check(stores.size() == 1, "UI placement did not create warehouse")
	return stores.size() == 1

func _test_freebuild_ui(dimensions):
	sim.new_game(14, "practice")
	var world = ui.world
	world.camera = Vector2(460, 490)
	world.selected_ids = [4]
	ui._refresh_ui()
	await _settle()
	_click_button(ui.build_warehouse)
	var position = Vector2(430.25, 520.5)
	_click_world(position, MOUSE_BUTTON_LEFT)
	var stores = sim.entities.filter(func(e): return e["kind"] == "warehouse" and e["team"] == 0)
	if not _check_logistics_store(stores): return
	var building = stores[0]
	_check(building["pos"].distance_to(position) < 0.1, "mouse building placement still snaps to a grid")
	for i in range(180): sim.step(0.1)
	building["hp"] -= 100
	var worker = sim.entity_by_id(4)
	worker["cargo"] = 13
	worker["cargo_kind"] = "wood"
	world.selected_ids = [4]
	ui._refresh_ui()
	await _settle()
	_key(KEY_R)
	_check(world.placing == "repair", "R did not enter repair target mode")
	_click_world(Vector2(610, 520), MOUSE_BUTTON_LEFT)
	_check(world.placing == "repair" and worker["cargo"] == 13, "invalid repair target changed order or cargo")
	_key(KEY_ESCAPE)
	_check(world.placing == "", "Esc did not cancel repair mode")
	_click_button(ui.repair_button)
	_click_world(building["pos"], MOUSE_BUTTON_LEFT)
	_check(worker["order"] == "repair" and world.placing == "" and worker["cargo"] == 13, "repair button failed to dispatch carrying worker")
	for i in range(12): sim.step(0.1)
	ui._refresh_ui()
	await _settle()
	_check(ui.selected_description.text.contains("维修") and ui.selected_description.get_visible_line_count() >= 3, "repair status not visible")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://.godot_user/rts_freebuild_repair_%dx%d.png" % [dimensions.x, dimensions.y])
	_click_world(building["pos"], MOUSE_BUTTON_LEFT)
	ui._refresh_ui()
	_check(ui.selected_description.text.contains("维修中"), "building lacks assigned repairer count")
	for i in range(150): sim.step(0.1)
	_check(building["hp"] == sim.config["buildings"]["warehouse"]["hp"] and worker["order"] == "idle" and worker["cargo"] == 13, "UI repair failed to complete without losing cargo")
	world.selected_ids = [4]
	ui._refresh_ui()
	await _settle()
	_click_button(ui.return_cargo_button)
	sim.step(0.1)
	_check(worker["cargo"] == 0, "manual delivery failed after a repair")
	sim.new_game()

func _test_worker_tasks_ui(dimensions):
	sim.new_game(14, "practice")
	var world = ui.world
	world.camera = Vector2(450, 490)
	world.zoom = 0.8
	sim.land_plots.clear()
	for district in sim.districts: district["owner"] = 0
	sim.deposits.clear()
	sim.entities = sim.entities.filter(func(e): return not sim.is_unit(e) or e["id"] == 4)
	var worker = sim.entity_by_id(4)
	worker["pos"] = Vector2(360, 600)
	sim.order_stop([4])
	sim._add_entity("worker", 0, Vector2(700, 650))
	sim._add_entity("cavalry", 0, Vector2(700, 450))
	sim._add_entity("cavalry", 0, Vector2(550, 800))
	sim.rebuild_navigation()
	sim.fog.refresh(sim)
	sim.resources[0] = {"money": 5000, "industry": 5000, "food": 5000, "wood": 5000}
	world.selected_ids = [4]
	ui._refresh_ui()
	await _settle()
	_click_button(ui.build_warehouse)
	_click_world(Vector2(430, 520), MOUSE_BUTTON_LEFT)
	var store = sim.entities.filter(func(e): return e["kind"] == "warehouse" and e["team"] == 0)
	if not _check_logistics_store(store): return
	var first = store[0]["id"]
	_click_button(ui.build_barracks)
	_click_world(Vector2(580, 540), MOUSE_BUTTON_LEFT, true)
	_check(worker["order"] == "build" and worker["target"] == first and worker.get("task_queue", []).size() == 1, "Shift placement replaced the current construction")
	_check(world.placing == "barracks", "Shift construction failed to keep placement mode")
	_key(KEY_ESCAPE)
	var hq = sim._hq(0)
	hq["hp"] -= 40
	_key(KEY_R)
	_click_world(hq["pos"], MOUSE_BUTTON_LEFT, true)
	_check(world.placing == "repair" and worker.get("task_queue", []).size() == 2, "Shift repair was not queued")
	_key(KEY_ESCAPE)
	_click_button(ui.farm_button)
	_click_world(Vector2(620, 710), MOUSE_BUTTON_LEFT, true)
	_check(world.placing == "farm" and worker.get("task_queue", []).size() == 3, "Shift farm placement was not queued")
	_key(KEY_ESCAPE)
	var moves = [Vector2(400, 720), Vector2(440, 720), Vector2(480, 720), Vector2(520, 720), Vector2(560, 720)]
	for point in moves: _click_world(point, MOUSE_BUTTON_RIGHT, true)
	_check(worker.get("task_queue", []).size() == 8, "Shift right-click failed to append worker moves")
	ui._refresh_ui()
	await _settle()
	_check(ui.task_panel.visible and ui.task_label.text.contains("后续任务 8 / 8"), "worker task count missing")
	_check(ui.task_label.text.contains("维修") and ui.task_label.text.contains("开垦农田"), "task order lacks readable work names")
	_check(ui.task_label.tooltip_text.contains("8."), "task tooltip does not contain all eight pending jobs")
	var panel_rect = ui.task_panel.get_global_rect()
	_check(panel_rect.position.y >= ui.objective_label.get_global_rect().end.y, "task panel overlaps the objective bar")
	_check(panel_rect.end.x <= dimensions.x and panel_rect.end.y <= dimensions.y, "task panel outside viewport")
	_check(not panel_rect.intersects(ui.selected_description.get_global_rect()), "task panel overlaps the bottom dock")
	_check(not panel_rect.intersects(world._minimap_rect()), "task panel overlaps the minimap")
	_check(ui.task_label.get_visible_line_count() >= 6, "task panel text clipped")
	var before = sim.resources[0].duplicate()
	var building_count = sim.entities.size()
	_click_button(ui.build_market)
	_click_world(Vector2(460, 710), MOUSE_BUTTON_LEFT, true)
	_check(sim.entities.size() == building_count and sim.resources[0] == before, "queue-full UI placement charged or created a site")
	_key(KEY_ESCAPE)
	ui._refresh_ui()
	await _settle()
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		_check(root.get_texture().get_image().save_png("res://.godot_user/rts_worker_tasks_%dx%d.png" % [dimensions.x, dimensions.y]) == OK, "worker task screenshot failed")
	_click_button(ui.clear_tasks_button)
	_check(worker.get("task_queue", []).is_empty() and worker["order"] == "build" and worker["target"] == first, "clear-pending button interrupted the current job")
	_check(sim.entity_by_id(first).get("complete", true) == false, "clearing tasks destroyed paid construction")
	_click_world(Vector2(420, 740), MOUSE_BUTTON_RIGHT, true)
	_check(worker.get("task_queue", []).size() == 1, "queue did not accept after clearing")
	sim.paused = true
	_click_world(Vector2(450, 740), MOUSE_BUTTON_RIGHT, true)
	_check(worker.get("task_queue", []).size() == 1, "paused input changed task queue")
	sim.paused = false
	ui._refresh_ui()
	_key(KEY_X)
	_check(worker["order"] == "idle" and worker.get("task_queue", []).is_empty(), "X did not stop current and pending tasks")
	_check(not ui.help_dialog.dialog_text.contains("\\n"), "worker help contains literal backslash-n")
	world.selected_ids = [hq["id"]]
	ui._refresh_ui()
	_check(not ui.task_panel.visible, "worker task panel remained on building selection")
	sim.new_game()

func _test_forestry_ui(dimensions):
	sim.new_game(14, "practice")
	var world = ui.world
	world.reset_selection()
	world.camera = Vector2(260, 280)
	world.zoom = 1.0
	var worker = sim.entity_by_id(4)
	worker["pos"] = Vector2(260, 270)
	sim.traffic.restore_standing_positions(sim)
	sim.fog.refresh(sim)
	ui._refresh_ui()
	await _settle()
	var trees = sim.forestry.active_trees(sim).filter(func(t): return t["deposit_id"] == 301 and sim.fog.sees_point(sim, t["pos"]))
	var point = trees[0]["pos"] + Vector2(0, -10)
	var hit = world._tree_at(point)
	if not _check_tree_hit(hit): return
	_click_world(point, MOUSE_BUTTON_LEFT)
	ui._refresh_ui()
	await _settle()
	_check(world.selected_tree == hit["index"] and world.selected_deposit == 301, "left-click lost specific tree identity")
	_check(ui.selected_description.text.contains("林区") and ui.selected_description.text.contains(str(hit["amount"])), "tree details omit remaining wood")
	world.selected_ids = [4]
	_click_world(point, MOUSE_BUTTON_RIGHT)
	_check(worker["order"] == "gather" and worker["target"] == 301 and worker.get("tree_index", -1) == hit["index"], "right-click did not target the rendered tree")
	var next_point = trees[-1]["pos"] + Vector2(0, -10)
	var next_hit = world._tree_at(next_point)
	_click_world(next_point, MOUSE_BUTTON_RIGHT, true)
	_check(worker["task_queue"].size() == 1 and worker["task_queue"][0].get("tree_index", -1) == next_hit["index"] and worker["tree_index"] == hit["index"], "Shift tree click replaced current target or lost queued tree index")
	var hq = sim._hq(0)
	world.selected_ids = [hq["id"]]
	_click_world(point, MOUSE_BUTTON_RIGHT)
	_check(hq.get("rally_deposit", -1) == 301 and hq.get("rally_tree", -1) == hit["index"], "HQ tree click did not set a lumberjack rally")
	_check(sim.save_game() and sim.load_game(), "UI tree queue save failed")
	hq = sim._hq(0)
	_check(hq.get("rally_tree", -1) == hit["index"], "load lost lumberjack rally tree")
	sim.paused = false
	var recruit = sim._add_entity("worker", 0, Vector2(400, 500))
	sim._apply_rally(hq, recruit)
	_check(recruit["order"] == "gather" and recruit.get("tree_index", -1) == hit["index"], "new lumberjack ignored tree rally")
	worker = sim.entity_by_id(4)
	_check(worker["task_queue"].size() == 1 and worker["task_queue"][0].get("tree_index", -1) == next_hit["index"], "loading lost Shift tree target")
	sim.paused = false
	var working = false
	for i in range(300):
		sim.step(0.1)
		if worker["harvest"] > 0.2 and not worker["returning"]:
			working = true
			break
	_check(working, "clicked tree never reached logging state")
	world.selected_ids = [4]
	ui._refresh_ui()
	await _settle()
	_check(ui.selected_description.text.contains("树木") and ui.selected_description.get_visible_line_count() >= 3, "worker tree status is missing or clipped")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		_check(root.get_texture().get_image().save_png("res://.godot_user/rts_forestry_%dx%d.png" % [dimensions.x, dimensions.y]) == OK, "forestry screenshot failed")
	sim.new_game()

func _check_tree_hit(hit):
	_check(not hit.is_empty(), "rendered tree cannot be clicked")
	return not hit.is_empty()
