extends RefCounted

const CELL = 32
const GRID = Vector2i(50, 30)
var explored = []
var visible = []
var buildings = [{}, {}]
var revision = 0
var clock = 0.0


func reset(sim):
	explored = []
	visible = []
	buildings = []
	clock = 0.0
	for team in range(sim.team_count):
		explored.append(PackedByteArray())
		visible.append(PackedByteArray())
		buildings.append({})
		explored[team].resize(GRID.x * GRID.y)
		visible[team].resize(GRID.x * GRID.y)
	refresh(sim)


func radius(sim, e):
	if e["hp"] <= 0 or not e["complete"]:
		return 0.0
	var base = float(sim.config["fog"]["radius"].get(e["kind"], 0))
	if sim.is_unit(e):
		base *= 1.0 + sim.tech_effect(e["team"], "sight_multiplier")
	return base


func sees_point(sim, point, team = 0):
	if team < 0 or team >= sim.team_count or not Rect2(Vector2.ZERO, Vector2(1600, 960)).has_point(point):
		return false
	for e in sim.entities:
		if e["team"] == team:
			var reach = radius(sim, e)
			if reach > 0 and e["pos"].distance_squared_to(point) <= reach * reach:
				return true
	return false


func sees_entity(sim, e, team = 0):
	return not e.is_empty() and e["hp"] > 0 and (e["team"] == team or sees_point(sim, e["pos"], team))


func explored_point(sim, point, team = 0):
	var cell = Vector2i(floori(point.x / CELL), floori(point.y / CELL))
	if cell.x < 0 or cell.y < 0 or cell.x >= GRID.x or cell.y >= GRID.y:
		return false
	return sees_point(sim, point, team) or (team < explored.size() and explored[team][cell.y * GRID.x + cell.x] != 0)


func knows_district(sim, d, team = 0):
	if d["owner"] == team or sees_point(sim, d["area"].get_center(), team):
		return true
	for y in range(int(d["area"].position.y / CELL), int(d["area"].end.y / CELL) + 1):
		for x in range(int(d["area"].position.x / CELL), int(d["area"].end.x / CELL) + 1):
			if explored[team][y * GRID.x + x] != 0:
				return true
	return false


func step(sim, delta):
	clock += delta
	if clock >= 0.2:
		clock = 0.0
		refresh(sim)


func refresh(sim):
	for team in range(sim.team_count):
		visible[team].fill(0)
		for e in sim.entities:
			if e["team"] != team:
				continue
			var reach = radius(sim, e)
			if reach <= 0:
				continue
			for y in range(maxi(0, int((e["pos"].y - reach) / CELL)), mini(GRID.y, int((e["pos"].y + reach) / CELL) + 1)):
				for x in range(maxi(0, int((e["pos"].x - reach) / CELL)), mini(GRID.x, int((e["pos"].x + reach) / CELL) + 1)):
					if e["pos"].distance_squared_to(Vector2(x + 0.5, y + 0.5) * CELL) <= reach * reach:
						visible[team][y * GRID.x + x] = 1
						explored[team][y * GRID.x + x] = 1
		for id in buildings[team].keys():
			if sees_point(sim, buildings[team][id]["pos"], team):
				buildings[team].erase(id)
		for e in sim.entities:
			if e["team"] != team and not sim.is_unit(e) and sees_entity(sim, e, team):
				buildings[team][e["id"]] = {"id": e["id"], "kind": e["kind"], "pos": e["pos"], "team": e["team"]}
	revision += 1


func save_state():
	return {"explored": explored.duplicate(true), "buildings": buildings.duplicate(true)}


func restore(sim, state):
	reset(sim)
	if state is Dictionary and state.get("explored", []).size() == sim.team_count and state.get("buildings", []).size() == sim.team_count:
		for team in range(sim.team_count):
			if state["explored"][team] is PackedByteArray and state["explored"][team].size() == GRID.x * GRID.y and state["buildings"][team] is Dictionary:
				explored[team] = state["explored"][team].duplicate()
				buildings[team] = state["buildings"][team].duplicate(true)
	refresh(sim)
