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
	_test_build_repair_chain()
	_test_gather_batches_and_save()
	_test_cancel_and_invalid()
	_test_capacity_and_farms()
	_test_blocked_and_resume()
	_test_shared_work()
	_test_ten_minutes()
	for message in failures: push_error(message)
	print("RTS worker tasks: %d checks, %d failures" % [checks, failures.size()])
	quit(0 if failures.is_empty() else 1)

func _check(condition, message):
	checks += 1
	if not condition: failures.append(message)
	return condition

func _fresh():
	sim.new_game(14, "practice")
	sim.entities = sim.entities.filter(func(e): return e["kind"] == "hq" or e["id"] in [4, 5])
	sim.land_plots.clear()
	for district in sim.districts: district["owner"] = 0
	sim.deposits.clear()
	sim.next_event_in = 999999
	sim.income_clock = -10000
	sim.order_stop([4, 5])
	sim.entity_by_id(4)["pos"] = Vector2(328, 616)
	sim.entity_by_id(5)["pos"] = Vector2(680, 648)
	sim.resources[0] = {"money": 10000, "industry": 10000, "wood": 10000, "food": 10000}
	sim._add_entity("cavalry", 0, Vector2(700, 450))
	sim._add_entity("cavalry", 0, Vector2(550, 800))
	sim.rebuild_navigation()
	sim.fog.refresh(sim)
	return sim.entity_by_id(4)

func _advance(seconds):
	for i in range(ceili(seconds * 10)): sim.step(0.1)

func _mine(kind = "wood", amount = 18000):
	var d = {"id": 901, "kind": kind, "name": "测试资源", "pos": Vector2(200, 650), "amount": amount}
	sim.deposits.append(d)
	sim.fog.refresh(sim)
	return d

func _test_build_repair_chain():
	var w = _fresh()
	var store = sim.place_building("warehouse", Vector2(430, 520), [4])
	var barracks = sim.place_building("barracks", Vector2(580, 540), [4], 0, true)
	var hq = sim._hq(0)
	hq["hp"] -= 64
	if not _check(store >= 0 and barracks >= 0, "failed to place two legal queued sites"): return
	_check(sim.defense.order_repair(sim, [4], hq["id"], 0, true), "repair append rejected")
	_check(w["order"] == "build" and w["target"] == store and w.get("task_queue", []).size() == 2, "append overwrote current construction")
	var industry = sim.resources[0]["industry"]
	var order_valid = true
	var reached_repair = false
	for i in range(850):
		sim.step(0.1)
		if sim.entity_by_id(barracks).get("progress", 0) > 0 and not sim.entity_by_id(store).get("complete", false): order_valid = false
		if w["order"] == "repair":
			reached_repair = true
			if not sim.entity_by_id(barracks).get("complete", false): order_valid = false
	_check(order_valid and reached_repair, "construction/repair chain ran out of order")
	_check(sim.entity_by_id(store)["complete"] and sim.entity_by_id(barracks)["complete"], "queued construction stalled")
	_check(hq["hp"] == sim.config["buildings"]["hq"]["hp"] and sim.resources[0]["industry"] < industry, "queued repair did not restore paid health")
	_check(w["order"] == "idle" and not sim.tasks.has_pending(w), "chain did not finish idle")
	_advance(5)
	_check(w["order"] == "idle", "finished chain revived old work")

func _test_gather_batches_and_save():
	var w = _fresh()
	var d = _mine()
	w["cargo"] = 7
	w["cargo_kind"] = "food"
	var food_before = sim.resources[0]["food"]
	var wood_before = sim.resources[0]["wood"]
	_check(sim.order_gather([4], d["id"]), "new gathering order rejected")
	_check(sim.order_move([4], Vector2(440, 728), 0, false, true), "gather follow-up rejected")
	_check(sim.save_game(), "queued state save failed")
	_check(sim.load_game(), "queued state load failed")
	w = sim.entity_by_id(4)
	d = sim.deposit_by_id(901)
	var elapsed = sim.elapsed
	sim.step(2)
	_check(sim.paused and sim.elapsed == elapsed and w["cargo"] == 7 and w.get("task_queue", []).size() == 1, "paused load changed cargo or pending task")
	sim.paused = false
	var old_delivered_before_work = false
	for i in range(900):
		sim.step(0.1)
		if sim.resources[0]["food"] == food_before + 7 and d["amount"] == 18000:
			old_delivered_before_work = w["order"] == "gather" and sim.tasks.has_pending(w)
	_check(old_delivered_before_work, "old cargo delivery incorrectly completed the new gather job")
	_check(sim.resources[0]["food"] == food_before + 7, "old cargo lost or credited twice")
	var collected = 18000 - d["amount"]
	_check(collected > 0 and sim.resources[0]["wood"] - wood_before == collected and w["cargo"] == 0, "new gathered batch not conserved")
	_check(collected <= 20, "queued gather did not yield after one batch")
	_check(w["order"] == "idle" and w["pos"].distance_to(w["march_goal"]) < 6 and not sim.tasks.has_pending(w), "gather chain failed after save/load")
	# Existing old saves have no task fields.
	w.erase("task_queue")
	_check(sim.save_game() and sim.load_game(), "old worker state without queue failed to load")
	_check(sim.entity_by_id(4).get("task_queue", []) == [], "old save invented pending jobs")

