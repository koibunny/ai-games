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
	_test_modes()
	_test_complete_practice()
	_test_save_compatibility()
	if failures.is_empty():
		print("RTS practice passed: mode isolation/timers/army caps, no automatic practice attacks, real nine-step economy-defense-siege victory, wave consent/save, pause and legacy migration.")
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


func _test_modes():
	sim.new_game(14, "practice")
	_check(sim.resources[0]["money"] == 1000 and sim.resources[1]["money"] == 650, "practice resource setup leaked to opponent")
	_check(not sim.guide.start_wave(sim), "practice wave started before preparations")
	_advance(400)
	_check(sim.result == "" and sim.practice["step"] == 0 and sim.commander.army(sim).size() == 2 and sim.ai_plan.is_empty(), "practice automatically attacked or expanded army")
	_check(sim.entities.filter(func(e): return e["kind"] == "tower").size() == 1, "practice fixture duplicated tower")
	sim.train(1, "worker")
	_advance(6)
	_check(not sim.milestones["train"], "worker training skipped military lesson")
	sim.new_game(14, "relaxed")
	_check(sim.next_attack == 240 and sim.resources[0]["money"] == 650, "relaxed timing/resources incorrect")
	_advance(29)
	_check(sim.entity_by_id(3)["queue"].is_empty() and sim.commander.army(sim).size() == 2, "relaxed trained too soon")
	_advance(2)
	_check(not sim.entity_by_id(3)["queue"].is_empty(), "relaxed never trained")
	_advance(208)
	_check(sim.ai_plan.get("mode", "") != "assault" and sim.result == "", "relaxed attacked before 240")
	_advance(2)
	_check(is_equal_approx(sim.next_attack, 315), "relaxed repeat attack interval wrong")
	sim.new_game(14, "relaxed")
	sim.set_next_attack(INF)
	_advance(480)
	var count = sim.commander.army(sim).size()
	for e in sim.entities:
		if e["team"] == 1:
			count += e["queue"].filter(func(item): return item["kind"] != "worker").size()
	_check(count == 8, "relaxed army cap did not include queued/live units")
	sim.new_game()
	_check(sim.match_mode == "standard" and sim.next_attack == 120 and sim.resources[0]["money"] == 650 and sim.entities.size() == 12, "practice or relaxed leaked into standard")
	_check(sim.mode_value("ai_train_interval", sim.config["ai_train_interval"]) == 18, "standard train interval changed")
	sim.new_game(14, "unknown")
	_check(sim.match_mode == "standard", "unknown mode did not fall back")


func _test_complete_practice():
	sim.new_game(14, "practice")
	sim.order_gather([4], 201)
	sim.order_gather([5], 202)
	for i in range(600):
		if sim.practice["step"] >= 1:
			break
		sim.step(0.1)
	_check(sim.practice["step"] == 1, "real mixed resource deliveries did not finish collection lesson")
	var b_id = sim.place_building("barracks", Vector2(430, 520), [6])
	_check(b_id > 0, "practice barracks placement failed")
	_advance(22)
	_check(sim.practice["step"] == 2, "real construction did not advance practice")
	_check(sim.train(b_id, "soldier"), "practice soldier training failed")
	_advance(7)
	_check(sim.practice["step"] == 3, "real military production did not advance practice")
	sim.order_move([7], Vector2(615, 310))
	_advance(5)
	_check(sim.buy_district(0), "practice land purchase failed")
	_advance(11)
	_check(sim.practice["step"] == 4, "actual rent did not advance practice")
	sim.order_move([7], Vector2(410, 410))
	var tower_id = sim.place_building("tower", Vector2(432, 352), [6])
	_check(tower_id > 0, "practice tower placement failed")
	_advance(26)
	_check(sim.practice["step"] == 5 and not sim.practice["wave_started"], "tower did not wait for player wave consent")
	sim.paused = true
	var before = sim.elapsed
	_check(not sim.guide.start_wave(sim), "paused wave accepted")
	_advance(5)
	_check(sim.elapsed == before, "paused practice advanced")
	sim.paused = false
	_check(sim.guide.start_wave(sim) and not sim.guide.start_wave(sim), "wave not started exactly once")
	_check(sim.save_game() and sim.load_game(), "wave save failed")
	_check(sim.practice["wave_started"] and sim.practice["wave_ids"].size() == 2 and sim.paused, "wave state not restored")
	sim.paused = false
	_advance(90)
	_check(sim.practice["step"] == 6 and sim.result == "", "actual defense failed to complete lesson")
	_check(sim.develop(1), "practice expansion could not be afforded")
	_advance(26)
	_check(sim.practice["step"] == 7, "HQ expansion did not advance lesson")
	_check(sim.train(b_id, "siege"), "practice siege could not be afforded")
	_advance(17)
	_check(sim.practice["step"] == 8, "siege production did not advance final lesson")
	var army = sim.entities.filter(func(e): return e["team"] == 0 and sim.is_combat_unit(e)).map(func(e): return e["id"])
	sim.order_move(army, Vector2(1330, 460), 0, true)
	_advance(180)
	_check(sim.result.begins_with("胜利"), "real practice siege did not reach victory: " + sim.result)
	_check(sim.resources[0].values().all(func(value): return value >= 0), "practice resources became negative")
	print("Guided practice completed at %.1f seconds: %s" % [sim.elapsed, sim.result])


func _test_save_compatibility():
	sim.new_game(14, "relaxed")
	sim.set_next_attack(277)
	_check(sim.save_game(), "relaxed save failed")
	sim.new_game(14, "practice")
	_check(sim.load_game() and sim.match_mode == "relaxed" and sim.next_attack == 277, "loading changed mode or stored schedule")
	var file = FileAccess.open(sim.SAVE_PATH, FileAccess.READ)
	var state = file.get_var(false)
	file.close()
	state.erase("match_mode")
	state.erase("practice")
	file = FileAccess.open(sim.SAVE_PATH, FileAccess.WRITE)
	file.store_var(state)
	file.close()
	_check(sim.load_game() and sim.match_mode == "standard" and sim.next_attack == 277, "legacy save did not preserve timer and default standard")
	sim.paused = false
	sim.order_gather([4], 201)
	_advance(20)
	_check(sim.practice["delivered"].get("industry", false), "legacy practice defaults failed during gathering")
