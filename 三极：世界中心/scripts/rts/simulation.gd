extends Node

signal notice(message)
signal sfx(name)
signal restarted

const SAVE_PATH = "user://saves/rts_slice.save"
const HOME_AREAS = [Rect2(120, 270, 380, 445), Rect2(1150, 250, 330, 470)]
const TEAM_TAGS = ["蓝", "红", "橙", "紫"]
const LAYOUT_KEYS = ["", "", "three_nation", "four_nation"]
const UnitTraffic = preload("res://scripts/rts/unit_traffic.gd")
const TerritoryEconomy = preload("res://scripts/rts/territory_economy.gd")
const AICommander = preload("res://scripts/rts/ai_commander.gd")
const FogOfWar = preload("res://scripts/rts/fog_of_war.gd")
const BaseDefense = preload("res://scripts/rts/base_defense.gd")
const PracticeGuide = preload("res://scripts/rts/practice_guide.gd")

var config = {}
var entities = []
var deposits = []
var districts = []
var resources = []
var effects = []
var history = []
var navigation = AStarGrid2D.new()
var traffic = UnitTraffic.new()
var territory = TerritoryEconomy.new()
var commander = AICommander.new()
var fog = FogOfWar.new()
var defense = BaseDefense.new()
var guide = PracticeGuide.new()
var match_mode = "standard"
var nations = ["novia", "seren"]
var team_count = 2
var eliminated = [false, false]
var home_areas = HOME_AREAS.duplicate()
var ai_deposits = {1: [203, 204]}
var ai_tower_spots = {}
var ai_plans_extra = {}
var techs = [[], []]
var researching = ["", ""]
var research_remaining = [0.0, 0.0]
var practice = {}
var ai_plan = {}
var rng = RandomNumberGenerator.new()
var next_id = 1
var elapsed = 0.0
var income_clock = 0.0
var event_clock = 0.0
var ai_clock = 0.0
var ai_economy_clock = 0.0
var next_attack = 85.0
var rent_boost = 0.0
var paused = false
var result = ""
var milestones = {}
var victory = {"financial": [0.0, 0.0], "military": [0.0, 0.0], "hold": [0.0, 0.0], "warned": [{"financial": false, "military": false}, {"financial": false, "military": false}]}


func _ready():
	config = JSON.parse_string(FileAccess.get_file_as_string("res://data/rts_slice.json"))
	new_game()


func new_game(seed_value = 14, mode = "standard", player_nation = "novia", opponents = 1):
	match_mode = mode if config["match_modes"].has(mode) else "standard"
	var ai_opponents = clampi(int(opponents), 1, 3) if typeof(opponents) != TYPE_BOOL else (2 if opponents else 1)
	if match_mode == "practice":
		ai_opponents = 1
	if not config["nations"].has(player_nation):
		player_nation = "novia"
	if ai_opponents >= 2:
		nations = [player_nation]
		for key in config["nations"]:
			if key != player_nation:
				nations.append(key)
		if ai_opponents == 3:
			nations.append(nations[1])
	else:
		var opponent = str(config["nations"][player_nation].get("ai_opponent", "seren"))
		if opponent == player_nation or not config["nations"].has(opponent):
			opponent = "seren" if player_nation != "seren" else "novia"
		nations = [player_nation, opponent]
	team_count = nations.size()
	var layout_key = LAYOUT_KEYS[clampi(team_count - 1, 0, LAYOUT_KEYS.size() - 1)]
	eliminated = []
	for i in range(team_count):
		eliminated.append(false)
	_apply_layout(layout_key)
	rng.seed = seed_value
	entities.clear()
	districts.clear()
	deposits.clear()
	resources = []
	for i in range(team_count):
		resources.append(config["starting_resources"].duplicate(true))
	resources[0] = mode_value("starting_resources", config["starting_resources"]).duplicate(true)
	effects.clear()
	history.clear()
	techs = []
	researching = []
	research_remaining = []
	for i in range(team_count):
		techs.append([])
		researching.append("")
		research_remaining.append(0.0)
	next_id = 1
	elapsed = 0.0
	income_clock = 0.0
	event_clock = 0.0
	ai_clock = 0.0
	ai_economy_clock = 0.0
	ai_plan = {}
	next_attack = float(mode_value("ai_first_attack", config["ai_first_attack"]))
	rent_boost = 0.0
	paused = false
	result = ""
	milestones = {"gather": false, "build": false, "train": false, "land": false, "rent": false}
	victory = {"financial": [], "military": [], "hold": [], "warned": []}
	for i in range(team_count):
		victory["financial"].append(0.0)
		victory["military"].append(0.0)
		victory["hold"].append(0.0)
		victory["warned"].append({"financial": false, "military": false})
	for row in config["districts"]:
		var d = row.duplicate(true)
		var r = row["rect"]
		d["area"] = Rect2(r[0], r[1], r[2], r[3])
		d["owner"] = -1
		territory.initialize(d)
		districts.append(d)
	if layout_key != "":
		for team in range(team_count):
			var start = config[layout_key]["starts"][team]
			_add_entity("hq", team, Vector2(start["hq"][0], start["hq"][1]))
			if team > 0:
				_add_entity("barracks", team, Vector2(start["barracks"][0], start["barracks"][1]))
			for spot in start["workers"]:
				_add_entity("worker", team, Vector2(spot[0], spot[1]))
			for spot in start["soldiers"]:
				_add_entity("soldier", team, Vector2(spot[0], spot[1]))
	else:
		_add_entity("hq", 0, Vector2(300, 470))
		_add_entity("hq", 1, Vector2(1330, 460))
		_add_entity("barracks", 1, Vector2(1290, 590))
		for point in [Vector2(250, 560), Vector2(280, 575), Vector2(315, 565)]:
			_add_entity("worker", 0, point)
		for point in [Vector2(410, 410), Vector2(430, 435)]:
			_add_entity("soldier", 0, point)
		for point in [Vector2(1230, 410), Vector2(1245, 445)]:
			_add_entity("soldier", 1, point)
		for point in [Vector2(1360, 560), Vector2(1390, 570)]:
			_add_entity("worker", 1, point)
	deposits = [
		{"id": 201, "kind": "industry", "name": "矿石堆", "pos": Vector2(200, 335), "amount": 3000},
		{"id": 202, "kind": "food", "name": "农田", "pos": Vector2(420, 635), "amount": 3000},
		{"id": 203, "kind": "industry", "name": "东岸矿脉", "pos": Vector2(1420, 335), "amount": 3000},
		{"id": 204, "kind": "food", "name": "东岸农田", "pos": Vector2(1380, 660), "amount": 3000}
	]
	if layout_key != "":
		for d in deposits:
			var override = config[layout_key]["deposit_overrides"].get(str(d["id"]), [])
			if not override.is_empty():
				d["pos"] = Vector2(override[0], override[1])
		for row in config[layout_key]["deposits_extra"]:
			deposits.append({"id": int(row["id"]), "kind": row["kind"], "name": row["name"], "pos": Vector2(row["pos"][0], row["pos"][1]), "amount": int(row["amount"])})
	guide.initialize(self)
	rebuild_navigation()
	fog.reset(self)
	for e in entities:
		if e["team"] >= 1 and e["kind"] == "worker":
			order_gather([e["id"]], _ai_deposit(e["team"], e["id"]), e["team"])
	if team_count == 4:
		_log("四国混战：%s（%s）对阵%s、%s与%s，敌国之间也会互相征战。" % [team_name(0), config["nations"][nations[0]]["summary"], team_name(1), team_name(2), team_name(3)])
	elif team_count == 3:
		_log("三国同场：%s（%s）对阵%s与%s，敌国之间也会互相征战。" % [team_name(0), config["nations"][nations[0]]["summary"], team_name(1), team_name(2)])
	else:
		_log("%s部队就绪（%s）。先指挥工人采集，再建设兵营。" % [team_name(0), config["nations"][nations[0]]["summary"]])
	restarted.emit()


