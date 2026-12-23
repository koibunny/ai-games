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
	_test_assignment()
	_test_income_traits()
	_test_gather_and_build_traits()
	_test_damage_traits()
	_test_signature_units()
	_test_save_migration()
	if failures.is_empty():
		print("RTS nations passed: assignment/opponent mapping, novia income/rent and training penalty, astra carry/build speed, seren unit/tower damage, save roundtrip and legacy defaults.")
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


func _collect(team):
	var before = sim.resources[team]["money"]
	sim._collect_rent()
	return sim.resources[team]["money"] - before


func _test_assignment():
	sim.new_game()
	_check(sim.nations == ["novia", "seren"] and sim.team_name(0) == "诺维亚" and sim.team_name(1) == "赛伦", "default nations or team names wrong")
	sim.new_game(14, "standard", "astra")
	_check(sim.nations == ["astra", "novia"] and sim.team_name(0) == "阿斯特拉" and sim.team_name(1) == "诺维亚", "astra pick or opponent mapping failed")
	sim.new_game(14, "standard", "seren")
	_check(sim.nations == ["seren", "astra"], "seren pick or opponent mapping failed")
	sim.new_game(14, "standard", "unknown")
	_check(sim.nations == ["novia", "seren"], "unknown nation did not fall back to novia")
	sim.new_game(14, "practice", "astra")
	_check(sim.nations == ["astra", "novia"] and sim.match_mode == "practice", "practice ignored nation pick")


func _test_income_traits():
	sim.new_game()
	_check(_collect(0) == 14 and _collect(1) == 11, "novia/seren base income traits wrong")
	sim.new_game(14, "standard", "astra")
	_check(_collect(0) == 12 and _collect(1) == 14, "astra player or novia AI income wrong")
	sim.new_game(14, "standard", "seren")
	_check(_collect(0) == 11 and _collect(1) == 12, "seren player or astra AI income wrong")
	sim.new_game()
	sim.districts[0]["owner"] = 0
	var report = sim.territory.report(sim, sim.districts[0])
	_check(report["base"] == 25 and report["nation"] == 5 and report["money"] == 30, "novia rent nation component wrong")
	sim.districts[0]["owner"] = 1
	report = sim.territory.report(sim, sim.districts[0])
	_check(report["nation"] == 0 and report["money"] == 25, "seren rent unexpectedly modified")


func _test_gather_and_build_traits():
	sim.new_game(14, "standard", "astra")
	var worker = sim.entity_by_id(4)
	sim.order_gather([4], 201)
	worker["pos"] = sim.deposit_by_id(201)["pos"]
	_advance(3)
	_check(worker["cargo"] == 15 and worker["returning"], "astra carry trait did not load 15 resources")
	sim.new_game()
	worker = sim.entity_by_id(4)
	sim.order_gather([4], 201)
	worker["pos"] = sim.deposit_by_id(201)["pos"]
	_advance(3)
	_check(worker["cargo"] == 12, "novia carry unexpectedly modified")
	sim.new_game(14, "standard", "astra")
	var bid = sim.place_building("barracks", Vector2(430, 520), [6])
	_check(bid > 0, "astra barracks placement failed")
	sim.entity_by_id(6)["pos"] = Vector2(430, 460)
	_advance(11)
	_check(sim.entity_by_id(bid)["complete"], "astra build speed trait did not finish barracks near 10s")
	sim.new_game()
	bid = sim.place_building("barracks", Vector2(430, 520), [6])
	sim.entity_by_id(6)["pos"] = Vector2(430, 460)
	_advance(11)
	_check(not sim.entity_by_id(bid)["complete"], "novia construction gained untrained speed")
	_advance(3)
	_check(sim.entity_by_id(bid)["complete"], "novia baseline construction failed")
	sim.new_game()
	_check(sim.train(1, "worker") and is_equal_approx(sim.entity_by_id(1)["queue"][0]["remaining"], 5.5), "novia training duration penalty missing")
	sim.new_game(14, "standard", "seren")
	_check(sim.train(1, "worker") and is_equal_approx(sim.entity_by_id(1)["queue"][0]["remaining"], 5.0), "seren training duration unexpectedly modified")


