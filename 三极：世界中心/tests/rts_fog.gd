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
	_test_initial_and_scouting()
	_test_target_loss()
	_test_memory_and_save()
	_test_information_guards()
	if failures.is_empty():
		print("RTS fog passed: symmetric vision, scout exploration, dead/worksite sources, hidden targeting, last-seen search, attack-move resume, building memory, pause/save/legacy, construction/resource guards, AI intelligence and private reports.")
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


func _test_initial_and_scouting():
	_fresh()
	_check(sim.fog.sees_entity(sim, sim.entity_by_id(1)), "own HQ not visible")
	_check(not sim.fog.sees_entity(sim, sim.entity_by_id(2)) and not sim.fog.sees_entity(sim, sim.entity_by_id(1), 1), "initial enemy bases revealed")
	_check(not sim.fog.explored_point(sim, Vector2(1400, 800)), "unexplored east corner visible")
	_check(not sim.fog.knows_district(sim, sim.districts[3]), "undiscovered economic information exposed")
	var scout = sim._add_entity("cavalry", 0, Vector2(640, 640))
	sim.order_move([scout["id"]], Vector2(960, 650))
	_advance(8)
	_check(sim.fog.explored_point(sim, Vector2(960, 650)) and sim.fog.knows_district(sim, sim.districts[3]), "real scout movement failed to chart east bank")
	_check(sim.fog.radius(sim, scout) > sim.fog.radius(sim, sim.entity_by_id(7)), "cavalry has no scouting advantage")
	scout["hp"] = 0
	_check(not sim.fog.sees_point(sim, Vector2(1050, 750)), "dead scout still grants vision")
	_check(sim.fog.explored_point(sim, Vector2(960, 650)), "exploration forgotten after scout loss")
	var worksite = sim._add_entity("market", 0, Vector2(1400, 800), false)
	_check(not sim.fog.sees_point(sim, worksite["pos"]), "unfinished worksite revealed enemy area")
	worksite["complete"] = true
	_check(sim.fog.sees_point(sim, worksite["pos"]), "completed market failed to grant vision")


func _test_target_loss():
	_fresh()
	sim.order_attack([7], 2)
	_check(sim.entity_by_id(7)["order"] == "idle", "direct hidden target ID accepted")
	sim.order_attack([9], 1, 1)
	_check(sim.entity_by_id(9)["order"] == "idle", "AI bypassed hidden target restriction")
	var attacker = sim.entity_by_id(7)
	var enemy = sim.entity_by_id(9)
	attacker["pos"] = Vector2(650, 800)
	enemy["pos"] = Vector2(750, 800)
	sim.order_attack([7], 9)
	_check(attacker["order"] == "attack", "visible target rejected")
	var observed = enemy["pos"]
	enemy["pos"] = Vector2(1300, 800)
	var hp = enemy["hp"]
	sim._combat(attacker, 0.1)
	_check(enemy["hp"] == hp and attacker["order"] == "attack_move" and attacker["target"] == -1, "lost enemy remained live attack target")
	_check(attacker["march_goal"].distance_to(observed) < 30, "search followed hidden current position instead of last seen")
	sim.order_move([7], Vector2(960, 650), 0, true)
	enemy["pos"] = Vector2(740, 800)
	sim._attack_move(attacker, 0.1)
	_check(attacker["target"] == 9, "attack move failed to acquire visible enemy")
	var goal = attacker["march_goal"]
	enemy["pos"] = Vector2(1300, 800)
	sim._attack_move(attacker, 0.1)
	_check(attacker["target"] == -1 and attacker["march_goal"] == goal, "attack move lost original destination when enemy disappeared")
	enemy["pos"] = Vector2(740, 800)
	sim.order_attack([7], 9)
	enemy["pos"] = Vector2(1300, 800)
	enemy["hp"] = 0
	sim._combat(attacker, 0.1)
	_check(attacker["order"] == "attack_move" and attacker["march_goal"].distance_to(Vector2(740, 800)) < 30, "unseen target death changed last-seen search into omniscient cancellation")


func _test_memory_and_save():
	_fresh()
	var scout = sim.entity_by_id(7)
	scout["pos"] = Vector2(1110, 460)
	sim.fog.refresh(sim)
	_check(sim.fog.buildings[0].has(2), "visible enemy building not remembered")
	scout["pos"] = Vector2(410, 410)
	sim.fog.refresh(sim)
	_check(not sim.fog.sees_entity(sim, sim.entity_by_id(2)) and sim.fog.buildings[0].has(2), "building memory missing after retreat")
	var original = sim.fog.buildings[0][2].duplicate(true)
	sim.entity_by_id(2)["pos"] = Vector2(1400, 470)
	sim.entity_by_id(2)["hp"] = 0
	sim.fog.refresh(sim)
	_check(sim.fog.buildings[0][2] == original, "unseen building movement/death updated remembered intelligence")
	_check(not original.has("hp") and not original.has("queue"), "building memory stores live combat or production details")
	sim.paused = true
	var remembered = sim.fog.save_state()
	_advance(5)
	_check(sim.fog.save_state() == remembered, "paused exploration changed")
	_check(sim.save_game() and sim.load_game(), "fog save failed")
	_check(sim.fog.save_state() == remembered and sim.paused, "fog save lost explored land or stale building memory")
	sim.entity_by_id(7)["pos"] = Vector2(1110, 460)
	sim.fog.refresh(sim)
	_check(not sim.fog.buildings[0].has(2), "revisited destroyed building was not removed from memory")
	var file = FileAccess.open(sim.SAVE_PATH, FileAccess.READ)
	var state = file.get_var(false)
	file.close()
	state.erase("fog")
	file = FileAccess.open(sim.SAVE_PATH, FileAccess.WRITE)
	file.store_var(state)
	file.close()
	_check(sim.load_game(), "legacy save without fog rejected")
	_check(not sim.fog.explored_point(sim, Vector2(1330, 460)), "legacy save granted unexplored enemy vision")
	sim.new_game()
	_check(sim.fog.buildings[0].is_empty(), "new game retained old building intelligence")


func _test_information_guards():
	_fresh()
	var before = sim.history.size()
	sim.develop(2, 1)
	sim.commander.raid(sim)
	_check(sim.history.size() == before, "private enemy research/military plan leaked into player history")
	sim.districts[3]["owner"] = 0
	_check(sim.construction_reason("market", Vector2(1050, 655), [4]).contains("侦察"), "blind remote construction exposed unseen occupancy")
	sim.order_gather([4], 203)
	_check(sim.entity_by_id(4)["order"] == "idle", "unexplored resource ID accepted")
	sim.districts[0]["owner"] = 0
	sim.districts[0]["level"] = 3
	sim.districts[3]["owner"] = -1
	_check(sim.territory.raid_goal(sim).is_empty(), "AI chose unseen high-income land")
	sim.entity_by_id(9)["pos"] = Vector2(690, 310)
	sim.fog.refresh(sim)
	_check(sim.territory.raid_goal(sim).get("id") == 0, "AI failed to act on scouted property")
	_fresh()
	var enemy = sim.entity_by_id(9)
	enemy["pos"] = Vector2(400, 470)
	sim.order_attack([9], 1, 1)
	sim._combat(enemy, 0.1)
	enemy["cooldown"] = 0
	sim._combat(enemy, 0.1)
	_check(sim.history.filter(func(line): return line.contains("指挥中心正在遭受攻击")).size() == 1, "actual HQ damage alert missing or repeated every hit")
