extends RefCounted

# Only rent-bearing districts own land. Ordinary ground uses physical footprints.
const PLOT_SIZE = 88.0


func area_at(_sim, point):
	return Rect2(point - Vector2.ONE * PLOT_SIZE / 2, Vector2.ONE * PLOT_SIZE)


func workers(sim, ids, team):
	return ids.filter(func(id): return sim.entity_by_id(id).get("kind", "") == "worker" and sim.entity_by_id(id).get("team", -1) == team)


func active_trees(sim):
	return sim.forestry.active_trees(sim)

func district_reason(sim, area, team):
	for district in sim.districts:
		if district["owner"] != team and district["area"].intersects(area):
			return "收租地产须先购买或占领，建筑和农田不能跨入未拥有的地产。"
	return ""


func site_at(sim, point):
	# Joining a worksite requires its actual center; old rectangles never snap new farms.
	for plot in sim.land_plots:
		if plot["area"].get_center().distance_to(point) < 0.01:
			return plot
	return {}


func obstruction_reason(sim, area, ignored_plot = -1):
	for tree in active_trees(sim):
		if area.grow(12).has_point(tree["pos"]):
			return "这里还有树木，请先派工人伐木。"
	for deposit in sim.deposits:
		if sim.forestry.is_forest(deposit):
			continue
		if deposit["amount"] <= 0 and not deposit.get("renewable", false):
			continue
		var radius = 44.0 if deposit.get("renewable", false) else 35.0
		var footprint = Rect2(deposit["pos"] - Vector2.ONE * radius, Vector2.ONE * radius * 2)
		if area.intersects(footprint):
			return "请避开已有农田、矿脉和林木资源点。"
	for plot in sim.land_plots:
		if plot["id"] == ignored_plot or not plot.get("cultivating", false) or plot.get("deposit_id", -1) >= 0:
			continue
		if area.intersects(area_at(sim, plot["area"].get_center())) and sim.tasks.working_plot(sim, plot["id"]):
			return "这里已有农田工地，请避开其实际占地。"
	return ""


func footprint_reason(sim, area, team, check_resources = true, ignored_plot = -1):
	if not Rect2(Vector2(16, 16), sim.world_size() - Vector2(32, 32)).encloses(area):
		return "农田占地超出地图边界。"
	var terrain_reason = sim.terrain_map.footprint_reason(area)
	if terrain_reason != "": return terrain_reason
	if sim.footprint_has_water(area):
		return "河流和桥梁不能种田。"
	var reason_text = district_reason(sim, area, team)
	if reason_text != "":
		return reason_text
	for e in sim.entities:
		if e["hp"] > 0 and not sim.is_unit(e):
			var radius = float(sim.config["buildings"][e["kind"]]["radius"]) + 8.0
			if area.intersects(Rect2(e["pos"] - Vector2.ONE * radius, Vector2.ONE * radius * 2)):
				return "这里已有建筑或工地，请避开其实际占地。"
	return obstruction_reason(sim, area, ignored_plot) if check_resources else ""


func reason(sim, point, ids, team, farm):
	if team < 0 or team >= sim.team_count or sim.eliminated[team]:
		return "无效阵营。"
	if workers(sim, ids, team).is_empty():
		return "先选中至少一名农民/工人。"
	var area = area_at(sim, point)
	for sample in [point, area.position, area.end, Vector2(area.position.x, area.end.y), Vector2(area.end.x, area.position.y)]:
		if not sim.fog.sees_point(sim, sample, team):
			return "先派单位侦察农田的完整占地。"
	var plot = site_at(sim, point)
	if not plot.is_empty():
		if plot.get("deposit_id", -1) >= 0:
			return "这里已经建成农田。"
		if not farm and plot["cleared"]:
			return "普通空地已可直接建设，无需圈定或开垦国土。"
		if sim.tasks.working_plot(sim, plot["id"]) and plot.get("working_team", team) != team:
			return "这里已有其他国家的农田工地。"
	return footprint_reason(sim, area, team, true, plot.get("id", -1))


