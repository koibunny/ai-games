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
    _test_code_resolution()
    _test_determinism()
    _test_modifiers()
    _test_invalid_and_daily()
    _test_save()
    await _test_dialog_flow()
    if failures.is_empty():
        print("RTS challenge passed: code resolution, determinism, six modifiers, invalid/daily codes, save migration and dialog flow.")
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


func _code_for(modifier_id):
    var defs = sim.config["challenges"]
    for i in range(200):
        var code = "TEST%04d" % i
        var info = sim.challenge_info(code)
        if not info.is_empty() and info["id"] == modifier_id:
            return code
    return ""


func _test_code_resolution():
    var info = sim.challenge_info("TEST0001")
    _check(not info.is_empty() and info["name"] != "" and info["seed"] > 0, "code resolution failed: %s" % [info])
    _check(sim.challenge_info("TEST0001")["id"] == info["id"], "resolution not stable")
    _check(sim.challenge_info("test0001")["id"] == info["id"], "lowercase code not normalized")
    for id in sim.config["challenges"].keys():
        _check(_code_for(id) != "", "no code found for modifier %s" % id)


func _test_determinism():
    sim.ai_personality_locked = "balanced"
    var code = "TEST0002"
    sim.new_game(14, "standard", "novia", 1, code)
    var first = sim.entities.map(func(e): return [e["kind"], e["team"], e["pos"]])
    var mode1 = sim.match_mode
    sim.new_game(14, "standard", "novia", 1, code)
    var second = sim.entities.map(func(e): return [e["kind"], e["team"], e["pos"]])
    _check(mode1 == "challenge" and sim.match_mode == "challenge", "challenge mode not set: %s" % sim.match_mode)
    _check(first == second, "same code produced different layouts")
    _check(sim.challenge != "" and sim.challenge_code == code, "challenge state wrong: %s/%s" % [sim.challenge, sim.challenge_code])
    _check(sim.history.any(func(line): return line.contains("挑战模式")), "challenge opening log missing")


func _test_modifiers():
    sim.ai_personality_locked = "balanced"
    sim.new_game(14, "standard", "novia", 1, _code_for("rich"))
    _check(sim.challenge == "rich", "rich not resolved: %s" % sim.challenge)
    _check(int(sim.resources[0]["money"]) == int(sim.config["starting_resources"]["money"] * 1.5), "rich resources wrong: %s" % sim.resources[0]["money"])
    sim.new_game(14, "standard", "novia", 1, _code_for("poor"))
    _check(int(sim.resources[0]["money"]) == int(sim.config["starting_resources"]["money"] * 0.6), "poor resources wrong")
    sim.new_game(14, "standard", "novia", 1, _code_for("blitz"))
    _check(float(sim.ai_attack_clocks[1]) == 60.0, "blitz first attack wrong: %s" % sim.ai_attack_clocks[1])
    _check(is_equal_approx(sim.ai_attack_interval_for(1), 36.0), "blitz interval wrong")
    sim.new_game(14, "standard", "novia", 1, _code_for("bandits"))
    for i in range(10):
        var v = sim._next_event_interval()
        _check(v >= 31.4 and v <= 42.1, "bandits interval wrong: %s" % v)
    sim.new_game(14, "standard", "novia", 1, _code_for("race"))
    sim.victory["financial"][0] = 100.0
    sim.victory["military"][0] = 100.0
    _advance(32)
    _check(sim.result.begins_with("胜利"), "race hold did not complete at 30s: %s" % sim.result)
    sim.new_game(14, "standard", "novia", 1, _code_for("repair"))
    _check(float(sim._challenge_mod("repair_mult", 1.0)) == 2.0, "repair modifier not active")


func _test_invalid_and_daily():
    sim.new_game(14, "standard", "novia", 1, "XX")
    _check(sim.challenge == "" and sim.match_mode == "standard", "invalid code leaked into challenge")
    var daily = sim.daily_challenge_code()
    _check(daily.length() == 8, "daily code length wrong: %s" % daily)
    _check(daily == sim.daily_challenge_code(), "daily code unstable")
    _check(not sim.challenge_info(daily).is_empty(), "daily code does not resolve")


func _test_save():
    sim.new_game(14, "standard", "novia", 1, "TEST0002")
    _check(sim.save_game() and sim.load_game(), "save/load failed")
    _check(sim.match_mode == "challenge" and sim.challenge != "" and sim.challenge_code == "TEST0002", "challenge not restored: %s/%s/%s" % [sim.match_mode, sim.challenge, sim.challenge_code])
    sim.paused = false
    _advance(1)
    _check(sim.result == "", "restored challenge broken")


func _test_dialog_flow():
    var ui = load("res://scenes/rts/World.tscn").instantiate()
    root.add_child(ui)
    var ui_sim = ui.sim
    ui_sim.set_process(false)
    await process_frame
    await process_frame
    ui.mode_selector.select(2)
    ui.challenge_input.text = "TEST0002"
    ui._refresh_mode_description()
    _check(ui.challenge_info_label.text.contains("挑战："), "challenge info label missing: %s" % ui.challenge_info_label.text)
    ui.restart_dialog.get_ok_button().pressed.emit()
    await process_frame
    _check(ui_sim.match_mode == "challenge" and ui_sim.challenge_code == "TEST0002", "dialog did not start challenge")
    ui._fill_daily_challenge()
    _check(ui.challenge_input.text == ui_sim.daily_challenge_code(), "daily fill wrong")
    ui.queue_free()
    await process_frame
