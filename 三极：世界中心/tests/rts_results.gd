extends SceneTree

const Simulation = preload("res://scripts/rts/simulation.gd")
var sim
var failures = []


func _initialize():
    call_deferred("_run")


func _run():
    sim = Simulation.new()
    root.add_child(sim)
    sim.set_process(false)
    sim.ai_personality_locked = "balanced"
    _test_fast_win()
    _test_medals()
    _test_stats_tracking()
    _test_save()
    await _test_results_dialog()
    if failures.is_empty():
        print("RTS results passed: fast-win grading and lightning medal, narrow-win/narrow-loss/no-loss/economic/conqueror medals, kill/loss/purchase/income/peak tracking, save migration, records accumulation and results dialog flow.")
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


func _win_by_hq():
    var hq = sim._hq(1)
    hq["hp"] = 5.0
    var attacker = sim._add_entity("soldier", 0, hq["pos"] + Vector2(-60, 0))
    sim.order_attack([attacker["id"]], hq["id"])
    _advance(3)


func _test_fast_win():
    sim.new_game()
    _win_by_hq()
    _check(sim.result.begins_with("胜利"), "expected win: %s" % sim.result)
    sim.step(0.1)
    _check(sim.stats.get("finalized", false), "match not finalized")
    var summary = sim.results_summary()
    _check(["S", "A", "B"].has(summary["grade"]), "win grade wrong: %s" % summary["grade"])
    _check(summary["medals"].has("闪电战"), "lightning medal missing: %s" % [summary["medals"]])
    _check(summary["won"] and summary["duration"] > 0, "summary basics wrong")
    var rec = sim.current_record()
    _check(int(rec.get("plays", 0)) >= 1 and int(rec.get("wins", 0)) >= 1, "record not written: %s" % [rec])
    _check(float(rec.get("best_time", 0.0)) > 0, "best time not recorded")


func _test_medals():
    sim.new_game()
    sim.stats["max_financial"] = 95.0
    var my_hq = sim._hq(0)
    my_hq["hp"] = 1.0
    var foe = sim._add_entity("soldier", 1, my_hq["pos"] + Vector2(60, 0))
    sim.order_attack([foe["id"]], my_hq["id"], 1)
    _advance(3)
    _check(sim.result.begins_with("失败"), "expected defeat: %s" % sim.result)
    sim.step(0.1)
    var summary = sim.results_summary()
    _check(summary["grade"] == "C", "defeat grade wrong: %s" % summary["grade"])
    _check(summary["medals"].has("惜败"), "narrow-loss medal missing: %s" % [summary["medals"]])
    sim.new_game()
    sim.stats["enemy_max_progress"] = 92.0
    _win_by_hq()
    sim.step(0.1)
    _check(sim.results_summary()["medals"].has("险胜"), "narrow-win medal missing: %s" % [sim.results_summary()["medals"]])
    sim.new_game()
    _win_by_hq()
    sim.step(0.1)
    _check(sim.results_summary()["medals"].has("零损失"), "no-loss medal missing: %s" % [sim.results_summary()["medals"]])
    sim.new_game()
    sim.config["victory"]["hold_seconds"] = 5
    sim.victory["financial"][0] = 100.0
    sim.victory["military"][0] = 100.0
    _advance(6)
    _check(sim.result.contains("霸权"), "expected hegemony win: %s" % sim.result)
    sim.step(0.1)
    _check(sim.results_summary()["medals"].has("经济制胜"), "economic medal missing: %s" % [sim.results_summary()["medals"]])
    sim.config["victory"]["hold_seconds"] = 60
    sim.new_game(14, "standard", "novia", 2)
    for team in [2, 1]:
        var hq = sim._hq(team)
        hq["hp"] = 5.0
        var attacker = sim._add_entity("soldier", 0, hq["pos"] + Vector2(-60, 0))
        sim.order_attack([attacker["id"]], hq["id"])
        _advance(2)
    _check(sim.result.contains("征服"), "expected conquest win: %s" % sim.result)
    sim.step(0.1)
    _check(sim.results_summary()["medals"].has("征服者"), "conqueror medal missing: %s" % [sim.results_summary()["medals"]])


func _test_stats_tracking():
    sim.new_game()
    var target = sim._add_entity("worker", 1, Vector2(420, 440))
    target["hp"] = 1.0
    var killer = sim._add_entity("soldier", 0, Vector2(400, 420))
    sim.order_attack([killer["id"]], target["id"])
    _advance(3)
    _check(int(sim.stats["kills"]) >= 1, "kill not tracked: %s" % sim.stats["kills"])
    var victim = sim._add_entity("worker", 0, Vector2(1240, 420))
    victim["hp"] = 1.0
    var enemy = sim._add_entity("soldier", 1, Vector2(1260, 440))
    sim.order_attack([enemy["id"]], victim["id"], 1)
    _advance(3)
    _check(int(sim.stats["losses"]) >= 1, "loss not tracked: %s" % sim.stats["losses"])
    sim.resources[0]["money"] = 500
    sim._add_entity("worker", 0, Vector2(560, 260))
    _check(sim.buy_district(0, 0), "purchase failed")
    _check(int(sim.stats["purchased"]) == 1, "purchase not tracked")
    _advance(10.5)
    _check(float(sim.stats["earned_money"]) >= 10.0, "income not tracked: %s" % sim.stats["earned_money"])
    _check(int(sim.stats["peak_population"]) >= 5, "peak population not tracked: %s" % sim.stats["peak_population"])


func _test_save():
    sim.new_game()
    sim._award_kill(0, {"team": 1, "kind": "soldier"})
    _check(sim.save_game() and sim.load_game(), "save/load failed")
    _check(int(sim.stats.get("kills", 0)) >= 1, "stats not restored: %s" % [sim.stats])
    sim.paused = false
    _advance(1)
    _check(sim.result == "", "restored match broken: %s" % sim.result)


func _test_results_dialog():
    var ui = load("res://scenes/rts/World.tscn").instantiate()
    root.add_child(ui)
    var ui_sim = ui.sim
    ui_sim.set_process(false)
    await process_frame
    await process_frame
    ui.restart_dialog.hide()
    ui.world.input_blocked = false
    ui_sim.result = "胜利：测试结算。"
    ui._refresh_ui()
    _check(ui.results_dialog.visible, "results dialog did not open")
    _check(ui.results_title.text.contains("胜利"), "results title wrong: %s" % ui.results_title.text)
    _check(ui.results_stats.text.contains("评级"), "results stats missing")
    _check(ui.results_medals.text.contains("勋章"), "results medals missing")
    ui._on_results_action("rematch")
    await process_frame
    _check(ui_sim.result == "" and not ui.results_dialog.visible, "rematch did not restart")
    ui.queue_free()
    await process_frame