func order(sim, ids, point, team, farm, append = false):
	if sim.paused or sim.result != "":
		return false
	ids = sim.tasks.available_ids(sim, ids, team, append)
	if ids.is_empty():
		return false
	var blocked = reason(sim, point, ids, team, farm)
	if blocked != "":
		if team == 0:
			sim.notice.emit(blocked)
		return false
	var plot = site_at(sim, point)
	if plot.is_empty():
		var id = 1000
		for existing in sim.land_plots:
			id = maxi(id, int(existing["id"]) + 1)
		plot = {"id": id, "name": "农田 %d" % (id - 999), "area": area_at(sim, point), "terrain": "wild", "owner": -1, "cleared": false, "progress": 0.0, "deposit_id": -1}
		sim.land_plots.append(plot)
	# Existing save tasks keep their coordinates; only new cultivation uses the crop footprint.
	plot["area"] = area_at(sim, point)
	if plot.get("working_team", team) != team or plot.get("cultivating", farm) != farm:
		plot["progress"] = 0.0
	plot["owner"] = -1
	plot["working_team"] = team
	plot["cultivating"] = farm
	for id in workers(sim, ids, team):
		var e = sim.entity_by_id(id)
		if sim.tasks.prepare(sim, e, {"kind": "clear", "target": plot["id"]}, append) != 1:
			continue
		e["order"] = "clear"
		e["target"] = plot["id"]
		e["harvest"] = 0.0
		e["returning"] = e["cargo"] > 0
		if e["returning"]:
			sim.logistics.begin(sim, e)
		else:
			sim._set_path(e, point)
	if team == 0:
		sim._log("工人前往指定位置：%s。" % ("开垦农田、播种和收获" if farm else "整理土地"))
	return true


func finish_clear(sim, plot, team):
	plot["owner"] = team
	plot["cleared"] = true
	plot["progress"] = 0.0
	if plot.get("cultivating", true):
		var id = 10000 + int(plot["id"])
		while not sim.deposit_by_id(id).is_empty():
			id += 1
		plot["deposit_id"] = id
		sim.deposits.append({"id": id, "plot_id": plot["id"], "kind": "food", "name": "%s·农田" % plot["name"], "pos": plot["area"].get_center(), "amount": 0, "renewable": true, "owner": team, "phase": "sowing", "phase_progress": 0.0, "cycles": 0})
	for e in sim.entities:
		if e["team"] == team and e["order"] == "clear" and e["target"] == plot["id"]:
			if sim.tasks.has_pending(e):
				sim.tasks.finish(sim, e)
			elif plot["deposit_id"] >= 0:
				sim.order_gather([e["id"]], plot["deposit_id"], team)
			else:
				sim.tasks.finish(sim, e)
	sim._log("%s完成%s开垦：%s。" % [sim.team_name(team), plot["name"], "农民开始播种" if plot["deposit_id"] >= 0 else "土地已整理，普通空地可自由建设或种田"], team)
	sim._sfx("build", team)


func deliver_cargo(sim, e, destination, delta):
	if e["cargo"] <= 0:
		return false
	e["returning"] = true
	if sim.logistics.step_delivery(sim, e, delta):
		sim._set_path(e, destination)
	return true


func step_clear(sim, e, delta):
	var plot = sim.land_plot_by_id(e["target"])
	if plot.is_empty() or plot["owner"] not in [-1, e["team"]]:
		sim.tasks.finish(sim, e, "农田工地已失效或被占用")
		return
	if plot.get("deposit_id", -1) >= 0:
		if sim.tasks.has_pending(e):
			sim.tasks.finish(sim, e)
		else:
			sim.order_gather([e["id"]], plot["deposit_id"], e["team"])
		return
	var center = plot["area"].get_center()
	if deliver_cargo(sim, e, center, delta):
		return
	if e["pos"].distance_to(center) >= 42:
		sim._walk(e, delta)
		return
	# A building placed while the worker travels must still prevent overlapping farms.
	var footprint = Rect2(center - Vector2(44, 44), Vector2(88, 88))
	if footprint_reason(sim, footprint, e["team"], true, plot["id"]) != "":
		sim.tasks.finish(sim, e, "农田工地已失效或被占用")
		return
	sim._settle_at_interaction(e, center, 38.0)
	if e.get("settling", false) and not e["path"].is_empty():
		sim._walk(e, delta)
		return
	e["path"] = PackedVector2Array()
	e["settling"] = false
	plot["progress"] += delta * sim.nation_trait(e["team"], "build_speed_multiplier") * (1.0 + sim.tech_effect(e["team"], "build_speed")) * 100.0 / float(sim.config.get("agriculture", {}).get("clear_seconds", 20.0))
	e["clear_progress"] = plot["progress"]
	if plot["progress"] >= 100.0:
		finish_clear(sim, plot, e["team"])


