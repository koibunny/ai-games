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
    _test_assignment()
    _test_intervals()
    _test_per_team_clocks()
    _test_announce()
    _test_final_push()
    _test_save()
    if failures.is_empty():
        print("RTS personality passed: assignment/lock, interval multipliers, per-team clocks, scouting-based attack preview, desperate and endangered final push with army gate, save migration.")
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


func _test_assignment():
    sim.new_game()
    _check(["aggressive", "economic", "balanced"].has(sim.ai_personality[1]), "personality not assigned: %s" % sim.ai_personality.get(1))
    sim.ai_personality_locked = "balanced"
    sim.new_game(14, "standard", "novia", 2)
    _check(sim.ai_personality[1] == "balanced" and sim.ai_personality[2] == "balanced", "lock not respected")
    _check(float(sim.ai_attack_clocks[1]) == 120.0 and float(sim.ai_attack_clocks[2]) == 120.0, "balanced clocks wrong: %s" % [sim.ai_attack_clocks])


func _test_intervals():
    sim.new_game()
    sim.set_ai_personality(1, "aggressive")
    _check(float(sim.ai_attack_clocks[1]) == 84.0, "aggressive first attack wrong: %s" % sim.ai_attack_clocks[1])
    _check(is_equal_approx(sim.ai_attack_interval_for(1), 31.5), "aggressive interval wrong")
    sim.set_ai_personality(1, "economic")
    _check(float(sim.ai_attack_clocks[1]) == 162.0, "economic first attack wrong: %s" % sim.ai_attack_clocks[1])
    _check(is_equal_approx(sim.ai_attack_interval_for(1), 60.75), "economic interval wrong")
    sim.set_ai_personality(1, "balanced")
    _check(is_equal_approx(sim.ai_attack_interval_for(1), 45.0), "balanced interval wrong")


func _test_per_team_clocks():
    sim.ai_personality_locked = "balanced"
    sim.new_game(14, "standard", "novia", 2)
    sim.ai_attack_clocks[1] = sim.elapsed
    sim.ai_attack_clocks[2] = sim.elapsed + 500.0
    sim.step(0.1)
    _check(float(sim.ai_attack_clocks[1]) > sim.elapsed + 40.0, "team 1 did not raid on schedule: %s" % sim.ai_attack_clocks[1])
    _check(float(sim.ai_attack_clocks[2]) > sim.elapsed + 400.0, "team 2 clock disturbed: %s" % sim.ai_attack_clocks[2])
    _check(sim.next_attack == float(sim.ai_attack_clocks[2]) or sim.next_attack == float(sim.ai_attack_clocks[1]), "shadow clock wrong: %s" % sim.next_attack)


func _test_announce():
    sim.new_game()
    var scout = sim._add_entity("cavalry", 0, Vector2(1300, 460))
    _advance(1.5)
    _check(sim._player_scouted_base(1), "scouting not registered")
    sim.ai_attack_clocks[1] = sim.elapsed + 10.0
    _advance(0.5)
    _check(sim.history.any(func(line): return line.contains("侦察报告")), "attack preview missing")
    sim.new_game()
    sim.ai_attack_clocks[1] = sim.elapsed + 10.0
    _advance(0.5)
    _check(not sim.history.any(func(line): return line.contains("侦察报告")), "preview fired without scouting")


func _test_final_push():
    sim.new_game()
    sim.victory["financial"][1] = 95.0
    sim.victory["military"][1] = 55.0
    for i in range(3):
        sim._add_entity("soldier", 1, Vector2(1300 + i * 20, 500))
    sim.step(0.1)
    _check(sim.ai_final_push.get(1, false), "desperate push not triggered")
    _check(sim.history.any(func(line): return line.contains("孤注一掷")), "final push log missing")
    sim.new_game()
    sim.victory["financial"][1] = 95.0
    sim.victory["military"][1] = 10.0
    sim.step(0.1)
    _check(not sim.ai_final_push.get(1, false), "push fired without credible path")
    sim.new_game()
    var hq1 = sim._hq(1)
    hq1["hp"] = 250.0
    for e in sim.entities.filter(func(x): return x["team"] == 1 and sim.is_combat_unit(x)):
        e["hp"] = 0.0
    sim.step(0.1)
    _check(not sim.ai_final_push.get(1, false), "push fired without army")
    sim.new_game()
    hq1 = sim._hq(1)
    hq1["hp"] = 250.0
    for i in range(3):
        sim._add_entity("soldier", 1, Vector2(1300 + i * 20, 500))
    sim.step(0.1)
    _check(sim.ai_final_push.get(1, false), "endangered push not triggered")


func _test_save():
    sim.new_game()
    sim.set_ai_personality(1, "aggressive")
    sim.ai_final_push[1] = true
    _check(sim.save_game() and sim.load_game(), "save/load failed")
    _check(sim.ai_personality.get(1) == "aggressive", "personality not restored: %s" % [sim.ai_personality])
    _check(float(sim.ai_attack_clocks.get(1, 0)) == 84.0, "clock not restored: %s" % [sim.ai_attack_clocks])
    _check(sim.ai_final_push.get(1, false), "final push not restored")
    sim.paused = false
    _advance(1)
    _check(sim.result == "", "restored match broken")
