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
	_test_financial_tick()
	_test_kill_awards()
	_test_capture_award()
	_test_ai_victory()
	_test_hold_victory()
	_test_hold_interrupt()
	_test_practice_disabled()
	_test_save()
	if failures.is_empty():
		print("RTS victory passed: financial tick/decay math, kill/building/market awards, capture swing, hold victory for both teams, hold interruption, practice opt-out, warning logs and save migration.")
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


func _history_has(fragment):
	for line in sim.history:
		if line.contains(fragment):
			return true
	return false


func _test_financial_tick():
	sim.new_game()
	sim.districts[0]["owner"] = 0
	sim.resources[0]["money"] = 1200
	sim.victory["military"][0] = 5.0
	_advance(11)
	# 1 district x2 + min(1244 / 500, 4) = 4 financial; military decays 5 -> 4.
	_check(is_equal_approx(sim.victory["financial"][0], 4.0), "financial tick math wrong: %s" % sim.victory["financial"][0])
	_check(is_equal_approx(sim.victory["military"][0], 4.0), "military decay wrong: %s" % sim.victory["military"][0])
	_check(is_equal_approx(sim.victory["financial"][1], 1.0), "AI financial tick wrong: %s" % sim.victory["financial"][1])


func _test_kill_awards():
	sim.new_game()
	var soldier = sim._add_entity("soldier", 0, Vector2(480, 820))
	var enemy_soldier = sim._add_entity("soldier", 1, Vector2(530, 820))
	enemy_soldier["hp"] = 5.0
	sim.order_attack([soldier["id"]], enemy_soldier["id"])
	sim._combat(soldier, 0.1)
	_check(is_equal_approx(sim.victory["military"][0], 2.0), "soldier kill award wrong: %s" % sim.victory["military"][0])
	var enemy_worker = sim._add_entity("worker", 1, Vector2(530, 820))
	enemy_worker["hp"] = 5.0
	sim.order_attack([soldier["id"]], enemy_worker["id"])
	soldier["cooldown"] = 0.0
	sim._combat(soldier, 0.1)
	_check(is_equal_approx(sim.victory["military"][0], 3.0), "worker kill award wrong: %s" % sim.victory["military"][0])
	var market = sim._add_entity("market", 1, Vector2(540, 820))
	market["hp"] = 5.0
	sim.victory["financial"][1] = 20.0
	sim.order_attack([soldier["id"]], market["id"])
	soldier["cooldown"] = 0.0
	sim._combat(soldier, 0.1)
	_check(is_equal_approx(sim.victory["military"][0], 9.0), "building destroy award wrong: %s" % sim.victory["military"][0])
	_check(is_equal_approx(sim.victory["financial"][1], 14.0), "market loss penalty wrong: %s" % sim.victory["financial"][1])
	var tower = sim._add_entity("tower", 0, Vector2(480, 820))
	var raider = sim._add_entity("worker", 1, Vector2(600, 820))
	raider["hp"] = 5.0
	sim.defense.step_tower(sim, tower, 0.1)
	_check(raider["hp"] <= 0 and is_equal_approx(sim.victory["military"][0], 10.0), "tower kill award wrong: %s" % sim.victory["military"][0])
	sim.victory["military"][0] = 79.0
	sim.award_military(0, 2)
	_check(_history_has("我方军事霸权进度已达 81/100"), "player warning log missing")
	sim.victory["military"][1] = 79.0
	sim.award_military(1, 2)
	_check(_history_has("最后通牒：敌方军事霸权进度已达 81/100"), "enemy warning log missing")
	sim.award_military(1, 2)
	_check(sim.history.filter(func(line): return line.contains("敌方军事霸权进度已达")).size() == 1, "warning logged twice")


func _test_capture_award():
	sim.new_game()
	sim.districts[0]["owner"] = 1
	sim.resources[1]["money"] = 0
	sim.victory["financial"][1] = 20.0
	sim._add_entity("soldier", 0, Vector2(615, 310))
	sim._add_entity("soldier", 0, Vector2(625, 300))
	_advance(16.5)
	_check(sim.districts[0]["owner"] == 0, "capture fixture failed")
	_check(is_equal_approx(sim.victory["military"][0], 8.0), "capture military award wrong: %s" % sim.victory["military"][0])
	_check(is_equal_approx(sim.victory["financial"][0], 11.0), "capture financial award wrong: %s" % sim.victory["financial"][0])
	_check(is_equal_approx(sim.victory["financial"][1], 12.0), "capture financial loss wrong: %s" % sim.victory["financial"][1])


