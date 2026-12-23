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
	_test_development()
	_test_effects()
	_test_ai()
	_test_save()
	if failures.is_empty():
		print("RTS ages passed: tier gating/cap/queue blocking, paid tier-two and tier-three development, population and income bonuses, tier-three tech effects (rent/train/tower/victory gain), AI tier-three timing and save migration.")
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
	_check(sim.research_reason("prestige").contains("3 级"), "tier-three tech not gated at tier one: %s" % sim.research_reason("prestige"))
	sim.entity_by_id(1)["tier"] = 2
	_check(sim.research_reason("prestige").contains("3 级"), "tier-three tech not gated at tier two")
	sim.resources[0] = {"money": 5000, "industry": 5000, "food": 5000}
	sim.train(1, "worker")
	_check(sim.development_reason(1).contains("队列"), "development allowed during training queue")
	sim.entity_by_id(1)["queue"].clear()
	sim.entity_by_id(1)["tier"] = 3
	_check(sim.development_reason(1).contains("最高三级") and not sim.develop(1), "tier cap not enforced")
	sim.entity_by_id(1)["tier"] = 1
	# Jumping straight to tier three is impossible: develop always targets tier + 1.
	sim.entity_by_id(1).erase("development_remaining")
	_check(sim.develop(1) and sim.entity_by_id(1)["development_remaining"] > 0, "tier-two development fixture failed")
	_check(int(sim.entity_by_id(1).get("tier", 1)) == 1, "development skipped a tier")


func _test_development():
	sim.new_game()
	sim.resources[0] = {"money": 5000, "industry": 5000, "food": 5000}
	var money = sim.resources[0]["money"]
	_check(sim.develop(1), "tier-two development rejected")
	_check(money - sim.resources[0]["money"] == 200, "tier-two charged wrong cost: %s" % (money - sim.resources[0]["money"]))
	_advance(26)
	_check(int(sim.entity_by_id(1)["tier"]) == 2, "tier-two development did not finish")
	money = sim.resources[0]["money"]
	_check(sim.develop(1), "tier-three development rejected: %s" % sim.development_reason(1))
	_check(money - sim.resources[0]["money"] == 420, "tier-three charged wrong cost: %s" % (money - sim.resources[0]["money"]))
	_check(is_equal_approx(sim.entity_by_id(1)["development_remaining"], 60.0), "tier-three duration wrong: %s" % sim.entity_by_id(1)["development_remaining"])
	_check(not sim.train(1, "worker") and sim.training_reason(1, "worker").contains("扩建"), "worker training allowed during development")
	_advance(30)
	_check(int(sim.entity_by_id(1)["tier"]) == 2, "tier-three finished early")
	_advance(31)
	_check(int(sim.entity_by_id(1)["tier"]) == 3, "tier-three development did not finish")


func _test_effects():
	sim.new_game()
	sim.entity_by_id(1)["tier"] = 3
	_check(sim.population_cap(0) == 36, "tier-three population cap wrong: %s" % sim.population_cap(0))
	_check(sim.population_cap(1) == 24, "population bonus leaked to AI")
	_check(sim.base_income(0) == 22, "tier-three base income wrong: %s" % sim.base_income(0))
	_check(sim.base_income(1) == 11, "income bonus leaked to AI: %s" % sim.base_income(1))
	sim.resources[0] = {"money": 5000, "industry": 5000, "food": 5000}
	_check(sim.research("finance_network"), "finance network research fixture failed")
	_advance(41)
	_check(sim.techs[0].has("finance_network"), "finance network did not complete")
	sim.districts[0]["owner"] = 0
	var report = sim.territory.report(sim, sim.districts[0])
	_check(report["tech"] == 5 and report["money"] == 35, "finance network rent effect wrong: %s" % report)
	sim.techs[0] = ["legion_drills"]
	_check(sim.train(1, "worker") and is_equal_approx(sim.entity_by_id(1)["queue"][0]["remaining"], 4.4), "legion drills train effect wrong: %s" % sim.entity_by_id(1)["queue"][0]["remaining"])
	sim.entity_by_id(1)["queue"].clear()
	sim.techs[0] = ["bulwark"]
	_check(is_equal_approx(sim.tower_range(0), 225.0), "bulwark range effect wrong: %s" % sim.tower_range(0))
	var tower = sim._add_entity("tower", 0, Vector2(480, 820))
	var worker = sim._add_entity("worker", 1, Vector2(600, 820))
	sim.defense.step_tower(sim, tower, 0.1)
	_check(is_equal_approx(worker["hp"], 55.0 - 20.7), "bulwark damage effect wrong: %s" % worker["hp"])
	sim.techs[0] = ["prestige"]
	sim.award_military(0, 2)
	_check(is_equal_approx(sim.victory["military"][0], 2.5), "prestige victory gain wrong: %s" % sim.victory["military"][0])
	sim.award_military(0, -1)
	_check(is_equal_approx(sim.victory["military"][0], 1.5), "prestige amplified a penalty: %s" % sim.victory["military"][0])


func _test_ai():
	sim.new_game()
	sim.entity_by_id(2)["tier"] = 2
	sim.resources[1] = {"money": 5000, "industry": 5000, "food": 5000}
	sim.elapsed = 419.0
	sim.ai_economy_clock = 999.0
	sim.step(0.1)
	_check(not sim.entity_by_id(2).has("development_remaining"), "AI developed tier three before its timer")
	sim.elapsed = 421.0
	sim.ai_economy_clock = 999.0
	sim.step(0.1)
	_check(sim.entity_by_id(2).has("development_remaining"), "AI skipped tier-three development")
	_check(sim.resources[1]["money"] <= 5000 - 420, "AI tier-three development was free: %s" % sim.resources[1]["money"])


func _test_save():
	sim.new_game()
	sim.entity_by_id(1)["tier"] = 3
	sim.techs[0] = ["prestige", "bulwark"]
	_check(sim.save_game() and sim.load_game(), "ages save failed")
	_check(int(sim.entity_by_id(1)["tier"]) == 3, "tier not restored")
	_check(sim.techs[0].has("prestige") and sim.population_cap(0) == 36 and sim.base_income(0) == 22, "tier-three bonuses not restored")
	sim.paused = false
	sim.award_military(0, 2)
	_check(is_equal_approx(sim.victory["military"][0], 2.5), "restored prestige stopped working")
