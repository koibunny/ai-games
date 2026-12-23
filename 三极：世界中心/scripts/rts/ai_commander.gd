extends RefCounted

func army(sim, team = 1):
	return sim.entities.filter(func(e): return e["hp"] > 0 and e["team"] == team and sim.is_combat_unit(e))


func _plan(sim, team):
	return sim.ai_plan if team == 1 else sim.ai_plans_extra.get(team, {})


func _set_plan(sim, team, value):
	if team == 1:
		sim.ai_plan = value
	else:
		sim.ai_plans_extra[team] = value


func _nearest_enemy(sim, team):
	var hq = sim._hq(team)
	var best = -1
	var best_d = INF
	for t in range(sim.team_count):
		if t == team or sim.eliminated[t]:
			continue
		var other = sim._hq(t)
		if other.is_empty():
			continue
		var dist = other["pos"].distance_squared_to(hq["pos"]) if not hq.is_empty() else 0.0
		if dist < best_d:
			best_d = dist
			best = t
	return best


func threat(sim, team = 1):
	var hq = sim._hq(team)
	if not hq.is_empty():
		var radius = float(sim.config["territory"]["ai_base_alert_radius"])
		var attackers = sim.entities.filter(func(e): return e["hp"] > 0 and e["team"] != team and not sim.eliminated[e["team"]] and sim.is_combat_unit(e) and e["pos"].distance_to(hq["pos"]) <= radius and sim.fog.sees_entity(sim, e, team))
		if not attackers.is_empty():
			return {"mode": "base", "district": -1, "goal": attackers[0]["pos"], "needed": army(sim, team).size(), "name": "指挥中心"}
	var chosen = {}
	var income = -1
	for d in sim.districts:
		if d["owner"] == team:
			d["ai_claimed"] = true
			var count = sim.entities.filter(func(e): return e["team"] != team and not sim.eliminated[e["team"]] and sim.is_combat_unit(e) and d["area"].has_point(e["pos"]) and sim.fog.sees_entity(sim, e, team)).size()
			if sim.territory.report(sim, d)["blocked"]:
				count = maxi(1, count)
			var value = sim.territory.report(sim, d)["potential"]
			if count > 0 and value > income:
				income = value
				chosen = {"mode": "defend", "district": d["id"], "goal": d["area"].get_center(), "needed": count + 1, "name": d["name"]}
	return chosen


func refresh(sim, team = 1):
	var danger = threat(sim, team)
	if not danger.is_empty():
		_assign(sim, team, danger)
		return true
	var plan = _plan(sim, team)
	var defense_ended = plan.get("mode", "") in ["base", "defend"]
	var recovered = plan.get("mode", "") == "recover" and sim.districts[plan["district"]]["owner"] == team
	if defense_ended or recovered:
		sim.order_stop(plan.get("units", []), team)
		_set_plan(sim, team, {})
		sim._log("侦察：%s结束本次救援，重新整备部队。" % sim.team_name(team) if defense_ended else "侦察：%s已收复失地，恢复经营。" % sim.team_name(team), team)
	return false


func raid(sim, team = 1):
	# Timed attacks must not overwrite an active rescue, even between economy ticks.
	if refresh(sim, team):
		return
	var units = army(sim, team)
	if units.is_empty():
		return
	var chosen = {}
	var income = -1
	for d in sim.districts:
		if d["owner"] != -1 and d["owner"] != team and d.get("ai_claimed", false) and sim.fog.knows_district(sim, d, team):
			var value = int(d["rent"] * sim.config["territory"]["rent_multipliers"][d["level"] - 1])
			if value > income:
				chosen = d
				income = value
	var recovering = not chosen.is_empty()
	if chosen.is_empty():
		chosen = sim.territory.raid_goal(sim, team)
	if not chosen.is_empty():
		_assign(sim, team, {"mode": "recover" if recovering else "raid", "district": chosen["id"], "goal": chosen["area"].get_center(), "needed": units.size(), "name": chosen["name"]})
	else:
		var target_team = _nearest_enemy(sim, team)
		if target_team == -1:
			return
		var ids = units.map(func(e): return e["id"])
		_set_plan(sim, team, {"mode": "assault", "district": -1, "units": ids})
		sim.order_move(ids, sim.home_areas[target_team].get_center(), team, true)
		sim._log("侦察警报：%s部队正在向%s推进。" % [sim.team_name(team), sim.team_name(target_team)], team)


func _assign(sim, team, mission):
	var previous = _plan(sim, team)
	var same = previous.get("mode", "") == mission["mode"] and previous.get("district", -2) == mission["district"]
	var available = army(sim, team)
	available.sort_custom(func(a, b): return a["pos"].distance_squared_to(mission["goal"]) < b["pos"].distance_squared_to(mission["goal"]))
	# Keep surviving responders assigned, avoiding repeated path resets and unit swaps.
	var ids = []
	if same:
		for id in previous.get("units", []):
			if not sim.entity_by_id(id).is_empty():
				ids.append(id)
	for e in available:
		if ids.size() >= mission["needed"]:
			break
		if not ids.has(e["id"]):
			ids.append(e["id"])
	if not same:
		sim.order_stop(previous.get("units", []), team)
	var dispatch = []
	for id in ids:
		var e = sim.entity_by_id(id)
		if not same or not previous.get("units", []).has(id) or (e["order"] == "idle" and e["pos"].distance_to(mission["goal"]) > 90):
			dispatch.append(id)
	if not dispatch.is_empty():
		sim.order_move(dispatch, mission["goal"], team, true)
	_set_plan(sim, team, {"mode": mission["mode"], "district": mission["district"], "units": ids})
	if (not same or previous.get("units", []).is_empty()) and not ids.is_empty():
		var action = {"base": "回防", "defend": "解围", "recover": "反攻失地", "raid": "进攻"}[mission["mode"]]
		sim._log("侦察警报：%s派出 %d 名部队%s%s。" % [sim.team_name(team), ids.size(), action, mission["name"]], team)


func ai_research(sim, team = 1):
	if sim.researching[team] != "":
		return
	for id in sim.config["ai_research_order"]:
		if sim.techs[team].has(id):
			continue
		var cost = sim.config["techs"][id]["cost"]
		if sim.resources[team]["money"] >= int(cost.get("money", 0)) + int(sim.mode_value("ai_reserve", sim.config["territory"]["ai_reserve"])):
			sim.research(id, team)
		return


func train_army(sim, building):
	if not sim.mode_value("ai_enabled", true):
		return
	var team = int(building["team"])
	var composition = {"soldier": 0, "archer": 0, "cavalry": 0, "siege": 0}
	for e in army(sim, team):
		composition[e["kind"]] = int(composition.get(e["kind"], 0)) + 1
	for e in sim.entities:
		if e["hp"] > 0 and e["team"] == team:
			for item in e["queue"]:
				composition[item["kind"]] = int(composition.get(item["kind"], 0)) + 1
	var choices = ["soldier", "archer", "cavalry"]
	var special = sim.signature_unit(team)
	if special != "":
		choices.append(special)
	if composition.values().reduce(func(total, count): return total + count, 0) >= sim.mode_value("army_limit", sim.population_cap(team)):
		return
	# Count queued siege too, so multiple barracks cannot order duplicate support.
	if composition["siege"] == 0 and army(sim, team).filter(func(e): return e["kind"] != "siege").size() >= 3:
		if sim.train(building["id"], "siege", team):
			return
	choices.sort_custom(func(a, b): return int(composition.get(a, 0)) < int(composition.get(b, 0)))
	for kind in choices:
		if sim.train(building["id"], kind, team):
			return
