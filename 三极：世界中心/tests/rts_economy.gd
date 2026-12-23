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
	_test_upgrades()
	_test_blockade()
	_test_capture_rules()
	_test_save_and_pause()
	_test_real_economic_attack()
	_test_ai()
	if failures.is_empty():
		print("RTS economy passed: upgrades/costs, income breakdown, blockade, contested/fortified/retreat rules, capture, save migration, real economic attack, AI investment and raid choice.")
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


func _advance(seconds):
	for i in range(int(seconds * 10)):
		sim.step(0.1)


func _test_upgrades():
	_fresh()
	var d = sim.districts[0]
	sim.entity_by_id(7)["pos"] = Vector2(615, 310)
	_check(sim.buy_district(0), "initial territory purchase failed")
	var money = sim.resources[0]["money"]
	var cost = sim.territory.upgrade_cost(sim, d)
	_check(cost == 117 and sim.territory.upgrade(sim, 0), "level-2 upgrade failed")
	_check(d["level"] == 2 and sim.resources[0]["money"] == money - cost, "upgrade charged incorrectly")
	_check(sim.territory.report(sim, d)["base"] == 37, "level-2 rent rounding incorrect")
	_check(sim.territory.upgrade(sim, 0), "level-3 upgrade failed")
	_check(d["level"] == 3 and sim.territory.report(sim, d)["base"] == 50, "level-3 rent incorrect")
	money = sim.resources[0]["money"]
	_check(not sim.territory.upgrade(sim, 0) and sim.resources[0]["money"] == money, "max-level upgrade spent money")
	_check(not sim.territory.upgrade(sim, 1), "neutral land was upgraded")
	_check(not sim.territory.upgrade(sim, 0, 1), "enemy land was upgraded")
	d["level"] = 1
	sim.resources[0]["money"] = 0
	_check(not sim.territory.upgrade(sim, 0) and d["level"] == 1, "unaffordable upgrade mutated level")
	sim.resources[0]["money"] = 1000
	var market = sim._add_entity("market", 0, Vector2(650, 340))
	sim.rent_boost = 30
	var report = sim.territory.report(sim, d)
	_check(report["base"] == 25 and report["market"] == 25 and report["event"] == 25 and report["nation"] == 15 and report["money"] == 90, "rent components do not match payment")
	sim._collect_rent()
	_check(sim.resources[0]["money"] == 1104, "actual income differs from displayed breakdown")
	market["hp"] = 0
	_check(sim.territory.report(sim, d)["market"] == 0, "destroyed market still pays rent")


func _test_blockade():
	_fresh()
	var d = sim.districts[0]
	d["owner"] = 0
	sim.entity_by_id(11)["pos"] = d["area"].get_center()
	_check(not sim.territory.report(sim, d)["blocked"], "worker alone should not blockade")
	sim.entity_by_id(9)["pos"] = d["area"].get_center()
	sim.entity_by_id(7)["pos"] = d["area"].get_center() + Vector2(30, 0)
	sim.territory.step(sim, 4)
	_check(d["war_state"] == "contested" and d["capture_progress"] == 0, "defended district should contest and halt capture")
	_check(sim.territory.report(sim, d)["money"] == 0 and sim.territory.report(sim, d)["food"] == 0, "blockade must suspend both currencies")
	var money = sim.resources[0]["money"]
	var food = sim.resources[0]["food"]
	sim._collect_rent()
	_check(sim.resources[0]["money"] == money + 14 and sim.resources[0]["food"] == food, "blockade leaked income or removed nation base income")
	_check(not sim.territory.upgrade(sim, 0), "blockaded district was upgraded")
	sim.entity_by_id(9)["hp"] = 0
	sim.territory.step(sim, 0.1)
	_check(d["war_state"] == "peace" and sim.territory.report(sim, d)["money"] == 30, "dead attacker did not release blockade")
	_check(sim.history.filter(func(line): return line.contains("遭敌军封锁")).size() == 1, "blockade alert was duplicated every tick")


