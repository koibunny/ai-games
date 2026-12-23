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
	_test_priorities()
	_test_reinforcement()
	_test_scout_isolation()
	_test_real_rescue()
	_test_recovery_and_save()
	if failures.is_empty():
		print("RTS AI passed: base/territory priorities, raid/scout isolation, stable orders, reinforcement, real rescue, recovery, pause/save migration, no free army or resources.")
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


func _test_priorities():
	_fresh()
	sim.districts[2]["owner"] = 1
	sim.districts[3]["owner"] = 1
	sim.entity_by_id(7)["pos"] = Vector2(960, 250)
	sim.entity_by_id(8)["pos"] = Vector2(970, 700)
	var before = sim.resources.duplicate(true)
	var count = sim.entities.size()
	_check(sim.commander.refresh(sim), "blocked property did not trigger defense")
	_check(sim.ai_plan.get("district") == 3 and sim.ai_plan.get("mode") == "defend", "defense did not prioritize valuable property")
	var paths = sim.entity_by_id(9)["path"].duplicate()
	var logs = sim.history.size()
	sim.commander.refresh(sim)
	_check(sim.entity_by_id(9)["path"] == paths and sim.history.size() == logs, "stable defense reset paths or spammed logs")
	sim.set_next_attack(sim.elapsed)
	sim.step(0.1)
	_check(sim.ai_plan.get("mode") == "defend", "timed raid overrode rescue")
	sim.territory.ai_step(sim)
	_check(sim.entity_by_id(9)["order"] == "attack_move", "economy stole a defender")
	sim.entity_by_id(7)["pos"] = Vector2(1310, 350)
	sim.commander.refresh(sim)
	_check(sim.ai_plan.get("mode") == "base", "HQ emergency did not override property defense")
	_check(sim.entities.size() == count and sim.resources == before, "commander created units or resources")
	sim.entity_by_id(7)["hp"] = 0
	sim.entity_by_id(8)["hp"] = 0
	sim.commander.refresh(sim)
	_check(sim.ai_plan.is_empty(), "resolved defense did not release units")
	_check(sim.entity_by_id(9)["order"] == "idle", "released soldier retained obsolete rescue order")


func _test_reinforcement():
	_fresh()
	sim.districts[2]["owner"] = 1
	sim.entity_by_id(7)["pos"] = Vector2(960, 250)
	sim.entity_by_id(10)["hp"] = 0
	sim.commander.refresh(sim)
	_check(sim.ai_plan["units"].size() == 1, "dead soldier assigned to rescue")
	var reinforcement = sim._add_entity("soldier", 1, Vector2(1190, 460))
	sim.commander.refresh(sim)
	_check(sim.ai_plan["units"].has(reinforcement["id"]) and reinforcement["order"] == "attack_move", "new soldier did not reinforce active defense")
	sim.entity_by_id(9)["hp"] = 0
	sim.commander.refresh(sim)
	_check(not sim.ai_plan["units"].has(9), "dead responder retained in mission")


func _test_real_rescue():
	_fresh()
	var d = sim.districts[2]
	d["owner"] = 1
	sim.entity_by_id(7)["pos"] = Vector2(990, 270)
	sim.entity_by_id(7)["hp"] = 30
	sim.entity_by_id(9)["pos"] = Vector2(1170, 280)
	sim.entity_by_id(10)["pos"] = Vector2(1170, 315)
	sim.territory.step(sim, 0.1)
	_check(sim.territory.report(sim, d)["blocked"], "rescue fixture not blockaded")
	sim.elapsed = 20
	sim.ai_economy_clock = 5
	_advance(12)
	_check(sim.entity_by_id(7).is_empty(), "real rescue failed to eliminate attacker")
	_check(d["owner"] == 1 and not sim.territory.report(sim, d)["blocked"], "real rescue failed to protect ownership and income")
	_check(not sim.history.any(func(line): return line.contains("解围北岸商街")), "AI rescue plan leaked through player reports")
	print("Actual defensive movement and combat cleared a blockade and preserved the property.")


func _test_scout_isolation():
	_fresh()
	sim.districts[2]["owner"] = 1
	sim.entity_by_id(7)["pos"] = Vector2(960, 250)
	sim.commander.refresh(sim)
	var goal = sim.entity_by_id(9)["march_goal"]
	sim.territory.ai_step(sim)
	_check(sim.entity_by_id(9)["march_goal"] == goal and sim.districts[3]["owner"] == -1, "neutral purchase diverted an assigned defender")
	_fresh()
	sim.entity_by_id(9)["hp"] = 0
	sim.entity_by_id(10)["hp"] = 0
	sim.entity_by_id(7)["pos"] = Vector2(1310, 350)
	sim.commander.refresh(sim)
	_check(sim.ai_plan.get("units", []).is_empty(), "empty defense invented responders")
	var unit = sim._add_entity("soldier", 1, Vector2(1230, 400))
	sim.commander.refresh(sim)
	_check(sim.ai_plan["units"].has(unit["id"]) and unit["order"] == "attack_move", "first available reinforcement was not dispatched")


func _test_recovery_and_save():
	_fresh()
	# This strategy fixture represents land already charted by earlier scouts.
	sim.fog.explored[1].fill(1)
	var d = sim.districts[2]
	d["owner"] = 1
	sim.territory.step(sim, 0.1)
	d["owner"] = 0
	sim.districts[1]["owner"] = 0
	sim.districts[1]["level"] = 3
	sim.commander.raid(sim)
	_check(sim.ai_plan.get("mode") == "recover" and sim.ai_plan.get("district") == 2, "lost property did not take priority over richer raid target")
	var plan = sim.ai_plan.duplicate(true)
	sim.paused = true
	_advance(10)
	_check(sim.ai_plan == plan and sim.elapsed == 0, "paused AI advanced")
	_check(sim.save_game() and sim.load_game(), "AI save failed")
	_check(sim.ai_plan == plan and sim.districts[2]["ai_claimed"], "save lost mission or ownership memory")
	sim.paused = false
	_advance(30)
	_check(sim.districts[2]["owner"] == 1, "real counterattack did not recapture lost land")
	sim.commander.refresh(sim)
	_check(sim.ai_plan.is_empty(), "completed recovery kept obsolete mission")
	sim.commander.raid(sim)
	_check(sim.ai_plan.get("mode") == "raid" and sim.ai_plan.get("district") == 1, "AI failed to resume regular attacks after recovery")
	_check(sim.save_game(), "migration fixture save failed")
	var file = FileAccess.open(sim.SAVE_PATH, FileAccess.READ)
	var state = file.get_var(false)
	file.close()
	state.erase("ai_plan")
	for land in state["districts"]:
		land.erase("ai_claimed")
	file = FileAccess.open(sim.SAVE_PATH, FileAccess.WRITE)
	file.store_var(state)
	file.close()
	_check(sim.load_game(), "old AI save rejected")
	_check(sim.ai_plan.is_empty() and sim.districts[2]["ai_claimed"] and not sim.districts[1]["ai_claimed"], "legacy ownership memory incorrectly inferred")
	sim.new_game()
	_check(sim.ai_plan.is_empty() and not sim.districts.any(func(land): return land["ai_claimed"]), "new game retained AI memory")
