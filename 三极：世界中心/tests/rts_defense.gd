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
	_test_construction_and_fire()
	_test_tower_save_and_fog()
	_test_repairs()
	_test_ai()
	_test_opening()
	if failures.is_empty():
		print("RTS defense passed: real tower construction, targeting/range/fog, no movement/production/capture, paid repairs/arrival/interrupt/pause/save, AI paid defense and opening comparison.")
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


func _test_construction_and_fire():
	_fresh()
	var before = sim.resources[0].duplicate()
	var id = sim.place_building("tower", Vector2(432, 352), [6])
	_check(id != -1, "legal tower placement failed")
	if id == -1:
		return
	var tower = sim.entity_by_id(id)
	_check(sim.resources[0]["money"] == before["money"] - 140 and sim.resources[0]["industry"] == before["industry"] - 90, "tower construction cost incorrect")
	var attacker = sim._add_entity("soldier", 1, Vector2(580, 352))
	sim.defense.step_tower(sim, tower, 2)
	_check(attacker["hp"] == 95 and sim.fog.radius(sim, tower) == 0, "unfinished tower fired or granted vision")
	attacker["hp"] = 0
	_advance(26)
	_check(tower["complete"] and not sim.milestones["build"], "tower not built by worker or skipped barracks tutorial")
	_check(sim.fog.radius(sim, tower) == 300, "completed tower lacks vision")
	var enemy_worker = sim._add_entity("worker", 1, Vector2(512, 352))
	attacker = sim._add_entity("archer", 1, Vector2(620, 352))
	sim.defense.step_tower(sim, tower, 2)
	_check(attacker["hp"] == 47 and enemy_worker["hp"] == 55, "tower did not prefer military target over nearer worker")
	var hp = attacker["hp"]
	sim.defense.step_tower(sim, tower, 0.1)
	_check(attacker["hp"] == hp, "tower ignored fire cooldown")
	attacker["pos"] = Vector2(680, 352)
	enemy_worker["hp"] = 0
	sim.defense.step_tower(sim, tower, 2)
	_check(attacker["hp"] == hp and tower["target"] == -1, "tower shot outside range")
	var enemy_market = sim._add_entity("market", 1, Vector2(550, 352))
	sim.defense.step_tower(sim, tower, 2)
	_check(enemy_market["hp"] == 340, "defensive tower attacked a building")
	var point = tower["pos"]
	sim.order_move([id], Vector2(600, 400), 0, true)
	_check(tower["pos"] == point and tower["path"].is_empty() and not sim.is_combat_unit(tower), "tower treated as mobile army")
	_check(not sim.train(id, "soldier") and not sim.set_rally(id, point), "tower allowed production or rally")
	sim.districts[0]["owner"] = 0
	tower["pos"] = sim.districts[0]["area"].get_center()
	attacker["pos"] = tower["pos"] + Vector2(60, 0)
	sim.territory.step(sim, 20)
	_check(sim.districts[0]["war_state"] == "fortified" and sim.districts[0]["owner"] == 0, "tower did not protect owned property from capture")
	tower["team"] = 1
	attacker["hp"] = 0
	sim.territory.step(sim, 20)
	_check(sim.districts[0]["owner"] == 0, "tower alone occupied hostile property")
	tower["hp"] = 0
	var worker_hp = sim.entity_by_id(4)["hp"]
	sim.defense.step_tower(sim, tower, 5)
	_check(sim.entity_by_id(4)["hp"] == worker_hp, "destroyed tower fired")


func _test_tower_save_and_fog():
	_fresh()
	sim.entities = sim.entities.filter(func(e): return not sim.is_unit(e))
	var tower = sim._add_entity("tower", 0, Vector2(432, 352))
	var target = sim._add_entity("soldier", 1, Vector2(620, 352))
	sim.rebuild_navigation()
	sim.step(0.1)
	var hp = target["hp"]
	var cooldown = tower["cooldown"]
	sim.paused = true
	_advance(3)
	_check(target["hp"] == hp and tower["cooldown"] == cooldown, "paused tower continued firing")
	_check(sim.save_game() and sim.load_game(), "tower save failed")
	tower = sim.entity_by_id(tower["id"])
	target = sim.entity_by_id(target["id"])
	_check(tower["cooldown"] == cooldown and tower["complete"], "tower save lost cooldown or completion")
	sim.paused = false
	sim.config["fog"]["radius"]["tower"] = 50
	sim.defense.step_tower(sim, tower, 2)
	_check(target["hp"] == hp, "tower fired through unavailable vision")
	sim.config["fog"]["radius"]["tower"] = 300
	sim.defense.step_tower(sim, tower, 2)
	_check(target["hp"] == hp - 18, "loaded tower failed to fire after reacquiring vision")


