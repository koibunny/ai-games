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
	_test_setup()
	_test_both_ai_economies()
	_test_elimination_and_conquest()
	_test_three_way_capture()
	_test_dual_victory_three()
	_test_practice_forces_duel()
	_test_save()
	if failures.is_empty():
		print("RTS three-nation passed: layout/starts, dual AI economies and district claims, elimination with district neutralization, conquest victory, strongest-attacker capture with progress reset, three-way dual-center outcomes, practice duel guard and save migration.")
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


func _test_setup():
	sim.new_game(14, "standard", "novia", true)
	_check(sim.team_count == 3 and sim.nations == ["novia", "astra", "seren"], "three-nation nations wrong: %s" % [sim.nations])
	_check(sim.resources.size() == 3 and sim.techs.size() == 3 and sim.victory["financial"].size() == 3, "team arrays not sized for three")
	_check(sim.home_areas.size() == 3 and sim.eliminated == [false, false, false], "layout state wrong")
	_check(not sim._hq(1).is_empty() and sim._hq(1)["pos"] == Vector2(1330, 250), "team 1 HQ missing")
	_check(not sim._hq(2).is_empty() and sim._hq(2)["pos"] == Vector2(1330, 690), "team 2 HQ missing")
	_check(sim.deposit_by_id(205)["pos"] == Vector2(1420, 580) and sim.deposit_by_id(206)["pos"] == Vector2(1380, 790), "south deposits missing")
	_check(sim.deposit_by_id(203)["pos"] == Vector2(1420, 220), "north deposit override missing")
	_check(sim.ai_deposits.get(2) == [205, 206], "team 2 deposit assignment wrong")
	_check(sim.history[0].contains("三国同场"), "three-nation opening log missing")


func _test_both_ai_economies():
	sim.new_game(14, "standard", "seren", true)
	_advance(30.5)
	var army1 = sim.entities.filter(func(e): return e["team"] == 1 and sim.is_combat_unit(e)).size()
	var army2 = sim.entities.filter(func(e): return e["team"] == 2 and sim.is_combat_unit(e)).size()
	_check(army1 >= 3 and army2 >= 3, "AI armies did not grow: %d / %d" % [army1, army2])
	_check(sim.districts[2]["owner"] == 1, "AI 1 did not buy east market district: %d" % sim.districts[2]["owner"])
	_check(sim.districts[3]["owner"] == 2, "AI 2 did not buy east trade district: %d" % sim.districts[3]["owner"])
	var busy2 = sim.entities.filter(func(e): return e["team"] == 2 and e["kind"] == "worker" and e["order"] != "idle").size()
	_check(busy2 >= 2, "team 2 workers idle: %d" % busy2)


func _test_elimination_and_conquest():
	sim.new_game(14, "standard", "novia", true)
	var hq2 = sim._hq(2)
	hq2["hp"] = 5.0
	var attacker = sim._add_entity("soldier", 0, hq2["pos"] + Vector2(-60, 0))
	sim.order_attack([attacker["id"]], hq2["id"])
	_advance(2)
	_check(sim.eliminated[2], "team 2 not eliminated")
	_check(sim.entities.filter(func(e): return e["team"] == 2).is_empty(), "eliminated team kept entities")
	_check(sim.result == "", "match ended on first elimination: %s" % sim.result)
	_check(sim.history.any(func(line): return line.contains("退出争霸")), "elimination log missing")
	var hq1 = sim._hq(1)
	hq1["hp"] = 5.0
	var second = sim._add_entity("soldier", 0, hq1["pos"] + Vector2(-60, 0))
	sim.order_attack([second["id"]], hq1["id"])
	_advance(2)
	_check(sim.result == "胜利：所有敌对国家均被征服！", "conquest victory wrong: %s" % sim.result)


func _test_three_way_capture():
	sim.new_game(14, "standard", "novia", true)
	sim.districts[0]["owner"] = 1
	var first = sim._add_entity("soldier", 0, Vector2(615, 310))
	var second = sim._add_entity("soldier", 0, Vector2(625, 300))
	var third = sim._add_entity("soldier", 2, Vector2(605, 320))
	_advance(1)
	_check(sim.districts[0]["capture_team"] == 0 and sim.districts[0]["war_state"] == "capturing", "strongest attacker not chosen: %s/%s" % [sim.districts[0]["capture_team"], sim.districts[0]["war_state"]])
	# Idle combat units auto-engage; clear every visible enemy so team 2 captures alone.
	for e in sim.entities.filter(func(x): return x["team"] == 0 and sim.is_combat_unit(x)):
		e["hp"] = 0
	third["order"] = "idle"
	third["target"] = -1
	third["path"] = PackedVector2Array()
	third["pos"] = Vector2(615, 310)
	_advance(1.5)
	_check(sim.districts[0]["capture_team"] == 2 and sim.districts[0]["capture_progress"] < 1.6, "capture progress not reset on attacker change: team=%d progress=%s" % [sim.districts[0]["capture_team"], sim.districts[0]["capture_progress"]])
	_advance(14.5)
	_check(sim.districts[0]["owner"] == 2, "team 2 capture failed: %d" % sim.districts[0]["owner"])
	_check(is_equal_approx(sim.victory["military"][2], 8.0), "team 2 capture military award wrong: %s" % sim.victory["military"][2])
	_check(sim.victory["financial"][2] >= 11.0, "team 2 capture financial award wrong: %s" % sim.victory["financial"][2])


func _test_dual_victory_three():
	sim.new_game(14, "standard", "novia", true)
	sim.config["victory"]["hold_seconds"] = 10
	sim.victory["financial"][1] = 100.0
	sim.victory["military"][1] = 100.0
	_advance(11)
	_check(sim.result.begins_with("失败") and sim.result.contains("双中心霸权") and sim.result.contains("阿斯特拉"), "AI dual victory wrong: %s" % sim.result)
	sim.new_game(14, "standard", "novia", true)
	sim.victory["financial"][0] = 100.0
	sim.victory["military"][0] = 100.0
	_advance(11)
	_check(sim.result.begins_with("胜利") and sim.result.contains("双中心霸权"), "player dual victory wrong: %s" % sim.result)
	sim.config["victory"]["hold_seconds"] = 60


func _test_practice_forces_duel():
	sim.new_game(14, "practice", "astra", true)
	_check(sim.team_count == 2, "practice accepted three nations")


func _test_save():
	sim.new_game(14, "standard", "seren", true)
	sim.victory["military"][2] = 33.0
	sim.ai_plans_extra[2] = {"mode": "raid", "district": 1, "units": [999]}
	_check(sim.save_game() and sim.load_game(), "three-nation save failed")
	_check(sim.team_count == 3 and sim.nations == ["seren", "novia", "astra"], "nations not restored: %s" % [sim.nations])
	_check(sim.victory["military"].size() == 3 and sim.victory["military"][2] == 33.0, "victory state not restored")
	_check(sim.ai_plans_extra.get(2, {}).get("mode") == "raid", "team 2 plan not restored")
	_check(sim.home_areas.size() == 3 and sim.eliminated.size() == 3, "layout state not restored")
	sim.paused = false
	_advance(1)
	_check(sim.result == "", "restored three-nation match broken: %s" % sim.result)
