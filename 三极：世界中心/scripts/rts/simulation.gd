extends Node

signal notice(message)
signal sfx(name)
signal restarted

const SAVE_PATH = "user://saves/rts_slice.save"
const RECORDS_PATH = "user://saves/rts_records.save"
const DEFAULT_WORLD_SIZE = Vector2(2400, 1440)
const HOME_AREAS = [Rect2(120, 270, 380, 445), Rect2(1150, 250, 330, 470)]
const TEAM_TAGS = ["蓝", "红", "橙", "紫"]
const LAYOUT_KEYS = ["", "", "three_nation", "four_nation"]
const UnitTraffic = preload("res://scripts/rts/unit_traffic.gd")
const TerritoryEconomy = preload("res://scripts/rts/territory_economy.gd")
const AICommander = preload("res://scripts/rts/ai_commander.gd")
const FogOfWar = preload("res://scripts/rts/fog_of_war.gd")
const BaseDefense = preload("res://scripts/rts/base_defense.gd")
const PracticeGuide = preload("res://scripts/rts/practice_guide.gd")
const FrontierEconomy = preload("res://scripts/rts/frontier_economy.gd")
const ResourceLogistics = preload("res://scripts/rts/resource_logistics.gd")
const WorkerTasks = preload("res://scripts/rts/worker_tasks.gd")
const ForestTrees = preload("res://scripts/rts/forest_trees.gd")
const TerrainMap = preload("res://scripts/rts/terrain_map.gd")
const LargeMapLayout = preload("res://scripts/rts/large_map_layout.gd")

var terrain_map = TerrainMap.new()
var large_layout = LargeMapLayout.new()
var config = {}
var entities = []
var deposits = []
var districts = []
var land_plots = []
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
var frontier = FrontierEconomy.new()
var logistics = ResourceLogistics.new()
var tasks = WorkerTasks.new()
var forestry = ForestTrees.new()
var navigation_revision = 0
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
var market_clock = 0.0
var market_prices = {}
var market_seed = 14
var event_clock = 0.0
var ai_clock = 0.0
var ai_economy_clock = 0.0
var next_attack = 85.0
var rent_boost = 0.0
var next_event_in = 0.0
var pending_event = {}
var event_timers = {}
var paused = false
var result = ""
var milestones = {}
var victory = {"financial": [0.0, 0.0], "military": [0.0, 0.0], "hold": [0.0, 0.0], "warned": [{"financial": false, "military": false}, {"financial": false, "military": false}]}
var stats = {}
var streak_count = 0
var last_stand = {}
var last_interfere_notice = -10.0
var ai_personality = {}
var ai_attack_clocks = {}
var ai_attack_announced = {}
var ai_final_push = {}
var ai_personality_locked = ""
var challenge = ""
var challenge_code = ""
var streak_deadline = 0.0


func _ready():
	config = JSON.parse_string(FileAccess.get_file_as_string("res://data/rts_slice.json"))
	new_game()


func world_size():
	if terrain_map.map_id == "highlands": return terrain_map.map_size
	var raw = config.get("map_size", [DEFAULT_WORLD_SIZE.x, DEFAULT_WORLD_SIZE.y])
	return Vector2(float(raw[0]), float(raw[1]))


func _resource_bundle(source):
	var bundle = source.duplicate(true)
	for key in ["money", "industry", "food", "wood"]:
		bundle[key] = int(bundle.get(key, 0))
	return bundle


func resource_reason(team, cost):
	if team < 0 or team >= resources.size():
		return "无效阵营。"
	var missing = []
	for key in cost:
		var need = int(cost[key])
		var have = int(resources[team].get(key, 0))
		if have < need:
			missing.append("%s还缺%d（现有%d/%d）" % [_resource_name(key), need - have, have, need])
	return "、".join(missing)


func _resource_name(key):
	return {"money": "资金", "industry": "工业", "food": "粮食", "wood": "木材"}.get(key, key)


func _initialize_market_prices():
	market_prices = {}
	for offer_id in config.get("trade", {}):
		market_prices[offer_id] = 1.0


func market_offer(offer_id):
	if not config.get("trade", {}).has(offer_id):
		return {}
	var source = config["trade"][offer_id]
	var offer = source.duplicate(true)
	var give_key = offer["give"].keys()[0]
	var get_key = offer["get"].keys()[0]
	var multiplier = float(market_prices.get(offer_id, 1.0))
	if get_key == "money":
		offer["get"][get_key] = maxi(1, int(round(float(source["get"][get_key]) * multiplier)))
	else:
		offer["give"][give_key] = maxi(1, int(round(float(source["give"][give_key]) * multiplier)))
	return offer


func market_price_text(offer_id):
	var offer = market_offer(offer_id)
	if offer.is_empty():
		return ""
	var give_key = offer["give"].keys()[0]
	var get_key = offer["get"].keys()[0]
	return "%d %s → %d %s · 行情 %.2fx" % [offer["give"][give_key], _resource_name(give_key), offer["get"][get_key], _resource_name(get_key), float(market_prices.get(offer_id, 1.0))]


func _refresh_market_prices(announce = true):
	# Independent, seeded quotations keep market noise out of combat/event randomness.
	var price_rng = RandomNumberGenerator.new()
	price_rng.seed = hash("%d:%d" % [market_seed, floori(elapsed / 30.0)])
	for resource_key in ["food", "industry", "wood"]:
		var total = 0
		var active = 0
		for team in range(team_count):
			if not eliminated[team]:
				total += int(resources[team].get(resource_key, 0))
				active += 1
		var starting = int(config["starting_resources"].get(resource_key, 100))
		var target = maxi(1, starting * maxi(1, active))
		var multiplier = clampf(float(target) / float(maxi(1, total)), 0.7, 1.5)
		multiplier = clampf(snapped(multiplier + price_rng.randf_range(-0.05, 0.05), 0.01), 0.65, 1.55)
		market_prices["sell_" + resource_key] = multiplier
		market_prices["buy_" + resource_key] = multiplier
	if announce and not resources.is_empty():
		_log("市场行情更新：粮食 %.2fx · 工业 %.2fx · 木材 %.2fx（各国库存共同影响价格）。" % [_resource_market_multiplier("food"), _resource_market_multiplier("industry"), _resource_market_multiplier("wood")])


func _resource_market_multiplier(resource_key):
	for offer_id in market_prices:
		var source = config["trade"].get(offer_id, {})
		if source.is_empty():
			continue
		var key = source["give"].keys()[0] if source["get"].keys()[0] == "money" else source["get"].keys()[0]
		if key == resource_key:
			return float(market_prices[offer_id])
	return 1.0


