extends SceneTree
const Simulation = preload("res://scripts/rts/simulation.gd")
var sim
var checks = 0
var failures = []

func _initialize(): call_deferred("_run")

func _run():
	sim = Simulation.new()
	root.add_child(sim)
	sim.set_process(false)
	_test_free_buildings()
	_test_farm_footprints()
	_test_rent_and_terrain()
	_test_old_save_and_trees()
	_test_attack_and_repairs()
	for message in failures: push_error(message)
	print("RTS freebuild: %d checks, %d failures" % [checks, failures.size()])
	quit(0 if failures.is_empty() else 1)

func _check(condition, message):
	checks += 1
	if not condition: failures.append(message)
	return condition

func _fresh():
	sim.new_game(14, "practice")
	sim.entities = sim.entities.filter(func(e): return e["kind"] == "hq" or e["id"] in [4, 5])
	sim.deposits.clear()
	sim.land_plots.clear()
	sim.next_event_in = 99999
	sim.income_clock = -10000
	sim.rebuild_navigation()
	sim.order_stop([4, 5])
	sim.entity_by_id(5)["pos"] = Vector2(400, 900)

func _scout(point, id = 4):
	var worker = sim.entity_by_id(id)
	worker["pos"] = point + Vector2(90, 0)
	sim.fog.refresh(sim)
	return worker

func _advance(seconds):
	for i in range(ceili(seconds * 10)): sim.step(0.1)

func _test_free_buildings():
	for kind in ["warehouse", "barracks", "market", "tower"]:
		_fresh()
		var point = Vector2(1123.5, 1057.25)
		_scout(point)
		var before = sim.land_plots.size()
		var id = sim.place_building(kind, point, [4])
		if _check(id >= 0, "ordinary ground outside national land rejected " + kind):
			_check(sim.entity_by_id(id)["pos"] == point, "free building was snapped")
			_advance(24)
			_check(sim.entity_by_id(id).get("complete", false), "free building worksite never completed")
		_check(sim.land_plots.size() == before, "building created a territorial claim")
	_fresh()
	var point = Vector2(1400, 680)
	_scout(point)
	_check(sim.home_areas[1].has_point(point) and sim.construction_reason("warehouse", point, [4]) == "", "old enemy home rectangle still limits empty ground")
	sim.land_plots.append({"id": 999, "area": Rect2(1200, 550, 350, 200), "owner": 1, "cleared": true, "terrain": "wild", "deposit_id": -1, "progress": 0})
	_check(sim.construction_reason("warehouse", point, [4]) == "", "old foreign ordinary claim still limits construction")

func _test_farm_footprints():
	_fresh()
	var a = Vector2(1080.25, 1030.5)
	var b = a + Vector2(96, 0)
	_scout(a)
	_scout(b, 5)
	_check(sim.order_develop_land([4], a), "first freely placed farm rejected")
	var plot = sim.land_plot_by_id(sim.entity_by_id(4)["target"])
	_check(plot["area"].get_center() == a and plot["area"].size == Vector2(88, 88), "farm still uses old center or 160-square area")
	_check(sim.order_develop_land([5], b), "neighbor farm blocked by oversized territorial cell")
	_check(not sim.order_develop_land([5], a + Vector2(40, 0)), "overlapping farm worksite accepted")
	_check(sim.construction_reason("warehouse", a, [5]) != "", "building overwrote an active farm worksite")
	_advance(26)
	var field = sim.deposit_by_id(plot["deposit_id"])
	if not _check(not field.is_empty(), "free farm failed to finish"):
		return
	_check(field["pos"] == a, "completed farm moved away from clicked location")
	sim.order_stop([4, 5])
	for phase in ["sowing", "growing", "harvest"]:
		field["phase"] = phase
		field["amount"] = 0
		_scout(a)
		_check(sim.development_land_reason(a + Vector2(30, 0), [4]) != "", "empty " + phase + " crop released its footprint")
	_scout(a + Vector2(0, 96))
	_check(sim.order_develop_land([4], a + Vector2(0, 96)), "free farm spacing still depends on legacy plots")

func _test_rent_and_terrain():
	_fresh()
	var district = sim.districts[0]
	var point = district["area"].get_center()
	_scout(point)
	var before = sim.resources[0].duplicate()
	_check(sim.place_building("warehouse", point, [4]) < 0 and sim.resources[0] == before, "unbought rent district allowed free construction or charged a rejected command")
	_check(not sim.order_develop_land([4], point), "farm bypassed district purchase")
	var edge = Vector2(district["area"].position.x - 20, point.y)
	_scout(edge)
	_check(sim.construction_reason("warehouse", edge, [4]).contains("地产"), "building center outside district bypassed overlap guard")
	_check(sim.development_land_reason(edge, [4]).contains("地产"), "farm center outside district bypassed overlap guard")
	_scout(point)
	_check(sim.buy_district(0), "real purchase fixture failed")
	_check(sim.construction_reason("warehouse", point, [4]) == "", "owned district rejected legal building")
	_check(sim.order_develop_land([4], point), "owned district rejected farm")
	_fresh()
	point = Vector2(824, 480)
	_scout(point)
	_check(sim.construction_reason("warehouse", point, [4]) != "" and not sim.order_develop_land([4], point), "free placement allowed water")
	_scout(Vector2(824, 310))
	_check(sim.construction_reason("barracks", Vector2(824, 310), [4]).contains("河道"), "bridge-centered building footprint extended over river")
	_check(sim.construction_reason("warehouse", Vector2(8, 8), [4]) != "", "free building crossed map edge")
	_check(sim.development_land_reason(Vector2(2280, 1300), [4]).contains("侦察"), "free farm bypassed scouting")