func _test_repairs():
	_fresh()
	var hq = sim.entity_by_id(1)
	var worker = sim.entity_by_id(4)
	hq["hp"] = 980
	worker["pos"] = Vector2(240, 470)
	worker["cargo"] = 12
	worker["cargo_kind"] = "industry"
	_check(not sim.defense.order_repair(sim, [7], 1) and not sim.defense.order_repair(sim, [4], 2), "non-worker or foreign repair accepted")
	var worksite = sim._add_entity("tower", 0, Vector2(432, 352), false)
	_check(not sim.defense.order_repair(sim, [4], worksite["id"]), "repair bypassed construction")
	var industry = sim.resources[0]["industry"]
	_check(sim.defense.order_repair(sim, [4], 1), "worker repair assignment failed")
	sim.defense.step_repair(sim, worker, 0.5)
	_check(hq["hp"] == 980 and sim.resources[0]["industry"] == industry, "repair charged before interval")
	sim.defense.order_repair(sim, [4], 1)
	sim.defense.step_repair(sim, worker, 0.5)
	_check(hq["hp"] == 988 and sim.resources[0]["industry"] == industry - 1, "repeat order reset repair timing or wrong charge")
	_advance(3)
	_check(hq["hp"] == 1000 and worker["order"] == "idle" and sim.resources[0]["industry"] == industry - 3, "repair exceeded max HP or charged after completion")
	_check(worker["cargo"] == 12, "repair discarded worker cargo")
	hq["hp"] = 960
	sim.resources[0]["industry"] = 0
	sim.defense.order_repair(sim, [4], 1)
	_advance(2)
	_check(hq["hp"] == 960 and worker["repair_starved"], "unfunded repair healed for free")
	sim.resources[0]["industry"] = 4
	_advance(1.2)
	_check(hq["hp"] == 968 and not worker["repair_starved"], "repair did not resume after industrial resupply")
	sim.paused = true
	var saved_hp = hq["hp"]
	var clock = worker["repair_clock"]
	_advance(3)
	_check(hq["hp"] == saved_hp and worker["repair_clock"] == clock and not sim.defense.order_repair(sim, [5], 1), "pause failed to freeze repairs")
	_check(sim.save_game() and sim.load_game(), "repair save failed")
	_check(sim.entity_by_id(4)["order"] == "repair" and sim.entity_by_id(4)["repair_clock"] == clock, "repair state not restored")
	sim.paused = false
	sim.order_stop([4])
	_advance(2)
	_check(sim.entity_by_id(1)["hp"] == saved_hp, "stopped worker kept repairing")
	sim.defense.order_repair(sim, [4], 1)
	sim.entity_by_id(1)["hp"] = 0
	sim.defense.step_repair(sim, sim.entity_by_id(4), 2)
	_check(sim.entity_by_id(4)["order"] == "idle", "repair resurrected a destroyed building")
	_fresh()
	sim.entity_by_id(1)["hp"] = 900
	sim.entity_by_id(4)["pos"] = Vector2(700, 470)
	industry = sim.resources[0]["industry"]
	sim.defense.order_repair(sim, [4], 1)
	_advance(1)
	_check(sim.entity_by_id(1)["hp"] == 900 and sim.resources[0]["industry"] == industry, "repair healed from outside work range")
	_advance(10)
	_check(sim.entity_by_id(1)["hp"] > 900, "worker failed to path to damaged building")


func _test_ai():
	sim.new_game()
	sim.set_next_attack(INF)
	_advance(300)
	var towers = sim.entities.filter(func(e): return e["team"] == 1 and e["kind"] == "tower")
	_check(towers.size() == 1 and towers[0]["complete"], "AI failed to pay and construct one tower")
	var hq = sim._hq(1)
	hq["hp"] = 920
	_advance(25)
	_check(hq["hp"] == 1000, "AI failed to dispatch real repair worker")
	_check(sim.entities.filter(func(e): return e["team"] == 1 and e["kind"] == "tower").size() == 1, "AI endlessly duplicated towers")
	for resources in sim.resources:
		_check(resources.values().all(func(amount): return amount >= 0), "AI defense spent resources below zero")


func _test_opening():
	sim.new_game(209)
	_check(sim.next_attack == 120, "new match opening buffer not applied")
	_advance(115)
	_check(sim.ai_plan.get("mode", "") != "assault" and sim.result == "", "AI launched timed attack before opening buffer")
	_advance(125)
	var unguarded = sim.elapsed
	_check(sim.result.begins_with("失败"), "new buffer removed consequences of neglecting defense")
	sim.new_game(209)
	var tower_id = sim.place_building("tower", Vector2(432, 352), [6])
	_check(tower_id != -1, "opening defensive build failed")
	_advance(240)
	var defended = sim.elapsed
	print("Opening comparison: no defense %.1fs; constructed tower %.1fs (%s)" % [unguarded, defended, sim.result if sim.result != "" else "HQ survived"])
	_check(defended > unguarded + 10, "real early tower failed to buy meaningful defense time")
	_fresh()
	sim.set_next_attack(77)
	_check(sim.save_game() and sim.load_game() and sim.next_attack == 77, "opening change overwrote existing save attack schedule")