func mode_value(key, fallback):
	return config["match_modes"][match_mode].get(key, fallback)


func signature_unit(team):
	var index = int(team)
	if index < 0 or index >= nations.size():
		return ""
	for kind in config["units"]:
		if str(config["units"][kind].get("nation", "")) == nations[index]:
			return kind
	return ""


func tech_effect(team, key):
	var index = int(team)
	if index < 0 or index >= techs.size():
		return 0.0
	var total = 0.0
	for id in techs[index]:
		total += float(config["techs"][id]["effects"].get(key, 0.0))
	return total


func research_reason(tech_id, team = 0):
	if team < 0 or team >= team_count or not config["techs"].has(tech_id):
		return "未知科技。"
	if techs[team].has(tech_id):
		return "该科技已研发。"
	if researching[team] != "":
		return "已有研发进行中，完成后才能开始下一项。"
	if development_tier(team) < int(config["techs"][tech_id].get("required_tier", 1)):
		return "需要先将指挥中心扩建至 %d 级。" % int(config["techs"][tech_id].get("required_tier", 1))
	if not can_afford(team, config["techs"][tech_id]["cost"]):
		return "研发资源不足。"
	return ""


func research(tech_id, team = 0):
	if paused or result != "":
		return false
	var reason = research_reason(tech_id, team)
	if reason != "":
		if team == 0:
			_log(reason)
		return false
	_pay(team, config["techs"][tech_id]["cost"])
	researching[team] = tech_id
	research_remaining[team] = float(config["techs"][tech_id]["duration"])
	_log("%s开始研发%s：%s" % [team_name(team), config["techs"][tech_id]["name"], config["techs"][tech_id]["description"]], team)
	return true


func tower_range(team):
	return float(config["buildings"]["tower"]["range"]) + tech_effect(team, "tower_range_flat")


func nation_trait(team, key, fallback = 1.0):
	var index = int(team)
	if index < 0 or index >= nations.size() or not config["nations"].has(nations[index]):
		return fallback
	return float(config["nations"][nations[index]]["traits"].get(key, fallback))


func _add_entity(kind, team, position, complete = true):
	var definition = config["units"].get(kind, config["buildings"].get(kind, {}))
	var entity = {"id": next_id, "kind": kind, "team": team, "pos": position, "hp": float(definition["hp"]), "complete": complete, "progress": 0.0, "queue": [], "order": "idle", "target": -1, "path": PackedVector2Array(), "cooldown": 0.0, "repath": 0.0, "harvest": 0.0, "returning": false, "cargo": 0, "cargo_kind": ""}
	next_id += 1
	entities.append(entity)
	return entity


func entity_by_id(id):
	for e in entities:
		if e["id"] == id and e["hp"] > 0:
			return e
	return {}


func deposit_by_id(id):
	for d in deposits:
		if d["id"] == id:
			return d
	return {}


func is_unit(e):
	return config["units"].has(e.get("kind", ""))


func is_combat_unit(e):
	return config["units"].get(e.get("kind", ""), {}).has("damage")


func development_tier(team):
	return int(_hq(team).get("tier", 1))


func development_reason(building_id, team = 0):
	var building = entity_by_id(building_id)
	if building.is_empty() or building["kind"] != "hq" or building["team"] != team or not building["complete"]:
		return "先选中己方指挥中心。"
	var tier = int(building.get("tier", 1))
	if tier >= 3:
		return "指挥中心已达最高三级。"
	if building.has("development_remaining"):
		return "指挥中心正在扩建。"
	if not building["queue"].is_empty():
		return "等待工人训练队列完成后再扩建。"
	if not can_afford(team, development_cost(tier + 1)):
		return "扩建资源不足。"
	return ""


func development_cost(tier):
	if tier >= 3 and config["development"].has("tier3"):
		return config["development"]["tier3"]["cost"]
	return config["development"]["cost"]


func development_duration(tier):
	if tier >= 3 and config["development"].has("tier3"):
		return float(config["development"]["tier3"]["duration"])
	return float(config["development"]["duration"])


func population_cap(team):
	var cap = int(config["population_cap"])
	if development_tier(team) >= 3:
		cap += int(config["development"].get("tier3_population_bonus", 0))
	return cap


func base_income(team):
	var income = float(config["base_income"]) * nation_trait(team, "income_multiplier")
	if development_tier(team) >= 3:
		income *= float(config["development"].get("tier3_income_multiplier", 1.0))
	return int(round(income))


func develop(building_id, team = 0):
	if paused or result != "" or development_reason(building_id, team) != "":
		return false
	var building = entity_by_id(building_id)
	var target_tier = int(building.get("tier", 1)) + 1
	_pay(team, development_cost(target_tier))
	building["development_remaining"] = development_duration(target_tier)
	if target_tier >= 3:
		_log("%s开始扩建指挥中心至三级，完成后人口上限提高并解锁三级科技。" % team_name(team), team)
	else:
		_log("%s开始扩建指挥中心，完成后兵营可训练射手和骑兵。" % team_name(team), team)
	_sfx("develop", team)
	return true


