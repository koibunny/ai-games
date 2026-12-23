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
    _test_preview_and_fire()
    _test_stage_gating()
    _test_effects()
    _test_interval()
    _test_save()
    _test_legacy_fallback()
    if failures.is_empty():
        print("RTS events passed: preview-then-fire timing, three-stage gating, twelve event effects, randomized interval, save migration and legacy fallback.")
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


func _test_preview_and_fire():
    sim.new_game()
    sim.event_clock = 999.0
    sim.step(0.1)
    _check(not sim.pending_event.is_empty(), "event not scheduled")
    _check(sim.history.any(func(line): return line.contains("事件预告")), "preview log missing")
    var food_before = int(sim.resources[0]["food"])
    _advance(9.0)
    _check(int(sim.resources[0]["food"]) == food_before, "event fired before preview elapsed")
    _advance(2.0)
    _check(sim.pending_event.is_empty(), "pending event not cleared")
    _check(sim.history.any(func(line): return line.contains("随机事件 ·")), "fire log missing")


func _test_stage_gating():
    sim.new_game()
    sim.elapsed = 50.0
    sim._schedule_event()
    _check(["harvest", "aid", "caravan"].has(str(sim.pending_event["id"])), "stage 0 pick wrong: %s" % sim.pending_event["id"])
    sim.elapsed = 300.0
    sim._schedule_event()
    _check(["boom", "rich_vein", "mercenary", "grain_price", "build_boom"].has(str(sim.pending_event["id"])), "stage 1 pick wrong: %s" % sim.pending_event["id"])
    sim.elapsed = 700.0
    sim._schedule_event()
    _check(["plague", "war_fever", "gold_fever", "bandit"].has(str(sim.pending_event["id"])), "stage 2 pick wrong: %s" % sim.pending_event["id"])


func _test_effects():
    sim.new_game()
    var food0 = int(sim.resources[0]["food"])
    sim._fire_event("harvest")
    _check(int(sim.resources[0]["food"]) == food0 + 35, "harvest wrong")
    var money0 = int(sim.resources[0]["money"])
    sim._fire_event("caravan")
    _check(int(sim.resources[0]["money"]) == money0 + 40, "caravan wrong")
    sim._fire_event("boom")
    _check(sim.rent_boost == 30.0, "boom wrong: %s" % sim.rent_boost)
    sim.resources[0]["money"] = 10
    sim.resources[0]["food"] = 50
    sim._fire_event("bandit")
    _check(int(sim.resources[0]["money"]) == 0 and int(sim.resources[0]["food"]) == 20, "bandit wrong: %s/%s" % [sim.resources[0]["money"], sim.resources[0]["food"]])
    var count0 = sim.deposits.size()
    sim._fire_event("rich_vein")
    _check(sim.deposits.size() == count0 + 1 and int(sim.deposits[-1]["amount"]) == 800, "rich vein wrong")
    sim._fire_event("rich_vein")
    _check(sim.deposits.size() == count0 + 2, "second vein should use another spot")
    sim._fire_event("war_fever")
    var m0 = float(sim.victory["military"][0])
    sim.award_military(0, 10.0)
    _check(is_equal_approx(float(sim.victory["military"][0]) - m0, 15.0), "war fever wrong: %s" % (float(sim.victory["military"][0]) - m0))
    sim._fire_event("gold_fever")
    var f0 = float(sim.victory["financial"][0])
    sim.award_financial(0, 10.0)
    _check(is_equal_approx(float(sim.victory["financial"][0]) - f0, 15.0), "gold fever wrong")
    sim.resources[0]["money"] = 500
    sim._add_entity("worker", 0, Vector2(560, 260))
    sim.buy_district(0, 0)
    _check(int(sim.territory.report(sim, sim.districts[0])["food"]) == 8, "food baseline wrong")
    sim._fire_event("grain_price")
    _check(int(sim.territory.report(sim, sim.districts[0])["food"]) == 4, "grain price wrong")
    sim._fire_event("mercenary")
    var hq = sim._hq(0)
    sim.resources[0]["food"] = 500
    _check(sim.train(hq["id"], "worker", 0), "train failed")
    var discounted = float(hq["queue"][-1]["remaining"])
    sim.event_timers["train_discount"] = 0.0
    _check(sim.train(hq["id"], "worker", 0), "second train failed")
    var normal = float(hq["queue"][-1]["remaining"])
    _check(discounted < normal * 0.75, "train discount wrong: %s vs %s" % [discounted, normal])
    sim._fire_event("plague")
    var remaining = float(hq["queue"][0]["remaining"])
    _advance(2.0)
    _check(is_equal_approx(float(hq["queue"][0]["remaining"]), remaining), "plague did not freeze queue")
    sim._fire_event("build_boom")
    _check(float(sim.event_timers["build_boost"]) == 30.0, "build boom wrong")


func _test_interval():
    sim.new_game()
    for i in range(20):
        var v = sim._next_event_interval()
        _check(v >= 45.0 and v <= 60.0, "interval out of range: %s" % v)


func _test_save():
    sim.new_game()
    sim.event_timers["war_fever"] = 12.0
    sim.pending_event = {"id": "harvest", "time": sim.elapsed + 8.0}
    sim.next_event_in = 51.0
    _check(sim.save_game() and sim.load_game(), "save/load failed")
    _check(float(sim.event_timers["war_fever"]) == 12.0, "timer not restored")
    _check(str(sim.pending_event.get("id", "")) == "harvest", "pending event not restored")
    _check(float(sim.next_event_in) == 51.0, "next interval not restored")
    sim.paused = false
    _advance(1)
    _check(sim.result == "", "restored match broken")


func _test_legacy_fallback():
    sim.new_game()
    sim.config.erase("events")
    sim.event_clock = 999.0
    sim.step(0.1)
    _check(sim.history.any(func(line): return line.contains("随机事件 ·")), "legacy event did not fire")
