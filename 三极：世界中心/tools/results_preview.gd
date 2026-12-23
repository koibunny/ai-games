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
    ui.restart_dialog.hide()
    ui.world.input_blocked = false
    sim.new_game(14, "standard", "novia", 1)
    for i in range(400):
        sim.step(0.1)
    sim.stats["kills"] = 14
    sim.stats["losses"] = 3
    sim.stats["purchased"] = 2
    sim.stats["captured"] = 1
    sim.stats["enemy_max_progress"] = 92.0
    var hq = sim._hq(1)
    hq["hp"] = 5.0
    var attacker = sim._add_entity("soldier", 0, hq["pos"] + Vector2(-60, 0))
    sim.order_attack([attacker["id"]], hq["id"])
    for i in range(30):
        sim.step(0.1)
    ui._refresh_ui()
    await process_frame
    await RenderingServer.frame_post_draw
    var shot = root.get_texture().get_image()
    shot.save_png("res://.godot_user/rts_results_preview.png")
    print("preview saved, result: ", sim.result)
    quit(0)
