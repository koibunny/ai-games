extends RefCounted

# Cargo is separate from the work target. Only arrival at a live friendly store credits it.
func accepts(sim, building, team):
	return not building.is_empty() and building.get("hp", 0) > 0 and building.get("team", -1) == team and building.get("complete", false) and building.get("kind", "") in ["hq", "warehouse"]


func reset_route(e):
	e["dropoff_id"] = -1
	e["dropoff_revision"] = -1
	e["dropoff_retry"] = 0.0
	e["dropoff_waiting"] = false


func find_route(sim, worker, preferred = -1):
	var start = sim._walkable_cell(worker["pos"])
	if start.x < 0:
		return {}
	var best = {}
	var best_length = INF
	for building in sim.entities:
		if not accepts(sim, building, worker["team"]) or (preferred >= 0 and building["id"] != preferred):
			continue
		if sim._near_building(worker["pos"], building):
			return {"id": building["id"], "goal": worker["pos"], "path": PackedVector2Array(), "length": 0.0}
		var reach = float(sim.config["buildings"][building["kind"]]["radius"]) + 24.0
		var goals = []
		for direction in [Vector2(-1, -1), Vector2(0, -1), Vector2(1, -1), Vector2(-1, 0), Vector2(1, 0), Vector2(-1, 1), Vector2(0, 1), Vector2(1, 1)]:
			var point = ((building["pos"] + direction * reach) / 16.0).floor() * 16.0 + Vector2(8, 8)
			if sim._near_building(point, building) and sim.traffic.can_stand(sim, point) and not goals.has(point):
				goals.append(point)
		goals.sort_custom(func(a, b): return worker["pos"].distance_squared_to(a) < worker["pos"].distance_squared_to(b))
		for goal in goals:
			if worker["pos"].distance_to(goal) >= best_length:
				continue
			var cell = Vector2i((goal / 16.0).floor())
			var path = sim.navigation.get_point_path(start, cell)
			if path.is_empty():
				continue
			var length = worker["pos"].distance_to(path[0])
			for i in range(1, path.size()):
				length += path[i - 1].distance_to(path[i])
			if length < best_length:
				best_length = length
				best = {"id": building["id"], "goal": goal, "path": path, "length": length}
	return best


func begin(sim, e, preferred = -1):
	reset_route(e)
	e["returning"] = e["cargo"] > 0
	e["dropoff_preferred"] = preferred
	if e["returning"]:
		_route(sim, e)


func _route(sim, e):
	var route = find_route(sim, e, int(e.get("dropoff_preferred", -1)))
	if route.is_empty() and e.get("dropoff_preferred", -1) >= 0:
		e["dropoff_preferred"] = -1
		route = find_route(sim, e)
	e["dropoff_revision"] = sim.navigation_revision
	e["dropoff_retry"] = sim.elapsed + 1.0
	e["dropoff_waiting"] = route.is_empty()
	e["dropoff_id"] = route.get("id", -1)
	e["path"] = route.get("path", PackedVector2Array())
	e["settling"] = false
	e["traffic_wait"] = 0.0
	if not route.is_empty():
		e["nav_goal"] = route["goal"]
		e["dropoff_goal"] = route["goal"]
	return not route.is_empty()


