extends SceneTree
var ui
var sim
var failures = []
func _initialize(): call_deferred("_run")
func _check(value, message):
	if not value: failures.append(message)
func _settle():
	for i in range(10): await process_frame
func _click(point, button = MOUSE_BUTTON_LEFT):
	var event = InputEventMouseButton.new()
	event.button_index = button
	event.position = point
	event.pressed = true
	ui.world._gui_input(event)
	event.pressed = false
	ui.world._gui_input(event)
func _run():
	ui = load("res://scenes/rts/World.tscn").instantiate()
	root.add_child(ui)
	sim = ui.sim
	sim.set_process(false)
	await _settle()
	_check(ui.map_selector.selected == 0, "new map is not default")
	_check(ui.restart_dialog.get_ok_button().is_visible_in_tree(), "start button hidden")
	ui.restart_dialog.get_ok_button().pressed.emit()
	await _settle()
	_check(sim.terrain_map.map_id == "highlands" and sim.world_size() == Vector2(6400,3840), "picker did not create highlands")
	_check(sim.fog.GRID == Vector2i(200,120), "UI fog does not cover new map")
	var world = ui.world
	for dimensions in [Vector2i(1280,720), Vector2i(1024,768)]:
		root.content_scale_size = Vector2i.ZERO
		root.size = dimensions
		world.zoom = 0.8
		world.camera = sim._hq(0)["pos"]
		world.selected_ids = [4]
		ui._refresh_ui()
		await _settle()
		_check(ui.selected_description.get_global_rect().end.y <= dimensions.y, "dock exceeds window")
		var click_position = sim.entity_by_id(4)["pos"]
		_click(world.to_screen(click_position))
		_check(world.selected_ids.has(4), "terrain artwork shifted unit selection")
		var before = Time.get_ticks_usec()
		for i in range(45): await process_frame
		var frame_ms = (Time.get_ticks_usec() - before) / 1000.0 / 45
		print("Highlands render %dx%d: %.2f ms/frame (includes VSync)" % [dimensions.x,dimensions.y,frame_ms])
		if DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			_check(root.get_texture().get_image().save_png("res://.godot_user/highlands_base_%dx%d.png" % [dimensions.x,dimensions.y]) == OK, "base screenshot failed")
		var area = world._minimap_rect()
		_click(area.position + area.size * Vector2(0.96,0.95))
		_check(world.camera.x > 5400 and world.camera.y > 3000, "minimap cannot reach far southeast")
		_check(Rect2(Vector2.ZERO,sim.world_size()).encloses(Rect2(world.camera-world.size/world.zoom/2, world.size/world.zoom)), "camera exposes outside-map ground")
		# Inspection screenshot only: reveal terrain so landform rendering can be reviewed.
		sim.fog.explored[0].fill(1)
		sim.fog.visible[0].fill(1)
		sim.fog.revision += 1
		world.camera = Vector2(3100,1850)
		world.zoom = 0.55
		world.reset_selection()
		ui._refresh_ui()
		await _settle()
		if DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			_check(root.get_texture().get_image().save_png("res://.godot_user/highlands_landscape_%dx%d.png" % [dimensions.x,dimensions.y]) == OK, "landscape screenshot failed")
		world.camera = Vector2(1550,1030)
		world.zoom = 0.85
		await _settle()
		if DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("res://.godot_user/highlands_hills_%dx%d.png" % [dimensions.x,dimensions.y])
		sim.fog.reset(sim)
	# Switching old/new maps must recreate differently sized GPU fog textures.
	sim.new_game()
	world.camera = Vector2(400,470)
	await _settle()
	_check(world.fog_texture.get_width() == 75, "classic fog texture size not restored")
	sim.new_game(14,"practice","novia",1,"","highlands")
	world.camera = sim._hq(0)["pos"]
	await _settle()
	_check(world.fog_texture.get_width() == 200, "large fog texture not recreated")
	ui._ask_restart()
	await _settle()
	_check(ui.map_selector.selected == 0, "new-match dialog forgot map selection")
	ui._restore_pause()
	ui.restart_dialog.hide()
	for player in ui.audio.players: player.stop()
	await create_timer(0.25).timeout
	for message in failures: push_error(message)
	print("RTS highlands UI: %d failures" % failures.size())
	quit(0 if failures.is_empty() else 1)