func _test_ai_victory():
	sim.new_game()
	for e in sim.entities.filter(func(x): return x["team"] == 1 and sim.is_combat_unit(x)):
		e["hp"] = 0.0
	sim.victory["financial"][1] = 100.0
	sim.victory["military"][1] = 100.0
	_advance(30)
	_check(sim.result == "" and sim.victory["hold"][1] > 25, "AI hold did not progress")
	_check(_history_has("最后通牒：赛伦开始霸权维持"), "AI hold warning missing")
	_advance(31)
	_check(sim.result.begins_with("失败") and sim.result.contains("双中心霸权"), "AI dual victory never fired: %s" % sim.result)


func _test_hold_victory():
	sim.new_game()
	sim.config["victory"]["hold_seconds"] = 10
	sim.victory["financial"][0] = 100.0
	sim.victory["military"][0] = 100.0
	_advance(9)
	_check(sim.result == "" and sim.victory["hold"][0] > 8, "player hold did not progress")
	_check(is_equal_approx(sim.victory["military"][0], 100.0), "military decayed during hold")
	_check(_history_has("我方进入霸权维持阶段"), "player hold log missing")
	_advance(2)
	_check(sim.result.begins_with("胜利") and sim.result.contains("双中心霸权"), "player dual victory never fired: %s" % sim.result)
	sim.config["victory"]["hold_seconds"] = 60


func _test_hold_interrupt():
	sim.new_game()
	sim.districts[0]["owner"] = 0
	sim.victory["financial"][0] = 100.0
	sim.victory["military"][0] = 100.0
	for point in [Vector2(615, 310), Vector2(625, 300), Vector2(605, 320)]:
		sim._add_entity("soldier", 1, point)
	_advance(20.5)
	_check(sim.districts[0]["owner"] == 1, "interrupt capture fixture failed")
	_check(sim.victory["hold"][0] == 0.0, "hold not reset after interruption")
	_check(_history_has("霸权维持被打断"), "interruption log missing")
	_check(is_equal_approx(sim.victory["financial"][0], 91.0), "post-capture financial wrong: %s" % sim.victory["financial"][0])
	sim.entities = sim.entities.filter(func(e): return e["team"] == 0 or not sim.is_unit(e))
	_advance(45)
	_check(sim.result == "", "match ended after hold was broken: %s" % sim.result)
	_check(sim.victory["financial"][0] < 100.0 and sim.victory["military"][0] < 100.0, "progress should stay below threshold after interruption")


func _test_practice_disabled():
	sim.new_game(14, "practice")
	_check(not sim.victory_enabled(), "practice should not judge dual victory")
	sim.award_military(0, 5)
	_check(sim.victory["military"][0] == 0.0, "practice accepted victory progress")
	sim.victory["financial"][0] = 100.0
	sim.victory["military"][0] = 100.0
	_advance(61)
	_check(sim.result == "", "practice ended by dual victory: %s" % sim.result)


func _test_save():
	sim.new_game()
	sim.victory["financial"][0] = 42.0
	sim.victory["military"][1] = 33.0
	sim.victory["hold"][0] = 12.5
	sim.victory["warned"][1]["military"] = true
	_check(sim.save_game() and sim.load_game(), "victory save failed")
	_check(sim.victory["financial"][0] == 42.0 and sim.victory["military"][1] == 33.0 and sim.victory["hold"][0] == 12.5, "victory state not restored")
	_check(sim.victory["warned"][1]["military"] == true, "warning state not restored")
	var file = FileAccess.open(sim.SAVE_PATH, FileAccess.READ)
	var state = file.get_var(false)
	file.close()
	state.erase("victory")
	file = FileAccess.open(sim.SAVE_PATH, FileAccess.WRITE)
	file.store_var(state)
	file.close()
	_check(sim.load_game(), "legacy save rejected")
	_check(sim.victory["financial"] == [0.0, 0.0] and sim.victory["military"] == [0.0, 0.0] and sim.victory["hold"] == [0.0, 0.0], "legacy save did not default victory state")
	sim.paused = false
	sim.award_military(0, 3)
	_check(sim.victory["military"][0] == 3.0, "legacy defaults blocked victory progress")
