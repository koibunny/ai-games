extends SceneTree

const Simulation = preload("res://scripts/rts/simulation.gd")
var sim
var failures = []
var minimum_spacing = INF
var overlap_pairs = {}


func _initialize():
	call_deferred("_run")


func _run():
	sim = Simulation.new()
	root.add_child(sim)
	sim.set_process(false)
	sim.ai_personality_locked = "balanced"
	_test_bridge(310)
	_test_bridge(650)
	_test_busy_resources()
	_test_rally_batches()
	_test_blocked_production()
	_test_building_occupancy()
	_test_pause_and_save()
	_test_legacy_overlap()
	_test_cross_swap()
	_test_shared_click()
	_test_legacy_path()
	if failures.is_empty():
		print("RTS traffic passed: two-way bridges, resource traffic, rally batches, blocked/released production, placement occupancy, pause/save, cross-swap deadlock recovery, shared-click settle and legacy overlap recovery.")
		print("Minimum moving-unit separation in traffic scenarios: %.3f" % minimum_spacing)
		quit(0)
	else:
		for message in failures:
			push_error(message)
		quit(1)


func _fresh():
	sim.new_game()
	sim.entities = sim.entities.filter(func(e): return not sim.is_unit(e))
	sim.ai_clock = -10000
	sim.set_next_attack(INF)


func _check(condition, message):
	if not condition and not failures.has(message):
		failures.append(message)


func _advance(seconds, check_space = true):
	for tick in range(int(seconds * 10)):
		sim.step(0.1)
		if check_space:
			var units = sim.entities.filter(func(e): return sim.is_unit(e))
			var seen = {}
			for i in range(units.size()):
				var e = units[i]
				_check(sim.traffic.can_stand(sim, e["pos"]), "unit entered water/building/map edge")
				for j in range(i + 1, units.size()):
					if float(e.get("ghost_until", 0.0)) > sim.elapsed or float(units[j].get("ghost_until", 0.0)) > sim.elapsed:
						continue
					var distance = e["pos"].distance_to(units[j]["pos"])
					minimum_spacing = minf(minimum_spacing, distance)
					var key = "%d|%d" % [mini(e["id"], units[j]["id"]), maxi(e["id"], units[j]["id"])]
					if distance < sim.traffic.SPACING - 0.01:
						overlap_pairs[key] = overlap_pairs.get(key, 0.0) + 0.1
						seen[key] = true
						_check(overlap_pairs[key] <= 3.0, "units stayed overlapped: %s (%s vs %s)" % [key, e["pos"], units[j]["pos"]])
			for key in overlap_pairs.keys():
				if not seen.has(key):
					overlap_pairs.erase(key)


func _test_bridge(y):
	_fresh()
	var west = []
	var east = []
	for i in range(12):
		west.append(sim._add_entity("worker", 0, Vector2(580 + (i % 4) * 28, y - 28 + int(i / 4) * 28))["id"])
		east.append(sim._add_entity("worker", 0, Vector2(990 + (i % 4) * 28, y - 28 + int(i / 4) * 28))["id"])
	sim.order_move(west, Vector2(1090, y))
	sim.order_move(east, Vector2(560, y))
	_advance(45)
	var reached = 0
	for id in west + east:
		var e = sim.entity_by_id(id)
		if e["pos"].distance_to(e["march_goal"]) < 24:
			reached += 1
	_check(reached == 24, "two-way bridge %d jammed: %d/24 arrived" % [y, reached])
	print("Bridge %d: %d/24 reached destination" % [y, reached])


func _test_busy_resources():
	_fresh()
	var workers = []
	for i in range(8):
		workers.append(sim._add_entity("worker", 0, Vector2(170 + i * 24, 560))["id"])
	var before = sim.resources[0]["industry"]
	sim.order_gather(workers, 201)
	_advance(65)
	_check(sim.resources[0]["industry"] >= before + 8 * 12, "crowded workers did not deliver resources")
	var productive = 0
	for id in workers:
		var e = sim.entity_by_id(id)
		if e.get("deliveries", 0) > 0:
			productive += 1
	_check(productive == 8, "one or more workers starved in resource traffic")
	print("Resource traffic: %d/8 workers delivered" % productive)


func _test_rally_batches():
	_fresh()
	var barracks = sim._add_entity("barracks", 0, Vector2(430, 520))
	sim.rebuild_navigation()
	sim.resources[0] = {"money": 10000, "food": 10000, "industry": 10000}
	sim.set_rally(barracks["id"], Vector2(670, 470))
	for batch in range(3):
		for i in range(3):
			_check(sim.train(barracks["id"], "soldier"), "rally batch training failed")
		_advance(21)
	_advance(10)
	var troops = sim.entities.filter(func(e): return e["kind"] == "soldier" and e["team"] == 0)
	_check(troops.size() == 9, "rally batches lost units")
	for e in troops:
		_check(e["pos"].distance_to(barracks["rally"]) < 100, "reinforcement failed to assemble near rally")
		_check(e["order"] == "idle", "reinforcement stuck moving at rally")


