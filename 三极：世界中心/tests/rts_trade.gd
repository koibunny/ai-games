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
    _test_market_required()
    _test_sell_and_buy()
    _test_ai_auto_trade()
    await _test_trade_buttons()
    await create_timer(0.25).timeout
    if failures.is_empty():
        print("RTS trade passed: market requirement, sell/buy rates, affordability guard, float text, AI auto-sell and context buttons.")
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


func _test_market_required():
    sim.new_game()
    _check(sim.trade_reason("sell_food", 0) != "", "trade allowed without market")
    _check(not sim.trade("sell_food", 0), "trade executed without market")


func _test_sell_and_buy():
    sim.new_game()
    sim._add_entity("market", 0, Vector2(560, 300))
    sim.resources[0]["food"] = 100
    var money0 = int(sim.resources[0]["money"])
    _check(sim.trade("sell_food", 0), "sell food failed")
    _check(int(sim.resources[0]["food"]) == 50 and int(sim.resources[0]["money"]) == money0 + 30, "sell food math wrong: %s/%s" % [sim.resources[0]["food"], sim.resources[0]["money"]])
    _check(sim.history.any(func(line): return line.contains("交易成交")), "trade log missing")
    _check(sim.effects.any(func(e): return e["kind"] == "text"), "trade float text missing")
    _check(sim.trade("sell_food", 0), "second sell should succeed at exactly 50")
    _check(not sim.trade("sell_food", 0), "trade should fail when food short")
    _check(sim.trade("buy_industry", 0), "buy industry failed")
    _check(int(sim.resources[0]["industry"]) == 200, "buy industry math wrong: %s" % sim.resources[0]["industry"])


func _test_ai_auto_trade():
    sim.new_game()
    sim._add_entity("market", 1, Vector2(1300, 300))
    sim.resources[1]["money"] = 50
    sim.resources[1]["food"] = 400
    sim.elapsed = 25.0
    sim.ai_economy_clock = 99.0
    sim.step(0.1)
    _check(int(sim.resources[1]["money"]) > 50, "AI did not auto-sell food: %s" % sim.resources[1]["money"])


func _test_trade_buttons():
    var ui = load("res://scenes/rts/World.tscn").instantiate()
    root.add_child(ui)
    var ui_sim = ui.sim
    ui_sim.set_process(false)
    ui_sim.ai_personality_locked = "balanced"
    await process_frame
    await process_frame
    ui.restart_dialog.hide()
    ui_sim.paused = false
    ui._refresh_ui()
    _check(not ui.trade_buttons["sell_food"].visible, "trade buttons visible without market selection")
    var market = ui_sim._add_entity("market", 0, Vector2(560, 300))
    ui.world.selected_ids = [market["id"]]
    ui._refresh_ui()
    _check(ui.trade_buttons["sell_food"].visible, "trade buttons hidden with market selected")
    var food0 = int(ui_sim.resources[0]["food"])
    ui.trade_buttons["buy_food"].pressed.emit()
    _check(int(ui_sim.resources[0]["food"]) == food0 + 40, "button trade failed: %s" % ui_sim.resources[0]["food"])
    ui.queue_free()
    await process_frame
