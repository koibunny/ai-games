extends RefCounted

const TREE_COUNT = 24
const REACH = 44.0
var navigation_dirty = false

func is_forest(d):
	return d.get("kind", "") == "wood" and (d.has("trees") or d.has("plot_id"))

func initialize(sim):
	navigation_dirty = false
	var random = RandomNumberGenerator.new()
	random.seed = 95
	for plot in sim.land_plots:
		if plot["terrain"] != "forest": continue
		var d = sim.deposit_by_id(plot.get("forest_id", -1))
		var layout = []
		for index in range(TREE_COUNT):
			var area = plot["area"].grow(-20)
			var pos = area.position + Vector2(random.randf() * area.size.x, random.randf() * area.size.y)
			var scale = random.randf_range(0.7, 1.25)
			layout.append({"index": index, "pos": pos, "scale": scale, "plot_id": plot["id"], "deposit_id": d.get("id", -1), "amount": 0})
		if d.is_empty(): continue
		if not d.get("trees", null) is Array or d["trees"].size() != TREE_COUNT:
			d["trees"] = layout
			var remaining = maxi(0, int(d["amount"]))
			var capacity = maxi(1, ceili(float(maxi(remaining, int(d.get("initial_amount", 480)))) / TREE_COUNT))
			for tree in d["trees"]:
				tree["amount"] = mini(capacity, remaining)
				remaining -= tree["amount"]
		for tree in d["trees"]:
			if tree["pos"] is Array: tree["pos"] = Vector2(tree["pos"][0], tree["pos"][1])
			tree["plot_id"] = plot["id"]
			tree["deposit_id"] = d["id"]
		reconcile(d)

# The regional counter is retained for old saves, AI and scenario editing.
func reconcile(d):
	if not d.has("trees"): return
	var total = 0
	for tree in d["trees"]: total += maxi(0, int(tree["amount"]))
	var difference = total - maxi(0, int(d["amount"]))
	if difference > 0:
		for i in range(d["trees"].size() - 1, -1, -1):
			var tree = d["trees"][i]
			var remove = mini(int(tree["amount"]), difference)
			tree["amount"] -= remove
			difference -= remove
			if difference == 0: break
	elif difference < 0 and not d["trees"].is_empty():
		d["trees"][0]["amount"] -= difference

func active_trees(sim):
	var result = []
	for d in sim.deposits:
		if not is_forest(d): continue
		reconcile(d)
		for tree in d.get("trees", []):
			if tree["amount"] > 0: result.append(tree)
	result.sort_custom(func(a, b): return a["pos"].y < b["pos"].y)
	return result

func tree_by_index(d, index):
	for tree in d.get("trees", []):
		if tree["index"] == index: return tree
	return {}

# Matches the 60x86 tree sprite and its ground anchor in WorldView._sprite.
func tree_rect(tree):
	var dimensions = Vector2(60, 86) * tree["scale"]
	return Rect2(tree["pos"] - Vector2(dimensions.x / 2, dimensions.y * 0.84), dimensions)

func is_known(sim, tree, team = 0):
	if tree.is_empty(): return false
	if sim.fog.explored_point(sim, tree["pos"], team): return true
	# A canopy can be visible while the trunk is still in the next fog cell.
	# Test only the sprite's own covered cells; fully hidden trees stay unknown.
	var area = tree_rect(tree)
	var step = float(sim.fog.CELL)
	for y in range(floori(area.position.y / step), ceili(area.end.y / step)):
		for x in range(floori(area.position.x / step), ceili(area.end.x / step)):
			var sample = Vector2(clampf((x + 0.5) * step, area.position.x, area.end.x - 0.001), clampf((y + 0.5) * step, area.position.y, area.end.y - 0.001))
			if sim.fog.explored_point(sim, sample, team): return true
	return false

func block_navigation(sim):
	for tree in active_trees(sim):
		var cell = Vector2i((tree["pos"] / 16.0).floor())
		if sim.navigation.is_in_boundsv(cell):
			sim.navigation.set_point_solid(cell)

func reset_worker(e):
	for key in ["tree_index", "tree_deposit", "tree_goal", "tree_revision", "tree_retry_at"]:
		e.erase(key)

func _reserved(sim, e, point):
	for other in sim.entities:
		if other["id"] == e["id"] or other["hp"] <= 0 or other.get("returning", false): continue
		if other["order"] == "gather" and other.has("tree_goal") and other["tree_goal"].distance_to(point) < sim.traffic.SPACING:
			return true
	return false

func _route(sim, e, tree):
	var start = sim._walkable_cell(e["pos"])
	if start.x < 0: return {}
	var center = Vector2i((tree["pos"] / 16.0).floor())
	var goals = []
	for y in range(-3, 4):
		for x in range(-3, 4):
			var cell = center + Vector2i(x, y)
			if not sim.navigation.is_in_boundsv(cell): continue
			var goal = sim.navigation.get_point_position(cell)
			if goal.distance_to(tree["pos"]) > REACH: continue
			if not sim.traffic.has_space(sim, goal, [e["id"]]) or _reserved(sim, e, goal): continue
			goals.append(goal)
	goals.sort_custom(func(a, b): return e["pos"].distance_squared_to(a) < e["pos"].distance_squared_to(b))
	var best = {}
	var best_length = INF
	for goal in goals:
		if e["pos"].distance_to(goal) >= best_length: continue
		var path = sim.navigation.get_point_path(start, Vector2i((goal / 16.0).floor()))
		if path.is_empty(): continue
		var length = e["pos"].distance_to(path[0])
		for i in range(1, path.size()): length += path[i - 1].distance_to(path[i])
		if length < best_length:
			best_length = length
			best = {"goal": goal, "path": path, "length": length}
	return best