func _test_cancel_and_invalid():
	var w = _fresh()
	var d = _mine()
	sim.order_gather([4], d["id"])
	w["cargo"] = 9
	w["cargo_kind"] = "wood"
	sim.order_move([4], Vector2(450, 710), 0, false, true)
	sim.order_move([4], Vector2(490, 710), 0, false, true)
	sim.tasks.clear_pending(w)
	_check(w["order"] == "gather" and w["cargo"] == 9 and not sim.tasks.has_pending(w), "clear pending changed current work/cargo")
	sim.order_move([4], Vector2(450, 710), 0, false, true)
	sim.order_stop([4])
	_check(w["order"] == "idle" and w["cargo"] == 9 and not sim.tasks.has_pending(w), "stop failed to preserve cargo or clear queue")
	_advance(3)
	_check(w["order"] == "idle", "stop revived old task")
	sim.order_gather([4], d["id"])
	sim.order_move([4], Vector2(450, 710), 0, false, true)
	sim.order_move([4], Vector2(520, 710))
	_check(w["order"] == "move" and not sim.tasks.has_pending(w) and w["cargo"] == 9, "ordinary order failed to replace prior jobs")
	# The first pending worksite is completed by someone else before dispatch.
	sim.order_stop([4])
	var site = sim._add_entity("barracks", 0, Vector2(580, 540), false)
	sim.order_move([4], Vector2(400, 700))
	sim.order_build([4], site["id"], 0, true)
	sim.order_gather([4], d["id"], 0, true)
	sim.order_move([4], Vector2(500, 728), 0, false, true)
	site["complete"] = true
	d["amount"] = 0
	_advance(30)
	_check(w["order"] == "idle" and not sim.tasks.has_pending(w) and w["pos"].distance_to(w["march_goal"]) < 6, "invalid worksite/depleted resource blocked next valid task")
	_check(w["cargo"] == 9, "skipped task discarded cargo")
	# Return/warehouse continuations must not resurrect after an explicit replacement.
	sim.order_stop([4])
	w["return_order"] = "gather"
	w["return_target"] = d["id"]
	w["build_resume_deposit"] = d["id"]
	w["build_resume_site"] = site["id"]
	sim.order_move([4], Vector2(480, 700))
	_check(not w.has("return_order") and not w.has("build_resume_deposit"), "new command retained hidden old continuation")

func _test_capacity_and_farms():
	var w = _fresh()
	sim.order_move([4], Vector2(440, 720))
	for i in range(8): sim.order_move([4], Vector2(450 + i * 16, 740), 0, false, true)
	_check(w.get("task_queue", []).size() == 8, "queue capacity not eight")
	var before = sim.resources[0].duplicate()
	var entities = sim.entities.size()
	var plots = sim.land_plots.size()
	_check(sim.place_building("warehouse", Vector2(430, 520), [4], 0, true) == -1, "full queue accepted paid building")
	_check(not sim.order_develop_land([4], Vector2(620, 710), 0, true, true), "full queue accepted cultivation")
	w["cargo"] = 3
	w["cargo_kind"] = "wood"
	_check(not sim.logistics.order_return(sim, [4], 0, -1, true), "full queue reported delivery accepted")
	_check(sim.resources[0] == before and sim.entities.size() == entities and sim.land_plots.size() == plots, "rejected queue created or charged work")
	sim.tasks.clear_pending(w)
	_check(sim.order_develop_land([4], Vector2(620, 710), 0, true, true), "queue did not accept cultivation after clearing")
	var reason = sim.construction_reason("warehouse", Vector2(620, 710), [4])
	_check(reason.contains("农田工地"), "queued cultivation failed to reserve its footprint")
	sim.tasks.clear_pending(w)
	_check(sim.construction_reason("warehouse", Vector2(620, 710), [4]) == "", "cancelled farm permanently reserved ordinary ground")
	# Invalid immediate move must not cancel a current task or pending intent.
	w = _fresh()
	var d = _mine()
	sim.order_gather([4], d["id"])
	sim.order_move([4], Vector2(450, 710), 0, false, true)
	for y in range(sim.navigation.region.size.y):
		for x in range(sim.navigation.region.size.x): sim.navigation.set_point_solid(Vector2i(x, y), true)
	_check(not sim.order_move([4], Vector2(450, 710)), "move with no valid cell unexpectedly succeeded")
	_check(w["order"] == "gather" and w.get("task_queue", []).size() == 1, "rejected immediate move destroyed existing plan")