func _test_capture_rules():
	_fresh()
	var d = sim.districts[0]
	d["owner"] = 1
	d["level"] = 2
	sim.entity_by_id(7)["pos"] = d["area"].get_center()
	var market = sim._add_entity("market", 1, Vector2(650, 340), false)
	sim.territory.step(sim, 20)
	_check(d["owner"] == 1 and d["war_state"] == "fortified" and d["capture_progress"] == 0, "enemy worksite should prevent capture until destroyed")
	market["hp"] = 0
	sim.territory.step(sim, 6)
	_check(d["capture_progress"] == 6, "unopposed capture did not progress")
	sim.entity_by_id(9)["pos"] = Vector2(690, 300)
	sim.territory.step(sim, 5)
	_check(d["capture_progress"] == 6 and d["owner"] == 1, "defender failed to pause existing capture")
	sim.entity_by_id(7)["pos"] = Vector2(450, 400)
	sim.territory.step(sim, 1)
	_check(d["capture_progress"] == 0 and d["capture_team"] == -1, "attacker retreat did not reset progress")
	sim.entity_by_id(9)["pos"] = Vector2(1200, 400)
	sim.entity_by_id(7)["pos"] = d["area"].get_center()
	sim.territory.step(sim, 14)
	_check(d["owner"] == 1, "capture completed before configured duration")
	sim.territory.step(sim, 1)
	_check(d["owner"] == 0 and d["level"] == 2 and d["capture_progress"] == 0, "capture failed to transfer ownership and preserve investment")
	_check(sim.territory.report(sim, d)["money"] == 44, "captured district did not pay new owner")
	var neutral = sim.districts[1]
	sim.entity_by_id(8)["pos"] = neutral["area"].get_center()
	sim.territory.step(sim, 30)
	_check(neutral["owner"] == -1, "military presence bypassed neutral purchase")


func _test_save_and_pause():
	_fresh()
	var d = sim.districts[0]
	d["owner"] = 1
	d["level"] = 3
	sim.entity_by_id(7)["pos"] = d["area"].get_center()
	_advance(4)
	sim.paused = true
	var saved = sim.districts.duplicate(true)
	var clock = sim.ai_economy_clock
	_check(not sim.territory.upgrade(sim, 0) and not sim.buy_district(1), "paused investment mutated economy")
	_advance(3)
	_check(sim.districts == saved, "paused capture advanced")
	_check(sim.save_game() and sim.load_game(), "territory save/load failed")
	_check(sim.districts == saved and sim.ai_economy_clock == clock and sim.paused, "load lost capture/upgrade/AI timing")
	sim.paused = false
	_advance(12)
	_check(sim.districts[0]["owner"] == 0, "saved capture failed to resume")
	for land in sim.districts:
		for key in ["level", "capture_team", "capture_progress", "war_state"]:
			land.erase(key)
	_check(sim.save_game() and sim.load_game(), "legacy district save rejected")
	_check(sim.districts[0]["owner"] == 0 and sim.districts[0]["level"] == 1 and sim.districts[0]["capture_progress"] == 0, "legacy territory defaults incorrect")


func _test_real_economic_attack():
	_fresh()
	sim.entities = sim.entities.filter(func(e): return e["team"] == 0 or not sim.is_unit(e))
	var d = sim.districts[0]
	d["owner"] = 1
	d["level"] = 3
	var market = sim._add_entity("market", 1, Vector2(620, 320))
	var market_id = market["id"]
	sim.rebuild_navigation()
	sim.order_move([7, 8], d["area"].get_center(), 0, true)
	_advance(60)
	_check(sim.entity_by_id(market_id).is_empty(), "real soldiers failed to destroy economic facility")
	_check(d["owner"] == 0 and d["level"] == 3, "real combat and occupation did not capture upgraded territory")
	_check(sim.history.any(func(line): return line.contains("领地易主")), "economic conquest lacks player feedback")
	print("Real economic raid captured upgraded district after destroying its market.")


func _test_ai():
	sim.new_game()
	sim.set_next_attack(INF)
	_advance(150)
	var owned = sim.districts.filter(func(d): return d["owner"] == 1)
	var improved = owned.filter(func(d): return d["level"] > 1)
	var markets = sim.entities.filter(func(e): return e["team"] == 1 and e["kind"] == "market" and e["complete"])
	print("AI investment at 150 seconds: %d properties, %d upgraded, %d completed markets" % [owned.size(), improved.size(), markets.size()])
	_check(not owned.is_empty() and not improved.is_empty() and not markets.is_empty(), "AI failed to buy, upgrade and construct a market using real actions")
	_check(not sim.milestones["land"] and not sim.milestones["build"], "AI investment polluted player tutorial milestones")
	for r in sim.resources:
		for amount in r.values():
			_check(amount >= 0, "AI spending caused negative resources")
	sim.districts[0]["owner"] = 0
	sim.districts[1]["owner"] = 0
	sim.districts[1]["level"] = 3
	_check(sim.territory.raid_goal(sim)["id"] == 1, "AI did not prioritize higher-income enemy district")
	sim.set_next_attack(sim.elapsed)
	sim.step(0.1)
	_check(sim.ai_plan.get("district") == 1 and not sim.ai_plan.get("units", []).is_empty(), "AI raid did not issue an economic-target command")
