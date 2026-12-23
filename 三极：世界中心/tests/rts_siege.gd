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
	_test_production()
	_test_damage_and_targets()
	_test_tower_and_counter()
	_test_movement_and_save()
	_test_ai()
	if failures.is_empty():
		print("RTS siege passed: tier/cost/queue/population, building bonus/target priority/fog, stand-off tower kill, cavalry counter, bridge/rally/save, paid AI support cap.")
		quit(0)
	else:
		for message in failures:
			push_error(message)
		quit(1)


func _check(condition, message):
	if not condition:
		failures.append(message)


func _fresh():
	sim.new_game()
	sim.ai_clock = -10000
	sim.ai_economy_clock = -10000
	sim.set_next_attack(INF)
	sim.event_clock = -10000


func _advance(seconds):
	for i in range(int(seconds * 10)):
		sim.step(0.1)


func _test_production():
	_fresh()
	var b = sim._add_entity("barracks", 0, Vector2(430, 520))
	_check(not sim.train(b["id"], "siege"), "tier one unlocked siege")
	sim.entity_by_id(1)["tier"] = 2
	_check(not sim.train(1, "siege") and not sim.train(3, "siege"), "wrong building/team produced siege")
	var before = sim.resources[0].duplicate()
	var population = sim.population(0)
	_check(sim.train(b["id"], "siege"), "unlocked siege training failed")
	for key in sim.config["units"]["siege"]["cost"]:
		_check(sim.resources[0][key] == before[key] - sim.config["units"]["siege"]["cost"][key], "wrong siege cost")
	_check(sim.population(0) == population + 1, "siege queue did not reserve population")
	_check(sim.save_game() and sim.load_game(), "siege queue save failed")
	b = sim.entity_by_id(b["id"])
	_check(b["queue"].size() == 1 and b["queue"][0]["kind"] == "siege", "siege queue lost on load")
	_advance(20)
	_check(b["queue"].size() == 1, "paused siege queue advanced")
	sim.paused = false
	sim.set_rally(b["id"], Vector2(620, 490))
	_advance(13)
	_check(not sim.entities.any(func(e): return e["kind"] == "siege"), "siege finished early")
	_advance(10)
	var units = sim.entities.filter(func(e): return e["kind"] == "siege")
	_check(units.size() == 1 and units[0]["pos"].distance_to(Vector2(620, 490)) < 40, "siege production/rally failed")
	sim.resources[0]["industry"] = 0
	_check(not sim.train(b["id"], "siege"), "siege trained without industry")
	sim.resources[0]["industry"] = 1000
	var cap = sim.config["population_cap"]
	sim.config["population_cap"] = sim.population(0)
	_check(not sim.train(b["id"], "siege"), "siege bypassed cap")
	sim.config["population_cap"] = cap


func _test_damage_and_targets():
	_fresh()
	sim.entities = sim.entities.filter(func(e): return not sim.is_unit(e))
	var siege = sim._add_entity("siege", 0, Vector2(420, 820))
	var tower = sim._add_entity("tower", 1, Vector2(680, 820))
	var worker = sim._add_entity("worker", 1, Vector2(460, 820))
	_check(sim._nearest_enemy(siege).get("id") == tower["id"], "siege preferred closer worker over building")
	sim.order_attack([siege["id"]], tower["id"])
	sim._combat(siege, 0.1)
	_check(tower["hp"] == 528 and siege["pos"] == Vector2(420, 820), "building multiplier or stand-off range wrong")
	_check(sim.effects.any(func(effect): return effect["kind"] == "bombard"), "siege did not emit bombard impact")
	sim._combat(siege, 0.1)
	_check(tower["hp"] == 528, "siege bypassed reload")
	siege["cooldown"] = 0
	sim.order_attack([siege["id"]], worker["id"])
	sim._combat(siege, 0.1)
	_check(worker["hp"] == 49, "manual unit target ignored or received building bonus")
	tower["pos"] = Vector2(710, 820)
	siege["cooldown"] = 0
	sim.order_attack([siege["id"]], tower["id"])
	sim._combat(siege, 0.1)
	_check(tower["hp"] == 528, "siege fired beyond 270 range")
	tower["pos"] = Vector2(1000, 820)
	_check(sim._nearest_enemy(siege).get("id") == worker["id"], "hidden building entered auto targeting")
	sim.order_stop([siege["id"]])
	sim.order_attack([siege["id"]], tower["id"])
	_check(siege["order"] == "idle", "manual siege attack bypassed fog")