func _apply_layout(layout_key):
	ai_deposits = {1: [203, 204]}
	ai_tower_spots = {}
	if layout_key != "" and config.has(layout_key):
		home_areas = []
		for r in config[layout_key]["home_areas"]:
			home_areas.append(Rect2(r[0], r[1], r[2], r[3]))
		for team in range(1, team_count):
			var start = config[layout_key]["starts"][team]
			ai_deposits[team] = start["deposits"].map(func(x): return int(x))
			ai_tower_spots[team] = start["tower_spots"].map(func(p): return Vector2(p[0], p[1]))
	else:
		home_areas = HOME_AREAS.duplicate()


func _ai_deposit(team, id):
	var deps = ai_deposits.get(team, [203, 204])
	return int(deps[id % deps.size()])


func team_name(team):
	var index = int(team)
	if index >= 0 and index < nations.size() and config["nations"].has(nations[index]):
		var name = str(config["nations"][nations[index]]["name"])
		if nations.count(nations[index]) > 1 and index < TEAM_TAGS.size():
			name += "·" + TEAM_TAGS[index]
		return name
	return "中立"


func population(team):
	var count = 0
	for e in entities:
		if e["team"] == team and e["hp"] > 0:
			count += 1 if is_unit(e) else e["queue"].size()
	return count


func can_afford(team, cost):
	for key in cost:
		if resources[team].get(key, 0) < cost[key]:
			return false
	return true


func _pay(team, cost):
	for key in cost:
		resources[team][key] -= cost[key]


func rebuild_navigation():
	navigation.clear()
	navigation.region = Rect2i(0, 0, 100, 60)
	navigation.cell_size = Vector2(16, 16)
	navigation.offset = Vector2(8, 8)
	navigation.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	navigation.update()
	for y in range(60):
		for x in range(100):
			var point = Vector2(x * 16 + 8, y * 16 + 8)
			if is_water(point):
				navigation.set_point_solid(Vector2i(x, y))
	for e in entities:
		if not is_unit(e) and e["hp"] > 0:
			var radius = float(config["buildings"][e["kind"]]["radius"])
			for y in range(int((e["pos"].y - radius) / 16), int((e["pos"].y + radius) / 16) + 1):
				for x in range(int((e["pos"].x - radius) / 16), int((e["pos"].x + radius) / 16) + 1):
					var cell = Vector2i(x, y)
					if navigation.is_in_boundsv(cell):
						navigation.set_point_solid(cell)
	for e in entities:
		if not is_unit(e) or e["path"].is_empty():
			continue
		for point in e["path"]:
			var cell = Vector2i(int(point.x / 16), int(point.y / 16))
			if navigation.is_in_boundsv(cell) and navigation.is_point_solid(cell):
				_set_path(e, e["path"][-1])
				break


func is_water(point):
	return point.x > 784 and point.x < 864 and not (point.y > 276 and point.y < 344) and not (point.y > 610 and point.y < 686)


func _walkable_cell(point):
	var base = Vector2i(clampi(int(point.x / 16), 0, 99), clampi(int(point.y / 16), 0, 59))
	for radius in range(12):
		for y in range(-radius, radius + 1):
			for x in range(-radius, radius + 1):
				var cell = base + Vector2i(x, y)
				if navigation.is_in_boundsv(cell) and not navigation.is_point_solid(cell):
					return cell
	return Vector2i(-1, -1)


func _set_path(e, destination):
	e["nav_goal"] = destination
	e["traffic_wait"] = 0.0
	var start = _walkable_cell(e["pos"])
	var goal = _walkable_cell(destination)
	if start.x < 0 or goal.x < 0:
		e["path"] = PackedVector2Array()
		return
	e["path"] = navigation.get_point_path(start, goal)


func order_move(ids, destination, team = 0, attack_move = false):
	var units = []
	for id in ids:
		var e = entity_by_id(id)
		if e.is_empty() or e["team"] != team or not is_unit(e):
			continue
		if not units.has(e):
			units.append(e)
	var columns = maxi(1, int(ceil(sqrt(units.size()))))
	var rows = int(ceil(float(units.size()) / columns))
	var unit_ids = units.map(func(e): return e["id"])
	var occupied = traffic.occupied_cells(self, unit_ids)
	for index in range(units.size()):
		var e = units[index]
		var offset = Vector2(index % columns - (columns - 1) / 2.0, int(index / columns) - (rows - 1) / 2.0) * 28
		var cell = _formation_cell(destination + offset, occupied)
		if cell.x < 0:
			continue
		var goal = navigation.get_point_position(cell)
		traffic._reserve_near(self, occupied, goal, traffic.SLOT_SPACING)
		e["order"] = "attack_move" if attack_move and is_combat_unit(e) else "move"
		e["march_goal"] = goal
		e["ignored_enemy"] = -1
		e["target"] = -1
		_set_path(e, goal)
	effects.append({"kind": "order", "pos": destination, "time": 1.0, "team": team})


func _formation_cell(point, occupied):
	var base = _walkable_cell(point)
	if base.x < 0:
		return base
	for radius in range(9):
		for y in range(-radius, radius + 1):
			for x in range(-radius, radius + 1):
				var cell = base + Vector2i(x, y)
				if navigation.is_in_boundsv(cell) and not occupied.has(cell) and traffic.can_stand(self, navigation.get_point_position(cell)):
					return cell
	return Vector2i(-1, -1)


func order_stop(ids, team = 0):
	for id in ids:
		var e = entity_by_id(id)
		if not e.is_empty() and e["team"] == team and is_unit(e):
			e["order"] = "idle"
			e["target"] = -1
			e["path"] = PackedVector2Array()
			e["harvest"] = 0.0
			e["traffic_blocked"] = false


func set_rally(building_id, destination, deposit_id = -1, team = 0):
	var building = entity_by_id(building_id)
	if building.is_empty() or building["team"] != team or not building["complete"] or building["kind"] not in ["hq", "barracks"]:
		return false
	var cell = _walkable_cell(destination)
	if cell.x < 0:
		return false
	var source = _walkable_cell(building["pos"] + Vector2(0, 70))
	if source.x < 0 or navigation.get_id_path(source, cell).is_empty():
		return false
	building["rally"] = navigation.get_point_position(cell)
	building["rally_deposit"] = deposit_id if not deposit_by_id(deposit_id).is_empty() else -1
	if team == 0:
		_log("集结点已设置，新训练的单位将自动前往；工人可直接开始资源采集。")
	return true


