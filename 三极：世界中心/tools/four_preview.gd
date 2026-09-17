extends SceneTree

func _initialize():
	call_deferred("_run")

func _run():
	var ui = load("res://scenes/rts/World.tscn").instantiate()
	root.add_child(ui)
	var sim = ui.sim
	sim.set_process(false)
	root.size = Vector2i(1280, 720)
	await process_frame
	await process_frame
	sim.new_game(14, "standard", "novia", 3)
	ui.restart_dialog.hide()
	ui.world.input_blocked = false
	ui.world.camera = Vector2(800, 480)
	ui.world.zoom = 0.62
	for i in range(300):
		sim.step(0.1)
	ui._refresh_ui()
	await process_frame
	await RenderingServer.frame_post_draw
	var shot = root.get_texture().get_image()
	shot.save_png("res://.godot_user/rts_four_preview.png")
	print("preview saved, teams: %d, nations: %s" % [sim.team_count, sim.nations])
	quit(0)