func _test_blocked_and_resume():
	var w = _fresh()
	w["pos"] = Vector2(600, 760)
	var goal = Vector2(1040, 760)
	sim.order_move([4], goal)
	sim.order_move([4], Vector2(1080, 840), 0, false, true)
	# Temporarily seal both bridge passages using the navigation grid.
	for y in range(sim.navigation.region.size.y):
		for x in range(48, 55): sim.navigation.set_point_solid(Vector2i(x, y), true)
	sim._set_path(w, goal)
	_advance(8)
	_check(w["order"] == "move" and w.get("task_queue", []).size() == 1 and w.get("task_wait_reason", "").contains("通路"), "blocked movement falsely completed or lost queue")
	var p = w["pos"]
	sim.paused = true
	_advance(4)
	_check(w["pos"] == p and w.get("task_queue", []).size() == 1, "pause advanced blocked queued movement")
	sim.paused = false
	sim.rebuild_navigation()
	_advance(50)
	_check(w["order"] == "idle" and not sim.tasks.has_pending(w) and w["pos"].distance_to(w["march_goal"]) < 6, "opening passage did not resume current and later tasks")

func _test_shared_work():
	var w = _fresh()
	var site = sim.place_building("warehouse", Vector2(430, 520), [4, 5])
	sim.order_move([4, 5], Vector2(650, 800), 0, false, true)
	_advance(45)
	_check(sim.entity_by_id(site).get("complete", false), "shared worksite never finished")
	for id in [4, 5]:
		var e = sim.entity_by_id(id)
		_check(e["order"] == "idle" and not sim.tasks.has_pending(e), "shared completion stranded one worker's queue")
	# Multiple farm plots queued by a single worker must both be completed.
	w = _fresh()
	_check(sim.order_develop_land([4], Vector2(540, 700)), "first farm placement failed")
	_check(sim.order_develop_land([4], Vector2(650, 720), 0, true, true), "second farm append failed")
	sim.order_move([4], Vector2(500, 800), 0, false, true)
	_advance(65)
	_check(sim.deposits.filter(func(d): return d.get("renewable", false)).size() == 2, "farm queue did not finish both plots")
	_check(w["order"] == "idle" and not sim.tasks.has_pending(w), "farm's automatic gather overwrote next task")

func _wood_total():
	var total = sim.resources[0]["wood"]
	for d in sim.deposits:
		if d["kind"] == "wood": total += d["amount"]
	for e in sim.entities:
		if e["team"] == 0 and e.get("cargo_kind", "") == "wood": total += e["cargo"]
	return total

func _test_ten_minutes():
	_fresh()
	var d = _mine("wood", 18000)
	var miners = [4]
	for i in range(7):
		var e = sim._add_entity("worker", 0, Vector2(120 + i * 24, 750))
		miners.append(e["id"])
	sim.order_gather(miners, d["id"])
	var builder = sim.entity_by_id(5)
	var store = sim.place_building("warehouse", Vector2(430, 520), [5])
	var barracks = sim.place_building("barracks", Vector2(580, 540), [5], 0, true)
	var farmer = sim._add_entity("worker", 0, Vector2(600, 820))
	sim.fog.refresh(sim)
	sim.order_develop_land([farmer["id"]], Vector2(650, 740))
	var total = _wood_total()
	var conserved = true
	var hq = sim._hq(0)
	var repairs = 0
	for i in range(6000):
		if i % 300 == 0 and i > 600 and builder["order"] == "idle":
			hq["hp"] -= 24
			sim.defense.order_repair(sim, [5], hq["id"])
			repairs += 1
		sim.step(0.1)
		if _wood_total() != total: conserved = false
	var delivered = 0
	for id in miners:
		if sim.entity_by_id(id).get("deliveries", 0) > 1: delivered += 1
	_check(conserved, "ten-minute mixed scene lost or duplicated wood")
	_check(delivered == miners.size(), "ten-minute resource crowd left a permanently blocked worker")
	_check(sim.entity_by_id(store).get("complete", false) and sim.entity_by_id(barracks).get("complete", false), "ten-minute builder queue never completed")
	_check(repairs > 2 and hq["hp"] == sim.config["buildings"]["hq"]["hp"], "ten-minute repeated repair stalled")
	_check(sim.resources[0]["food"] > 10000, "ten-minute cultivation/transport stopped producing food")
	print("Mixed 600s: %d/%d miners delivered, %d repairs, wood conserved=%s" % [delivered, miners.size(), repairs, conserved])
