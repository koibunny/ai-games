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
	_test_development()
	_test_production()
	_test_combat()
	_test_territory_and_ai()
	_test_ai_development()
	if failures.is_empty():
		print("RTS roster passed: development costs/locks/timing/pause/save, production/rally/population, counters/range/melee buildings, mixed orders, occupation, AI unlock and paid mixed army.")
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


func _test_development():
	_fresh()
	var barracks = sim._add_entity("barracks", 0, Vector2(430, 520))
	_check(not sim.train(barracks["id"], "archer") and not sim.train(barracks["id"], "cavalry"), "tier-one barracks trained locked units")
	_check(not sim.develop(2) and not sim.develop(barracks["id"]) and not sim.develop(-1), "invalid/foreign development accepted")
	_check(sim.train(1, "worker"), "worker fixture training failed")
	_check(not sim.develop(1), "development bypassed occupied training queue")
	_advance(6)
	var before = sim.resources[0].duplicate()
	_check(sim.develop(1), "valid development failed")
	for key in sim.config["development"]["cost"]:
		_check(sim.resources[0][key] == before[key] - sim.config["development"]["cost"][key], "development charged wrong cost")
	before = sim.resources[0].duplicate()
	_check(not sim.develop(1) and not sim.train(1, "worker") and sim.resources[0] == before, "duplicate development/training mutated resources")
	_advance(10)
	sim.paused = true
	var remaining = sim.entity_by_id(1)["development_remaining"]
	_advance(8)
	_check(sim.entity_by_id(1)["development_remaining"] == remaining, "paused development advanced")
	_check(sim.save_game() and sim.load_game(), "development save failed")
	_check(sim.entity_by_id(1)["development_remaining"] == remaining and sim.development_tier(0) == 1, "load lost development progress")
	sim.paused = false
	_advance(14)
	_check(sim.development_tier(0) == 1, "development finished early")
	_advance(2)
	_check(sim.development_tier(0) == 2 and not sim.develop(1), "development failed to finish once at tier two")
	_check(sim.development_tier(1) == 1 and sim.train(1, "worker"), "development affected opponent or permanently blocked workers")
	_check(sim.save_game() and sim.load_game() and sim.development_tier(0) == 2, "completed tier not saved")
	_fresh()
	sim.resources[0]["industry"] = 0
	_check(not sim.develop(1), "unaffordable development accepted")
	sim.resources[0]["industry"] = 1000
	sim.paused = true
	_check(not sim.develop(1) and not sim.train(1, "worker"), "paused production accepted")
	sim.paused = false
	sim.result = "ended"
	_check(not sim.develop(1) and not sim.train(1, "worker"), "ended production accepted")
	_fresh()
	_check(sim.save_game() and sim.load_game() and sim.development_tier(0) == 1, "legacy HQ without tier fields rejected")
	_fresh()
	_check(sim.develop(1), "destroyed HQ fixture could not develop")
	sim.entity_by_id(1)["hp"] = 0
	_advance(30)
	_check(sim.result != "" and not sim.history.any(func(line): return line.contains("扩建完成")), "destroyed HQ completed development")


func _test_production():
	_fresh()
	sim.entity_by_id(1)["tier"] = 2
	var b = sim._add_entity("barracks", 0, Vector2(430, 520))
	sim.rebuild_navigation()
	_check(not sim.train(1, "archer") and not sim.train(2, "archer") and not sim.train(b["id"], "unknown"), "wrong building/team/kind accepted")
	_check(sim.set_rally(b["id"], Vector2(650, 480)), "roster rally failed")
	var before = sim.population(0)
	_check(sim.train(b["id"], "archer") and sim.train(b["id"], "cavalry"), "unlocked roster training failed")
	_check(sim.population(0) == before + 2, "mixed queue did not reserve population")
	_advance(25)
	var roster = sim.entities.filter(func(e): return e["team"] == 0 and e["kind"] in ["archer", "cavalry"])
	_check(roster.size() == 2 and sim.population(0) == before + 2, "mixed production lost/duplicated units")
	for e in roster:
		_check(e["pos"].distance_to(Vector2(650, 480)) < 75, "new unit failed to follow rally")
	var ids = roster.map(func(e): return e["id"])
	ids.append(4)
	sim.order_move(ids, Vector2(690, 420), 0, true)
	for e in roster:
		_check(e["order"] == "attack_move", "new combat kind excluded from attack move")
	_check(sim.entity_by_id(4)["order"] == "move", "worker became a combat unit")
	sim.order_stop(ids)
	_check(roster.all(func(e): return e["order"] == "idle"), "stop ignored new military kinds")
	var cap = sim.config["population_cap"]
	sim.config["population_cap"] = sim.population(0)
	_check(not sim.train(b["id"], "archer"), "new kind bypassed population cap")
	sim.config["population_cap"] = cap
	_check(sim.save_game() and sim.load_game(), "mixed roster save failed")
	for e in roster:
		_check(sim.entity_by_id(e["id"]).get("kind") == e["kind"], "saved new unit changed kind")
	_check(sim.development_tier(0) == 2, "roster save lost unlock tier")