func new_game(seed_value = 14, mode = "standard", player_nation = "novia", opponents = 1, challenge_input_code = "", map_selection = "classic"):
	terrain_map.configure(map_selection)
	challenge = ""
	challenge_code = ""
	if challenge_input_code != "":
		var info = challenge_info(challenge_input_code)
		if not info.is_empty():
			challenge = str(info["id"])
			challenge_code = str(info["code"])
			seed_value = int(info["seed"])
			mode = "challenge"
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
	market_seed = seed_value
	ai_personality = {}
	ai_attack_clocks = {}
	ai_attack_announced = {}
	ai_final_push = {}
	var traits = ["aggressive", "economic", "balanced"]
	for team in range(1, team_count):
		if ai_personality_locked == "":
			ai_personality[team] = traits[rng.randi_range(0, 2)]
		else:
			ai_personality[team] = ai_personality_locked
		ai_attack_clocks[team] = float(_challenge_mod("ai_first_attack", mode_value("ai_first_attack", config["ai_first_attack"]))) * _personality_attack_mult(team)
	entities.clear()
	districts.clear()
	land_plots.clear()
	deposits.clear()
	resources = []
	for i in range(team_count):
		resources.append(_resource_bundle(config["starting_resources"]))
	resources[0] = _resource_bundle(mode_value("starting_resources", config["starting_resources"]))
	var start_mult = float(_challenge_mod("starting_mult", 1.0))
	if start_mult != 1.0:
		for r in resources:
			for key in r:
				r[key] = int(r[key] * start_mult)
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
	market_clock = 0.0
	_initialize_market_prices()
	event_clock = 0.0
	ai_clock = 0.0
	ai_economy_clock = 0.0
	ai_plan = {}
	next_attack = float(mode_value("ai_first_attack", config["ai_first_attack"]))
	rent_boost = 0.0
	pending_event = {}
	event_timers = {"train_discount": 0.0, "food_penalty": 0.0, "build_boost": 0.0, "plague": 0.0, "war_fever": 0.0, "gold_fever": 0.0}
	next_event_in = _next_event_interval()
	paused = false
	result = ""
	streak_count = 0
	streak_deadline = 0.0
	last_stand = {}
	for i in range(team_count):
		last_stand[i] = {"used": false, "until": 0.0}
	last_interfere_notice = -10.0
	stats = {"kills": 0, "losses": 0, "captured": 0, "purchased": 0, "peak_population": 0, "earned_money": 0.0, "max_financial": 0.0, "max_military": 0.0, "enemy_max_progress": 0.0, "hq_lowest": 1.0, "finalized": false}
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
	for row in config.get("frontier_plots", []):
		var rect = row["rect"]
		land_plots.append({"id": int(row["id"]), "name": str(row["name"]), "area": Rect2(rect[0], rect[1], rect[2], rect[3]), "terrain": str(row.get("terrain", "wild")), "owner": -1, "cleared": false, "progress": 0.0, "deposit_id": -1})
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
	if terrain_map.map_id == "highlands": large_layout.apply(self)
	_initialize_forests()
	guide.initialize(self)
	rebuild_navigation()
	traffic.restore_standing_positions(self)
	fog.reset(self)
	for e in entities:
		if e["team"] >= 1 and e["kind"] == "worker":
			order_gather([e["id"]], _ai_deposit(e["team"], e["id"]), e["team"])
	if challenge != "":
		var cdef = config["challenges"][challenge]
		_log("挑战模式 · %s：%s" % [str(cdef["name"]), str(cdef["description"])])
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
		return "研发" + resource_reason(team, config["techs"][tech_id]["cost"])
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
	if kind == "worker":
		entity["task_queue"] = []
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


func land_plot_by_id(id):
	for plot in land_plots:
		if plot["id"] == id:
			return plot
	return {}


func _initialize_forests():
	for plot in land_plots:
		if plot["terrain"] != "forest":
			continue
		var id = 301 + int(plot["id"])
		plot["forest_id"] = id
		if deposit_by_id(id).is_empty():
			deposits.append({"id": id, "kind": "wood", "name": plot["name"], "pos": plot["area"].get_center(), "amount": 0 if plot["cleared"] else 480, "initial_amount": 480, "plot_id": plot["id"]})

	forestry.initialize(self)


func frontier_plot_at(point):
	for plot in land_plots:
		if (plot.get("cultivating", false) or plot.get("deposit_id", -1) >= 0) and frontier.area_at(self, plot["area"].get_center()).has_point(point):
			return int(plot["id"])
	for plot in land_plots:
		if plot["area"].has_point(point):
			return int(plot["id"])
	return -1


func clear_land_reason(plot_id, worker_ids, team = 0):
	var plot = land_plot_by_id(plot_id)
	if plot.is_empty():
		return "没有可开垦的荒地。"
	var forest = deposit_by_id(plot.get("forest_id", -1))
	if not forest.is_empty() and forest["amount"] > 0 and not frontier.workers(self, worker_ids, team).is_empty() and fog.explored_point(self, forest["pos"], team):
		return ""
	return development_land_reason(plot["area"].get_center(), worker_ids, team)


func development_land_reason(point, worker_ids, team = 0, farm = true):
	return frontier.reason(self, point, worker_ids, team, farm)


func order_develop_land(ids, point, team = 0, farm = true, append = false):
	return frontier.order(self, ids, point, team, farm, append)


func order_clear_land(ids, plot_id, team = 0):
	var plot = land_plot_by_id(plot_id)
	if plot.is_empty():
		return false
	var forest = deposit_by_id(plot.get("forest_id", -1))
	if not forest.is_empty() and forest["amount"] > 0:
		return order_gather(ids, forest["id"], team)
	return order_develop_land(ids, plot["area"].get_center(), team)


func _finish_land_clear(plot, team):
	frontier.finish_clear(self, plot, team)


func _finish_forestry(deposit, team):
	var plot = land_plot_by_id(deposit.get("plot_id", -1))
	if plot.is_empty() or plot["cleared"]:
		return
	plot["owner"] = team
	plot["cleared"] = true
	plot["progress"] = 0.0
	_log("%s伐木完成：%s已腾出空地，可自由安排建筑或农田。" % [team_name(team), plot["name"]], team)
	_sfx("build", team)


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
		return "扩建" + resource_reason(team, development_cost(tier + 1))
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


func can_expand_workers(team):
	var hq = _hq(team)
	if hq.is_empty() or hq.has("development_remaining"):
		return false
	var tier = int(hq.get("tier", 1))
	if tier < 3:
		var start = float(config["development"]["ai_start"]) if tier == 1 else float(config["development"]["tier3"]["ai_start"])
		start *= {"aggressive": 1.15, "economic": 0.75}.get(ai_personality.get(team, "balanced"), 1.0)
		if elapsed + float(config["territory"]["ai_interval"]) + 1.0 >= start and can_afford(team, development_cost(tier + 1)):
			return false
	return true


func _ai_forestry(team):
	var workers = entities.filter(func(e): return e["hp"] > 0 and e["team"] == team and e["kind"] == "worker")
	var hq = _hq(team)
	if hq.is_empty():
		return
	if can_expand_workers(team) and int(resources[team].get("wood", 0)) < 100 and workers.size() + hq["queue"].filter(func(item): return item["kind"] == "worker").size() < 3:
		train(hq["id"], "worker", team)
	var lumberjacks = workers.filter(func(e): return e.get("ai_lumber", false))
	for worker in lumberjacks:
		if int(resources[team].get("wood", 0)) >= 160:
			worker.erase("ai_lumber")
			if worker["order"] in ["gather", "move", "idle"]:
				order_gather([worker["id"]], _ai_deposit(team, worker["id"]), team)
	if int(resources[team].get("wood", 0)) >= 100 or workers.size() < 2:
		return
	var forests = deposits.filter(func(d): return d["kind"] == "wood" and d["amount"] > 0)
	if forests.is_empty():
		return
	forests.sort_custom(func(a, b): return a["pos"].distance_squared_to(hq["pos"]) < b["pos"].distance_squared_to(hq["pos"]))
	workers.sort_custom(func(a, b): return int(a.get("ai_lumber", false)) * 10 + int(a["order"] == "idle") > int(b.get("ai_lumber", false)) * 10 + int(b["order"] == "idle"))
	for worker in workers:
		if worker["order"] not in ["idle", "gather", "move"] or worker.get("ai_farmer", false):
			continue
		# With two starting workers, keep the miner supplying defense and siege.
		if workers.size() <= 2 and worker["order"] == "gather" and deposit_by_id(worker["target"]).get("kind", "") == "industry":
			continue
		var forest = forests[0]
		worker["ai_lumber"] = true
		if worker["order"] == "gather" and worker["target"] == forest["id"]:
			return
		if fog.explored_point(self, forest["pos"], team):
			order_gather([worker["id"]], forest["id"], team)
		elif worker["order"] != "move":
			order_move([worker["id"]], forest["pos"], team)
		return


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
	navigation_revision += 1
	navigation.clear()
	var map = world_size()
	var width = ceili(map.x / 16.0)
	var height = ceili(map.y / 16.0)
	navigation.region = Rect2i(0, 0, width, height)
	navigation.cell_size = Vector2(16, 16)
	navigation.offset = Vector2(8, 8)
	navigation.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	navigation.update()
	if terrain_map.map_id == "highlands":
		for cell in terrain_map.solid_cells:
			navigation.set_point_solid(cell)
	else:
		for y in range(height):
			for x in range(width):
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
	forestry.block_navigation(self)
	for e in entities:
		if not is_unit(e) or e["path"].is_empty():
			continue
		for point in e["path"]:
			var cell = Vector2i(int(point.x / 16), int(point.y / 16))
			if navigation.is_in_boundsv(cell) and navigation.is_point_solid(cell):
				_set_path(e, e["path"][-1])
				break