func _test_blocked_production():
	_fresh()
	var barracks = sim._add_entity("barracks", 0, Vector2(430, 520))
	sim.rebuild_navigation()
	_check(sim.train(barracks["id"], "soldier"), "blocked-exit training failed")
	var origin = barracks["pos"] + Vector2(0, 70)
	var base = sim._walkable_cell(origin)
	var blockers = []
	for y in range(-8, 9, 2):
		for x in range(-8, 9, 2):
			var p = sim.navigation.get_point_position(base + Vector2i(x, y))
			if p.distance_to(origin) <= 128 and sim.traffic.can_stand(sim, p):
				blockers.append(sim._add_entity("worker", 0, p))
	var money = sim.resources[0]["money"]
	_advance(6.8)
	_check(barracks["queue"].size() == 1 and barracks.get("spawn_blocked", false), "blocked production lost queued unit")
	_check(sim.resources[0]["money"] == money, "blocked queue charged twice")
	_check(barracks["queue"][0]["remaining"] == 0, "blocked timer should stop at zero")
	var new_id = sim.next_id
	blockers.sort_custom(func(a, b): return a["pos"].distance_to(origin) < b["pos"].distance_to(origin))
	blockers[0]["hp"] = 0
	_advance(0.2)
	_check(barracks["queue"].is_empty() and not sim.entity_by_id(new_id).is_empty(), "freed exit did not release queued unit")
	_check(not barracks["spawn_blocked"], "blocked-exit flag was not cleared")


func _test_building_occupancy():
	sim.new_game()
	sim.entity_by_id(5)["pos"] = Vector2(430, 520)
	var money = sim.resources[0]["money"]
	_check(sim.construction_reason("barracks", Vector2(430, 520), [6]).contains("单位"), "construction failed to explain occupied footprint")
	_check(sim.place_building("barracks", Vector2(430, 520), [6]) == -1 and sim.resources[0]["money"] == money, "occupied construction must not charge")


func _test_pause_and_save():
	_fresh()
	var terrain_before = {}
	for y in range(60):
		for x in range(100):
			var cell = Vector2i(x, y)
			terrain_before[cell] = sim.navigation.is_point_solid(cell)
	var ids = []
	for i in range(6):
		ids.append(sim._add_entity("worker", 0, Vector2(540 + i * 24, 320))["id"])
	sim.order_move(ids, Vector2(1040, 310))
	_advance(2)
	sim.paused = true
	var saved = sim.entities.duplicate(true)
	_advance(2)
	_check(sim.entities == saved, "paused traffic changed positions/timers")
	_check(sim.save_game() and sim.load_game(), "traffic save/load failed")
	_check(sim.entities == saved and sim.paused, "load lost traffic state")
	sim.paused = false
	_advance(20)
	for id in ids:
		var e = sim.entity_by_id(id)
		_check(e["pos"].distance_to(e["march_goal"]) < 24, "loaded traffic did not resume")
	for y in range(60):
		for x in range(100):
			var cell = Vector2i(x, y)
			var p = sim.navigation.get_point_position(cell)
			if p.x > 500 and p.x < 1150:
				_check(sim.navigation.is_point_solid(cell) == terrain_before[cell], "temporary unit occupancy leaked into terrain")


func _test_legacy_overlap():
	_fresh()
	var ids = []
	for i in range(4):
		ids.append(sim._add_entity("worker", 0, Vector2(600, 472))["id"])
	sim.order_move(ids, Vector2(700, 470))
	_advance(10, false)
	for i in range(ids.size()):
		for j in range(i + 1, ids.size()):
			_check(sim.entity_by_id(ids[i])["pos"].distance_to(sim.entity_by_id(ids[j])["pos"]) >= sim.traffic.SPACING - 0.01, "legacy overlapping units could not separate")


func _test_cross_swap():
	_fresh()
	var a = sim._add_entity("soldier", 0, Vector2(640, 480))
	var b = sim._add_entity("soldier", 0, Vector2(700, 480))
	sim.order_move([a["id"]], Vector2(700, 480))
	sim.order_move([b["id"]], Vector2(640, 480))
	_advance(15)
	_check(a["order"] == "idle" and a["pos"].distance_to(a["march_goal"]) < 24, "swap A stuck: %s goal %s" % [a["pos"], a["march_goal"]])
	_check(b["order"] == "idle" and b["pos"].distance_to(b["march_goal"]) < 24, "swap B stuck: %s goal %s" % [b["pos"], b["march_goal"]])


func _test_shared_click():
	_fresh()
	var ids = []
	for i in range(6):
		ids.append(sim._add_entity("soldier", 0, Vector2(500 + (i % 3) * 24, 440 + int(i / 3) * 24))["id"])
	sim.order_move(ids, Vector2(700, 480))
	_advance(20)
	var settled = 0
	for id in ids:
		var e = sim.entity_by_id(id)
		if e["order"] == "idle" and e["pos"].distance_to(Vector2(700, 480)) < 60:
			settled += 1
	_check(settled == 6, "shared click group did not settle: %d/6" % settled)


func _test_legacy_path():
	_fresh()
	var unit = sim._add_entity("worker", 0, Vector2(550, 320))
	sim.order_move([unit["id"]], Vector2(700, 320))
	unit.erase("nav_goal")
	unit.erase("traffic_wait")
	var id = unit["id"]
	_check(sim.save_game() and sim.load_game(), "legacy moving state failed to load")
	unit = sim.entity_by_id(id)
	_check(unit.get("nav_goal") == unit["path"][-1], "legacy moving state lost its navigation goal")
	sim._add_entity("worker", 0, Vector2(616, 328))
	sim.paused = false
	_advance(10)
	_check(unit["pos"].distance_to(unit["march_goal"]) < 1, "legacy movement failed to detour after loading")
