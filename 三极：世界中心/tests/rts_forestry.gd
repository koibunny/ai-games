extends SceneTree
const Simulation = preload("res://scripts/rts/simulation.gd")
var sim
var checks = 0
var failures = []
func _initialize(): call_deferred("_run")
func _check(value, message):
	checks += 1
	if not value: failures.append(message)
	return value
func _advance(seconds):
	for i in range(ceili(seconds * 10)): sim.step(0.1)
func _run():
	sim = Simulation.new()
	root.add_child(sim)
	sim.set_process(false)
	_test_single_tree()
	_test_partial_and_save()
	_test_reachability()
	_test_crowd()
	_test_legacy()
	for error in failures: push_error(error)
	print("RTS forestry: %d checks, %d failures" % [checks, failures.size()])
	quit(0 if failures.is_empty() else 1)
func _fresh(points, amounts):
	sim.new_game(14, "practice")
	sim.entities = sim.entities.filter(func(e): return e["kind"] == "hq" or e["id"] in [4, 5])
	sim.deposits.clear()
	sim.land_plots = [{"id": 800, "name": "测试林地", "terrain": "wild", "area": Rect2(400, 550, 380, 350), "owner": -1, "cleared": false, "progress": 0, "deposit_id": -1}]
	for district in sim.districts: district["owner"] = 0
	sim.next_event_in = 999999
	sim.income_clock = -10000
	sim.resources[0] = {"money": 10000, "industry": 10000, "food": 10000, "wood": 10000}
	sim.order_stop([4, 5])
	sim.entity_by_id(4)["pos"] = Vector2(408, 648)
	sim.entity_by_id(5)["pos"] = Vector2(680, 530)
	sim._add_entity("cavalry", 0, Vector2(600, 430))
	var trees = []
	var total = 0
	for i in range(points.size()):
		trees.append({"index": i, "pos": points[i], "amount": amounts[i], "scale": 1.0, "deposit_id": 901, "plot_id": 800})
		total += amounts[i]
	var d = {"id": 901, "kind": "wood", "name": "测试林地", "pos": points[0], "amount": total, "initial_amount": total, "plot_id": 800, "trees": trees}
	sim.deposits.append(d)
	sim.rebuild_navigation()
	sim.traffic.restore_standing_positions(sim)
	sim.fog.refresh(sim)
	return d
func _cell(point): return Vector2i((point / 16.0).floor())
func _tree_sum(d):
	var sum = 0
	for tree in d["trees"]: sum += tree["amount"]
	return sum
func _total(d):
	var total = d["amount"] + sim.resources[0]["wood"]
	for e in sim.entities:
		if e["team"] == 0 and e.get("cargo_kind", "") == "wood": total += e["cargo"]
	return total
func _test_single_tree():
	var a = Vector2(504, 648)
	var b = Vector2(680, 800)
	var d = _fresh([a, b], [12, 24])
	var before = _total(d)
	_check(sim.navigation.is_point_solid(_cell(a)), "living trunk not solid")
	_check(sim.construction_reason("warehouse", a, [4]).contains("树木"), "living tree allowed construction")
	_check(sim.order_gather([4], 901, 0, false, 0), "specific tree order rejected")
	var w = sim.entity_by_id(4)
	_check(w.get("tree_index", -1) == 0 and w["nav_goal"] != a, "worker did not select requested tree/free work position")
	sim.order_move([4], Vector2(400, 760), 0, false, true)
	_advance(22)
	_check(d["trees"][0]["amount"] == 0 and d["trees"][1]["amount"] == 24, "tree harvest removed wrong tree or region")
	_check(d["amount"] == 24 and _total(d) == before, "specific tree harvest broke conservation")
	_check(not sim.navigation.is_point_solid(_cell(a)) and sim.navigation.is_point_solid(_cell(b)), "cleared trunk did not open only its own space")
	_check(w["order"] == "idle" and w["cargo"] == 0 and not sim.tasks.has_pending(w), "one batch did not deliver then continue queue")
	sim.entity_by_id(5)["pos"] = Vector2(600, 600)
	sim.fog.refresh(sim)
	_check(sim.construction_reason("warehouse", a, [4]) == "", "old region center still blocks cleared construction")
	_check(sim.development_land_reason(a, [4]) == "", "cleared tree ground cannot become farmland")
	_check(sim.order_develop_land([4], a), "farm on cleared trunk rejected")
	_advance(25)
	_check(sim.deposits.any(func(r): return r.get("renewable", false) and r["pos"] == a), "worker did not cultivate freed land")
func _test_partial_and_save():
	var d = _fresh([Vector2(504, 648), Vector2(584, 760)], [5, 20])
	var w = sim.entity_by_id(4)
	w["cargo"] = 7
	w["cargo_kind"] = "food"
	sim.order_gather([4], 901, 0, false, 0)
	sim.order_move([4], Vector2(400, 760), 0, false, true)
	var paused_at_partial = false
	for i in range(350):
		sim.step(0.1)
		if w["cargo_kind"] == "wood" and w["cargo"] == 5 and not w["returning"]:
			paused_at_partial = true
			break
	_check(paused_at_partial, "short tree was delivered early instead of continuing one batch")
	var saved_trees = d["trees"].duplicate(true)
	var total = _total(d)
	_check(sim.save_game() and sim.load_game(), "partial tree/cargo save load failed")
	w = sim.entity_by_id(4)
	d = sim.deposit_by_id(901)
	_check(d["trees"] == saved_trees and w["cargo"] == 5 and w["task_queue"].size() == 1, "load reset trees/cargo/queued intention")
	var elapsed = sim.elapsed
	sim.step(5)
	_check(sim.paused and sim.elapsed == elapsed and d["trees"] == saved_trees, "pause advanced tree harvesting")
	sim.paused = false
	_advance(40)
	_check(d["trees"][0]["amount"] == 0 and d["amount"] == 13, "next tree did not fill remainder of 12-unit batch")
	_check(_total(d) == total and sim.resources[0]["food"] == 10007 and sim.resources[0]["wood"] == 10012, "old food or new wood lost/credited twice")
	_check(w["order"] == "idle" and w["cargo"] == 0 and w["task_queue"].is_empty(), "tree switch overwrote queued movement")
	w["cargo"] = 3
	w["cargo_kind"] = "wood"
	sim.order_gather([4], 901, 0, false, 1)
	sim.order_stop([4])
	_advance(3)
	_check(w["order"] == "idle" and w["cargo"] == 3 and not w.has("tree_index"), "stop revived logging or dropped wood")
