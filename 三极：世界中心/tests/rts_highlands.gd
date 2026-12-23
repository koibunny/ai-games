extends SceneTree
const Simulation = preload("res://scripts/rts/simulation.gd")
var sim
var failures = []
var checks = 0
func _initialize(): call_deferred("_run")
func _check(value, message):
	checks += 1
	if not value: failures.append(message)
	return value
func _advance(seconds):
	for i in range(ceili(seconds * 10)): sim.step(0.1)
func _run():
	sim = Simulation.new()
	root.add_child(sim)
	sim.set_process(false)
	_test_layouts()
	_test_terrain()
	_test_travel_economy()
	_test_save_fog()
	for message in failures: push_error(message)
	print("RTS highlands: %d checks, %d failures" % [checks, failures.size()])
	quit(0 if failures.is_empty() else 1)
func _new(opponents = 1, mode = "practice"):
	sim.new_game(14, mode, "novia", opponents, "", "highlands")
	sim.next_event_in = 999999
func _path(a, b):
	return sim.navigation.get_point_path(sim._walkable_cell(a), sim._walkable_cell(b))
func _test_layouts():
	for opponents in [1, 2, 3]:
		var started = Time.get_ticks_usec()
		_new(opponents, "standard")
		var ms = (Time.get_ticks_usec() - started) / 1000.0
		_check(sim.world_size() == Vector2(6400, 3840), "new map dimensions incorrect")
		_check(sim.team_count == opponents + 1, "map changed requested country count")
		_check(sim.land_plots.size() >= 24, "expanded map lacks distributed forest")
		_check(sim.deposits.filter(func(d): return d["kind"] == "industry").size() >= 10, "expanded map lacks distant mining")
		_check(sim.entities.all(func(e): return not sim.is_unit(e) or sim.traffic.can_stand(sim, e["pos"])), "new army spawned inside impassable terrain")
		for team in range(sim.team_count):
			var hq = sim._hq(team)
			_check(not sim.is_water(hq["pos"]) and not sim.terrain_map.is_cliff(hq["pos"]), "headquarters on forbidden terrain")
			var mine = sim.deposit_by_id(201 + team * 2)
			_check(sim.fog.sees_point(sim, mine["pos"], team), "home resources outside starting vision")
			_check(not _path(hq["pos"] + Vector2(0, 90), mine["pos"]).is_empty(), "home mining unreachable")
			if team > 0:
				_check(hq["pos"].distance_to(sim._hq(0)["pos"]) > 1800, "new countries still crowded in old map corner")
				_check(not _path(hq["pos"] + Vector2(0, 90), sim._hq(0)["pos"] + Vector2(0, 90)).is_empty(), "countries separated by an unpassable map")
		_check(sim.districts.all(func(d): return Rect2(Vector2.ZERO, sim.world_size()).encloses(d["area"])), "rent district outside map")
		print("Highlands %d countries: %.1f ms new game, %d forests, %d navigation cells" % [sim.team_count, ms, sim.land_plots.size(), sim.navigation.region.size.x * sim.navigation.region.size.y])
func _test_terrain():
	_new()
	var high = Vector2.INF
	var slope = Vector2.INF
	var cliff = Vector2.INF
	var water = Vector2.INF
	var max_height = 0.0
	for y in range(64, 3800, 64):
		for x in range(64, 6360, 64):
			var p = Vector2(x, y)
			max_height = maxf(max_height, sim.terrain_map.height_at(p))
			if sim.is_water(p): water = p
			elif sim.terrain_map.is_cliff(p): cliff = p
			else:
				if sim.terrain_map.movement_factor(p) < 0.95: slope = p
				if sim.terrain_map.height_at(p) > 40 and sim.terrain_map.footprint_reason(Rect2(p - Vector2(48, 48), Vector2(96, 96))) == "": high = p
	_check(max_height > 60 and high != Vector2.INF, "map lacks substantial buildable high ground")
	_check(slope != Vector2.INF, "no walkable slower hillside")
	_check(cliff != Vector2.INF and water != Vector2.INF, "map lacks rock barriers or river")
	if cliff != Vector2.INF:
		_check(sim.navigation.is_point_solid(Vector2i((cliff / 16).floor())), "cliff art does not block navigation")
		_check(sim.terrain_map.footprint_reason(Rect2(cliff - Vector2(32, 32), Vector2(64, 64))) != "", "cliff permits building/farming")
	if high != Vector2.INF:
		var worker = sim.entity_by_id(4)
		worker["pos"] = high + Vector2(130, 0)
		sim.traffic.restore_standing_positions(sim)
		sim._add_entity("cavalry", 0, high + Vector2(0, 120))
		sim.fog.refresh(sim)
		for district in sim.districts: district["owner"] = 0
		sim.resources[0]["wood"] = 10000
		_check(sim.construction_reason("warehouse", high, [4]) == "", "flat high ground cannot be developed")
		var site = sim.place_building("warehouse",high,[4])
		_advance(24)
		var store = sim.entity_by_id(site)
		_check(not store.is_empty() and store.get("complete",false), "high-ground warehouse did not finish")
		if not store.is_empty():
			store["hp"] -= 40
			sim.defense.order_repair(sim,[4],site)
			_advance(12)
			_check(store["hp"] == sim.config["buildings"]["warehouse"]["hp"], "worker cannot repair a high-ground building")
		var farm_point = high + Vector2(0,-160)
		_check(sim.order_develop_land([4],farm_point), "flat high ground cannot be cultivated")
		_advance(45)
		_check(sim.deposits.any(func(d): return d.get("renewable",false) and d["pos"] == farm_point), "high-ground farm did not finish cultivation")
	for bridge in sim.terrain_map.bridges:
		_check(not sim.is_water(bridge.get_center()), "bridge center still water")
		_check(sim.terrain_map.footprint_reason(bridge.grow(-12)) != "", "construction may obstruct the bridge")
	_check(sim.terrain_map.movement_factor(Vector2(700, 900)) == 1.0, "safe base terrain slows normal movement")
	print("Highlands height %.1f; plateau %s; slope %s; cliff %s" % [max_height, high, slope, cliff])
