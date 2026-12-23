extends RefCounted

const RADIUS = 7.0
const SPACING = 16.0
const SLOT_SPACING = 28.0
const CELL_SIZE = 16.0


func can_stand(sim, point):
	if not Rect2(Vector2(8, 8), sim.world_size() - Vector2(16, 16)).has_point(point):
		return false
	for offset in [Vector2.ZERO, Vector2(RADIUS, 0), Vector2(-RADIUS, 0), Vector2(0, RADIUS), Vector2(0, -RADIUS)]:
		var p = point + offset
		var cell = Vector2i(floori(p.x / CELL_SIZE), floori(p.y / CELL_SIZE))
		if not sim.navigation.is_in_boundsv(cell) or sim.navigation.is_point_solid(cell):
			return false
	return true


func has_space(sim, point, ignored_ids = [], spacing = SPACING):
	if not can_stand(sim, point):
		return false
	for other in sim.entities:
		if other["hp"] > 0 and sim.is_unit(other) and not ignored_ids.has(other["id"]):
			if point.distance_to(other["pos"]) < spacing:
				return false
	return true


func can_move(sim, unit, destination):
	var start = unit["pos"]
	var samples = maxi(1, int(ceil(start.distance_to(destination) / 4.0)))
	for i in range(1, samples + 1):
		if not can_stand(sim, start.lerp(destination, float(i) / samples)):
			return false
	if float(unit.get("ghost_until", 0.0)) > sim.elapsed:
		return true
	for other in sim.entities:
		if other["id"] == unit["id"] or other["hp"] <= 0 or not sim.is_unit(other):
			continue
		var initial = start.distance_to(other["pos"])
		# Legacy saves can contain overlapping units; permit movement out, never further in.
		if initial < SPACING and destination.distance_to(other["pos"]) > initial + 0.001:
			continue
		var closest = Geometry2D.get_closest_point_to_segment(other["pos"], start, destination)
		if closest.distance_to(other["pos"]) < SPACING - 0.001:
			return false
	return true


func occupied_cells(sim, ignored_ids):
	var occupied = {}
	for other in sim.entities:
		if other["hp"] <= 0 or not sim.is_unit(other) or ignored_ids.has(other["id"]):
			continue
		_reserve_near(sim, occupied, other["pos"], SLOT_SPACING)
		if other["order"] in ["move", "attack_move"] and other.has("march_goal"):
			_reserve_near(sim, occupied, other["march_goal"], SLOT_SPACING)
	return occupied


func _reserve_near(sim, cells, point, distance):
	var center = Vector2i(floori(point.x / CELL_SIZE), floori(point.y / CELL_SIZE))
	for y in range(-2, 3):
		for x in range(-2, 3):
			var cell = center + Vector2i(x, y)
			if sim.navigation.is_in_boundsv(cell) and sim.navigation.get_point_position(cell).distance_to(point) < distance:
				cells[cell] = true


func path_around_units(sim, unit, destination):
	var blocked = {}
	for other in sim.entities:
		if other["hp"] <= 0 or other["id"] == unit["id"] or not sim.is_unit(other):
			continue
		if other["pos"].distance_to(unit["pos"]) < 128:
			_reserve_near(sim, blocked, other["pos"], SPACING - 0.001)
	var start = sim._walkable_cell(unit["pos"])
	blocked.erase(start)
	var requested_goal = sim._walkable_cell(destination)
	if requested_goal.x >= 0 and has_space(sim, sim.navigation.get_point_position(requested_goal), [unit["id"]]):
		blocked.erase(requested_goal)
	var changed = []
	for cell in blocked:
		if not sim.navigation.is_point_solid(cell):
			sim.navigation.set_point_solid(cell)
			changed.append(cell)
	# Temporary occupancy affects only this native AStar query, never the shared terrain.
	var goal = sim._walkable_cell(destination)
	var path = PackedVector2Array()
	if start.x >= 0 and goal.x >= 0:
		path = sim.navigation.get_point_path(start, goal)
	for cell in changed:
		sim.navigation.set_point_solid(cell, false)
	return path


func spawn_point(sim, building):
	var origin = building["pos"] + Vector2(0, 70)
	var base = sim._walkable_cell(origin)
	if base.x < 0:
		return Vector2.INF
	for radius in range(7):
		for y in range(-radius, radius + 1):
			for x in range(-radius, radius + 1):
				if radius > 0 and absi(x) != radius and absi(y) != radius:
					continue
				var cell = base + Vector2i(x, y)
				if sim.navigation.is_in_boundsv(cell):
					var point = sim.navigation.get_point_position(cell)
					if point.distance_to(origin) <= 96 and has_space(sim, point, [], SLOT_SPACING):
						return point
	return Vector2.INF


func restore_standing_positions(sim):
	# Some older multi-country starts place a worker in the HQ's rasterized edge.
	# Normalize only invalid terrain occupancy at new/load, keeping valid positions.
	for unit in sim.entities:
		if not sim.is_unit(unit) or unit["hp"] <= 0 or can_stand(sim, unit["pos"]):
			continue
		var origin = unit["pos"]
		var best = Vector2.INF
		var distance = INF
		for y in range(-4, 5):
			for x in range(-4, 5):
				var point = (origin / CELL_SIZE).floor() * CELL_SIZE + Vector2(8 + x * CELL_SIZE, 8 + y * CELL_SIZE)
				var candidate_distance = origin.distance_squared_to(point)
				if candidate_distance < distance and candidate_distance <= 64.0 * 64.0 and has_space(sim, point, [unit["id"]]):
					best = point
					distance = candidate_distance
		if best != Vector2.INF:
			unit["pos"] = best
			if unit.has("nav_goal") and unit["order"] != "idle":
				sim._set_path(unit, unit["nav_goal"])