func _apply_rally(building, unit):
	if not building.has("rally"):
		return
	var deposit = deposit_by_id(building.get("rally_deposit", -1))
	if unit["kind"] == "worker" and not deposit.is_empty() and deposit["amount"] > 0:
		order_gather([unit["id"]], deposit["id"], unit["team"])
	else:
		order_move([unit["id"]], building["rally"], unit["team"])


func order_gather(ids, deposit_id, team = 0):
	var d = deposit_by_id(deposit_id)
	if d.is_empty() or d["amount"] <= 0 or not fog.explored_point(self, d["pos"], team):
		return
	for id in ids:
		var e = entity_by_id(id)
		if e.is_empty() or e["team"] != team or e["kind"] != "worker":
			continue
		e["order"] = "gather"
		e["target"] = deposit_id
		e["returning"] = e["cargo"] > 0
		_set_path(e, _hq(team)["pos"] if e["returning"] else d["pos"])


func order_attack(ids, target_id, team = 0):
	var target = entity_by_id(target_id)
	if target.is_empty() or target["team"] == team or not fog.sees_entity(self, target, team):
		return
	for id in ids:
		var e = entity_by_id(id)
		if not e.is_empty() and e["team"] == team and is_combat_unit(e):
			e["order"] = "attack"
			e["target"] = target_id
			e["last_seen"] = target["pos"]
			e["repath"] = 0.0


func construction_reason(kind, position, worker_ids, team = 0):
	if team < 0 or team >= team_count:
		return "无效阵营。"
	if not config["buildings"].has(kind) or kind == "hq":
		return "不可建造这种建筑。"
	var has_worker = false
	for id in worker_ids:
		var e = entity_by_id(id)
		if not e.is_empty() and e["team"] == team and e["kind"] == "worker":
			has_worker = true
	if not has_worker:
		return "先选中至少一名工人。"
	if not can_afford(team, config["buildings"][kind]["cost"]):
		return "资金或工业不足。"
	var radius = float(config["buildings"][kind]["radius"]) + 8
	var footprint = Rect2(position - Vector2.ONE * radius, Vector2.ONE * radius * 2)
	var owned = home_areas[team].encloses(footprint)
	for d in districts:
		if d["owner"] == team and d["area"].encloses(footprint):
			owned = true
	if not owned:
		return "建筑须完全位于本土或已购买的领地内。"
	for point in [position, footprint.position, footprint.end, Vector2(footprint.position.x, footprint.end.y), Vector2(footprint.end.x, footprint.position.y)]:
		if not fog.sees_point(self, point, team):
			return "先派单位侦察建造区域。"
	for point in [footprint.position, footprint.end, position]:
		if is_water(point):
			return "不能建在河道上。"
	for e in entities:
		if is_unit(e) and footprint.grow(traffic.RADIUS).has_point(e["pos"]):
			return "建造范围内有单位，请先移开。"
		if not is_unit(e) and e["pos"].distance_to(position) < radius + float(config["buildings"][e["kind"]]["radius"]) + 12:
			return "与现有建筑距离太近。"
	for d in deposits:
		if d["pos"].distance_to(position) < radius + 35:
			return "请避开资源点。"
	return ""


func place_building(kind, position, worker_ids, team = 0):
	if paused or result != "":
		return -1
	var reason = construction_reason(kind, position, worker_ids, team)
	if reason != "":
		_log(reason)
		return -1
	_pay(team, config["buildings"][kind]["cost"])
	var building = _add_entity(kind, team, position, false)
	rebuild_navigation()
	order_build(worker_ids, building["id"], team)
	_log("%s已放置%s工地，工人正在前往施工。" % [team_name(team), config["buildings"][kind]["name"]], team)
	return building["id"]


func order_build(ids, building_id, team = 0):
	var building = entity_by_id(building_id)
	if building.is_empty() or building["complete"] or building["team"] != team:
		return
	for id in ids:
		var e = entity_by_id(id)
		if not e.is_empty() and e["kind"] == "worker" and e["team"] == team:
			e["order"] = "build"
			e["target"] = building_id
			_set_path(e, building["pos"])


func training_reason(building_id, kind):
	var building = entity_by_id(building_id)
	if building.is_empty() or not building["complete"]:
		return "先选中已完工的生产建筑。"
	if not config["units"].has(kind) or building["kind"] != ("hq" if kind == "worker" else "barracks"):
		return "工人在指挥中心训练，作战部队在兵营训练。"
	if building.has("development_remaining"):
		return "扩建期间暂停训练工人。"
	var owner_nation = str(config["units"][kind].get("nation", ""))
	if owner_nation != "" and nations[building["team"]] != owner_nation:
		return "这是%s的专属兵种，无法在我方兵营训练。" % config["nations"][owner_nation]["name"]
	if development_tier(building["team"]) < int(config["units"][kind].get("required_tier", 1)):
		return "需要先将指挥中心扩建至二级。"
	if building["queue"].size() >= 3:
		return "训练队列已满（3）。"
	if population(building["team"]) >= population_cap(building["team"]):
		return "已达到本次试玩的人口上限。"
	if not can_afford(building["team"], config["units"][kind]["cost"]):
		return "训练资源不足。"
	return ""


func train(building_id, kind, team = 0):
	if paused or result != "":
		return false
	var building = entity_by_id(building_id)
	if training_reason(building_id, kind) != "" or building["team"] != team:
		return false
	_pay(team, config["units"][kind]["cost"])
	building["queue"].append({"kind": kind, "remaining": float(config["units"][kind]["duration"]) * nation_trait(building["team"], "train_duration_multiplier") * (1.0 - tech_effect(building["team"], "train_speed"))})
	return true


func purchase_reason(district_id, team = 0):
	if district_id < 0 or district_id >= districts.size() or team < 0 or team >= team_count:
		return "点击地图上的虚线领地，查看并购买。"
	var d = districts[district_id]
	if not fog.knows_district(self, d, team):
		return "先派单位侦察这片地产。"
	if d["owner"] != -1:
		return "此地已归属一个国家。"
	if resources[team]["money"] < d["price"]:
		return "资金不足，购买需要 %d。" % d["price"]
	var nearby = false
	for e in entities:
		if not is_unit(e) or e["hp"] <= 0:
			continue
		if d["area"].grow(36).has_point(e["pos"]):
			if e["team"] != team:
				return "附近存在敌军，先清除敌军再购买。"
			nearby = true
	return "" if nearby else "先派一名工人或士兵到领地附近。"