func assign(sim, e, d, preferred = -1):
	reconcile(d)
	var candidates = d.get("trees", []).filter(func(t): return t["amount"] > 0)
	candidates.sort_custom(func(a, b):
		if a["index"] == preferred: return true
		if b["index"] == preferred: return false
		return e["pos"].distance_squared_to(a["pos"]) < e["pos"].distance_squared_to(b["pos"]))
	var best = {}
	var chosen = {}
	var best_score = INF
	for tree in candidates:
		# Straight-line distance is a lower bound on the reachable route.
		if tree["index"] != preferred and e["pos"].distance_to(tree["pos"]) - REACH > best_score: continue
		var route = _route(sim, e, tree)
		if route.is_empty(): continue
		if tree["index"] == preferred:
			chosen = tree
			best = route
			break
		var assigned = sim.entities.filter(func(w): return w["id"] != e["id"] and w["order"] == "gather" and w.get("tree_deposit", -1) == d["id"] and w.get("tree_index", -1) == tree["index"]).size()
		var score = route["length"] + assigned * 24.0
		if score < best_score:
			best_score = score
			chosen = tree
			best = route
	e["tree_retry_at"] = sim.elapsed + 1.0
	e["tree_revision"] = sim.navigation_revision
	if chosen.is_empty():
		e["tree_index"] = -1
		e["path"] = PackedVector2Array()
		e["task_wait_reason"] = "林木暂不可达，等待通路或工作位置"
		return false
	if e.get("tree_index", -1) != chosen["index"]: e["harvest"] = 0.0
	e["tree_index"] = chosen["index"]
	e["tree_deposit"] = d["id"]
	e["tree_goal"] = best["goal"]
	e["nav_goal"] = best["goal"]
	e["path"] = best["path"]
	e["settling"] = false
	e["traffic_wait"] = 0.0
	e.erase("task_wait_reason")
	return true

func step(sim, e, d, delta):
	reconcile(d)
	var tree = tree_by_index(d, e.get("tree_index", -1))
	var invalid = tree.is_empty() or tree.get("amount", 0) <= 0 or e.get("tree_deposit", -1) != d["id"]
	var route_changed = e.get("tree_revision", -1) != sim.navigation_revision or e.get("nav_goal", Vector2.INF) != e.get("tree_goal", Vector2.ZERO)
	var lost = e["path"].is_empty() and (invalid or e["pos"].distance_to(e.get("tree_goal", Vector2.INF)) >= 6)
	if route_changed or ((invalid or lost) and sim.elapsed >= e.get("tree_retry_at", 0.0)):
		if not assign(sim, e, d, e.get("tree_index", -1)):
			if e["cargo"] > 0:
				e["gather_batch_ready"] = true
				sim.logistics.begin(sim, e)
			return
		tree = tree_by_index(d, e["tree_index"])
	if tree.is_empty() or tree["amount"] <= 0: return
	# Reaching a tree means reaching a free work position, never its solid trunk.
	# Being near the slot does not guarantee being within axe reach of the tree.
	# Finish the remaining approach instead of selecting the same slot forever.
	if e["pos"].distance_to(e.get("tree_goal", Vector2.INF)) >= 6 or e["pos"].distance_to(tree["pos"]) > REACH:
		sim._walk(e, delta)
		return
	if not sim.traffic.can_stand(sim, e["pos"]):
		e["tree_revision"] = -1
		return
	e["path"] = PackedVector2Array()
	e.erase("task_wait_reason")
	e["harvest"] += delta
	var duration = float(sim.config["units"]["worker"]["harvest_time"]) * (1.0 - sim.tech_effect(e["team"], "harvest_speed"))
	if e["harvest"] < duration: return
	e["harvest"] = 0.0
	var capacity = int(round(float(sim.config["units"]["worker"]["carry"]) * sim.nation_trait(e["team"], "carry_multiplier") * (1.0 + sim.tech_effect(e["team"], "carry_multiplier"))))
	var amount = mini(capacity - int(e["cargo"]), int(tree["amount"]))
	tree["amount"] -= amount
	d["amount"] -= amount
	e["cargo"] += amount
	e["cargo_kind"] = "wood"
	sim.effects.append({"kind": "woodcut", "pos": tree["pos"], "team": e["team"], "time": 0.4})
	if tree["amount"] == 0:
		e["tree_index"] = -1
		e["tree_retry_at"] = 0.0
		navigation_dirty = true
		if d["amount"] <= 0: sim._finish_forestry(d, e["team"])
	if e["cargo"] >= capacity or d["amount"] <= 0:
		e["gather_batch_ready"] = true
		sim.logistics.begin(sim, e)
