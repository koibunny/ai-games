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
	_test_gating()
	_test_effects()
	_test_ai()
	_test_save()
	if failures.is_empty():
		print("RTS tech passed: gating/tier/cost/concurrency, real research applying carry/harvest/damage/train/build/tower/sight/rent/repair effects, team isolation, paid AI research order and save migration.")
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


func _test_gating():
	sim.new_game()
	_check(not sim.research("unknown"), "unknown tech accepted")
	_check(not sim.research("logistics") and sim.research_reason("logistics").contains("2 级"), "tier gate bypassed")
	var money = sim.resources[0]["money"]
	_check(sim.research("cartography"), "tier-one tech rejected at tier one")
	_check(money - sim.resources[0]["money"] == 90, "cartography charged wrong cost")
	_check(not sim.research("agronomy") and sim.research_reason("agronomy").contains("进行中"), "concurrent research accepted")
	sim.paused = true
	_check(not sim.research("agronomy"), "paused research accepted")
	sim.paused = false
	_advance(16)
	_check(sim.techs[0].has("cartography") and sim.researching[0] == "", "research did not finish on time")
	_check(not sim.research("cartography") and sim.research_reason("cartography").contains("已研发"), "duplicate research accepted")
	_check(sim.techs[1].is_empty(), "player research leaked to AI")


func _test_effects():
	sim.new_game()
	sim.entity_by_id(1)["tier"] = 2
	_check(sim.research("steel_weapons"), "real research fixture failed")
	_advance(26)
	_check(sim.techs[0].has("steel_weapons"), "real research did not complete")
	var soldier = sim._add_entity("soldier", 0, Vector2(480, 820))
	var worker = sim._add_entity("worker", 1, Vector2(530, 820))
	sim.order_attack([soldier["id"]], worker["id"])
	sim._combat(soldier, 0.1)
	_check(is_equal_approx(worker["hp"], 55 - 13.44), "steel weapons damage effect wrong")
	sim.techs[0] = ["logistics", "field_drills", "masonry", "watchtower", "cartography", "agronomy", "market_network"]
	var gatherer = sim.entity_by_id(4)
	sim.order_gather([4], 201)
	gatherer["pos"] = sim.deposit_by_id(201)["pos"]
	_advance(2.2)
	_check(gatherer["cargo"] == 16 and gatherer["returning"], "logistics/agronomy carry-harvest effects wrong")
	_check(sim.train(1, "worker") and is_equal_approx(sim.entity_by_id(1)["queue"][0]["remaining"], 4.675), "field drills train effect wrong")
	var bid = sim.place_building("barracks", Vector2(430, 520), [6])
	sim.entity_by_id(6)["pos"] = Vector2(430, 460)
	_advance(10)
	_check(sim.entity_by_id(bid)["complete"], "masonry build speed effect wrong")
	var tower = sim._add_entity("tower", 0, Vector2(480, 820))
	worker = sim._add_entity("worker", 1, Vector2(710, 820))
	sim.defense.step_tower(sim, tower, 0.1)
	_check(is_equal_approx(worker["hp"], 37.0), "watchtower range tech did not extend tower fire")
	_check(is_equal_approx(sim.fog.radius(sim, soldier), 300.0), "cartography sight effect wrong")
	sim.districts[0]["owner"] = 0
	var report = sim.territory.report(sim, sim.districts[0])
	_check(report["nation"] == 5 and report["tech"] == 4 and report["money"] == 34, "market network rent component wrong")
	var hq = sim.entity_by_id(1)
	hq["hp"] = 900
	var industry = sim.resources[0]["industry"]
	_check(sim.defense.order_repair(sim, [4], 1), "repair fixture failed")
	sim.entity_by_id(4)["pos"] = hq["pos"] + Vector2(50, 0)
	_advance(1.2)
	_check(is_equal_approx(hq["hp"], 910.0) and sim.resources[0]["industry"] == industry - 1, "masonry repair effect wrong")
	var scout = sim._add_entity("soldier", 1, Vector2(1300, 400))
	_check(is_equal_approx(sim.fog.radius(sim, scout), 240.0), "player techs leaked to enemy sight")


func _test_ai():
	sim.new_game()
	sim.entity_by_id(2)["tier"] = 2
	sim.resources[1] = {"money": 5000, "industry": 5000, "food": 5000}
	sim.commander.ai_research(sim)
	_check(sim.researching[1] == "steel_weapons", "AI did not start priority research")
	_advance(26)
	_check(sim.techs[1].has("steel_weapons") and sim.techs[0].is_empty(), "AI research failed or leaked")
	_check(sim.resources[1]["money"] <= 5000 - 150, "AI research was free")
	sim.commander.ai_research(sim)
	_check(sim.researching[1] == "field_drills", "AI did not follow research order")
	sim.researching[1] = ""
	sim.resources[1]["money"] = 100
	sim.commander.ai_research(sim)
	_check(sim.researching[1] == "", "AI researched without money reserve")


func _test_save():
	sim.new_game()
	sim.entity_by_id(1)["tier"] = 2
	_check(sim.research("cartography"), "save fixture tier-one research failed")
	_advance(16)
	_check(sim.research("logistics"), "save fixture research failed")
	_advance(5)
	_check(sim.save_game() and sim.load_game(), "tech save failed")
	_check(sim.techs[0].has("cartography") and sim.researching[0] == "logistics" and sim.research_remaining[0] > 10, "tech state not restored")
	sim.paused = false
	_advance(16)
	_check(sim.techs[0].has("logistics"), "restored research never finished")
	var file = FileAccess.open(sim.SAVE_PATH, FileAccess.READ)
	var state = file.get_var(false)
	file.close()
	for key in ["techs", "research", "research_remaining"]:
		state.erase(key)
	file = FileAccess.open(sim.SAVE_PATH, FileAccess.WRITE)
	file.store_var(state)
	file.close()
	_check(sim.load_game() and sim.techs == [[], []] and sim.researching == ["", ""], "legacy save did not default tech state")
	sim.paused = false
	_check(sim.research("cartography"), "legacy defaults blocked new research")