func is_water(point):
	if terrain_map.map_id == "highlands": return terrain_map.is_water(point)
	return point.x > 784 and point.x < 864 and not (point.y > 276 and point.y < 344) and not (point.y > 610 and point.y < 686)


func footprint_has_water(area):
	if terrain_map.map_id == "highlands":
		for y in range(int(area.position.y), int(area.end.y) + 9, 8):
			for x in range(int(area.position.x), int(area.end.x) + 9, 8):
				if is_water(Vector2(minf(x, area.end.x), minf(y, area.end.y))): return true
		return false
	if area.end.x <= 784 or area.position.x >= 864:
		return false
	var on_north_bridge = area.position.y > 276 and area.end.y < 344
	var on_south_bridge = area.position.y > 610 and area.end.y < 686
	return not (on_north_bridge or on_south_bridge)


func _walkable_cell(point):
	var map = world_size()
	var base = Vector2i(clampi(int(point.x / 16), 0, ceili(map.x / 16.0) - 1), clampi(int(point.y / 16), 0, ceili(map.y / 16.0) - 1))
	for radius in range(12):
		for y in range(-radius, radius + 1):
			for x in range(-radius, radius + 1):
				var cell = base + Vector2i(x, y)
				if navigation.is_in_boundsv(cell) and not navigation.is_point_solid(cell):
					return cell
	return Vector2i(-1, -1)


func _set_path(e, destination):
	e["nav_goal"] = destination
	e["settling"] = false
	e["traffic_wait"] = 0.0
	var start = _walkable_cell(e["pos"])
	var goal = _walkable_cell(destination)
	if start.x < 0 or goal.x < 0:
		e["path"] = PackedVector2Array()
		return
	e["path"] = navigation.get_point_path(start, goal)


func order_move(ids, destination, team = 0, attack_move = false, append = false):
	if paused or result != "":
		return false
	var units = []
	var assigned = false
	for id in ids:
		var e = entity_by_id(id)
		if e.is_empty() or e["team"] != team or not is_unit(e):
			continue
		if units.has(e):
			continue
		if append and e["kind"] == "worker" and (e["order"] != "idle" or tasks.has_pending(e)):
			var prepared = tasks.prepare(self, e, {"kind": "move", "position": destination}, true)
			assigned = assigned or prepared == 2
		else:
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
		tasks.prepare(self, e, {"kind": "move", "position": destination}, false)
		traffic._reserve_near(self, occupied, goal, traffic.SLOT_SPACING)
		e["order"] = "attack_move" if attack_move and is_combat_unit(e) else "move"
		e["march_goal"] = goal
		e["ignored_enemy"] = -1
		e["target"] = -1
		_set_path(e, goal)
		assigned = true
	effects.append({"kind": "order", "pos": destination, "time": 1.0, "team": team})
	return assigned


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


func order_stop(ids, team = 0, keep_tasks = false):
	for id in ids:
		var e = entity_by_id(id)
		if not e.is_empty() and e["team"] == team and is_unit(e):
			if not keep_tasks:
				tasks.replace(e)
			e["returning"] = false
			e["settling"] = false
			logistics.reset_route(e)
			e["order"] = "idle"
			e["target"] = -1
			e["path"] = PackedVector2Array()
			e["harvest"] = 0.0
			e["traffic_blocked"] = false


func set_rally(building_id, destination, deposit_id = -1, team = 0, tree_index = -1):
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
	if tree_index >= 0: building["rally_tree"] = tree_index
	else: building.erase("rally_tree")
	if team == 0:
		_log("集结点已设置，新训练的单位将自动前往；工人可直接开始资源采集。")
	return true


func _apply_rally(building, unit):
	if not building.has("rally"):
		return
	var deposit = deposit_by_id(building.get("rally_deposit", -1))
	if unit["kind"] == "worker" and not deposit.is_empty() and (deposit["amount"] > 0 or deposit.get("renewable", false)):
		order_gather([unit["id"]], deposit["id"], unit["team"], false, building.get("rally_tree", -1))
	else:
		order_move([unit["id"]], building["rally"], unit["team"])


func order_gather(ids, deposit_id, team = 0, append = false, tree_index = -1):
	var d = deposit_by_id(deposit_id)
	var selected_tree = forestry.tree_by_index(d, tree_index)
	var known = fog.explored_point(self, d.get("pos", Vector2(-1, -1)), team) or forestry.is_known(self, selected_tree, team)
	if paused or result != "" or d.is_empty() or (d["amount"] <= 0 and not d.get("renewable", false)) or not known or d.get("owner", team) not in [-1, team] or _hq(team).is_empty():
		return false
	var assigned = false
	for id in ids:
		var e = entity_by_id(id)
		if e.is_empty() or e["team"] != team or e["kind"] != "worker":
			continue
		var prepared = tasks.prepare(self, e, {"kind": "gather", "target": deposit_id, "tree_index": tree_index}, append)
		if prepared != 1:
			assigned = assigned or prepared == 2
			continue
		forestry.reset_worker(e)
		e["tree_index"] = tree_index
		e["gather_batch_ready"] = false
		e["order"] = "gather"
		e["target"] = deposit_id
		e["harvest"] = 0.0
		e["returning"] = e["cargo"] > 0
		if e["returning"]:
			logistics.begin(self, e)
		elif forestry.is_forest(d):
			forestry.assign(self, e, d, tree_index)
		else:
			_set_path(e, d["pos"])
		assigned = true
	return assigned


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
		return resource_reason(team, config["buildings"][kind]["cost"])
	var radius = float(config["buildings"][kind]["radius"]) + 8
	var footprint = Rect2(position - Vector2.ONE * radius, Vector2.ONE * radius * 2)
	if not Rect2(Vector2.ZERO, world_size()).encloses(footprint):
		return "建筑超出地图边界。"
	var district_block = frontier.district_reason(self, footprint, team)
	if district_block != "":
		return district_block
	for point in [position, footprint.position, footprint.end, Vector2(footprint.position.x, footprint.end.y), Vector2(footprint.end.x, footprint.position.y)]:
		if not fog.sees_point(self, point, team):
			return "先派单位侦察建造区域。"
	if footprint_has_water(footprint):
		return "不能建在河道上。"
	var terrain_reason = terrain_map.footprint_reason(footprint)
	if terrain_reason != "": return terrain_reason
	for e in entities:
		if is_unit(e) and footprint.grow(traffic.RADIUS).has_point(e["pos"]):
			return "建造范围内有单位，请先移开。"
		if not is_unit(e) and e["pos"].distance_to(position) < radius + float(config["buildings"][e["kind"]]["radius"]) + 12:
			return "与现有建筑距离太近。"
	return frontier.obstruction_reason(self, footprint)


func place_building(kind, position, worker_ids, team = 0, append = false):
	if paused or result != "":
		return -1
	worker_ids = tasks.available_ids(self, worker_ids, team, append)
	if worker_ids.is_empty():
		return -1
	var reason = construction_reason(kind, position, worker_ids, team)
	if reason != "":
		_log(reason)
		return -1
	_pay(team, config["buildings"][kind]["cost"])
	var building = _add_entity(kind, team, position, false)
	rebuild_navigation()
	order_build(worker_ids, building["id"], team, append)
	_log("%s已放置%s工地，工人正在前往施工。" % [team_name(team), config["buildings"][kind]["name"]], team)
	return building["id"]


func order_build(ids, building_id, team = 0, append = false):
	var building = entity_by_id(building_id)
	if paused or result != "" or building.is_empty() or building["complete"] or building["team"] != team:
		return false
	var assigned = false
	for id in ids:
		var e = entity_by_id(id)
		if not e.is_empty() and e["kind"] == "worker" and e["team"] == team:
			var prepared = tasks.prepare(self, e, {"kind": "build", "target": building_id}, append)
			if prepared != 1:
				assigned = assigned or prepared == 2
				continue
			assigned = true
			if building["kind"] == "warehouse" and e["order"] == "gather":
				e["build_resume_deposit"] = e["target"]
				e["build_resume_site"] = building_id
			elif e.get("build_resume_site", -1) != building_id:
				e.erase("build_resume_deposit")
				e.erase("build_resume_site")
			e["order"] = "build"
			e["target"] = building_id
			if e["cargo"] > 0:
				logistics.begin(self, e)
			else:
				_set_path(e, building["pos"])
	return assigned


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
		return "训练" + resource_reason(building["team"], config["units"][kind]["cost"])
	return ""


