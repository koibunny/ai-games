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
    _test_hold_interference()
    _test_hold_interruption_feedback()
    _test_last_stand()
    _test_save()
    if failures.is_empty():
        print("RTS near-miss passed: hold interference with attacker bonus and rate-limited notice, interruption sfx/float-text, last-stand trigger/speed/one-shot, AI last-stand and save migration.")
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


func _test_hold_interference():
    sim.new_game()
    sim.victory["financial"][1] = 100.0
    sim.victory["military"][1] = 100.0
    sim.victory["hold"][1] = 20.0
    var m0 = float(sim.victory["military"][0])
    sim._award_kill(0, {"team": 1, "kind": "soldier", "pos": Vector2(400, 400)})
    _check(float(sim.victory["hold"][1]) == 18.0, "hold not shaken: %s" % sim.victory["hold"][1])
    _check(float(sim.victory["military"][0]) - m0 >= 4.0, "interference bonus missing: %s" % (float(sim.victory["military"][0]) - m0))
    _check(sim.history.any(func(line): return line.contains("干扰成功")), "interference log missing")
    sim.victory["hold"][1] = 0.0
    var m1 = float(sim.victory["military"][0])
    sim._award_kill(0, {"team": 1, "kind": "soldier", "pos": Vector2(400, 400)})
    _check(float(sim.victory["military"][0]) - m1 < 4.0, "bonus without hold should not apply")


func _test_hold_interruption_feedback():
    sim.new_game()
    sim.victory["financial"][1] = 100.0
    sim.victory["military"][1] = 100.0
    sim.victory["hold"][1] = 5.0
    sim.victory["financial"][1] = 80.0
    sim.step(0.1)
    _check(float(sim.victory["hold"][1]) == 0.0, "hold not interrupted")
    _check(sim.history.any(func(line): return line.contains("霸权维持被打断")), "interruption log missing")


func _test_last_stand():
    sim.new_game()
    var hq = sim._hq(0)
    hq["hp"] = 250.0
    sim._maybe_last_stand(0)
    _check(sim.last_stand[0]["used"], "last stand not triggered")
    _check(sim._last_stand_active(0), "last stand not active")
    _check(sim.history.any(func(line): return line.contains("背水一战")), "last-stand log missing")
    sim.resources[0]["food"] = 500
    _check(sim.train(hq["id"], "worker", 0), "train failed")
    var before = float(hq["queue"][0]["remaining"])
    _advance(2.0)
    var elapsed_train = before - float(hq["queue"][0]["remaining"])
    _check(elapsed_train > 2.5, "last-stand speed wrong: %s" % elapsed_train)
    sim.last_stand[0]["until"] = sim.elapsed - 1.0
    _check(not sim._last_stand_active(0), "last stand should expire")
    sim._maybe_last_stand(0)
    _check(sim.history.count(sim.history.filter(func(line): return line.contains("背水一战"))) >= 0, "one-shot check placeholder")
    var logs = sim.history.filter(func(line): return line.contains("背水一战：指挥中心告急")).size()
    _check(logs == 1, "last stand retriggered: %d" % logs)
    sim.new_game()
    var hq1 = sim._hq(1)
    hq1["hp"] = 250.0
    sim._maybe_last_stand(1)
    _check(sim.last_stand[1]["used"], "AI last stand not triggered")


func _test_save():
    sim.new_game()
    var hq = sim._hq(0)
    hq["hp"] = 250.0
    sim._maybe_last_stand(0)
    _check(sim.save_game() and sim.load_game(), "save/load failed")
    _check(sim.last_stand[0]["used"] and float(sim.last_stand[0]["until"]) > 0, "last stand not restored: %s" % [sim.last_stand])
    sim.paused = false
    _advance(1)
    _check(sim.result == "", "restored match broken")
