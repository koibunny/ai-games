extends RefCounted


func initialize(d):
	d["level"] = clampi(int(d.get("level", 1)), 1, 3)
	d["capture_team"] = int(d.get("capture_team", -1))
	d["capture_progress"] = float(d.get("capture_progress", 0.0))
	d["war_state"] = d.get("war_state", "peace")
	d["ai_claimed"] = bool(d.get("ai_claimed", d.get("owner", -1) == 1))


func pressure(sim, d):
	var soldiers = []
	var buildings = []
	for i in range(sim.team_count):
		soldiers.append(0)
		buildings.append(0)
	for e in sim.entities:
		if e["hp"] <= 0 or not d["area"].has_point(e["pos"]):
			continue
		if sim.is_combat_unit(e):
			soldiers[e["team"]] += 1
		elif not sim.is_unit(e):
			buildings[e["team"]] += 1
	return {"soldiers": soldiers, "buildings": buildings}


func report(sim, d):
	var base = int(d["rent"] * sim.config["territory"]["rent_multipliers"][d.get("level", 1) - 1])
	var market = 0
	for e in sim.entities:
		if e["hp"] > 0 and e["kind"] == "market" and e["complete"] and e["team"] == d["owner"] and d["area"].has_point(e["pos"]):
			market += int(sim.config["buildings"]["market"]["rent_bonus"])
	var total = int((base + market) * (1.5 if sim.rent_boost > 0 else 1.0))
	var nation = 0
	var tech = 0
	if d["owner"] >= 0:
		nation = int(round(total * (sim.nation_trait(int(d["owner"]), "rent_multiplier") - 1.0)))
		tech = int(round(total * sim.tech_effect(int(d["owner"]), "rent_multiplier")))
	total += nation + tech
	var blocked = false
	if d["owner"] >= 0:
		var hostile = pressure(sim, d)
		for t in range(sim.team_count):
			if t != int(d["owner"]) and hostile["soldiers"][t] > 0:
				blocked = true
	return {"base": base, "market": market, "event": total - base - market - nation - tech, "nation": nation, "tech": tech, "potential": total, "money": total if d["owner"] >= 0 and not blocked else 0, "food": (int(d["food"]) / 2 if sim.event_timers.get("food_penalty", 0.0) > 0 else int(d["food"])) if d["owner"] >= 0 and not blocked else 0, "blocked": blocked}


func upgrade_cost(sim, d):
	var level = int(d.get("level", 1))
	if level >= 3:
		return 0
	return int(ceil(d["price"] * sim.config["territory"]["upgrade_price_rates"][level - 1]))


func upgrade_reason(sim, district_id, team = 0):
	if district_id < 0 or district_id >= sim.districts.size() or team < 0 or team >= sim.team_count:
		return "先选择己方地产。"
	var d = sim.districts[district_id]
	if d["owner"] != team:
		return "只能升级己方地产。"
	if int(d.get("level", 1)) >= 3:
		return "地产已达到最高三级。"
	if report(sim, d)["blocked"]:
		return "地产遭到封锁，先清除敌方作战部队。"
	if sim.resources[team]["money"] < upgrade_cost(sim, d):
		return sim.resource_reason(team, {"money": upgrade_cost(sim, d)})
	return ""


func upgrade(sim, district_id, team = 0):
	if sim.paused or sim.result != "":
		return false
	var reason = upgrade_reason(sim, district_id, team)
	if reason != "":
		if team == 0:
			sim._log(reason)
		return false
	var d = sim.districts[district_id]
	sim.resources[team]["money"] -= upgrade_cost(sim, d)
	d["level"] += 1
	if team == 0 or sim.fog.knows_district(sim, d):
		sim._log("%s将%s升级至 %d 级，基础租金 %d。" % [sim.team_name(team), d["name"], d["level"], report(sim, d)["base"]])
	return true


