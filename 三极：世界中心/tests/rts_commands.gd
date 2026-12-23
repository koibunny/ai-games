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
	_test_attack_move()
	_test_stop_and_override()
	_test_formation()
	_test_rally()
	_test_save_compatibility()
	if failures.is_empty():
		print("RTS commands passed: attack-move combat/resume, bounded pursuit, stop/override, formation slots, rally production, save compatibility.")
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


func _test_attack_move():
	sim.new_game()
	var enemy = sim.entity_by_id(11)
	enemy["pos"] = Vector2(540, 410)
	sim.order_stop([11], 1)
	var goal = Vector2(700, 440)
	sim.order_move([7, 4], goal, 0, true)
	_check(sim.entity_by_id(4)["order"] == "move", "workers must move, not attempt combat")
	var soldier = sim.entity_by_id(7)
	sim.step(0.1)
	_check(soldier["target"] == enemy["id"] and soldier["order"] == "attack_move", "march did not acquire nearby enemy")
	_advance(9)
	_check(sim.entity_by_id(11).is_empty(), "attack-move did not defeat encountered enemy")
	_check(soldier["pos"].distance_to(soldier["march_goal"]) < 20, "soldier did not resume original destination after combat")
	_check(soldier["order"] == "idle", "completed march must return to idle")
	sim.new_game()
	soldier = sim.entity_by_id(7)
	enemy = sim.entity_by_id(11)
	enemy["pos"] = Vector2(520, 410)
	sim.order_stop([11], 1)
	sim.order_move([7], Vector2(710, 700), 0, true)
	sim.step(0.1)
	_check(soldier["target"] == 11, "pursuit test did not acquire target")
	enemy["pos"] = Vector2(710, 410)
	_advance(0.2)
	_check(soldier["target"] == -1 and soldier["order"] == "attack_move", "escaping enemy should release limited pursuit")
	_check(not soldier["path"].is_empty() and soldier["path"][-1] == soldier["march_goal"], "released pursuit lost march destination")


func _test_stop_and_override():
	sim.new_game()
	var worker = sim.entity_by_id(4)
	worker["cargo"] = 12
	worker["cargo_kind"] = "industry"
	sim.order_gather([4], 201)
	sim.order_stop([4, 9])
	_check(worker["order"] == "idle" and worker["path"].is_empty() and worker["cargo"] == 12, "stop must cancel work without deleting cargo")
	var position = worker["pos"]
	_advance(1)
	_check(worker["pos"] == position, "stopped worker kept walking")
	sim.order_gather([4], 201)
	_check(worker["returning"], "reassigned loaded worker must deposit existing cargo first")
	sim.order_move([7], Vector2(650, 500), 0, true)
	sim.order_move([7], Vector2(500, 500))
	_check(sim.entity_by_id(7)["order"] == "move" and sim.entity_by_id(7)["target"] == -1, "move must override attack-move")
	sim.order_stop([7])
	_check(sim.entity_by_id(7)["path"].is_empty(), "stop must discard march path")
	_check(sim.entity_by_id(9)["team"] == 1 and sim.entity_by_id(9)["order"] == "idle", "stop changed enemy ownership/state")


func _test_formation():
	sim.new_game()
	var ids = [4, 5, 6, 7, 8]
	for i in range(7):
		ids.append(sim._add_entity("soldier", 0, Vector2(420 + i * 20, 440))["id"])
	for goal in [Vector2(1599, 959), Vector2(820, 320), Vector2(300, 470)]:
		sim.order_move(ids, goal)
		var destinations = {}
		for id in ids:
			var e = sim.entity_by_id(id)
			_check(not e["path"].is_empty(), "formation produced an empty path")
			if e["path"].is_empty():
				continue
			var point = e["path"][-1]
			_check(not destinations.has(point), "formation assigned duplicate endpoint near obstacle/edge")
			destinations[point] = true
			for step in e["path"]:
				_check(not sim.is_water(step), "formation route crossed river water")
	sim.new_game()
	sim.order_move([4, 5, 6, 7, 8], Vector2(650, 470))
	_advance(9)
	var reached = {}
	for id in [4, 5, 6, 7, 8]:
		var e = sim.entity_by_id(id)
		_check(e["pos"].distance_to(e["march_goal"]) < 1, "formation unit failed to arrive")
		_check(not reached.has(e["pos"]), "arrived units overlap")
		reached[e["pos"]] = true


func _test_rally():
	sim.new_game()
	_check(not sim.set_rally(2, Vector2(500, 500)), "cannot change enemy rally")
	_check(not sim.set_rally(4, Vector2(500, 500)), "unit cannot have production rally")
	_check(sim.set_rally(1, Vector2(200, 335), 201), "HQ resource rally rejected")
	_check(sim.train(1, "worker"), "worker rally training failed")
	_advance(5.8)
	var worker = sim.entity_by_id(13)
	_check(not worker.is_empty() and worker["order"] == "gather" and worker["target"] == 201, "new worker did not automatically gather")
	var building = sim._add_entity("barracks", 0, Vector2(430, 520))
	sim.rebuild_navigation()
	_check(sim.set_rally(building["id"], Vector2(640, 480)), "barracks rally rejected")
	_check(sim.train(building["id"], "soldier"), "rally soldier training failed")
	_advance(6.8)
	var soldier = sim.entity_by_id(15)
	_check(not soldier.is_empty() and soldier["order"] == "move", "new soldier did not move to rally")
	_advance(5)
	_check(soldier["pos"].distance_to(building["rally"]) < 1, "trained soldier failed to reach rally")
	sim.deposit_by_id(201)["amount"] = 0
	var added = sim._add_entity("worker", 0, Vector2(250, 530))
	sim._apply_rally(sim.entity_by_id(1), added)
	_check(added["order"] == "move", "exhausted resource rally should fall back to movement")


func _test_save_compatibility():
	sim.new_game()
	sim.set_rally(1, Vector2(200, 335), 201)
	sim.order_move([7], Vector2(700, 470), 0, true)
	_advance(1)
	var saved = sim.entities.duplicate(true)
	_check(sim.save_game() and sim.load_game(), "command-state save/load failed")
	_check(sim.entities == saved and sim.paused, "save lost rally/march state")
	sim.paused = false
	_advance(5)
	_check(sim.entity_by_id(7)["order"] == "idle", "loaded attack march failed to resume")
	# Version-1 saves have no new order or rally fields; access must remain optional.
	sim.new_game()
	for e in sim.entities:
		for key in ["march_goal", "ignored_enemy", "pursuit_origin", "rally", "rally_deposit"]:
			e.erase(key)
	_check(sim.save_game() and sim.load_game(), "legacy version-1 state was rejected")
	sim.paused = false
	sim.train(1, "worker")
	_advance(6)
	_check(not sim.entity_by_id(13).is_empty(), "legacy building cannot train without rally fields")