func _test_old_save_and_trees():
	_fresh()
	var center = Vector2(1100, 1100)
	sim.land_plots.append({"id": 900, "name": "旧存档大地块", "area": Rect2(900, 900, 400, 400), "owner": 1, "cleared": true, "terrain": "wild", "deposit_id": 10900, "progress": 0})
	sim.deposits.append({"id": 10900, "name": "旧农田", "kind": "food", "pos": center, "owner": 1, "renewable": true, "phase": "growing", "phase_progress": 3.5, "cycles": 2, "amount": 0})
	var point = center + Vector2(120, 0)
	_scout(point)
	_check(sim.save_game() and sim.load_game(), "old land save failed to restore")
	var field = sim.deposit_by_id(10900)
	_check(field["pos"] == center and field["phase_progress"] == 3.5 and sim.land_plot_by_id(900)["area"].size == Vector2(400, 400), "load moved or rewrote old farm")
	sim.paused = false
	_scout(point)
	_check(sim.construction_reason("warehouse", point, [4]) == "", "old farm reserved its entire legacy rectangle")
	_check(sim.order_develop_land([4], point) and sim.land_plot_by_id(sim.entity_by_id(4)["target"])["area"].get_center() == point, "new farm snapped to old save's center or respected old ordinary ownership")
	_fresh()
	sim.land_plots.append({"id": 888, "name": "林木检验", "area": Rect2(960, 800, 480, 400), "owner": -1, "cleared": false, "terrain": "forest", "deposit_id": -1, "progress": 0})
	sim._initialize_forests()
	var trees = sim.frontier.active_trees(sim)
	var tree_point = trees[0]["pos"]
	_scout(tree_point)
	_check(sim.construction_reason("warehouse", tree_point, [4]).contains("树木"), "construction ignored visible tree trunks")
	var gap_found = false
	for y in range(860, 1150, 32):
		for x in range(1020, 1390, 32):
			var gap = Vector2(x, y)
			_scout(gap)
			if sim.construction_reason("tower", gap, [4]) == "":
				gap_found = true
				break
		if gap_found: break
	_check(gap_found, "entire forest rectangle still blocks its actual clear gaps")
	var forest = sim.deposit_by_id(sim.land_plot_by_id(888)["forest_id"])
	forest["amount"] = 0
	sim._finish_forestry(forest, 1)
	_scout(tree_point)
	_check(sim.construction_reason("warehouse", tree_point, [4]) == "", "logged foreign forest prevented using free ground")

func _test_attack_and_repairs():
	for kind in ["hq", "barracks", "market", "warehouse", "tower"]:
		_fresh()
		var building = sim._hq(0) if kind == "hq" else sim._add_entity(kind, 0, Vector2(1120, 1050))
		sim.rebuild_navigation()
		var worker = sim.entity_by_id(4)
		worker["pos"] = building["pos"] + Vector2(-72, 0)
		worker["cargo"] = 19
		worker["cargo_kind"] = "wood"
		var attacker = sim._add_entity("archer", 1, building["pos"] + Vector2(150, 0))
		sim.fog.refresh(sim)
		var maximum = float(sim.config["buildings"][kind]["hp"])
		sim.order_attack([attacker["id"]], building["id"], 1)
		sim._combat(attacker, 0.1)
		_check(building["hp"] < maximum, "actual attack did not damage " + kind)
		sim.entities = sim.entities.filter(func(e): return e["id"] != attacker["id"])
		_check(sim.defense.order_repair(sim, [4], building["id"]), "friendly damaged " + kind + " cannot be repaired")
		var industry = sim.resources[0]["industry"]
		var wood = sim.resources[0]["wood"]
		_advance(12)
		_check(building["hp"] == maximum and worker["order"] == "idle", "repair failed to restore and stop on " + kind)
		_check(sim.resources[0]["industry"] < industry and sim.resources[0]["wood"] == wood and worker["cargo"] == 19, "repair was free or lost carried wood on " + kind)
		var paid = sim.resources[0]["industry"]
		_advance(2)
		_check(sim.resources[0]["industry"] == paid and building["hp"] == maximum, "full building continued charging for repairs")
	_fresh()
	var building = sim._add_entity("warehouse", 0, Vector2(1120, 1050))
	building["hp"] = 100
	sim.rebuild_navigation()
	for id in [4, 5]:
		sim.entity_by_id(id)["pos"] = building["pos"] + Vector2(-72, (id - 4) * 24)
	sim.defense.order_repair(sim, [4, 5], building["id"])
	_advance(25)
	_check(building["hp"] == 420 and sim.entity_by_id(4)["order"] == "idle" and sim.entity_by_id(5)["order"] == "idle", "cooperative repair exceeded max health or did not stop")
	building["hp"] = 300
	sim.resources[0]["industry"] = 0
	sim.defense.order_repair(sim, [4], building["id"])
	_advance(2)
	_check(building["hp"] == 300 and sim.entity_by_id(4).get("repair_starved"), "repair without materials healed for free")
	sim.resources[0]["industry"] = 5
	_advance(2)
	_check(building["hp"] > 300, "repair did not resume after replenishment")
	building["team"] = 1
	sim.defense.step_repair(sim, sim.entity_by_id(4), 1)
	_check(sim.entity_by_id(4)["order"] == "idle", "repair continued on a foreign building")