func _duel(first, second):
	_fresh()
	sim.entities = sim.entities.filter(func(e): return not sim.is_unit(e))
	var a = sim._add_entity(first, 0, Vector2(480, 820))
	var b = sim._add_entity(second, 1, Vector2(660, 820))
	sim.order_attack([a["id"]], b["id"])
	sim.order_attack([b["id"]], a["id"], 1)
	_advance(20)
	_check(a["hp"] > 0 and b["hp"] <= 0, "%s failed positional counter test against %s (hp %.1f / %.1f)" % [first, second, a["hp"], b["hp"]])
	print("Duel %s vs %s: remaining HP %.1f / %.1f" % [first, second, a["hp"], b["hp"]])


func _test_combat():
	_duel("soldier", "cavalry")
	_duel("archer", "soldier")
	_duel("cavalry", "archer")
	_fresh()
	var a = sim._add_entity("archer", 0, Vector2(480, 820))
	var b = sim._add_entity("soldier", 1, Vector2(660, 820))
	sim.order_attack([a["id"]], b["id"])
	sim._combat(a, 0.1)
	_check(is_equal_approx(b["hp"], 71.0) and a["pos"] == Vector2(480, 820), "ranged bonus not applied from stand-off distance")
	a["cooldown"] = 0
	b["pos"] = Vector2(720, 820)
	sim._combat(a, 0.1)
	_check(is_equal_approx(b["hp"], 71.0), "archer fired beyond range")
	_fresh()
	var rider = sim._add_entity("cavalry", 0, Vector2(480, 820))
	var market = sim._add_entity("market", 1, Vector2(660, 820))
	sim.rebuild_navigation()
	sim.order_attack([rider["id"]], market["id"])
	_advance(35)
	_check(market["hp"] <= 0, "short-range cavalry cannot strike blocked building footprint")


func _test_territory_and_ai():
	for kind in ["archer", "cavalry"]:
		_fresh()
		var d = sim.districts[0]
		d["owner"] = 1
		sim._add_entity(kind, 0, d["area"].get_center())
		sim.territory.step(sim, 1)
		_check(sim.territory.report(sim, d)["blocked"], "new combat kind failed blockade")
		sim.territory.step(sim, 14)
		_check(d["owner"] == 0, "new combat kind failed occupation")
		var enemy = sim._add_entity(kind, 1, Vector2(1230, 360))
		sim._add_entity(kind, 0, Vector2(1350, 370))
		sim.commander.refresh(sim)
		_check(sim.ai_plan.get("mode") == "base" and sim.ai_plan["units"].has(enemy["id"]), "new kinds excluded from AI threat/army")


func _test_ai_development():
	sim.new_game()
	sim.set_next_attack(INF)
	_advance(420)
	var kinds = sim.commander.army(sim).map(func(e): return e["kind"])
	_check(sim.development_tier(1) == 2 and kinds.has("archer") and kinds.has("cavalry"), "AI failed normal-cost development and mixed production")
	_check(kinds.count("siege") == 1, "AI failed normal-cost capped siege production")
	_check(sim.development_tier(0) == 1, "AI upgraded player HQ")
	for r in sim.resources:
		_check(r.values().all(func(value): return value >= 0), "AI spent resources below zero")
	print("AI development at 420 seconds: tier %d, army %s" % [sim.development_tier(1), kinds])