func normalize_farms(sim):
	for d in sim.deposits:
		if d.get("renewable", false) and not d.has("phase"):
			d["phase"] = "harvest"
			d["phase_progress"] = 0.0
			d["amount"] = int(sim.config.get("agriculture", {}).get("harvest_yield", 120))
			d["cycles"] = 0


func step(sim, delta):
	for d in sim.deposits:
		if not d.get("renewable", false) or d.get("phase", "") != "growing":
			continue
		d["phase_progress"] += delta
		if d["phase_progress"] >= float(sim.config.get("agriculture", {}).get("grow_seconds", 12.0)):
			d["phase"] = "harvest"
			d["phase_progress"] = 0.0
			d["amount"] = int(sim.config.get("agriculture", {}).get("harvest_yield", 120))
			d["cycles"] = int(d.get("cycles", 0)) + 1


func tend(sim, e, d, delta):
	if not d.get("renewable", false):
		return false
	if d["phase"] == "harvest":
		return false
	if d["phase"] == "sowing":
		d["phase_progress"] += delta / (1.0 - sim.tech_effect(e["team"], "harvest_speed"))
		if d["phase_progress"] >= float(sim.config.get("agriculture", {}).get("sow_seconds", 6.0)):
			d["phase"] = "growing"
			d["phase_progress"] = 0.0
	return true


func farm_status(sim, d):
	var phase = d.get("phase", "harvest")
	var rules = sim.config.get("agriculture", {})
	if phase == "sowing":
		return "播种 %d%% · 需要农民耕作" % int(100 * float(d.get("phase_progress", 0.0)) / float(rules.get("sow_seconds", 6.0)))
	if phase == "growing":
		return "生长中 · %.0f 秒后成熟" % maxf(0, float(rules.get("grow_seconds", 12.0)) - float(d.get("phase_progress", 0.0)))
	return "可收获 %d 粮食 · 收完自动补种" % int(d.get("amount", 0))


func ai_step(sim, team):
	if sim.elapsed < float(sim.config.get("agriculture", {}).get("ai_start", 75)):
		return
	var hq = sim._hq(team)
	if hq.is_empty():
		return
	var staff = sim.entities.filter(func(e): return e["hp"] > 0 and e["team"] == team and e["kind"] == "worker")
	var farms = sim.deposits.filter(func(d): return d.get("renewable", false) and d.get("owner", -1) == team)
	if farms.size() >= 2:
		return
	# Do not replace miners, builders or the active logger; pay for a new farmer.
	if sim.can_expand_workers(team) and staff.size() + hq["queue"].filter(func(item): return item["kind"] == "worker").size() < 4:
		sim.train(hq["id"], "worker", team)
	for e in staff:
		if e["order"] == "clear" or (e["order"] == "gather" and sim.deposit_by_id(e["target"]).get("renewable", false)):
			return
	for e in staff:
		if e["order"] not in ["idle", "gather"] or e.get("ai_lumber", false):
			continue
		var source = sim.deposit_by_id(e["target"])
		if e["order"] == "gather" and source.get("kind", "") != "food" and source.get("amount", 0) > 0:
			continue
		if not farms.is_empty():
			sim.order_gather([e["id"]], farms[0]["id"], team)
			e["ai_farmer"] = true
			return
		# Scan local known ground so crowded three/four-nation layouts also find fields.
		var points = []
		for y in range(-288, 289, 48):
			for x in range(-288, 289, 48):
				var offset = Vector2(x, y)
				if offset.length() >= 144 and offset.length() <= 320:
					points.append(hq["pos"] + offset)
		points.sort_custom(func(a, b): return a.distance_squared_to(hq["pos"]) < b.distance_squared_to(hq["pos"]))
		for point in points:
			if sim.frontier_plot_at(point) >= 0:
				var existing = sim.land_plot_by_id(sim.frontier_plot_at(point))
				if existing["terrain"] == "forest" and not existing["cleared"]:
					continue
			if reason(sim, point, [e["id"]], team, true) == "" and order(sim, [e["id"]], point, team, true):
				e["ai_farmer"] = true
				return


func owns_footprint(sim, area, team):
	# Legacy compatibility: ordinary ground no longer requires an ownership claim.
	return district_reason(sim, area, team) == ""