func train(building_id, kind, team = 0):
	if paused or result != "":
		return false
	var building = entity_by_id(building_id)
	if training_reason(building_id, kind) != "" or building["team"] != team:
		return false
	_pay(team, config["units"][kind]["cost"])
	building["queue"].append({"kind": kind, "remaining": float(config["units"][kind]["duration"]) * nation_trait(building["team"], "train_duration_multiplier") * (1.0 - tech_effect(building["team"], "train_speed")) * (0.5 if event_timers.get("train_discount", 0.0) > 0 else 1.0)})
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
		return resource_reason(team, {"money": d["price"]})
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
		stats["purchased"] = int(stats.get("purchased", 0)) + 1
	if team == 0 or fog.knows_district(self, d):
		_log("%s购入%s，每 %d 秒基础租金 %d；可升级或建市场提高收益。" % [team_name(team), d["name"], config["income_interval"], d["rent"]])
	return true


func _process(delta):
	step(minf(delta, 0.1))


func step(delta):
	if paused:
		return
	if result != "":
		if not stats.get("finalized", false):
			_finalize_match()
		return
	_resolve_conquest()
	if result != "":
		return
	elapsed += delta
	income_clock += delta
	market_clock += delta
	event_clock += delta
	ai_clock += delta
	ai_economy_clock += delta
	rent_boost = maxf(0, rent_boost - delta)
	for key in event_timers:
		event_timers[key] = maxf(0.0, event_timers[key] - delta)
	if not pending_event.is_empty() and elapsed >= float(pending_event["time"]):
		_fire_event(str(pending_event["id"]))
		pending_event = {}
	for effect in effects:
		effect["time"] -= delta
	effects = effects.filter(func(e): return e["time"] > 0)
	frontier.step(self, delta)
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
			if event_timers.get("plague", 0.0) <= 0:
				var speed = 1.5 if _last_stand_active(e["team"]) else 1.0
				e["queue"][0]["remaining"] = maxf(0.0, e["queue"][0]["remaining"] - delta * speed)
			if e["queue"][0]["remaining"] <= 0:
				var position = traffic.spawn_point(self, e)
				e["spawn_blocked"] = position == Vector2.INF
				if not e["spawn_blocked"]:
					var order = e["queue"].pop_front()
					var unit = _add_entity(order["kind"], e["team"], position)
					unit["trained_at"] = e["id"]
					unit["trained_position"] = position
					unit["trained_time"] = elapsed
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
	_resolve_conquest()
	entities = entities.filter(func(e): return e["hp"] > 0)
	if rebuild or forestry.navigation_dirty:
		forestry.navigation_dirty = false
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
	if market_clock >= 30.0:
		market_clock -= 30.0
		_refresh_market_prices()
	if next_event_in <= 0.0:
		next_event_in = _next_event_interval()
	if event_clock >= next_event_in:
		event_clock = 0.0
		next_event_in = _next_event_interval()
		_schedule_event()
	guide.advance(self)
	if not mode_value("ai_enabled", true):
		return
	if elapsed >= float(config["territory"]["ai_start"]) and ai_economy_clock >= float(config["territory"]["ai_interval"]):
		ai_economy_clock = 0.0
		for team in range(1, team_count):
			if eliminated[team]:
				continue
			commander.refresh(self, team)
			_ai_forestry(team)
			frontier.ai_step(self, team)
			defense.ai_step(self, team)
			var hq = _hq(team)
			if not hq.is_empty() and not hq.has("development_remaining"):
				var tier = int(hq.get("tier", 1))
				if tier < 3:
					var dev_start = float(config["development"]["ai_start"]) if tier == 1 else float(config["development"].get("tier3", {}).get("ai_start", 420))
					dev_start *= {"aggressive": 1.15, "economic": 0.75}.get(ai_personality.get(team, "balanced"), 1.0)
					if elapsed >= dev_start and resources[team]["money"] >= float(development_cost(tier + 1)["money"]) + float(mode_value("ai_reserve", config["territory"]["ai_reserve"])):
						develop(hq.get("id", -1), team)
			territory.ai_step(self, team)
			if int(resources[team]["money"]) < 100 and int(resources[team]["food"]) > 300 and has_market(team):
				trade("sell_food", team)
			commander.ai_research(self, team)
			logistics.ai_step(self, team)
	if ai_clock >= float(mode_value("ai_train_interval", config["ai_train_interval"])):
		ai_clock -= float(mode_value("ai_train_interval", config["ai_train_interval"]))
		for e in entities:
			if e["team"] >= 1 and e["team"] < team_count and not eliminated[e["team"]] and e["kind"] == "barracks":
				commander.train_army(self, e)
	for team in range(1, team_count):
		if eliminated[team]:
			continue
		var clock = float(ai_attack_clocks.get(team, elapsed + 45.0))
		if victory_enabled() and victory["hold"][0] > 0:
			clock = minf(clock, elapsed + 1.0)
		if not ai_attack_announced.get(team, false) and clock - elapsed <= 15.0 and clock > elapsed:
			ai_attack_announced[team] = true
			if _player_scouted_base(team):
				_log("侦察报告：%s正在集结部队，预计 %d 秒后进攻。" % [team_name(team), int(ceil(clock - elapsed))])
		if not ai_final_push.get(team, false):
			var hq2 = _hq(team)
			var fin2 = float(victory["financial"][team])
			var mil2 = float(victory["military"][team])
			var desperate = maxf(fin2, mil2) >= 90.0 and minf(fin2, mil2) >= 50.0
			var endangered = not hq2.is_empty() and float(hq2["hp"]) / float(config["buildings"]["hq"]["hp"]) < 0.3
			if (desperate or endangered) and commander.army(self, team).size() >= 4:
				ai_final_push[team] = true
				ai_attack_clocks[team] = elapsed
				_log("最后通牒：%s正在集结全部兵力，准备孤注一掷！" % team_name(team))
		if elapsed >= float(ai_attack_clocks.get(team, elapsed + 45.0)):
			ai_attack_clocks[team] = float(ai_attack_clocks.get(team, elapsed)) + ai_attack_interval_for(team)
			ai_attack_announced[team] = false
			commander.raid(self, team)
	next_attack = INF
	for team in range(1, team_count):
		if not eliminated[team]:
			next_attack = minf(next_attack, float(ai_attack_clocks.get(team, INF)))


func _step_unit(e, delta):
	e["cooldown"] = maxf(0, e["cooldown"] - delta)
	if float(e.get("ghost_until", 0.0)) > 0.0 and float(e.get("ghost_until", 0.0)) <= elapsed:
		for other in entities:
			if other["id"] != e["id"] and other["hp"] > 0 and is_unit(other) and other["pos"].distance_to(e["pos"]) < traffic.SPACING - 0.001:
				e["ghost_until"] = elapsed + 0.5
				break
	if e["order"] == "attack":
		_combat(e, delta)
	elif e["order"] == "attack_move":
		_attack_move(e, delta)
	elif e["order"] == "gather":
		_gather(e, delta)
	elif e["order"] == "deliver":
		logistics.step_return(self, e, delta)
	elif e["order"] == "repair":
		defense.step_repair(self, e, delta)
	elif e["order"] == "build":
		var building = entity_by_id(e["target"])
		if building.is_empty() or building["complete"] or building["team"] != e["team"]:
			var resume_deposit = e.get("build_resume_deposit", -1)
			tasks.finish(self, e, "建筑已失效" if building.is_empty() or building.get("team", -1) != e["team"] else "")
			if not tasks.has_pending(e) and resume_deposit >= 0:
				order_gather([e["id"]], resume_deposit, e["team"])
		elif e["cargo"] > 0:
			if logistics.step_delivery(self, e, delta):
				_set_path(e, building["pos"])
		elif _near_building(e["pos"], building):
			_settle_at_interaction(e, building["pos"], float(config["buildings"][building["kind"]]["radius"]) + 28)
			if e.get("settling", false):
				if e["path"].is_empty():
					e["settling"] = false
				else:
					_walk(e, delta)
					return
			building["progress"] += delta * nation_trait(building["team"], "build_speed_multiplier") * (1.0 + tech_effect(building["team"], "build_speed")) * (1.5 if event_timers.get("build_boost", 0.0) > 0 else 1.0)
			if building["progress"] >= float(config["buildings"][building["kind"]]["duration"]):
				building["complete"] = true
				if building["team"] == 0:
					if building["kind"] == "barracks":
						milestones["build"] = true
				_sfx("build", building["team"])
				_log("%s的%s施工完成。" % [team_name(building["team"]), config["buildings"][building["kind"]]["name"]], building["team"])
		else:
			_walk(e, delta)
	elif e["order"] == "clear":
		frontier.step_clear(self, e, delta)
	else:
		_walk(e, delta)
		if e["path"].is_empty() and (e["order"] != "move" or _at_move_goal(e)):
			e["order"] = "idle"
	tasks.advance(self, e)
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
	return goal.x >= 0 and e["pos"].distance_to(navigation.get_point_position(goal)) < 6


