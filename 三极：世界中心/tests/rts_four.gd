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
	_test_setup()
	_test_three_ai_economies()
	_test_elimination_chain()
	_test_practice_forces_duel()
	_test_bool_compatibility()
	await _test_dialog_flow()
	_test_save()
	if failures.is_empty():
		print("RTS four-nation passed: layout/starts, mirror nation naming, three AI economies and district claims, elimination chain, conquest victory, practice duel guard, legacy bool argument, dialog flow and save migration.")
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


func _test_setup():
	sim.new_game(14, "standard", "novia", 3)
	_check(sim.team_count == 4 and sim.nations == ["novia", "astra", "seren", "astra"], "four-nation nations wrong: %s" % [sim.nations])
	_check(sim.resources.size() == 4 and sim.techs.size() == 4 and sim.victory["financial"].size() == 4, "team arrays not sized for four")
	_check(sim.home_areas.size() == 4 and sim.eliminated == [false, false, false, false], "layout state wrong")
	_check(not sim._hq(0).is_empty() and sim._hq(0)["pos"] == Vector2(300, 690), "player HQ missing at south-west")
	_check(not sim._hq(3).is_empty() and sim._hq(3)["pos"] == Vector2(300, 250), "team 3 HQ missing at north-west")
	_check(sim.deposit_by_id(207)["pos"] == Vector2(200, 190) and sim.deposit_by_id(208)["pos"] == Vector2(440, 360), "north-west deposits missing")
	_check(sim.deposit_by_id(201)["pos"] == Vector2(210, 800), "player deposit override missing")
	_check(sim.ai_deposits.get(3) == [207, 208], "team 3 deposit assignment wrong")
	_check(sim.team_name(1) == "阿斯特拉·红" and sim.team_name(3) == "阿斯特拉·紫", "mirror nation naming wrong: %s / %s" % [sim.team_name(1), sim.team_name(3)])
	_check(sim.team_name(0) == "诺维亚" and sim.team_name(2) == "赛伦", "unique nation naming wrong")
	_check(sim.history[0].contains("四国混战"), "four-nation opening log missing")


func _test_three_ai_economies():
	sim.new_game(14, "standard", "seren", 3)
	_advance(30.5)
	for team in [1, 2, 3]:
		var army = sim.entities.filter(func(e): return e["team"] == team and sim.is_combat_unit(e)).size()
		_check(army >= 3, "AI team %d army did not grow: %d" % [team, army])
	_check(sim.districts[2]["owner"] == 1, "AI 1 did not buy east market district: %d" % sim.districts[2]["owner"])
	_check(sim.districts[3]["owner"] == 2, "AI 2 did not buy east trade district: %d" % sim.districts[3]["owner"])
	var west_owner = maxi(sim.districts[0]["owner"], sim.districts[1]["owner"])
	_check(west_owner == 3, "west AI did not buy a west district: %d / %d" % [sim.districts[0]["owner"], sim.districts[1]["owner"]])
	var busy3 = sim.entities.filter(func(e): return e["team"] == 3 and e["kind"] == "worker" and e["order"] != "idle").size()
	_check(busy3 >= 2, "team 3 workers idle: %d" % busy3)


func _test_elimination_chain():
	sim.new_game(14, "standard", "novia", 3)
	for team in [3, 2]:
		var hq = sim._hq(team)
		hq["hp"] = 5.0
		var attacker = sim._add_entity("soldier", 0, hq["pos"] + Vector2(-60, 0))
		sim.order_attack([attacker["id"]], hq["id"])
		_advance(2)
		_check(sim.eliminated[team], "team %d not eliminated" % team)
		_check(sim.entities.filter(func(e): return e["team"] == team).is_empty(), "eliminated team %d kept entities" % team)
		_check(sim.result == "", "match ended early on team %d: %s" % [team, sim.result])
	var hq1 = sim._hq(1)
	hq1["hp"] = 5.0
	var last = sim._add_entity("soldier", 0, hq1["pos"] + Vector2(-60, 0))
	sim.order_attack([last["id"]], hq1["id"])
	_advance(2)
	_check(sim.result == "胜利：所有敌对国家均被征服！", "conquest victory wrong: %s" % sim.result)


func _test_practice_forces_duel():
	sim.new_game(14, "practice", "astra", 3)
	_check(sim.team_count == 2, "practice accepted four nations")


func _test_bool_compatibility():
	sim.new_game(14, "standard", "novia", true)
	_check(sim.team_count == 3, "legacy bool true did not give three nations")
	sim.new_game(14, "standard", "novia", false)
	_check(sim.team_count == 2, "legacy bool false did not give duel")
	sim.new_game(14, "standard", "novia")
	_check(sim.team_count == 2, "default argument did not give duel")


func _test_save():
	sim.new_game(14, "standard", "seren", 3)
	sim.victory["military"][3] = 33.0
	sim.ai_plans_extra[3] = {"mode": "raid", "district": 1, "units": [999]}
	_check(sim.save_game() and sim.load_game(), "four-nation save failed")
	_check(sim.team_count == 4 and sim.nations == ["seren", "novia", "astra", "novia"], "nations not restored: %s" % [sim.nations])
	_check(sim.victory["military"].size() == 4 and sim.victory["military"][3] == 33.0, "victory state not restored")
	_check(sim.ai_plans_extra.get(3, {}).get("mode") == "raid", "team 3 plan not restored")
	_check(sim.home_areas.size() == 4 and sim.eliminated.size() == 4, "layout state not restored")
	sim.paused = false
	_advance(1)
	_check(sim.result == "", "restored four-nation match broken: %s" % sim.result)

func _test_dialog_flow():
	var ui = load("res://scenes/rts/World.tscn").instantiate()
	root.add_child(ui)
	var ui_sim = ui.sim
	ui_sim.set_process(false)
	await process_frame
	await process_frame
	# 练习模式下对手数量选择器必须锁定在 1 个 AI
	ui.mode_selector.select(0)
	ui.scale_selector.select(2)
	ui._refresh_mode_description()
	_check(ui.scale_selector.disabled and ui.scale_selector.selected == 0, "practice did not lock opponent selector")
	# 标准对战选择 3 个 AI 后应进入四国混战
	ui.mode_selector.select(2)
	ui.scale_selector.select(2)
	ui._refresh_mode_description()
	_check(not ui.scale_selector.disabled, "standard mode kept selector locked")
	_check(ui.mode_description.text.contains("四国混战"), "four-nation description missing")
	ui.restart_dialog.get_ok_button().pressed.emit()
	await process_frame
	_check(ui_sim.team_count == 4 and ui_sim.nations.size() == 4, "dialog did not start four-nation match: %d" % ui_sim.team_count)
	ui.queue_free()
	await process_frame