func _test_damage_traits():
	sim.new_game(14, "standard", "seren")
	var soldier = sim._add_entity("soldier", 0, Vector2(480, 820))
	var worker = sim._add_entity("worker", 1, Vector2(530, 820))
	sim.order_attack([soldier["id"]], worker["id"])
	sim._combat(soldier, 0.1)
	_check(is_equal_approx(worker["hp"], 55 - 13.8), "seren damage trait not applied to units")
	sim.new_game()
	soldier = sim._add_entity("soldier", 0, Vector2(480, 820))
	worker = sim._add_entity("worker", 1, Vector2(530, 820))
	sim.order_attack([soldier["id"]], worker["id"])
	sim._combat(soldier, 0.1)
	_check(is_equal_approx(worker["hp"], 43.0), "novia unit damage unexpectedly modified")
	sim.new_game(14, "standard", "seren")
	var tower = sim._add_entity("tower", 0, Vector2(480, 820))
	worker = sim._add_entity("worker", 1, Vector2(560, 820))
	sim.defense.step_tower(sim, tower, 0.1)
	_check(is_equal_approx(worker["hp"], 55 - 20.7), "seren damage trait not applied to towers")
	sim.new_game()
	tower = sim._add_entity("tower", 0, Vector2(480, 820))
	worker = sim._add_entity("worker", 1, Vector2(560, 820))
	sim.defense.step_tower(sim, tower, 0.1)
	_check(is_equal_approx(worker["hp"], 37.0), "novia tower damage unexpectedly modified")


func _test_signature_units():
	sim.new_game()
	sim.entity_by_id(1)["tier"] = 2
	var b = sim._add_entity("barracks", 0, Vector2(430, 520))
	_check(not sim.train(b["id"], "raider"), "novia trained seren signature unit")
	_check(sim.training_reason(b["id"], "raider").contains("赛伦"), "nation gate reason missing nation name")
	var industry = sim.resources[0]["industry"]
	_check(sim.train(b["id"], "mercenary"), "novia signature training failed")
	_check(sim.resources[0]["industry"] == industry, "mercenary charged industry")
	sim.new_game(14, "standard", "astra")
	b = sim._add_entity("barracks", 0, Vector2(430, 520))
	_check(not sim.train(b["id"], "guard") and sim.training_reason(b["id"], "guard").contains("二级"), "tier-one bypassed signature gate")
	sim.entity_by_id(1)["tier"] = 2
	_check(sim.train(b["id"], "guard"), "astra signature training failed")
	_check(sim.save_game() and sim.load_game() and sim.entity_by_id(b["id"])["queue"][0]["kind"] == "guard", "signature unit lost on load")
	sim.new_game(14, "standard", "seren")
	sim.entity_by_id(1)["tier"] = 2
	var raider = sim._add_entity("raider", 0, Vector2(480, 820))
	var worker = sim._add_entity("worker", 1, Vector2(525, 820))
	sim.order_attack([raider["id"]], worker["id"])
	sim._combat(raider, 0.1)
	_check(is_equal_approx(worker["hp"], 55 - 25.875), "raider worker bonus or seren damage wrong")
	var guard = sim._add_entity("guard", 0, Vector2(480, 820))
	_check(guard["hp"] == 210 and sim.is_combat_unit(guard) and guard["kind"] == "guard", "guard stats or combat flag wrong")
	sim.new_game()
	sim.entity_by_id(2)["tier"] = 2
	sim.resources[1] = {"money": 5000, "industry": 5000, "food": 5000}
	for i in range(6):
		if sim.entity_by_id(3)["queue"].size() >= 3:
			break
		sim.commander.train_army(sim, sim.entity_by_id(3))
	_check(sim.entity_by_id(3)["queue"].any(func(item): return item["kind"] == "raider"), "AI never queued seren raider")


func _test_save_migration():
	sim.new_game(14, "standard", "astra")
	_check(sim.save_game(), "nation save failed")
	sim.new_game()
	_check(sim.load_game() and sim.nations == ["astra", "novia"], "load lost nation pick")
	var file = FileAccess.open(sim.SAVE_PATH, FileAccess.READ)
	var state = file.get_var(false)
	file.close()
	state.erase("nations")
	file = FileAccess.open(sim.SAVE_PATH, FileAccess.WRITE)
	file.store_var(state)
	file.close()
	_check(sim.load_game() and sim.nations == ["novia", "seren"], "legacy save did not default nations")
	file = FileAccess.open(sim.SAVE_PATH, FileAccess.READ)
	state = file.get_var(false)
	file.close()
	state["nations"] = ["novia", "novia"]
	file = FileAccess.open(sim.SAVE_PATH, FileAccess.WRITE)
	file.store_var(state)
	file.close()
	_check(sim.load_game() and sim.nations == ["novia", "seren"], "mirror nations were not repaired")