func _test_travel_economy():
	_new()
	var scout = sim._add_entity("cavalry", 0, Vector2(1100, 1100))
	var goal = Vector2(5350, 2520)
	var route = _path(scout["pos"], goal)
	_check(not route.is_empty(), "cross-map scouting route missing")
	_check(Array(route).all(func(p): return not sim.is_water(p) and not sim.terrain_map.is_cliff(p)), "planned path cuts across water/rock")
	sim.order_move([scout["id"]], goal)
	var start = Time.get_ticks_usec()
	_advance(100)
	_check(scout["pos"].distance_to(goal) < 64, "scout did not cross large map")
	_check(sim.fog.explored_point(sim, goal), "far map does not retain exploration")
	_check(sim.fog.GRID == Vector2i(200, 120), "fog grid did not expand to full map")
	print("100s cross-map simulation: %.1f ms, scout at %s" % [(Time.get_ticks_usec() - start) / 1000.0, scout["pos"]])
	_new(3, "standard")
	_advance(150)
	for team in range(1, 4):
		_check(sim.entities.any(func(e): return e["team"] == team and e.get("deliveries", 0) > 0), "AI economy stalled at a new starting location")
	_check(sim.entities.all(func(e): return not sim.is_unit(e) or sim.traffic.can_stand(sim, e["pos"])), "running units entered mountain or water")
func _test_save_fog():
	_new()
	var far_index = 116 * sim.fog.GRID.x + 193
	sim.fog.explored[0][far_index] = 1
	var snapshot = sim.entities.duplicate(true)
	var forest = sim.deposits.filter(func(d): return sim.forestry.is_forest(d))[0]
	forest["trees"][0]["amount"] -= 5
	forest["amount"] -= 5
	var remaining = forest["amount"]
	_check(sim.save_game(), "large map save failed")
	sim.new_game()
	_check(sim.load_game(), "large map load failed")
	_check(sim.terrain_map.map_id == "highlands" and sim.world_size() == Vector2(6400, 3840), "load restored wrong map")
	_check(sim.entities == snapshot and sim.paused, "load moved valid entities or resumed game")
	_check(sim.fog.GRID == Vector2i(200, 120) and sim.fog.explored[0][far_index] == 1, "load shifted distant exploration")
	_check(sim.deposit_by_id(forest["id"])["amount"] == remaining, "load regenerated cut wood")
	sim.new_game()
	sim.save_game()
	var f = FileAccess.open(sim.SAVE_PATH, FileAccess.READ)
	var state = f.get_var(false)
	f.close()
	state.erase("map_id")
	state["version"] = 2
	f = FileAccess.open(sim.SAVE_PATH, FileAccess.WRITE)
	f.store_var(state)
	f.close()
	_new()
	_check(sim.load_game() and sim.terrain_map.map_id == "classic" and sim.world_size() == Vector2(2400, 1440), "old save enlarged or moved original map")
	_check(sim.fog.GRID == Vector2i(75, 45), "old map restored wrong fog dimensions")
	_check(not sim.fog.explored_point(sim, Vector2(-1, 30)) and not sim.fog.explored_point(sim, sim.world_size()), "fog edge query leaked or indexed outside grid")
