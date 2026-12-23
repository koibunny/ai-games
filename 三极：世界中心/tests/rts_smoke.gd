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
	_test_economy_and_building()
	_test_market_income()
	_test_navigation()
	_test_save()
	_test_complete_match()
	_test_enemy_raid()
	if failures.is_empty():
		print("RTS smoke test passed: gathering, construction, training, ownership/rent, bridge navigation, save/load and complete match.")
		quit(0)
	else:
		for message in failures:
			push_error(message)
		quit(1)


func _advance(seconds):
	for i in range(int(seconds * 10)):
		sim.step(0.1)


func _check(condition, message):
	if not condition:
		failures.append(message)


func _test_economy_and_building():
	sim.new_game()
	var before = sim.resources[0]["industry"]
	sim.order_gather([4], 201)
	_advance(20)
	_check(sim.resources[0]["industry"] > before and sim.milestones["gather"], "worker must return gathered resources to HQ")
	var before_money = sim.resources[0]["money"]
	_check(sim.place_building("barracks", Vector2(825, 450), [6]) == -1, "river construction must be rejected")
	_check(sim.resources[0]["money"] == before_money, "invalid placement must not charge resources")
	var building_id = sim.place_building("barracks", Vector2(430, 520), [6])
	_check(building_id > 0, "valid construction failed")
	_advance(20)
	var building = sim.entity_by_id(building_id)
	_check(not building.is_empty() and building["complete"], "worker did not complete construction")
	_check(sim.train(building_id, "soldier"), "completed barracks must train soldiers")
	_check(not sim.train(2, "worker"), "cannot train units in enemy HQ")
	var population = sim.population(0)
	_advance(7)
	_check(sim.population(0) == population, "queued unit must turn into a live unit without changing reserved population")
	_check(sim.milestones["train"], "training completion was not recorded")
	_check(not sim.buy_district(0), "distant land purchase must be rejected")
	sim.order_move([7], Vector2(615, 310))
	_advance(5)
	_check(sim.buy_district(0), "nearby neutral territory purchase failed")
	_check(not sim.buy_district(0), "owned territory cannot be bought again")
	var rent_before = sim.resources[0]["money"]
	sim.rent_boost = 0
	sim._collect_rent()
	_check(sim.resources[0]["money"] == rent_before + 14 + 30, "owned territory must pay configured rent")
	sim.paused = true
	var elapsed_before = sim.elapsed
	_advance(5)
	_check(sim.elapsed == elapsed_before, "pause must stop the simulation")
	sim.paused = false


func _test_navigation():
	sim.new_game()
	_check(not sim.navigation.is_point_solid(Vector2i(26, 32)), "new game must clear previous building obstacles")
	_check(not sim.navigation.is_point_solid(Vector2i(38, 20)), "new game must clear previous market obstacles")
	sim.order_move([7], Vector2(1080, 650))
	var unit = sim.entity_by_id(7)
	_check(not unit["path"].is_empty(), "cross-river order needs a path")
	for point in unit["path"]:
		_check(not sim.is_water(point), "path crossed water instead of a bridge")
	_advance(20)
	_check(unit["pos"].distance_to(Vector2(1080, 650)) < 40, "unit failed to reach cross-river destination")


func _test_market_income():
	sim.new_game()
	sim.order_move([7], Vector2(615, 310))
	_advance(5)
	_check(sim.buy_district(0), "market test land purchase failed")
	sim.order_move([7], Vector2(690, 250))
	_advance(2)
	var market_id = sim.place_building("market", Vector2(620, 330), [6])
	_check(market_id > 0, "market placement inside owned land failed")
	_advance(25)
	var market = sim.entity_by_id(market_id)
	_check(not market.is_empty() and market["complete"], "market construction failed")
	var before = sim.resources[0]["money"]
	sim._collect_rent()
	_check(sim.resources[0]["money"] == before + 14 + 60, "completed market must increase district rent")


func _test_save():
	sim.new_game()
	sim.order_gather([4], 201)
	_advance(4)
	var saved = sim.entities.duplicate(true)
	var elapsed = sim.elapsed
	_check(sim.save_game(), "RTS save failed")
	_advance(3)
	_check(sim.load_game(), "RTS load failed")
	_check(sim.entities == saved and is_equal_approx(sim.elapsed, elapsed), "save/load lost live orders or positions")
	_check(sim.paused, "loaded matches should be paused")
	sim.paused = false
	_advance(15)
	_check(sim.milestones["gather"], "loaded worker order must resume correctly")


func _test_complete_match():
	sim.new_game(73)
	sim.order_gather([4], 201)
	sim.order_gather([5], 202)
	var barracks_id = sim.place_building("barracks", Vector2(430, 520), [6])
	sim.order_move([7], Vector2(615, 310))
	var builder_reassigned = false
	var assault_started = false
	for tick in range(6000):
		if sim.result != "":
			break
		if tick % 10 == 0:
			if sim.districts[0]["owner"] == -1 and sim.purchase_reason(0) == "":
				sim.buy_district(0)
			var building = sim.entity_by_id(barracks_id)
			if not building.is_empty() and building["complete"]:
				if not builder_reassigned:
					sim.order_gather([6], 202)
					builder_reassigned = true
				if building["queue"].size() < 2:
					sim.train(barracks_id, "soldier")
			var army = []
			for e in sim.entities:
				if e["team"] == 0 and e["kind"] == "soldier":
					army.append(e["id"])
			if army.size() >= 15 or assault_started:
				assault_started = true
				var defenders = []
				var attackers = army
				if army.size() > 5:
					defenders = army.slice(army.size() - 5)
					attackers = army.slice(0, army.size() - 5)
					if tick % 50 == 0:
						sim.order_move(defenders, Vector2(320, 470))
				var enemy_hq = sim._hq(1)
				if not enemy_hq.is_empty():
					sim.order_move(attackers, enemy_hq["pos"], 0, true)
		sim.step(0.1)
	_check(sim.result != "", "scripted RTS match did not finish within ten minutes")
	_check(sim.milestones["gather"] and sim.milestones["build"] and sim.milestones["train"] and sim.milestones["land"] and sim.milestones["rent"], "full match skipped an economic milestone")
	_check(sim.result.begins_with("胜利"), "economy and army strategy should win the deterministic smoke match")
	for r in sim.resources:
		for value in r.values():
			_check(value >= 0, "resources went negative")
	print("RTS full match: %.1f seconds, %s" % [sim.elapsed, sim.result])


func _test_enemy_raid():
	sim.new_game(209)
	_advance(300)
	_check(sim.next_attack > float(sim.config["ai_first_attack"]), "enemy AI did not launch a raid")
	_check(sim.result.begins_with("失败"), "undefended HQ should eventually fall to enemy raids")
	print("RTS defense check: %.1f seconds, %s" % [sim.elapsed, sim.result])