func _work_approach_needed(e):
	if e["kind"] != "worker":
		return false
	if e["order"] in ["gather", "clear", "build"] and e["cargo"] > 0:
		return false
	if e["order"] in ["build", "repair"]:
		var target = entity_by_id(e["target"])
		return not target.is_empty() and not _near_building(e["pos"], target)
	if e["order"] == "gather":
		var target = deposit_by_id(e["target"])
		if forestry.is_forest(target):
			return e["pos"].distance_to(e.get("tree_goal", e["pos"])) >= 6
		return not target.is_empty() and e["pos"].distance_to(target["pos"]) >= 32
	if e["order"] == "clear":
		var target = land_plot_by_id(e["target"])
		return not target.is_empty() and e["pos"].distance_to(target["area"].get_center()) >= 42
	return false


func _walk(e, delta):
	e["traffic_wait"] = maxf(0.0, e.get("traffic_wait", 0.0) - delta)
	while not e["path"].is_empty() and e["pos"].is_equal_approx(e["path"][0]):
		e["path"].remove_at(0)
	if e["path"].is_empty():
		if e["order"] in ["gather", "build", "clear", "repair", "move", "attack_move"] and e.has("nav_goal") and (not _at_move_goal(e) or _work_approach_needed(e)):
			e["traffic_blocked"] = true
			e["task_wait_reason"] = "工作位置暂不可达，等待通路" if _work_approach_needed(e) else "目的地暂不可达，等待通路"
			e["stuck_time"] = e.get("stuck_time", 0.0) + delta
			if e["stuck_time"] > 2.0 and float(e.get("ghost_until", 0.0)) <= elapsed:
				e["ghost_until"] = elapsed + 1.2
				e["stuck_time"] = 0.0
			if e["traffic_wait"] <= 0:
				_repath_traffic(e)
		return
	var destination = e["path"][0]
	var step_distance = float(config["units"][e["kind"]]["speed"]) * delta * terrain_map.movement_factor(e["pos"])
	var next = e["pos"].move_toward(destination, step_distance)
	if traffic.can_move(self, e, next):
		e.erase("task_wait_reason")
		e["traffic_blocked"] = false
		e["stuck_time"] = 0.0
		e["pos"] = next
		if next.is_equal_approx(destination):
			e["path"].remove_at(0)
	else:
		e["traffic_blocked"] = true
		e["stuck_time"] = e.get("stuck_time", 0.0) + delta
		if e["stuck_time"] > 2.0 and float(e.get("ghost_until", 0.0)) <= elapsed:
			e["ghost_until"] = elapsed + 1.2
			e["stuck_time"] = 0.0
		if e["traffic_wait"] <= 0:
			_repath_traffic(e)


func _free_spot_near(point, center, max_dist, ignore_id):
	var map = world_size()
	var base = Vector2i(clampi(int(point.x / 16), 0, ceili(map.x / 16.0) - 1), clampi(int(point.y / 16), 0, ceili(map.y / 16.0) - 1))
	for radius in range(5):
		for y in range(-radius, radius + 1):
			for x in range(-radius, radius + 1):
				var cell = base + Vector2i(x, y)
				if not navigation.is_in_boundsv(cell) or navigation.is_point_solid(cell):
					continue
				var pos = navigation.get_point_position(cell)
				if pos.distance_to(center) > max_dist:
					continue
				if traffic.has_space(self, pos, [ignore_id]) and not _spot_reserved(pos, ignore_id):
					return pos
	return Vector2.INF


func _spot_reserved(pos, ignore_id):
	for other in entities:
		if other["id"] == ignore_id or other["hp"] <= 0 or not is_unit(other):
			continue
		if other.get("settling", false) and other.has("settle_spot") and other["settle_spot"].distance_to(pos) < traffic.SPACING:
				return true
	return false


func _settle_at_interaction(e, center, max_dist):
	if float(e.get("ghost_until", 0.0)) <= elapsed:
		return
	var overlapped = false
	for other in entities:
		if other["id"] != e["id"] and other["hp"] > 0 and is_unit(other) and other["pos"].distance_to(e["pos"]) < traffic.SPACING - 0.001:
			overlapped = true
			break
	if not overlapped:
		e["ghost_until"] = 0.0
		return
	var spot = _free_spot_near(e["pos"], center, max_dist, e["id"])
	if spot != Vector2.INF:
		e["ghost_until"] = 0.0
		e["settling"] = true
		e["settle_spot"] = spot
		e["path"] = PackedVector2Array([spot])
	else:
		e["ghost_until"] = elapsed + 0.5


func _repath_traffic(e):
	var goal = e.get("nav_goal", e["pos"])
	var path = traffic.path_around_units(self, e, goal)
	e["traffic_blocked"] = true
	# A blocked unit keeps its original order; stagger retries to avoid lockstep crowds.
	if not path.is_empty():
		e["path"] = path
	elif float(e.get("ghost_until", 0.0)) > elapsed:
		var start = _walkable_cell(e["pos"])
		var goal_cell = _walkable_cell(goal)
		if start.x >= 0 and goal_cell.x >= 0:
			e["path"] = navigation.get_point_path(start, goal_cell)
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
	if e["cargo"] > 0 and (not forestry.is_forest(deposit) or e["returning"] or e["cargo_kind"] != "wood" or deposit.get("amount", 0) <= 0):
		e["returning"] = true
		if logistics.step_delivery(self, e, delta):
			if tasks.has_pending(e) and e.get("gather_batch_ready", true):
				tasks.finish(self, e)
				return
			e["gather_batch_ready"] = false
			if not deposit.is_empty() and deposit.get("owner", e["team"]) in [-1, e["team"]] and (deposit["amount"] > 0 or deposit.get("renewable", false)):
				_set_path(e, deposit["pos"])
			else:
				tasks.finish(self, e)
		return
	if deposit.is_empty() or deposit.get("owner", e["team"]) not in [-1, e["team"]]:
		tasks.finish(self, e, "资源已消失或易主")
		return
	e["returning"] = false
	if deposit["amount"] <= 0 and not deposit.get("renewable", false):
		tasks.finish(self, e, "资源已耗尽")
	elif forestry.is_forest(deposit):
		forestry.step(self, e, deposit, delta)
	elif e["pos"].distance_to(deposit["pos"]) < 32:
		_settle_at_interaction(e, deposit["pos"], 31.0)
		if e.get("settling", false):
			if e["path"].is_empty():
				e["settling"] = false
			else:
				_walk(e, delta)
				return
		if frontier.tend(self, e, deposit, delta):
			e["path"] = PackedVector2Array()
			return
		e["harvest"] += delta
		if e["harvest"] >= float(config["units"]["worker"]["harvest_time"]) * (1.0 - tech_effect(e["team"], "harvest_speed")):
			e["harvest"] = 0.0
			e["cargo"] = min(int(round(float(config["units"]["worker"]["carry"]) * nation_trait(e["team"], "carry_multiplier") * (1.0 + tech_effect(e["team"], "carry_multiplier")))), deposit["amount"])
			e["cargo_kind"] = deposit["kind"]
			e["gather_batch_ready"] = true
			deposit["amount"] -= e["cargo"]
			if deposit["kind"] == "wood" and deposit["amount"] <= 0:
				_finish_forestry(deposit, e["team"])
			elif deposit.get("renewable", false) and deposit["amount"] <= 0:
				deposit["phase"] = "sowing"
				deposit["phase_progress"] = 0.0
			logistics.begin(self, e)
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
			if target["kind"] == "hq" and target["hp"] > 0:
				_maybe_last_stand(target["team"])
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
	if eliminated[team]: return
	eliminated[team] = true
	for plot in land_plots:
		if plot["owner"] == team:
			plot["owner"] = -1
			var farm = deposit_by_id(plot.get("deposit_id", -1))
			if not farm.is_empty():
				farm["owner"] = -1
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