func buy_district(district_id, team = 0):
	if paused or result != "":
		return false
	var reason = purchase_reason(district_id, team)
	if reason != "":
		_log(reason)
		return false
	var d = districts[district_id]
	resources[team]["money"] -= d["price"]
	d["owner"] = team
	if team >= 1:
		d["ai_claimed"] = true
	if team == 0:
		milestones["land"] = true
	if team == 0 or fog.knows_district(self, d):
		_log("%s购入%s，每 %d 秒基础租金 %d；可升级或建市场提高收益。" % [team_name(team), d["name"], config["income_interval"], d["rent"]])
	return true


func _process(delta):
	step(minf(delta, 0.1))


func step(delta):
	if paused or result != "":
		return
	elapsed += delta
	income_clock += delta
	event_clock += delta
	ai_clock += delta
	ai_economy_clock += delta
	rent_boost = maxf(0, rent_boost - delta)
	for effect in effects:
		effect["time"] -= delta
	effects = effects.filter(func(e): return e["time"] > 0)
	# Training and deaths can mutate the entity list; update a stable snapshot.
	for e in entities.duplicate():
		if e["hp"] <= 0:
			continue
		if is_unit(e):
			_step_unit(e, delta)
		elif e["kind"] == "tower":
			defense.step_tower(self, e, delta)
		elif e.has("development_remaining"):
			e["development_remaining"] = maxf(0, e["development_remaining"] - delta)
			if e["development_remaining"] <= 0:
				e.erase("development_remaining")
				e["tier"] = int(e.get("tier", 1)) + 1
				if e["tier"] >= 3:
					_log("%s指挥中心扩建完成：人口上限提高，基础收入提升，解锁三级科技。" % team_name(e["team"]), e["team"])
				else:
					_log("%s指挥中心扩建完成：兵营解锁射手与骑兵。" % team_name(e["team"]), e["team"])
				_sfx("develop", e["team"])
		elif e["complete"] and not e["queue"].is_empty():
			e["queue"][0]["remaining"] = maxf(0.0, e["queue"][0]["remaining"] - delta)
			if e["queue"][0]["remaining"] <= 0:
				var position = traffic.spawn_point(self, e)
				e["spawn_blocked"] = position == Vector2.INF
				if not e["spawn_blocked"]:
					var order = e["queue"].pop_front()
					var unit = _add_entity(order["kind"], e["team"], position)
					_apply_rally(e, unit)
					if e["team"] == 0:
						if is_combat_unit(unit):
							milestones["train"] = true
						_sfx("train")
						_log("%s训练完成。" % config["units"][order["kind"]]["name"])
	for team in range(team_count):
		if researching[team] != "":
			research_remaining[team] = maxf(0.0, research_remaining[team] - delta)
			if research_remaining[team] <= 0:
				var finished = researching[team]
				researching[team] = ""
				techs[team].append(finished)
				_sfx("research", team)
				_log("%s研发完成：%s。" % [team_name(team), config["techs"][finished]["name"]], team)
	var rebuild = false
	for e in entities:
		if e["hp"] <= 0:
			if not is_unit(e):
				rebuild = true
			if e["kind"] == "hq":
				if e["team"] == 0:
					result = "失败：我方指挥中心被摧毁。"
					_sfx("defeat")
					_log(result)
				elif team_count == 2:
					result = "胜利：敌方指挥中心已被摧毁！"
					_sfx("victory")
					_log(result)
				else:
					_eliminate(e["team"])
	entities = entities.filter(func(e): return e["hp"] > 0)
	if rebuild:
		rebuild_navigation()
	if result != "":
		return
	fog.step(self, delta)
	territory.step(self, delta)
	_victory_step(delta)
	if result != "":
		return
	if income_clock >= float(config["income_interval"]):
		income_clock -= float(config["income_interval"])
		_collect_rent()
		_victory_tick()
	if event_clock >= float(config["event_interval"]):
		event_clock -= float(config["event_interval"])
		_random_event()
	guide.advance(self)
	if not mode_value("ai_enabled", true):
		return
	if elapsed >= float(config["territory"]["ai_start"]) and ai_economy_clock >= float(config["territory"]["ai_interval"]):
		ai_economy_clock = 0.0
		for team in range(1, team_count):
			if eliminated[team]:
				continue
			commander.refresh(self, team)
			defense.ai_step(self, team)
			var hq = _hq(team)
			if not hq.is_empty() and not hq.has("development_remaining"):
				var tier = int(hq.get("tier", 1))
				if tier < 3:
					var dev_start = float(config["development"]["ai_start"]) if tier == 1 else float(config["development"].get("tier3", {}).get("ai_start", 420))
					if elapsed >= dev_start and resources[team]["money"] >= float(development_cost(tier + 1)["money"]) + float(config["territory"]["ai_reserve"]):
						develop(hq.get("id", -1), team)
			territory.ai_step(self, team)
			commander.ai_research(self, team)
	if ai_clock >= float(mode_value("ai_train_interval", config["ai_train_interval"])):
		ai_clock -= float(mode_value("ai_train_interval", config["ai_train_interval"]))
		for e in entities:
			if e["team"] >= 1 and e["team"] < team_count and not eliminated[e["team"]] and e["kind"] == "barracks":
				commander.train_army(self, e)
	if victory_enabled() and victory["hold"][0] > 0:
		next_attack = minf(next_attack, elapsed + 1.0)
	if elapsed >= next_attack:
		next_attack += float(mode_value("ai_attack_interval", config["ai_attack_interval"]))
		for team in range(1, team_count):
			if not eliminated[team]:
				commander.raid(self, team)


func _step_unit(e, delta):
	e["cooldown"] = maxf(0, e["cooldown"] - delta)
	if e["order"] == "attack":
		_combat(e, delta)
	elif e["order"] == "attack_move":
		_attack_move(e, delta)
	elif e["order"] == "gather":
		_gather(e, delta)
	elif e["order"] == "repair":
		defense.step_repair(self, e, delta)
	elif e["order"] == "build":
		var building = entity_by_id(e["target"])
		if building.is_empty() or building["complete"]:
			e["order"] = "idle"
			e["path"] = PackedVector2Array()
		elif _near_building(e["pos"], building):
			building["progress"] += delta * nation_trait(building["team"], "build_speed_multiplier") * (1.0 + tech_effect(building["team"], "build_speed"))
			if building["progress"] >= float(config["buildings"][building["kind"]]["duration"]):
				building["complete"] = true
				if building["team"] == 0:
					if building["kind"] == "barracks":
						milestones["build"] = true
				_sfx("build", building["team"])
				_log("%s的%s施工完成。" % [team_name(building["team"]), config["buildings"][building["kind"]]["name"]], building["team"])
		else:
			_walk(e, delta)
	else:
		_walk(e, delta)
		if e["path"].is_empty() and (e["order"] != "move" or _at_move_goal(e)):
			e["order"] = "idle"
	if is_combat_unit(e) and e["order"] == "idle":
		var nearest = _nearest_enemy(e)
		if not nearest.is_empty():
			order_attack([e["id"]], nearest["id"], e["team"])


