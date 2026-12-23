extends SceneTree

const Simulation = preload("res://scripts/rts/simulation.gd")
var sim
var failures = []


func _initialize():
    call_deferred("_run")


func _run():
    DirAccess.remove_absolute("user://saves/rts_records.save")
    sim = Simulation.new()
    root.add_child(sim)
    sim.set_process(false)
    sim.ai_personality_locked = "balanced"
    _test_hard_config()
    _test_unlock_flow()
    await _test_dialog_lock()
    if failures.is_empty():
        print("RTS unlock passed: hard mode config, standard-win unlock with announcement, dialog lock/unlock, totals and records isolation.")
        quit(0)
    else:
        for message in failures:
            push_error(message)
        quit(1)


func _check(condition, message):
    if not condition:
        failures.append(message)


func _advance(seconds):
    for i in range(int(seconds * 10)):
        sim.step(0.1)


func _test_hard_config():
    _check(not sim.hard_unlocked(), "hard unlocked without records")
    sim.new_game(14, "hard")
    _check(sim.match_mode == "hard", "hard mode not set")
    _check(float(sim.ai_attack_clocks[1]) == 90.0, "hard first attack wrong: %s" % sim.ai_attack_clocks[1])
    _check(is_equal_approx(sim.ai_attack_interval_for(1), 36.0), "hard interval wrong")
    _check(float(sim.mode_value("ai_train_interval", 0)) == 14.0, "hard train interval wrong")
    _check(float(sim.mode_value("ai_reserve", 0)) == 60.0, "hard reserve wrong")
    _check(sim.mode_value("name", "") == "困难对战", "hard mode name wrong")


func _test_unlock_flow():
    sim.new_game(14, "standard")
    var hq = sim._hq(1)
    hq["hp"] = 5.0
    var attacker = sim._add_entity("soldier", 0, hq["pos"] + Vector2(-60, 0))
    sim.order_attack([attacker["id"]], hq["id"])
    _advance(3)
    _check(sim.result.begins_with("胜利"), "standard win failed: %s" % sim.result)
    sim.step(0.1)
    _check(sim.stats.get("unlocked_hard", false), "unlock flag missing")
    _check(sim.hard_unlocked(), "hard still locked after standard win")
    var total = sim.total_record()
    _check(int(total["plays"]) >= 1 and int(total["wins"]) >= 1, "totals wrong: %s" % [total])


func _test_dialog_lock():
    DirAccess.remove_absolute("user://saves/rts_records.save")
    var ui = load("res://scenes/rts/World.tscn").instantiate()
    root.add_child(ui)
    var ui_sim = ui.sim
    ui_sim.set_process(false)
    ui_sim.ai_personality_locked = "balanced"
    await process_frame
    await process_frame
    _check(ui.mode_selector.is_item_disabled(3), "hard mode not locked in dialog")
    ui.restart_dialog.hide()
    ui.results_dialog.hide()
    ui_sim.new_game(14, "standard")
    var hq = ui_sim._hq(1)
    hq["hp"] = 5.0
    var attacker = ui_sim._add_entity("soldier", 0, hq["pos"] + Vector2(-60, 0))
    ui_sim.order_attack([attacker["id"]], hq["id"])
    for i in range(40):
        ui_sim.step(0.1)
    _check(ui_sim.result.begins_with("胜利"), "ui sim win failed: %s" % ui_sim.result)
    await process_frame
    await process_frame
    ui.results_dialog.hide()
    ui._ask_restart()
    _check(not ui.mode_selector.is_item_disabled(3), "hard mode not unlocked in dialog")
    ui.mode_selector.select(3)
    ui.challenge_input.text = ""
    ui.restart_dialog.get_ok_button().pressed.emit()
    await process_frame
    _check(ui_sim.match_mode == "hard", "hard match did not start: %s" % ui_sim.match_mode)
    ui.queue_free()
    await process_frame
    await create_timer(0.5).timeout