func _resolve_conquest():
	if result != "" or team_count < 2: return
	# A removed headquarters is just as defeated as a dead HQ still in the list.
	# Resolve the player's survival first, independent of entity iteration order.
	if _hq(0).is_empty():
		result = "失败：我方指挥中心被摧毁。"
		_sfx("defeat")
		_log(result)
		return
	for team in range(1, team_count):
		if _hq(team).is_empty() and not eliminated[team]:
			_eliminate(team)
	var remaining = range(1, team_count).any(func(team): return not eliminated[team])
	if not remaining:
		result = "胜利：敌方指挥中心已被摧毁！" if team_count == 2 else "胜利：所有敌对国家均被征服！"
		_sfx("victory")
		_log(result)


func building_tier(e):
	return clampi(int(e.get("tier", 1)), 1, 3) if e["kind"] == "hq" else development_tier(e["team"])


func enemy_base_intel(team):
	if team <= 0 or team >= team_count: return {}
	if eliminated[team]: return {"team": team, "state": "defeated", "name": team_name(team)}
	for memory in fog.buildings[0].values():
		if memory["team"] == team and memory["kind"] == "hq":
			return {"team": team, "state": "discovered", "name": team_name(team), "pos": memory["pos"], "visible": fog.sees_point(self, memory["pos"])}
	# Public starting-region guidance, not a live hidden HQ location or vision reveal.
	var home = home_areas[team].get_center()
	var map = world_size()
	var east = home.x >= map.x / 2
	var south = home.y >= map.y / 2
	var direction = ("东" if east else "西") + ("南" if south else "北")
	return {"team": team, "state": "unknown", "name": team_name(team), "direction": direction, "pos": map * Vector2(0.75 if east else 0.25, 0.75 if south else 0.25)}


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
		if track == "military" and event_timers.get("war_fever", 0.0) > 0:
			points *= 1.5
		if track == "financial" and event_timers.get("gold_fever", 0.0) > 0:
			points *= 1.5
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
	if int(target["team"]) >= 0 and int(target["team"]) < team_count and float(victory["hold"][int(target["team"])]) > 0:
		victory["hold"][int(target["team"])] = maxf(0.0, float(victory["hold"][int(target["team"])]) - 2.0)
		award_military(team, 2.0)
		if team == 0 and elapsed - last_interfere_notice >= 6.0:
			last_interfere_notice = elapsed
			_log("干扰成功：我方攻击动摇了%s的霸权维持。" % team_name(int(target["team"])))
	if team == 0:
		stats["kills"] = int(stats.get("kills", 0)) + 1
		var gain = float(config["victory"]["military"]["destroy_building"])
		if is_unit(target):
			gain = float(config["victory"]["military"]["kill_soldier"]) if is_combat_unit(target) else float(config["victory"]["military"]["kill_worker"])
		float_text(target.get("pos", Vector2.ZERO), "+%d" % int(gain), "f5a98a")
		if elapsed > streak_deadline:
			streak_count = 0
		streak_count += 1
		streak_deadline = elapsed + 15.0
		if streak_count == 3:
			_sfx("kill")
			_log("三连击杀：我方部队正在压制战场！")
		elif streak_count == 5:
			_sfx("kill")
			_log("五连击杀：横扫敌军！")
	if int(target["team"]) == 0:
		stats["losses"] = int(stats.get("losses", 0)) + 1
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
	for team3 in range(team_count):
		_maybe_last_stand(team3)
	stats["peak_population"] = maxi(int(stats.get("peak_population", 0)), population(0))
	var hq0 = _hq(0)
	if not hq0.is_empty():
		stats["hq_lowest"] = minf(float(stats.get("hq_lowest", 1.0)), float(hq0["hp"]) / float(config["buildings"]["hq"]["hp"]))
	stats["max_financial"] = maxf(float(stats.get("max_financial", 0.0)), float(victory["financial"][0]))
	stats["max_military"] = maxf(float(stats.get("max_military", 0.0)), float(victory["military"][0]))
	for team2 in range(1, team_count):
		if not eliminated[team2]:
			stats["enemy_max_progress"] = maxf(float(stats.get("enemy_max_progress", 0.0)), maxf(float(victory["financial"][team2]), float(victory["military"][team2])))


func _victory_step(delta):
	if not victory_enabled() or result != "":
		return
	var threshold = float(config["victory"]["threshold"])
	var hold_seconds = float(_challenge_mod("hold_seconds", config["victory"]["hold_seconds"]))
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
			_sfx("warning" if team == 0 else "kill")
			_log("%s霸权维持被打断，进度需重新拉满。" % team_name(team))
			var hq2 = _hq(team)
			if not hq2.is_empty() and (team == 0 or fog.sees_point(self, hq2["pos"])):
				float_text(hq2["pos"], "霸权被打断！", "e08a8a")


func _collect_rent():
	for team in range(team_count):
		if eliminated[team]:
			continue
		resources[team]["money"] += base_income(team)
	if not eliminated[0]:
		stats["earned_money"] = float(stats.get("earned_money", 0.0)) + base_income(0)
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
			if rent > 0:
				float_text(d["area"].get_center(), "+%d" % rent)
	stats["earned_money"] = float(stats.get("earned_money", 0.0)) + earned
	if earned > 0:
		milestones["rent"] = true
		_sfx("cash")
		_log("地产租金到账：+%d 资金。" % earned)


func _personality_attack_mult(team):
	return {"aggressive": 0.7, "economic": 1.35}.get(ai_personality.get(team, "balanced"), 1.0)


func _challenge_mod(key, fallback = 1.0):
	if challenge == "" or not config.get("challenges", {}).has(challenge):
		return fallback
	return config["challenges"][challenge].get(key, fallback)


func _challenge_hash(text):
	var h = 2166136261
	for i in range(text.length()):
		h = int((h ^ text.unicode_at(i)) * 16777619) % 4294967296
	return h


func _code_from_hash(h):
	var alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
	var code = ""
	var v = h
	for i in range(8):
		code += alphabet[v % 32]
		v = int(v / 32)
	return code


func daily_challenge_code():
	return _code_from_hash(_challenge_hash(Time.get_date_string_from_system()))


func challenge_info(code):
	var defs = config.get("challenges", {})
	var normalized = code.strip_edges().to_upper()
	if defs.is_empty() or normalized.length() != 8:
		return {}
	var h = _challenge_hash(normalized)
	var keys = defs.keys()
	keys.sort()
	var id = keys[h % keys.size()]
	return {"id": id, "name": defs[id]["name"], "description": defs[id]["description"], "seed": h % 100000 + 1, "code": normalized}


func set_next_attack(value):
	next_attack = value
	for t in ai_attack_clocks.keys():
		ai_attack_clocks[t] = value


func set_ai_personality(team, value):
	ai_personality[team] = value
	ai_attack_clocks[team] = float(mode_value("ai_first_attack", config["ai_first_attack"])) * _personality_attack_mult(team)


func ai_attack_interval_for(team):
	return float(mode_value("ai_attack_interval", config["ai_attack_interval"])) * _personality_attack_mult(team) * float(_challenge_mod("ai_attack_mult", 1.0))


func _player_scouted_base(team):
	var hq = _hq(team)
	if not hq.is_empty() and fog.explored_point(self, hq["pos"]):
		return true
	for e in entities:
		if e["team"] == team and not is_unit(e) and e["hp"] > 0 and fog.explored_point(self, e["pos"]):
			return true
	return false


func _next_event_interval():
	var ev = config.get("events", {})
	return rng.randf_range(float(ev.get("interval_min", config["event_interval"])), float(ev.get("interval_max", config["event_interval"]))) * float(_challenge_mod("event_mult", 1.0))