func _nearest_enemy(e, excluded_id = -1):
	var nearest = {}
	var definition = config["units"][e["kind"]]
	var sight = float(definition["sight"]) * (1.0 + tech_effect(e["team"], "sight_multiplier"))
	var best = INF
	for other in entities:
		var d = e["pos"].distance_to(other["pos"])
		if other["id"] != excluded_id and other["team"] != e["team"] and other["hp"] > 0 and d < sight and fog.sees_entity(self, other, e["team"]):
			var score = d + (sight if definition.get("prefer_buildings", false) and is_unit(other) else 0.0)
			if score < best:
				nearest = other
				best = score
	return nearest


func _attack_move(e, delta):
	var target = entity_by_id(e["target"])
	if not target.is_empty() and not fog.sees_entity(self, target, e["team"]):
		target = {}
	var ignored = entity_by_id(e.get("ignored_enemy", -1))
	if ignored.is_empty() or ignored["pos"].distance_to(e["pos"]) > float(config["units"][e["kind"]]["sight"]):
		e["ignored_enemy"] = -1
	# A limited pursuit keeps a passing enemy from pulling the march across the map.
	if not target.is_empty() and target["pos"].distance_to(e.get("pursuit_origin", e["pos"])) > float(config["units"][e["kind"]]["sight"]) * 1.5:
		e["ignored_enemy"] = target["id"]
		target = {}
	if target.is_empty():
		if e["target"] != -1:
			e["target"] = -1
			_set_path(e, e["march_goal"])
		target = _nearest_enemy(e, e.get("ignored_enemy", -1))
		if not target.is_empty():
			e["target"] = target["id"]
			e["pursuit_origin"] = e["pos"]
			e["repath"] = 0.0
	if not target.is_empty():
		_combat(e, delta)
	else:
		_walk(e, delta)
		if e["path"].is_empty() and _at_move_goal(e):
			e["order"] = "idle"


func _at_move_goal(e):
	var goal = _walkable_cell(e.get("nav_goal", e["pos"]))
	return goal.x >= 0 and e["pos"].distance_to(navigation.get_point_position(goal)) < 1


func _walk(e, delta):
	e["traffic_wait"] = maxf(0.0, e.get("traffic_wait", 0.0) - delta)
	while not e["path"].is_empty() and e["pos"].is_equal_approx(e["path"][0]):
		e["path"].remove_at(0)
	if e["path"].is_empty():
		if e["order"] in ["gather", "build", "repair", "move", "attack_move"] and e.has("nav_goal") and not _at_move_goal(e) and e["traffic_wait"] <= 0:
			_repath_traffic(e)
		return
	var destination = e["path"][0]
	var step_distance = float(config["units"][e["kind"]]["speed"]) * delta
	var next = e["pos"].move_toward(destination, step_distance)
	if traffic.can_move(self, e, next):
		e["traffic_blocked"] = false
		e["pos"] = next
		if next.is_equal_approx(destination):
			e["path"].remove_at(0)
	else:
		e["traffic_blocked"] = true
		if e["traffic_wait"] <= 0:
			_repath_traffic(e)


func _repath_traffic(e):
	var goal = e.get("nav_goal", e["pos"])
	var path = traffic.path_around_units(self, e, goal)
	e["traffic_blocked"] = true
	# A blocked unit keeps its original order; stagger retries to avoid lockstep crowds.
	if not path.is_empty():
		e["path"] = path
	e["traffic_wait"] = 0.35 + (int(e["id"]) % 5) * 0.05


func _hq(team):
	for e in entities:
		if e["team"] == team and e["kind"] == "hq" and e["hp"] > 0:
			return e
	return {}


func _near_building(point, building):
	var extent = float(config["buildings"][building["kind"]]["radius"]) + 28
	return Rect2(building["pos"] - Vector2.ONE * extent, Vector2.ONE * extent * 2).has_point(point)


func _gather(e, delta):
	var deposit = deposit_by_id(e["target"])
	var hq = _hq(e["team"])
	if deposit.is_empty() or hq.is_empty():
		e["order"] = "idle"
		return
	if e["returning"]:
		if _near_building(e["pos"], hq):
			resources[e["team"]][e["cargo_kind"]] += e["cargo"]
			if e["cargo"] > 0:
				e["deliveries"] = e.get("deliveries", 0) + 1
			if e["team"] == 0 and e["cargo"] > 0:
				milestones["gather"] = true
				practice["delivered"][e["cargo_kind"]] = true
			e["cargo"] = 0
			e["returning"] = false
			_set_path(e, deposit["pos"])
		else:
			_walk(e, delta)
	elif deposit["amount"] <= 0:
		e["order"] = "idle"
	elif e["pos"].distance_to(deposit["pos"]) < 32:
		e["harvest"] += delta
		if e["harvest"] >= float(config["units"]["worker"]["harvest_time"]) * (1.0 - tech_effect(e["team"], "harvest_speed")):
			e["harvest"] = 0.0
			e["cargo"] = min(int(round(float(config["units"]["worker"]["carry"]) * nation_trait(e["team"], "carry_multiplier") * (1.0 + tech_effect(e["team"], "carry_multiplier")))), deposit["amount"])
			e["cargo_kind"] = deposit["kind"]
			deposit["amount"] -= e["cargo"]
			e["returning"] = true
			_set_path(e, hq["pos"])
	else:
		_walk(e, delta)