func step_delivery(sim, e, delta):
	if e["cargo"] <= 0:
		e["returning"] = false
		return true
	var building = sim.entity_by_id(e.get("dropoff_id", -1))
	var valid = accepts(sim, building, e["team"])
	var revised = e.get("dropoff_revision", -1) != sim.navigation_revision
	var displaced = valid and e.get("nav_goal", Vector2.INF) != e.get("dropoff_goal", Vector2.INF)
	var lost_path = valid and e["path"].is_empty() and not sim._near_building(e["pos"], building) and sim.elapsed >= e.get("dropoff_retry", 0.0)
	if revised or displaced or lost_path or (not valid and (not e.get("dropoff_waiting", false) or sim.elapsed >= e.get("dropoff_retry", 0.0))):
		_route(sim, e)
		building = sim.entity_by_id(e.get("dropoff_id", -1))
	if not accepts(sim, building, e["team"]):
		return false
	if sim._near_building(e["pos"], building):
		var kind = e["cargo_kind"]
		if not sim.resources[e["team"]].has(kind):
			return false
		sim.resources[e["team"]][kind] += e["cargo"]
		e["deliveries"] = e.get("deliveries", 0) + 1
		building["received_batches"] = building.get("received_batches", 0) + 1
		if e["team"] == 0:
			sim.milestones["gather"] = true
			sim.practice["delivered"][kind] = true
		e["cargo"] = 0
		e["cargo_kind"] = ""
		e["returning"] = false
		reset_route(e)
		e["path"] = PackedVector2Array()
		return true
	sim._walk(e, delta)
	return false


func order_return(sim, ids, team = 0, preferred = -1, append = false):
	if sim.paused or sim.result != "":
		return false
	if preferred >= 0 and not accepts(sim, sim.entity_by_id(preferred), team):
		return false
	var assigned = false
	for id in ids:
		var e = sim.entity_by_id(id)
		if e.is_empty() or e["team"] != team or e["kind"] != "worker" or e["cargo"] <= 0:
			continue
		if append:
			var prepared = sim.tasks.prepare(sim, e, {"kind": "deliver", "target": preferred}, true)
			if prepared != 1:
				assigned = assigned or prepared == 2
				continue
		if e["order"] != "deliver":
			e["return_order"] = e["order"]
			e["return_target"] = e["target"]
		e["order"] = "deliver"
		begin(sim, e, preferred)
		assigned = true
	return assigned


func step_return(sim, e, delta):
	if not step_delivery(sim, e, delta):
		return
	var order = e.get("return_order", "idle")
	var target = e.get("return_target", -1)
	e.erase("return_order")
	e.erase("return_target")
	var completed_batch = order == "gather" and e.get("gather_batch_ready", true)
	sim.order_stop([e["id"]], e["team"], true)
	if completed_batch and sim.tasks.has_pending(e):
		return
	if order == "gather":
		sim.tasks.resume(sim, e, {"kind": "gather", "target": target})
	elif order == "clear":
		var plot = sim.land_plot_by_id(target)
		if not plot.is_empty() and plot["owner"] in [-1, e["team"]] and not (plot["cleared"] and not plot.get("cultivating", false)):
			e["order"] = "clear"
			e["target"] = target
			sim._set_path(e, plot["area"].get_center())
	elif order == "build":
		sim.tasks.resume(sim, e, {"kind": "build", "target": target})
	elif order == "repair":
		sim.tasks.resume(sim, e, {"kind": "repair", "target": target})


func ai_step(sim, team):
	if sim.elapsed < 240 or sim.entities.any(func(e): return e["team"] == team and e["hp"] > 0 and e["kind"] == "warehouse"):
		return
	var cost = sim.config["buildings"]["warehouse"]["cost"]
	if not sim.can_afford(team, cost) or sim.resources[team]["money"] < cost["money"] + 180 or sim.resources[team]["wood"] < cost["wood"] + 30:
		return
	var hq = sim._hq(team)
	if hq.is_empty() or hq.has("development_remaining"):
		return
	for e in sim.entities:
		if e["team"] != team or e["kind"] != "worker" or e["order"] != "gather":
			continue
		var deposit = sim.deposit_by_id(e["target"])
		if deposit.is_empty() or (deposit["amount"] <= 0 and not deposit.get("renewable", false)) or deposit["pos"].distance_to(hq["pos"]) < 300:
			continue
		for offset in [Vector2(-112, 0), Vector2(112, 0), Vector2(0, -112), Vector2(0, 112), Vector2(-112, -112), Vector2(112, 112)]:
			var point = (deposit["pos"] + offset).snapped(Vector2(16, 16))
			if sim.construction_reason("warehouse", point, [e["id"]], team) == "":
				sim.place_building("warehouse", point, [e["id"]], team)
				return