func _test_reachability():
	var d = _fresh([Vector2(824, 800), Vector2(680, 800)], [20, 20])
	var w = sim.entity_by_id(4)
	w["pos"] = Vector2(620, 780)
	sim._add_entity("cavalry", 0, Vector2(700, 780))
	sim.fog.refresh(sim)
	_check(sim.order_gather([4], 901, 0, false, 0), "unreachable preferred target rejected whole forest")
	_check(w.get("tree_index", -1) == 1, "worker failed to choose reachable tree instead of river trunk")
	for point in w["path"]: _check(not sim.is_water(point), "tree route crossed water")
	d = _fresh([Vector2(504, 648)], [24])
	w = sim.entity_by_id(4)
	for y in range(36, 45):
		for x in range(28, 36): sim.navigation.set_point_solid(Vector2i(x, y))
	sim.order_gather([4], 901)
	sim.order_move([4], Vector2(400, 760), 0, false, true)
	_advance(4)
	_check(w["order"] == "gather" and w["task_queue"].size() == 1 and d["amount"] == 24, "unreachable logging falsely finished/harvested")
	_check(w.get("task_wait_reason", "").contains("不可达"), "blocked forest has no waiting reason")
	sim.rebuild_navigation()
	_advance(25)
	_check(sim.resources[0]["wood"] == 10012 and w["order"] == "idle", "opening path did not resume logging and queue")
func _test_crowd():
	var d = _fresh([Vector2(504, 648), Vector2(552, 712), Vector2(616, 760)], [5, 13, 24])
	var ids = [4, 5]
	for i in range(6): ids.append(sim._add_entity("worker", 0, Vector2(320 + i * 24, 780))["id"])
	var total = _total(d)
	sim.order_gather(ids, 901)
	var slots = {}
	var assigned = 0
	for id in ids:
		var w = sim.entity_by_id(id)
		if w.has("tree_goal"):
			assigned += 1
			slots[str(w["tree_goal"])] = true
	_check(assigned > 1 and slots.size() == assigned, "workers reserved duplicate logging work positions")
	var valid = true
	var terrain_valid = true
	for i in range(1600):
		sim.step(0.1)
		if _total(d) != total or _tree_sum(d) != d["amount"] or d["trees"].any(func(t): return t["amount"] < 0): valid = false
		for id in ids:
			if not sim.traffic.can_stand(sim, sim.entity_by_id(id)["pos"]): terrain_valid = false
	_check(valid, "simultaneous last-tree harvesting lost/duplicated wood")
	_check(terrain_valid, "lumberjack walked through solid trunk or water")
	_check(d["amount"] == 0 and sim.resources[0]["wood"] == 10042, "crowd did not deliver all partial final loads")
	_check(ids.all(func(id): return sim.entity_by_id(id)["cargo"] == 0), "exhausted forest stranded carried timber")
	print("Forestry crowd: 8 workers, 42 wood fully delivered, conserved=%s" % valid)
func _test_legacy():
	sim.new_game(14, "practice")
	sim.next_event_in = 999999
	var original = sim.deposit_by_id(301)["trees"].duplicate(true)
	for d in sim.deposits:
		if sim.forestry.is_forest(d): d.erase("trees")
	var forest = sim.deposit_by_id(301)
	forest["amount"] = 137
	# Old versions allowed a saved unit to stand inside a decorative trunk.
	sim.entity_by_id(4)["pos"] = original[0]["pos"]
	sim.deposit_by_id(304)["amount"] = 0
	_check(sim.save_game() and sim.load_game(), "legacy forest save failed migration")
	forest = sim.deposit_by_id(301)
	_check(forest["trees"].size() == 24 and _tree_sum(forest) == 137 and forest["amount"] == 137, "legacy migration reset wood amount")
	var same_positions = true
	for i in range(24):
		if forest["trees"][i]["pos"] != original[i]["pos"]: same_positions = false
	_check(same_positions, "legacy tree layout moved")
	_check(sim.traffic.can_stand(sim, sim.entity_by_id(4)["pos"]), "legacy worker remained trapped inside a new solid tree")
	_check(sim.deposit_by_id(304)["trees"].all(func(t): return t["amount"] == 0), "depleted legacy forest regrew")
	var migrated = forest["trees"].duplicate(true)
	_check(sim.save_game() and sim.load_game() and sim.deposit_by_id(301)["trees"] == migrated, "reloading migrated trees changed distribution")
	var foliage = sim.forestry.active_trees(sim).filter(func(t): return t["deposit_id"] == 301)
	_check(foliage.size() == 7, "legacy partial forest changed visible tree count")