func _combat(e, delta):
	var target = entity_by_id(e["target"])
	if target.is_empty() or not fog.sees_entity(self, target, e["team"]):
		# Lost targets become a search at their last observed position, not a live chase.
		if e["order"] == "attack" and e.has("last_seen"):
			order_move([e["id"]], e.get("last_seen", e["pos"]), e["team"], true)
		else:
			e["order"] = "idle"
			e["path"] = PackedVector2Array()
		return
	e["last_seen"] = target["pos"]
	var definition = config["units"][e["kind"]]
	var reach = float(definition["range"])
	# Short-range units must reach a building's edge, not its blocked center.
	if not is_unit(target) and definition.get("attack_style", "ranged") == "melee":
		reach += float(config["buildings"][target["kind"]]["radius"])
	if e["pos"].distance_to(target["pos"]) <= reach:
		e["path"] = PackedVector2Array()
		if e["cooldown"] <= 0:
			e["cooldown"] = float(definition["cooldown"])
			var multiplier = definition.get("bonus", {}).get(target["kind"], 1.0) if is_unit(target) else definition.get("building_bonus", 1.0)
			target["hp"] -= float(definition["damage"]) * float(multiplier) * nation_trait(e["team"], "damage_multiplier") * (1.0 + tech_effect(e["team"], "damage_multiplier"))
			if target["hp"] <= 0:
				_sfx("combat", mini(e["team"], target["team"]))
				_award_kill(e["team"], target)
			if target["team"] == 0 and target["kind"] == "hq" and elapsed - target.get("last_attack_notice", -10.0) >= 10:
				target["last_attack_notice"] = elapsed
				_log("战斗警报：我方指挥中心正在遭受攻击。")
			var effect_kind = "strike" if definition.get("attack_style", "ranged") == "melee" else "shot"
			if e["kind"] == "siege":
				effect_kind = "bombard"
			effects.append({"kind": effect_kind, "pos": e["pos"], "end": target["pos"], "time": 0.35 if effect_kind == "bombard" else 0.18, "team": e["team"]})
	else:
		e["repath"] -= delta
		if e["repath"] <= 0:
			e["repath"] = 0.65
			if e["path"].is_empty() or e.get("nav_goal", Vector2.INF).distance_to(target["pos"]) > 24:
				_set_path(e, target["pos"])
		_walk(e, delta)


func _eliminate(team):
	eliminated[team] = true
	_log("%s指挥中心陷落，退出争霸。" % team_name(team))
	for other in entities:
		if other["team"] == team:
			other["hp"] = 0
	for d in districts:
		if d["owner"] == team:
			d["owner"] = -1
			d["ai_claimed"] = false
			d["war_state"] = "peace"
			d["capture_team"] = -1
			d["capture_progress"] = 0.0
	var standing = false
	for t in range(1, team_count):
		if not eliminated[t]:
			standing = true
	if not standing:
		result = "胜利：所有敌对国家均被征服！"
		_sfx("victory")
		_log(result)


func victory_enabled():
	return mode_value("dual_victory", true)


func award_financial(team, points):
	_award_progress("financial", team, points)


func award_military(team, points):
	_award_progress("military", team, points)


func _award_progress(track, team, points):
	if not victory_enabled() or team < 0 or team >= team_count or eliminated[team]:
		return
	if points > 0:
		points *= 1.0 + tech_effect(team, "victory_gain")
	var threshold = float(config["victory"]["threshold"])
	victory[track][team] = clampf(victory[track][team] + points, 0.0, threshold)
	var warning = float(config["victory"]["warning"])
	if points > 0 and victory[track][team] >= warning and not victory["warned"][team][track]:
		victory["warned"][team][track] = true
		var label = "金融霸权" if track == "financial" else "军事霸权"
		_sfx("warning")
		if team == 0:
			_log("我方%s进度已达 %d/%d，继续保持。" % [label, int(victory[track][team]), int(threshold)])
		else:
			_log("最后通牒：敌方%s进度已达 %d/%d，立即施压！" % [label, int(victory[track][team]), int(threshold)])


func _award_kill(team, target):
	if team == target["team"] or target["kind"] == "hq":
		return
	var military = config["victory"]["military"]
	if is_unit(target):
		award_military(team, float(military["kill_soldier"]) if is_combat_unit(target) else float(military["kill_worker"]))
	else:
		award_military(team, float(military["destroy_building"]))
		if target["kind"] == "market":
			award_financial(target["team"], -float(config["victory"]["financial"]["market_destroyed_loss"]))


func _victory_tick():
	if not victory_enabled():
		return
	var financial = config["victory"]["financial"]
	var military = config["victory"]["military"]
	var threshold = float(config["victory"]["threshold"])
	for team in range(team_count):
		if eliminated[team]:
			continue
		var owned = 0
		for d in districts:
			if d["owner"] == team:
				owned += 1
		var markets = 0
		for e in entities:
			if e["team"] == team and not is_unit(e) and e["kind"] == "market" and e["complete"] and e["hp"] > 0:
				markets += 1
		var money_part = mini(int(resources[team]["money"]) / int(financial["money_divisor"]), int(financial["money_cap"]))
		award_financial(team, owned * float(financial["per_district"]) + markets * float(financial["per_market"]) + money_part)
		var holding = victory["financial"][team] >= threshold and victory["military"][team] >= threshold
		if not holding:
			award_military(team, -float(military["decay"]))


func _victory_step(delta):
	if not victory_enabled() or result != "":
		return
	var threshold = float(config["victory"]["threshold"])
	var hold_seconds = float(config["victory"]["hold_seconds"])
	for team in range(team_count):
		if eliminated[team]:
			continue
		var holding = victory["financial"][team] >= threshold and victory["military"][team] >= threshold
		if holding:
			if victory["hold"][team] <= 0:
				_sfx("warning")
				if team == 0:
					_log("我方进入霸权维持阶段：双中心进度满值，坚守 %d 秒！" % int(hold_seconds))
				else:
					_log("最后通牒：%s开始霸权维持，%d 秒内将其任一进度压回 %d 以下！" % [team_name(team), int(hold_seconds), int(threshold)])
			victory["hold"][team] += delta
			if victory["hold"][team] >= hold_seconds:
				result = "胜利：达成双中心霸权，世界金融与军事中心尽归%s！" % team_name(0) if team == 0 else "失败：%s达成双中心霸权，统治世界。" % team_name(team)
				_sfx("victory" if team == 0 else "defeat")
				_log(result)
				return
		elif victory["hold"][team] > 0:
			victory["hold"][team] = 0.0
			_log("%s霸权维持被打断，进度需重新拉满。" % team_name(team))