func _schedule_event():
	var pool = config.get("events", {}).get("pool", [])
	if pool.is_empty():
		_random_event()
		return
	var stage = 0 if elapsed < 180.0 else (1 if elapsed < 600.0 else 2)
	var candidates = pool.filter(func(e): return int(e.get("stage", 0)) == stage)
	if candidates.is_empty():
		candidates = pool
	var total = 0
	for e in candidates:
		total += int(e.get("weight", 1))
	var roll = rng.randi_range(1, maxi(total, 1))
	var pick = candidates[0]
	for e in candidates:
		roll -= int(e.get("weight", 1))
		if roll <= 0:
			pick = e
			break
	var preview = float(config.get("events", {}).get("preview_seconds", 10))
	pending_event = {"id": str(pick["id"]), "time": elapsed + preview}
	_log("事件预告：%s——%s" % [str(pick["name"]), str(pick["preview"])])


func _fire_event(event_id):
	var def = {}
	for e in config.get("events", {}).get("pool", []):
		if str(e["id"]) == event_id:
			def = e
			break
	if def.is_empty():
		return
	var amount = int(def.get("amount", 0))
	var duration = float(def.get("duration", 30))
	match event_id:
		"harvest":
			for r in resources:
				r["food"] += amount
		"aid":
			for r in resources:
				r["industry"] += amount
		"caravan":
			for r in resources:
				r["money"] += amount
		"boom":
			rent_boost = duration
		"rich_vein":
			_spawn_vein(def)
		"mercenary":
			event_timers["train_discount"] = duration
		"grain_price":
			event_timers["food_penalty"] = duration
		"build_boom":
			event_timers["build_boost"] = duration
		"plague":
			event_timers["plague"] = duration
		"war_fever":
			event_timers["war_fever"] = duration
		"gold_fever":
			event_timers["gold_fever"] = duration
		"bandit":
			for r in resources:
				var loss = mini(amount, int(r["money"]))
				r["money"] -= loss
				r["food"] = maxi(0, int(r["food"]) - (amount - loss))
	_log("随机事件 · %s：%s" % [str(def["name"]), str(def["text"])])


func _spawn_vein(def):
	for spot in def.get("spots", [[700, 480], [960, 480], [680, 700]]):
		var pos = Vector2(spot[0], spot[1])
		var taken = false
		for d in deposits:
			if d["pos"].distance_to(pos) < 80:
				taken = true
		if taken:
			continue
		deposits.append({"id": 900 + next_id, "kind": str(def.get("kind", "industry")), "name": str(def.get("vein_name", "富矿")), "pos": pos, "amount": int(def.get("amount", 800))})
		return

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


func _last_stand_active(team):
	return float(last_stand.get(team, {}).get("until", 0.0)) > elapsed


func _maybe_last_stand(team):
	var state = last_stand.get(team, {"used": false, "until": 0.0})
	if state.get("used", false) or eliminated[team] or result != "":
		return
	var hq = _hq(team)
	if hq.is_empty():
		return
	if float(hq["hp"]) / float(config["buildings"]["hq"]["hp"]) >= 0.3:
		return
	state["used"] = true
	state["until"] = elapsed + 60.0
	last_stand[team] = state
	if team == 0:
		_sfx("warning")
		_log("背水一战：指挥中心告急！未来 60 秒全军训练速度提高 50%。")
		float_text(hq["pos"], "背水一战！", "f5a98a")
	elif fog.sees_point(self, hq["pos"]):
		_log("敌方背水一战：%s正在加速训练，尽快给予最后一击！" % team_name(team))


func has_market(team):
	for e in entities:
		if e["team"] == team and e["kind"] == "market" and e["complete"] and e["hp"] > 0:
			return true
	return false


func _first_market(team):
	for e in entities:
		if e["team"] == team and e["kind"] == "market" and e["complete"] and e["hp"] > 0:
			return e
	return {}


func trade_reason(offer_id, team = 0):
	if not config.get("trade", {}).has(offer_id):
		return "未知交易。"
	if not has_market(team):
		return "需要一座完工的市场才能交易。"
	var offer = market_offer(offer_id)
	if not can_afford(team, offer["give"]):
		return resource_reason(team, offer["give"]) + "，无法成交。"
	return ""


func trade(offer_id, team = 0):
	if paused or result != "":
		return false
	var reason = trade_reason(offer_id, team)
	if reason != "":
		if team == 0:
			_sfx("deny")
			_log(reason)
		return false
	var offer = market_offer(offer_id)
	_pay(team, offer["give"])
	for key in offer["get"]:
		resources[team][key] += offer["get"][key]
	var names = {"money": "资金", "industry": "工业", "food": "粮食"}
	var give_parts = []
	for key in offer["give"]:
		give_parts.append("%d %s" % [offer["give"][key], names[key]])
	var get_parts = []
	for key in offer["get"]:
		get_parts.append("%d %s" % [offer["get"][key], names[key]])
	_log("交易成交（%s）：%s → %s。" % [team_name(team), "、".join(give_parts), "、".join(get_parts)], team)
	if team == 0:
		_sfx("cash")
		var market = _first_market(0)
		if not market.is_empty():
			float_text(market["pos"], "+%s" % ["、".join(get_parts)], "ffe9a8")
	return true


func float_text(pos, text, color = "ffe9a8", team = 0):
	effects.append({"kind": "text", "pos": pos, "text": str(text), "time": 1.4, "duration": 1.4, "color": color, "team": team})


func _sfx(name, team = 0):
	if team > 0:
		return
	sfx.emit(name)


func _log(message, audience = -1):
	if audience > 0:
		return
	history.append("%02d:%02d  %s" % [int(elapsed) / 60, int(elapsed) % 60, message])
	notice.emit(message)


func _finalize_match():
	stats["finalized"] = true
	for team3 in range(team_count):
		_maybe_last_stand(team3)
	stats["peak_population"] = maxi(int(stats.get("peak_population", 0)), population(0))
	var hq0 = _hq(0)
	if not hq0.is_empty():
		stats["hq_lowest"] = minf(float(stats.get("hq_lowest", 1.0)), float(hq0["hp"]) / float(config["buildings"]["hq"]["hp"]))
	else:
		stats["hq_lowest"] = 0.0
	_record_outcome(result.begins_with("胜利"))


func match_won():
	return result.begins_with("胜利")


func match_grade():
	if not match_won():
		return "C"
	var losses = int(stats.get("losses", 0))
	if elapsed <= 720.0 and losses <= 5:
		return "S"
	if elapsed <= 1080.0 and losses <= 15:
		return "A"
	return "B"


func match_medals():
	var medals = []
	var won = match_won()
	if won and (float(stats.get("hq_lowest", 1.0)) <= 0.3 or float(stats.get("enemy_max_progress", 0.0)) >= 90.0):
		medals.append("险胜")
	if not won and maxf(float(stats.get("max_financial", 0.0)), float(stats.get("max_military", 0.0))) >= 90.0:
		medals.append("惜败")
	if won and int(stats.get("losses", 0)) == 0:
		medals.append("零损失")
	if won and elapsed < 600.0:
		medals.append("闪电战")
	if won and result.contains("霸权") and int(stats.get("kills", 0)) <= 10:
		medals.append("经济制胜")
	if won and result.contains("征服"):
		medals.append("征服者")
	return medals


func results_summary():
	return {"result": result, "won": match_won(), "duration": elapsed, "kills": int(stats.get("kills", 0)), "losses": int(stats.get("losses", 0)), "captured": int(stats.get("captured", 0)), "purchased": int(stats.get("purchased", 0)), "peak_population": int(stats.get("peak_population", 0)), "earned_money": int(stats.get("earned_money", 0.0)), "max_financial": int(stats.get("max_financial", 0.0)), "max_military": int(stats.get("max_military", 0.0)), "grade": match_grade(), "medals": match_medals()}


func _grade_rank(grade):
	return {"": 0, "C": 1, "B": 2, "A": 3, "S": 4}.get(str(grade), 0)


func load_records():
	var file = FileAccess.open(RECORDS_PATH, FileAccess.READ)
	if file == null:
		return {}
	var data = file.get_var(false)
	return data if typeof(data) == TYPE_DICTIONARY else {}