func _test_tower_and_counter():
	_fresh()
	sim.entities = sim.entities.filter(func(e): return not sim.is_unit(e))
	var siege = sim._add_entity("siege", 0, Vector2(420, 820))
	var tower = sim._add_entity("tower", 1, Vector2(680, 820))
	sim.rebuild_navigation()
	sim.order_attack([siege["id"]], tower["id"])
	_advance(28)
	_check(tower["hp"] <= 0 and siege["hp"] == 90, "unopposed siege failed safe stand-off tower kill")
	_fresh()
	sim.entities = sim.entities.filter(func(e): return not sim.is_unit(e))
	siege = sim._add_entity("siege", 0, Vector2(420, 820))
	var rider = sim._add_entity("cavalry", 1, Vector2(590, 820))
	sim.order_attack([siege["id"]], rider["id"])
	sim.order_attack([rider["id"]], siege["id"], 1)
	_advance(12)
	_check(siege["hp"] <= 0 and rider["hp"] > 0, "cavalry failed to counter unescorted siege")


func _test_movement_and_save():
	_fresh()
	var siege = sim._add_entity("siege", 0, Vector2(700, 310))
	sim.order_move([siege["id"]], Vector2(920, 310), 0, true)
	_check(siege["order"] == "attack_move", "siege excluded from attack move")
	_advance(8)
	_check(siege["pos"].x > 870, "siege could not cross bridge")
	sim.order_stop([siege["id"]])
	_check(siege["order"] == "idle", "siege stop failed")
	siege["cooldown"] = 1.7
	_check(sim.save_game() and sim.load_game(), "siege unit save failed")
	var restored = sim.entity_by_id(siege["id"])
	_check(restored.get("kind") == "siege" and is_equal_approx(restored.get("cooldown", 0), 1.7), "siege save lost kind/cooldown")
	sim.paused = false
	var d = sim.districts[0]
	d["owner"] = 1
	restored["pos"] = d["area"].get_center()
	sim.territory.step(sim, 15)
	_check(d["owner"] == 0, "siege crew excluded from military occupation")


func _test_ai():
	_fresh()
	sim.entity_by_id(2)["tier"] = 2
	sim.resources[1] = {"money": 1000, "industry": 1000, "food": 1000}
	var b = sim.entity_by_id(3)
	sim.commander.train_army(sim, b)
	_check(b["queue"][0]["kind"] != "siege", "AI built siege without three escorts")
	b["queue"].clear()
	sim._add_entity("soldier", 1, Vector2(1190, 380))
	var before = sim.resources[1].duplicate()
	sim.commander.train_army(sim, b)
	_check(b["queue"][0]["kind"] == "siege", "AI failed to queue siege support")
	for key in sim.config["units"]["siege"]["cost"]:
		_check(sim.resources[1][key] == before[key] - sim.config["units"]["siege"]["cost"][key], "AI siege was free")
	var second = sim._add_entity("barracks", 1, Vector2(1450, 640))
	sim.commander.train_army(sim, second)
	_check(second["queue"][0]["kind"] != "siege", "AI duplicated queued siege across barracks")
	_advance(15)
	_check(sim.commander.army(sim).any(func(e): return e["kind"] == "siege"), "AI siege failed production")
	sim.commander.raid(sim)
	var siege = sim.commander.army(sim).filter(func(e): return e["kind"] == "siege")[0]
	_check(sim.ai_plan.get("units", []).has(siege["id"]), "AI left siege out of raid")
	sim.commander.train_army(sim, b)
	_check(not b["queue"].any(func(item): return item["kind"] == "siege"), "AI ignored existing siege cap")