func _collect_rent():
	for team in range(team_count):
		if eliminated[team]:
			continue
		resources[team]["money"] += base_income(team)
	var earned = 0
	for d in districts:
		if d["owner"] == -1:
			continue
		var report = territory.report(self, d)
		var rent = report["money"]
		resources[d["owner"]]["money"] += rent
		resources[d["owner"]]["food"] += report["food"]
		if d["owner"] == 0:
			earned += rent
	if earned > 0:
		milestones["rent"] = true
		_sfx("cash")
		_log("地产租金到账：+%d 资金。" % earned)


func _random_event():
	match rng.randi_range(0, 2):
		0:
			for r in resources:
				r["food"] += 35
			_log("随机事件 · 丰收：双方获得 35 粮食。")
		1:
			rent_boost = 30.0
			_log("随机事件 · 贸易繁荣：未来 30 秒地产租金提高 50%。")
		2:
			for r in resources:
				r["industry"] += 30
			_log("随机事件 · 技术援助：双方获得 30 工业。")


func _sfx(name, team = 0):
	if team > 0:
		return
	sfx.emit(name)


func _log(message, audience = -1):
	if audience > 0:
		return
	history.append("%02d:%02d  %s" % [int(elapsed) / 60, int(elapsed) % 60, message])
	notice.emit(message)


func save_game():
	DirAccess.make_dir_recursive_absolute("user://saves")
	var file = FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		_log("保存失败。")
		return false
	file.store_var({"version": 1, "match_mode": match_mode, "nations": nations, "techs": techs, "victory": victory, "research": researching, "research_remaining": research_remaining, "practice": practice, "entities": entities, "deposits": deposits, "districts": districts, "resources": resources, "next_id": next_id, "elapsed": elapsed, "income_clock": income_clock, "event_clock": event_clock, "ai_clock": ai_clock, "ai_economy_clock": ai_economy_clock, "ai_plan": ai_plan, "ai_plans_extra": ai_plans_extra, "eliminated": eliminated, "fog": fog.save_state(), "next_attack": next_attack, "rent_boost": rent_boost, "history": history, "milestones": milestones, "result": result, "rng_state": rng.state})
	_log("实时对局已保存。")
	return true


func load_game():
	var file = FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		_log("还没有实时对局存档。")
		return false
	var state = file.get_var(false)
	if not state is Dictionary or state.get("version", 0) != 1:
		_log("存档格式无效。")
		return false
	for key in ["entities", "deposits", "districts", "resources", "next_id", "elapsed", "income_clock", "event_clock", "ai_clock", "next_attack", "rent_boost", "history", "milestones", "result"]:
		if not state.has(key):
			return false
	for key in ["entities", "deposits", "districts", "resources", "next_id", "elapsed", "income_clock", "event_clock", "ai_clock", "next_attack", "rent_boost", "history", "milestones", "result"]:
		set(key, state[key])
	rng.state = state.get("rng_state", rng.state)
	match_mode = state.get("match_mode", "standard")
	if not config["match_modes"].has(match_mode):
		match_mode = "standard"
	nations = state.get("nations", ["novia", "seren"])
	var valid_nations = typeof(nations) == TYPE_ARRAY and nations.size() >= 2 and nations.size() <= config["nations"].size() + 1
	if valid_nations:
		var seen = {}
		for i in range(nations.size()):
			var n = nations[i]
			if not config["nations"].has(n):
				valid_nations = false
			elif seen.has(n) and (i == 0 or nations.size() != 4 or n == nations[0]):
				valid_nations = false
			seen[n] = true
	if not valid_nations:
		nations = ["novia", "seren"]
	team_count = nations.size()
	_apply_layout(LAYOUT_KEYS[clampi(team_count - 1, 0, LAYOUT_KEYS.size() - 1)])
	eliminated = state.get("eliminated", [])
	if typeof(eliminated) != TYPE_ARRAY or eliminated.size() != team_count:
		eliminated = []
		for i in range(team_count):
			eliminated.append(false)
	techs = state.get("techs", [])
	if typeof(techs) != TYPE_ARRAY or techs.size() != team_count:
		techs = []
		for i in range(team_count):
			techs.append([])
	for team in range(team_count):
		techs[team] = techs[team].filter(func(id): return config["techs"].has(id))
	researching = state.get("research", [])
	if typeof(researching) != TYPE_ARRAY or researching.size() != team_count:
		researching = []
		for i in range(team_count):
			researching.append("")
	for team in range(team_count):
		if not config["techs"].has(researching[team]) or techs[team].has(researching[team]):
			researching[team] = ""
	research_remaining = state.get("research_remaining", [])
	if typeof(research_remaining) != TYPE_ARRAY or research_remaining.size() != team_count:
		research_remaining = []
		for i in range(team_count):
			research_remaining.append(0.0)
	ai_plans_extra = state.get("ai_plans_extra", {})
	if typeof(ai_plans_extra) != TYPE_DICTIONARY:
		ai_plans_extra = {}
	practice = state.get("practice", {"step": 0, "delivered": {}, "wave_started": false, "wave_ids": []}).duplicate(true)
	victory = state.get("victory", {})
	if typeof(victory) != TYPE_DICTIONARY:
		victory = {}
	for track in ["financial", "military"]:
		var values = victory.get(track, [])
		if typeof(values) != TYPE_ARRAY or values.size() != team_count:
			values = []
			for i in range(team_count):
				values.append(0.0)
		var clamped = []
		for v in values:
			clamped.append(clampf(float(v), 0.0, 100.0))
		victory[track] = clamped
	var saved_hold = victory.get("hold", [])
	if typeof(saved_hold) != TYPE_ARRAY or saved_hold.size() != team_count:
		saved_hold = []
		for i in range(team_count):
			saved_hold.append(0.0)
	victory["hold"] = saved_hold.map(func(v): return maxf(0.0, float(v)))
	var saved_warned = victory.get("warned", [])
	if typeof(saved_warned) != TYPE_ARRAY or saved_warned.size() != team_count or saved_warned.any(func(w): return not w is Dictionary):
		saved_warned = []
		for i in range(team_count):
			saved_warned.append({"financial": false, "military": false})
	victory["warned"] = saved_warned
	ai_economy_clock = float(state.get("ai_economy_clock", 0.0))
	ai_plan = state.get("ai_plan", {}).duplicate(true)
	for d in districts:
		territory.initialize(d)
	effects.clear()
	paused = true
	for e in entities:
		if is_unit(e) and not e.has("nav_goal") and not e["path"].is_empty():
			e["nav_goal"] = e["path"][-1]
	rebuild_navigation()
	fog.restore(self, state.get("fog", {}))
	restarted.emit()
	_log("已读取实时对局，当前暂停；按空格继续。")
	return true
