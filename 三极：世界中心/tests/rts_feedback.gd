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
    _test_rent_float_text()
    _test_kill_float_text_and_streak()
    _test_effects_expire()
    await _test_money_flash()
    if failures.is_empty():
        print("RTS feedback passed: rent float text, kill float text, three/five kill-streak broadcasts, effect expiry and income flash.")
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


func _text_effects():
    return sim.effects.filter(func(e): return e["kind"] == "text")


func _test_rent_float_text():
    sim.new_game()
    sim.resources[0]["money"] = 500
    sim._add_entity("worker", 0, Vector2(560, 260))
    _check(sim.buy_district(0, 0), "purchase failed")
    _advance(10.5)
    var texts = _text_effects()
    _check(texts.any(func(e): return e["text"] == "+30"), "rent float text missing: %s" % [texts.map(func(e): return e["text"])])


func _test_kill_float_text_and_streak():
    sim.new_game()
    var target = sim._add_entity("worker", 1, Vector2(420, 440))
    target["hp"] = 1.0
    var killer = sim._add_entity("soldier", 0, Vector2(400, 420))
    sim.order_attack([killer["id"]], target["id"])
    for i in range(30):
        sim.step(0.1)
        if int(sim.stats["kills"]) >= 1:
            break
    _check(int(sim.stats["kills"]) >= 1, "real kill not tracked")
    _check(_text_effects().any(func(e): return e["text"] == "+1"), "kill float text missing: %s" % [_text_effects().map(func(e): return e["text"])])
    sim.new_game()
    for i in range(5):
        sim._award_kill(0, {"team": 1, "kind": "soldier", "pos": Vector2(400, 400)})
    _check(sim.streak_count == 5, "streak count wrong: %d" % sim.streak_count)
    _check(sim.history.any(func(line): return line.contains("三连击杀")), "three-streak log missing")
    _check(sim.history.any(func(line): return line.contains("五连击杀")), "five-streak log missing")
    sim.streak_deadline = sim.elapsed - 1.0
    sim._award_kill(0, {"team": 1, "kind": "soldier", "pos": Vector2(400, 400)})
    _check(sim.streak_count == 1, "streak did not reset after window: %d" % sim.streak_count)


func _test_effects_expire():
    sim.new_game()
    sim._award_kill(0, {"team": 1, "kind": "soldier", "pos": Vector2(400, 400)})
    _check(not _text_effects().is_empty(), "effect not created")
    _advance(2.0)
    _check(_text_effects().is_empty(), "text effect did not expire")


func _test_money_flash():
    var ui = load("res://scenes/rts/World.tscn").instantiate()
    root.add_child(ui)
    var ui_sim = ui.sim
    ui_sim.set_process(false)
    await process_frame
    await process_frame
    ui.restart_dialog.hide()
    ui._refresh_ui()
    _check(ui.money_flash <= 0.0, "unexpected flash on baseline")
    ui_sim.resources[0]["money"] += 100
    ui._refresh_ui()
    _check(ui.money_flash > 0.0, "income flash did not trigger")
    _check(ui.resource_label.modulate != Color.WHITE, "income flash tint missing")
    for i in range(4):
        ui._refresh_ui()
    _check(ui.resource_label.modulate == Color.WHITE, "income flash did not settle")
    ui.queue_free()
    await process_frame