func hard_unlocked():
	var records = load_records()
	for key in records:
		if str(key).begins_with("standard|") and int(records[key].get("wins", 0)) > 0:
			return true
	return false


func total_record():
	var plays = 0
	var wins = 0
	for key in load_records():
		var rec = load_records()[key]
		plays += int(rec.get("plays", 0))
		wins += int(rec.get("wins", 0))
	return {"plays": plays, "wins": wins}


func current_record():
	return load_records().get("%s|%d|%s" % [match_mode, team_count, nations[0]], {})


func _record_outcome(won):
	var records = load_records()
	var key = "%s|%d|%s" % [match_mode, team_count, nations[0]]
	var had_standard_win = false
	for k in records:
		if str(k).begins_with("standard|") and int(records[k].get("wins", 0)) > 0:
			had_standard_win = true
	var rec = records.get(key, {"plays": 0, "wins": 0, "best_time": 0.0, "best_grade": ""})
	rec["plays"] = int(rec.get("plays", 0)) + 1
	if won:
		rec["wins"] = int(rec.get("wins", 0)) + 1
		if float(rec.get("best_time", 0.0)) <= 0.0 or elapsed < float(rec["best_time"]):
			rec["best_time"] = elapsed
		if _grade_rank(match_grade()) > _grade_rank(rec.get("best_grade", "")):
			rec["best_grade"] = match_grade()
	if won and match_mode == "standard" and not had_standard_win:
		stats["unlocked_hard"] = true
	records[key] = rec
	DirAccess.make_dir_recursive_absolute("user://saves")
	var file = FileAccess.open(RECORDS_PATH, FileAccess.WRITE)
	if file != null:
		file.store_var(records)


func save_game():
	DirAccess.make_dir_recursive_absolute("user://saves")
	var file = FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		_log("保存失败。")
		return false
	file.store_var({"version": 3, "map_id": terrain_map.map_id, "match_mode": match_mode, "nations": nations, "techs": techs, "victory": victory, "research": researching, "research_remaining": research_remaining, "practice": practice, "entities": entities, "deposits": deposits, "districts": districts, "land_plots": land_plots, "resources": resources, "market_seed": market_seed, "market_clock": market_clock, "market_prices": market_prices, "next_id": next_id, "elapsed": elapsed, "income_clock": income_clock, "event_clock": event_clock, "ai_clock": ai_clock, "ai_economy_clock": ai_economy_clock, "ai_plan": ai_plan, "ai_plans_extra": ai_plans_extra, "eliminated": eliminated, "fog": fog.save_state(), "next_attack": next_attack, "rent_boost": rent_boost, "next_event_in": next_event_in, "pending_event": pending_event, "last_stand": last_stand, "event_timers": event_timers, "challenge": challenge, "challenge_code": challenge_code, "ai_personality": ai_personality, "ai_attack_clocks": ai_attack_clocks, "ai_final_push": ai_final_push, "history": history, "milestones": milestones, "result": result, "stats": stats, "rng_state": rng.state})
	_log("实时对局已保存。")
	return true


func load_game():
	var file = FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		_log("还没有实时对局存档。")
		return false
	var state = file.get_var(false)
	if not state is Dictionary or state.get("version", 0) not in [1, 2, 3]:
		_log("存档格式无效。")
		return false
	for key in ["entities", "deposits", "districts", "resources", "next_id", "elapsed", "income_clock", "event_clock", "ai_clock", "next_attack", "rent_boost", "history", "milestones", "result"]:
		if not state.has(key):
			return false
	for key in ["entities", "deposits", "districts", "resources", "next_id", "elapsed", "income_clock", "event_clock", "ai_clock", "next_attack", "rent_boost", "history", "milestones", "result"]:
		set(key, state[key])
	var normalized_resources = []
	for bundle in resources:
		normalized_resources.append(_resource_bundle(bundle))
	resources = normalized_resources
	terrain_map.configure(str(state.get("map_id", "classic")))
	land_plots = state.get("land_plots", [])
	if typeof(land_plots) != TYPE_ARRAY or land_plots.is_empty():
		land_plots = []
		for row in config.get("frontier_plots", []):
			var rect = row["rect"]
			land_plots.append({"id": int(row["id"]), "name": str(row["name"]), "area": Rect2(rect[0], rect[1], rect[2], rect[3]), "terrain": str(row.get("terrain", "wild")), "owner": -1, "cleared": false, "progress": 0.0, "deposit_id": -1})
	for plot in land_plots:
		var rect_value = plot.get("area", Rect2())
		if rect_value is Array:
			plot["area"] = Rect2(rect_value[0], rect_value[1], rect_value[2], rect_value[3])
		plot["owner"] = int(plot.get("owner", -1))
		plot["cleared"] = bool(plot.get("cleared", false))
		plot["progress"] = float(plot.get("progress", 0.0))
		plot["deposit_id"] = int(plot.get("deposit_id", -1))
	_initialize_forests()
	market_seed = int(state.get("market_seed", 14))
	frontier.normalize_farms(self)
	market_clock = float(state.get("market_clock", 0.0))
	market_prices = state.get("market_prices", {})
	if typeof(market_prices) != TYPE_DICTIONARY:
		_initialize_market_prices()
	else:
		for offer_id in config.get("trade", {}):
			market_prices[offer_id] = clampf(float(market_prices.get(offer_id, 1.0)), 0.65, 1.55)
	rng.state = state.get("rng_state", rng.state)
	challenge_code = str(state.get("challenge_code", ""))
	challenge = str(state.get("challenge", ""))
	if challenge != "" and not config.get("challenges", {}).has(challenge):
		challenge = ""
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
	large_layout.restore_ai(self)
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
	stats = state.get("stats", {})
	if typeof(stats) != TYPE_DICTIONARY:
		stats = {}
	for key in ["kills", "losses", "captured", "purchased", "peak_population", "earned_money", "max_financial", "max_military", "enemy_max_progress"]:
		stats[key] = float(stats.get(key, 0.0))
	stats["hq_lowest"] = float(stats.get("hq_lowest", 1.0))
	stats["finalized"] = result != ""
	last_stand = state.get("last_stand", {})
	if typeof(last_stand) != TYPE_DICTIONARY:
		last_stand = {}
	for i in range(team_count):
		var st = last_stand.get(i, {})
		last_stand[i] = {"used": bool(st.get("used", false)), "until": float(st.get("until", 0.0))}
	ai_personality = state.get("ai_personality", {})
	if typeof(ai_personality) != TYPE_DICTIONARY:
		ai_personality = {}
	ai_attack_clocks = state.get("ai_attack_clocks", {})
	if typeof(ai_attack_clocks) != TYPE_DICTIONARY:
		ai_attack_clocks = {}
	ai_final_push = state.get("ai_final_push", {})
	if typeof(ai_final_push) != TYPE_DICTIONARY:
		ai_final_push = {}
	for team in range(1, team_count):
		if not ai_personality.has(team):
			ai_personality[team] = "balanced"
		if not ai_attack_clocks.has(team):
			ai_attack_clocks[team] = next_attack
	ai_attack_announced = {}
	next_event_in = float(state.get("next_event_in", 0.0))
	pending_event = state.get("pending_event", {})
	if typeof(pending_event) != TYPE_DICTIONARY:
		pending_event = {}
	event_timers = state.get("event_timers", {})
	if typeof(event_timers) != TYPE_DICTIONARY:
		event_timers = {}
	for key in ["train_discount", "food_penalty", "build_boost", "plague", "war_fever", "gold_fever"]:
		event_timers[key] = float(event_timers.get(key, 0.0))
	ai_economy_clock = float(state.get("ai_economy_clock", 0.0))
	ai_plan = state.get("ai_plan", {}).duplicate(true)
	for d in districts:
		territory.initialize(d)
	effects.clear()
	paused = true
	for e in entities:
		tasks.normalize(e)
		if is_unit(e) and not e.has("nav_goal") and not e["path"].is_empty():
			e["nav_goal"] = e["path"][-1]
	rebuild_navigation()
	traffic.restore_standing_positions(self)
	fog.restore(self, state.get("fog", {}))
	restarted.emit()
	_log("已读取实时对局，当前暂停；按空格继续。")
	return true