func step(sim, delta):
	for d in sim.districts:
		if d["owner"] == -1:
			continue
		var owner = int(d["owner"])
		if owner >= 1:
			d["ai_claimed"] = true
		var p = pressure(sim, d)
		var attacker = -1
		var best = 0
		for t in range(sim.team_count):
			if t != owner and p["soldiers"][t] > best:
				best = p["soldiers"][t]
				attacker = t
		var previous = d["war_state"]
		if attacker == -1:
			d["war_state"] = "peace"
			d["capture_team"] = -1
			d["capture_progress"] = 0.0
		else:
			if d["capture_team"] != attacker:
				d["capture_progress"] = 0.0
			d["capture_team"] = attacker
			if p["soldiers"][owner] > 0:
				d["war_state"] = "contested"
			elif p["buildings"][owner] > 0:
				d["war_state"] = "fortified"
			else:
				d["war_state"] = "capturing"
				d["capture_progress"] += delta
		var observed = owner == 0 or sim.fog.sees_point(sim, d["area"].get_center())
		if observed and previous == "peace" and d["war_state"] != "peace":
			sim._log("经济警报：%s的%s遭敌军封锁，资金与粮食收益暂停。" % [sim.team_name(owner), d["name"]])
		elif observed and previous != "peace" and d["war_state"] == "peace":
			sim._log("%s已解除封锁，恢复经营。" % d["name"])
		if d["war_state"] == "capturing" and d["capture_progress"] >= float(sim.config["territory"]["capture_seconds"]):
			d["owner"] = attacker
			sim.award_military(attacker, float(sim.config["victory"]["military"]["capture_gain"]))
			sim.award_financial(attacker, float(sim.config["victory"]["financial"]["capture_gain"]))
			sim.award_financial(owner, -float(sim.config["victory"]["financial"]["capture_loss"]))
			if attacker >= 1:
				d["ai_claimed"] = true
			d["capture_progress"] = 0.0
			d["capture_team"] = -1
			d["war_state"] = "peace"
			if attacker == 0:
				sim.milestones["land"] = true
				sim.stats["captured"] = int(sim.stats.get("captured", 0)) + 1
				sim.float_text(d["area"].get_center(), "占领！", "a8e8c0")
			if sim.fog.knows_district(sim, d):
				sim._log("领地易主：%s夺取%s，保留 %d 级地产，收益归新领主。" % [sim.team_name(attacker), d["name"], d["level"]])


func state_text(sim, d):
	if d["owner"] == -1:
		return "中立 · 抵达后购买"
	if not report(sim, d)["blocked"]:
		return "正常经营"
	var p = pressure(sim, d)
	if p["soldiers"][int(d["owner"])] > 0:
		return "交战停产 · 占领暂停"
	if p["buildings"][int(d["owner"])] > 0:
		return "封锁停产 · 建筑尚存"
	return "占领中 %d%% · 停产" % mini(100, int(d.get("capture_progress", 0) / sim.config["territory"]["capture_seconds"] * 100))


func ai_step(sim, team = 1):
	var busy = sim.ai_plan.get("units", []) if team == 1 else sim.ai_plans_extra.get(team, {}).get("units", [])
	var scout = {}
	for e in sim.entities:
		if e["hp"] > 0 and e["team"] == team and sim.is_combat_unit(e) and not busy.has(e["id"]):
			scout = e
			break
	var reserve = int(sim.mode_value("ai_reserve", sim.config["territory"]["ai_reserve"]))
	var hq = sim._hq(team)
	var home_west = not hq.is_empty() and hq["pos"].x < 864
	for d in sim.districts:
		if (d["area"].get_center().x < 864) != home_west or d["owner"] != -1 or scout.is_empty() or not sim.fog.knows_district(sim, d, team):
			continue
		if sim.resources[team]["money"] >= d["price"] + reserve:
			if sim.purchase_reason(d["id"], team) == "":
				sim.buy_district(d["id"], team)
				sim.order_move([scout["id"]], d["area"].position + Vector2(24, 24), team, true)
			elif scout["order"] == "idle":
				sim.order_move([scout["id"]], d["area"].get_center(), team, true)
			return
	for d in sim.districts:
		if d["owner"] != team or report(sim, d)["blocked"]:
			continue
		var market_exists = false
		for e in sim.entities:
			if e["hp"] > 0 and e["team"] == team and e["kind"] == "market" and d["area"].has_point(e["pos"]):
				market_exists = true
		if not market_exists and sim.resources[team]["money"] >= sim.config["buildings"]["market"]["cost"]["money"] + reserve:
			for e in sim.entities:
				if e["hp"] <= 0 or e["team"] != team or e["kind"] != "worker" or e["order"] in ["build", "repair", "clear"] or e.get("ai_farmer", false) or e.get("ai_lumber", false):
					continue
				for offset in [Vector2(0, 30), Vector2(-32, 16), Vector2(32, 16)]:
					var position = (d["area"].get_center() + offset).snapped(Vector2(16, 16))
					if sim.construction_reason("market", position, [e["id"]], team) == "":
						sim.place_building("market", position, [e["id"]], team)
						return
		if upgrade_reason(sim, d["id"], team) == "" and sim.resources[team]["money"] >= upgrade_cost(sim, d) + reserve:
			upgrade(sim, d["id"], team)
			return
	for e in sim.entities:
		if e["team"] == team and e["kind"] == "worker" and e["order"] == "idle":
			sim.order_gather([e["id"]], sim._ai_deposit(team, e["id"]), team)


func raid_goal(sim, team = 1):
	var chosen = {}
	var income = -1
	for d in sim.districts:
		var value = int(d["rent"] * sim.config["territory"]["rent_multipliers"][d["level"] - 1])
		if d["owner"] != -1 and d["owner"] != team and sim.fog.knows_district(sim, d, team) and value > income:
			chosen = d
			income = value
	return chosen
