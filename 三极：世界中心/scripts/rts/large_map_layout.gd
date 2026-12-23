extends RefCounted

const SIZE = Vector2(6400, 3840)
const CORNERS = [Vector2(700, 900), Vector2(5700, 900), Vector2(5700, 2940), Vector2(700, 2940)]

func _starts(count):
	return [CORNERS[0], CORNERS[2]] if count == 2 else CORNERS.slice(0, count)

func restore_ai(sim):
	if sim.terrain_map.map_id != "highlands": return
	sim.home_areas = []
	sim.ai_tower_spots = {}
	for team in range(sim.team_count):
		var center = sim._hq(team).get("pos", _starts(sim.team_count)[team])
		sim.home_areas.append(Rect2(center - Vector2(280, 260), Vector2(560, 560)))
		sim.ai_tower_spots[team] = [center + Vector2(-220, 20), center + Vector2(-180, 190), center + Vector2(170, -180)]

func _clear_area(sim, point, extent, foundation = true):
	var area = Rect2(point - extent / 2, extent)
	if not Rect2(Vector2(40, 40), SIZE - Vector2(80, 80)).encloses(area): return false
	if sim.terrain_map.bridges.any(func(b): return b.intersects(area)): return false
	if foundation and sim.terrain_map.footprint_reason(area) != "": return false
	for y in range(int(area.position.y), int(area.end.y) + 1, 24):
		for x in range(int(area.position.x), int(area.end.x) + 1, 24):
			if sim.is_water(Vector2(x, y)) or sim.terrain_map.is_cliff(Vector2(x, y)): return false
	for e in sim.entities:
		if not sim.is_unit(e) and area.grow(95).has_point(e["pos"]): return false
	for d in sim.deposits:
		if area.grow(70).has_point(d["pos"]): return false
	for plot in sim.land_plots:
		if area.grow(20).intersects(plot["area"]): return false
	return true

func _site(sim, desired, extent, foundation = true):
	for radius in range(13):
		for y in range(-radius, radius + 1):
			for x in range(-radius, radius + 1):
				if radius > 0 and absi(x) != radius and absi(y) != radius: continue
				var point = desired + Vector2(x, y) * 64
				if _clear_area(sim, point, extent, foundation): return point
	return Vector2.INF

func apply(sim):
	var starts = _starts(sim.team_count)
	var old_hq = []
	for team in range(sim.team_count): old_hq.append(sim._hq(team)["pos"])
	for e in sim.entities:
		e["pos"] += starts[e["team"]] - old_hq[e["team"]]
		e["path"] = PackedVector2Array()
		if e.has("nav_goal"): e.erase("nav_goal")
	sim.land_plots.clear()
	sim.deposits.clear()
	for team in range(sim.team_count):
		var center = starts[team]
		sim.deposits.append({"id": 201 + team * 2, "kind": "industry", "name": "基地矿脉", "pos": center + Vector2(-160, -110), "amount": 3000})
		sim.deposits.append({"id": 202 + team * 2, "kind": "food", "name": "基地农田", "pos": center + Vector2(150, 180), "amount": 3000})
		if team > 0: sim.ai_deposits[team] = [201 + team * 2, 202 + team * 2]
	# Expandable resources occupy the whole continent, not an empty border around old spawns.
	var ore_targets = [Vector2(1750, 500), Vector2(2200, 1450), Vector2(1450, 2650), Vector2(2500, 3300), Vector2(4400, 500), Vector2(4050, 1450), Vector2(4750, 2650), Vector2(4050, 3300)]
	for i in range(ore_targets.size()):
		var point = _site(sim, ore_targets[i], Vector2(100, 100))
		if point != Vector2.INF:
			sim.deposits.append({"id": 501 + i, "kind": "industry", "name": "远征矿脉", "pos": point, "amount": 5000})
	var forest_targets = []
	for center in CORNERS:
		for offset in [Vector2(-380, -80), Vector2(0, -410), Vector2(370, -260), Vector2(-150, 430)]:
			forest_targets.append(center + offset)
	forest_targets.append_array([Vector2(1750, 850), Vector2(2250, 500), Vector2(2400, 2400), Vector2(1950, 3260), Vector2(4100, 720), Vector2(4500, 1100), Vector2(4300, 2250), Vector2(4570, 3300), Vector2(1040, 1850), Vector2(5360, 1850), Vector2(2850, 3450), Vector2(3550, 350)])
	for desired in forest_targets:
		var point = _site(sim, desired, Vector2(240, 180), false)
		if point == Vector2.INF: continue
		var id = sim.land_plots.size()
		sim.land_plots.append({"id": id, "name": "山河林区 %d" % (id + 1), "area": Rect2(point - Vector2(120, 90), Vector2(240, 180)), "terrain": "forest", "owner": -1, "cleared": false, "progress": 0.0, "deposit_id": -1})
	var rent_targets = [Vector2(1240, 1250), Vector2(2470, 1860), Vector2(3900, 1860), Vector2(5000, 2600)]
	for i in range(sim.districts.size()):
		var point = _site(sim, rent_targets[i], Vector2(240, 180))
		if point == Vector2.INF: point = rent_targets[i]
		sim.districts[i]["area"] = Rect2(point - Vector2(120, 90), Vector2(240, 180))
	restore_ai(sim)
