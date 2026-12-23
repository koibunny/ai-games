extends RefCounted


func step_tower(sim, tower, delta):
	if tower["hp"] <= 0 or not tower["complete"]:
		return
	tower["cooldown"] = maxf(0, tower["cooldown"] - delta)
	var definition = sim.config["buildings"]["tower"]
	var target = {}
	var best = INF
	for e in sim.entities:
		if e["team"] == tower["team"] or not sim.is_unit(e) or not sim.fog.sees_entity(sim, e, tower["team"]):
			continue
		var reach = sim.tower_range(tower["team"])
		var distance = tower["pos"].distance_to(e["pos"])
		if distance > reach:
			continue
		var score = distance + (0 if sim.is_combat_unit(e) else reach)
		if score < best:
			target = e
			best = score
	tower["target"] = target.get("id", -1)
	if target.is_empty() or tower["cooldown"] > 0:
		return
	tower["cooldown"] = float(definition["cooldown"])
	target["hp"] -= float(definition["damage"]) * sim.nation_trait(tower["team"], "damage_multiplier") * (1.0 + sim.tech_effect(tower["team"], "damage_multiplier") + sim.tech_effect(tower["team"], "tower_damage"))
	if target["hp"] <= 0:
		sim._award_kill(tower["team"], target)
	sim.effects.append({"kind": "shot", "pos": tower["pos"], "end": target["pos"], "team": tower["team"], "time": 0.18})


func repair_reason(sim, building_id, team = 0):
	var building = sim.entity_by_id(building_id)
	if building.is_empty() or building["team"] != team or sim.is_unit(building):
		return "只能维修己方存活建筑。"
	if not building["complete"]:
		return "工地尚未完工，请继续施工。"
	if building["hp"] >= sim.config["buildings"][building["kind"]]["hp"]:
		return "建筑完好，无需维修。"
	return ""


func order_repair(sim, ids, building_id, team = 0, append = false):
	if sim.paused or sim.result != "" or repair_reason(sim, building_id, team) != "":
		return false
	var building = sim.entity_by_id(building_id)
	var assigned = false
	for id in ids:
		var worker = sim.entity_by_id(id)
		if worker.is_empty() or worker["team"] != team or worker["kind"] != "worker":
			continue
		var prepared = sim.tasks.prepare(sim, worker, {"kind": "repair", "target": building_id}, append)
		if prepared != 1:
			assigned = assigned or prepared == 2
			continue
		if worker["order"] == "repair" and worker["target"] == building_id:
			assigned = true
			continue
		worker["order"] = "repair"
		worker["target"] = building_id
		worker["repair_clock"] = 0.0
		worker["repair_starved"] = false
		sim._set_path(worker, building["pos"])
		assigned = true
	return assigned


func step_repair(sim, worker, delta):
	var building = sim.entity_by_id(worker["target"])
	if repair_reason(sim, worker["target"], worker["team"]) != "":
		sim.tasks.finish(sim, worker)
		worker["repair_starved"] = false
		return
	if not sim._near_building(worker["pos"], building):
		sim._walk(worker, delta)
		return
	sim._settle_at_interaction(worker, building["pos"], float(sim.config["buildings"][building["kind"]]["radius"]) + 28)
	if worker.get("settling", false):
		if worker["path"].is_empty():
			worker["settling"] = false
		else:
			sim._walk(worker, delta)
			return
	else:
		worker["path"] = PackedVector2Array()
	var definition = sim.config["repair"]
	worker["repair_starved"] = not sim.can_afford(worker["team"], definition["cost"])
	if worker["repair_starved"]:
		return
	worker["repair_clock"] = worker.get("repair_clock", 0.0) + delta
	if worker["repair_clock"] < float(definition["interval"]):
		return
	worker["repair_clock"] -= float(definition["interval"])
	sim._pay(worker["team"], definition["cost"])
	building["hp"] = minf(sim.config["buildings"][building["kind"]]["hp"], building["hp"] + float(definition["amount"]) * (1.0 + sim.tech_effect(worker["team"], "build_speed")) * float(sim._challenge_mod("repair_mult", 1.0)))
	if repair_reason(sim, building["id"], worker["team"]) != "":
		sim.tasks.finish(sim, worker)


func ai_step(sim, team = 1):
	var workers = sim.entities.filter(func(e): return e["hp"] > 0 and e["team"] == team and e["kind"] == "worker")
	# Keep one gatherer available; prefer the food worker so industrial income continues.
	workers.sort_custom(func(a, b): return int(a["id"]) % 2 > int(b["id"]) % 2)
	if workers.size() >= 2 and not workers.any(func(e): return e["order"] == "repair"):
		var damaged = sim.entities.filter(func(e): return repair_reason(sim, e["id"], team) == "")
		damaged.sort_custom(func(a, b): return int(a["kind"] == "hq") > int(b["kind"] == "hq"))
		for building in damaged:
			for worker in workers:
				if worker["order"] not in ["build", "repair"] and sim.can_afford(team, sim.config["repair"]["cost"]):
					order_repair(sim, [worker["id"]], building["id"], team)
					return
	if sim.elapsed < sim.config["defense"]["ai_start"] or workers.size() < 2:
		return
	if sim.entities.any(func(e): return e["hp"] > 0 and e["team"] == team and e["kind"] == "tower"):
		return
	if sim.resources[team]["money"] < sim.config["buildings"]["tower"]["cost"]["money"] + sim.mode_value("ai_reserve", sim.config["territory"]["ai_reserve"]):
		return
	var spots = sim.ai_tower_spots.get(team, [Vector2(1216, 448), Vector2(1216, 512), Vector2(1184, 384)]).duplicate()
	var home = sim._hq(team)
	if not home.is_empty():
		for y in range(-192, 193, 32):
			for x in range(-192, 193, 32):
				var offset = Vector2(x, y)
				if offset.length() >= 112 and offset.length() <= 220:
					spots.append(home["pos"] + offset)
	for worker in workers:
		if worker["order"] in ["build", "repair", "clear"] or worker.get("ai_farmer", false) or worker.get("ai_lumber", false):
			continue
		for position in spots:
			if sim.construction_reason("tower", position, [worker["id"]], team) == "":
				sim.place_building("tower", position, [worker["id"]], team)
				return
