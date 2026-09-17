extends Node

signal changed
signal log_added(message)

const HUMAN_INDEX = 0
const LEVEL_MULTIPLIERS = [1.0, 1.5, 2.2]
const SAVE_FOLDER = "saves"
const SAVE_PATH = "user://saves/m0_autosave.json"

var rng = RandomNumberGenerator.new()
var tile_defs = {}
var card_defs = {}
var tech_defs = {}
var players = []
var map_tiles = []
var current_player_index = 0
var turn_number = 1
var phase = "setup"
var remaining_move = 0
var action_points = 0
var selected_tile_index = -1
var current_roll = [0, 0]
var winner_text = ""
var log = []


func start_new_game(seed_value = -1):
	if seed_value < 0:
		rng.randomize()
	else:
		rng.seed = seed_value
	_load_definitions()
	_build_players()
	_build_map()
	current_player_index = 0
	turn_number = 1
	winner_text = ""
	log.clear()
	selected_tile_index = players[0]["position"]
	_start_turn()
	_add_log("新局开始：目标是在金融与军事双中心同时达到 100，并维持 4 回合。", "system")
	emit_signal("changed")


func is_human_turn():
	return current_player_index == HUMAN_INDEX and winner_text == ""


func get_current_player():
	if players.is_empty():
		return {}
	return players[current_player_index]


func get_selected_tile():
	if selected_tile_index < 0 or selected_tile_index >= map_tiles.size():
		return {}
	return map_tiles[selected_tile_index]


func select_tile(tile_index):
	if tile_index < 0 or tile_index >= map_tiles.size():
		return
	selected_tile_index = tile_index
	emit_signal("changed")


func roll_dice():
	if not is_human_turn() or phase != "roll":
		return
	_roll_for_current_player()
	emit_signal("changed")


func move_to_tile(tile_index):
	if not is_human_turn() or phase != "move" or remaining_move <= 0:
		select_tile(tile_index)
		return

	var player = get_current_player()
	var current_tile = map_tiles[player["position"]]
	if not current_tile["neighbors"].has(tile_index):
		_add_log("只能移动到相邻格。", "move")
		select_tile(tile_index)
		return

	_move_current_player_to(tile_index)
	if remaining_move <= 0 or _is_forced_stop(tile_index):
		_land_current_player()
	emit_signal("changed")


func hold_remaining_move():
	if not is_human_turn() or phase != "move":
		return
	var player = get_current_player()
	var cap = _move_reserve_cap(player)
	player["reserved_move"] = min(cap, player["reserved_move"] + remaining_move)
	_add_log("%s 保留 %d 移动点到下回合。" % [player["name"], remaining_move], "move")
	remaining_move = 0
	_land_current_player()
	emit_signal("changed")


func buy_current_tile():
	if not is_human_turn() or phase != "action" or action_points <= 0:
		return
	var tile = map_tiles[get_current_player()["position"]]
	var tile_def = tile_defs[tile["type"]]
	if tile["owner"] != -1:
		_add_log("该地块已有归属，不能购买。", "economy")
		return
	if tile_def.get("tags", []).has("special") or tile_def.get("tags", []).has("world_core"):
		_add_log("特殊格和世界中心不能直接购买。", "economy")
		return

	var player = get_current_player()
	var cost = int(tile_def.get("cost", 0))
	if player["resources"]["money"] < cost:
		_add_log("资金不足，无法购买。", "economy")
		return

	player["resources"]["money"] -= cost
	tile["owner"] = current_player_index
	tile["level"] = 1
	tile["control"] = 50
	action_points -= 1
	_add_log("%s 购买了 %s。" % [player["name"], tile["name"]], "economy")
	_update_all_progress()
	_check_victory()
	emit_signal("changed")


func upgrade_current_tile():
	if not is_human_turn() or phase != "action" or action_points <= 0:
		return
	var player = get_current_player()
	var tile = map_tiles[player["position"]]
	if tile["owner"] != current_player_index:
		_add_log("只能升级自己的当前地块。", "economy")
		return
	if tile["level"] <= 0 or tile["level"] >= 3:
		_add_log("该地块无法继续升级。", "economy")
		return

	var tile_def = tile_defs[tile["type"]]
	var costs = tile_def.get("upgrade_cost", [])
	if costs.size() < tile["level"]:
		_add_log("该地块没有升级配置。", "economy")
		return

	var cost = int(costs[tile["level"] - 1])
	if player["resources"]["money"] < cost:
		_add_log("资金不足，无法升级。", "economy")
		return

	player["resources"]["money"] -= cost
	tile["level"] += 1
	action_points -= 1
	_add_log("%s 将 %s 升至 Lv%d。" % [player["name"], tile["name"], tile["level"]], "economy")
	_update_all_progress()
	_check_victory()
	emit_signal("changed")


func attack_current_tile():
	if not is_human_turn() or phase != "action" or action_points <= 0:
		return
	_attack_tile_at_position(current_player_index)
	emit_signal("changed")


func run_auction_from_current_tile():
	if not is_human_turn() or phase != "action" or action_points <= 0:
		return
	var tile = map_tiles[get_current_player()["position"]]
	var tags = tile_defs[tile["type"]].get("tags", [])
	if not tags.has("auction") and not tags.has("world_core"):
		_add_log("当前格不能发起竞标。", "auction")
		return
	_run_auction(current_player_index)
	action_points -= 1
	emit_signal("changed")


func start_research(tech_id):
	if not is_human_turn() or phase != "action" or action_points <= 0:
		return
	if _start_research_for_player(current_player_index, tech_id):
		action_points -= 1
		emit_signal("changed")


func play_card(card_index, target_player_index = -1):
	if not is_human_turn() or winner_text != "":
		return
	var player = get_current_player()
	if card_index < 0 or card_index >= player["hand"].size():
		return
	if player["cards_played"] >= 3:
		_add_log("每回合最多打出 3 张卡。", "card")
		return

	var card_id = player["hand"][card_index]
	var card = card_defs[card_id]
	player["hand"].remove_at(card_index)
	player["cards_played"] += 1
	_add_log("%s 打出卡牌：%s。" % [player["name"], card["name"]], "card")
	_apply_card_effects(current_player_index, card, target_player_index)
	_update_all_progress()
	_check_victory()
	emit_signal("changed")


func end_turn():
	if not is_human_turn() or phase == "move":
		return
	_finish_current_turn()
	if winner_text != "":
		emit_signal("changed")
		return
	_advance_to_next_player()
	_start_turn()
	_run_ai_until_human()
	emit_signal("changed")


func save_game():
	if players.is_empty():
		return false
	var user_dir = DirAccess.open("user://")
	if user_dir != null and not user_dir.dir_exists(SAVE_FOLDER):
		user_dir.make_dir_recursive(SAVE_FOLDER)
	var file = FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		_add_log("保存失败：无法写入存档。", "system")
		emit_signal("changed")
		return false

	var state = {
		"version": 1,
		"players": players,
		"map_tiles": map_tiles,
		"current_player_index": current_player_index,
		"turn_number": turn_number,
		"phase": phase,
		"remaining_move": remaining_move,
		"action_points": action_points,
		"selected_tile_index": selected_tile_index,
		"current_roll": current_roll,
		"winner_text": winner_text,
		"log": log
	}
	file.store_string(JSON.stringify(state))
	_add_log("已保存当前对局。", "system")
	emit_signal("changed")
	return true


func load_game():
	if not FileAccess.file_exists(SAVE_PATH):
		_add_log("没有找到可读取的存档。", "system")
		emit_signal("changed")
		return false

	var file = FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		_add_log("读取失败：无法打开存档。", "system")
		emit_signal("changed")
		return false

	var parsed = JSON.parse_string(file.get_as_text())
	if parsed == null:
		_add_log("读取失败：存档格式无效。", "system")
		emit_signal("changed")
		return false

	_load_definitions()
	players = parsed.get("players", [])
	map_tiles = parsed.get("map_tiles", [])
	_normalize_map_numbers()
	current_player_index = int(parsed.get("current_player_index", 0))
	turn_number = int(parsed.get("turn_number", 1))
	phase = str(parsed.get("phase", "roll"))
	remaining_move = int(parsed.get("remaining_move", 0))
	action_points = int(parsed.get("action_points", 0))
	selected_tile_index = int(parsed.get("selected_tile_index", 0))
	current_roll = parsed.get("current_roll", [0, 0])
	winner_text = str(parsed.get("winner_text", ""))
	log = parsed.get("log", [])
	_add_log("已读取存档。", "system")
	_update_all_progress()
	emit_signal("changed")
	return true


func has_save_game():
	return FileAccess.file_exists(SAVE_PATH)


func get_available_techs(player_index):
	if player_index < 0 or player_index >= players.size():
		return []
	var player = players[player_index]
	if not player.get("current_research", {}).is_empty():
		return []
	var result = []
	for tech in ConfigLoader.get_items("tech"):
		if not player.get("researched_techs", []).has(tech["id"]):
			result.append(tech)
	return result


func can_start_research(player_index, tech_id):
	if player_index < 0 or player_index >= players.size():
		return false
	if not tech_defs.has(tech_id):
		return false
	var player = players[player_index]
	if player.get("researched_techs", []).has(tech_id):
		return false
	if not player.get("current_research", {}).is_empty():
		return false
	return _can_afford_cost(player_index, tech_defs[tech_id].get("cost", {}))


func _load_definitions():
	ConfigLoader.load_all()
	tile_defs.clear()
	for item in ConfigLoader.get_items("tiles"):
		tile_defs[item["id"]] = item

	card_defs.clear()
	for item in ConfigLoader.get_items("cards"):
		card_defs[item["id"]] = item

	tech_defs.clear()
	for item in ConfigLoader.get_items("tech"):
		tech_defs[item["id"]] = item


func _build_players():
	players.clear()
	for country in ConfigLoader.get_items("countries"):
		var resources = country.get("initial_resources", {}).duplicate(true)
		for resource_id in ["money", "industry", "food", "population", "influence"]:
			resources[resource_id] = int(resources.get(resource_id, 0))

		var player = {
			"id": country["id"],
			"name": country["name"],
			"short_name": country["short_name"],
			"symbol": country["symbol"],
			"color": country["color"],
			"human": country.get("human", false),
			"resources": resources,
			"military": int(country.get("initial_military", 0)),
			"deterrence": int(country.get("initial_deterrence", 0)),
			"morale": 55,
			"position": int(country.get("start_tile", 0)),
			"reserved_move": 0,
			"hand": [],
			"cards_played": 0,
			"battle_bonus": 0,
			"researched_techs": [],
			"current_research": {},
			"financial_shield": false,
			"financial_reflect": false,
			"ceasefire": 0,
			"financial_progress": 0,
			"military_progress": 0,
			"center_hold": 0
		}
		players.append(player)

	for player_index in range(players.size()):
		for i in range(4):
			_draw_card(player_index)


func _build_map():
	map_tiles.clear()
	var raw_tiles = ConfigLoader.get_config("map").get("tiles", [])
	for raw_tile in raw_tiles:
		var owner_index = -1
		var owner_value = raw_tile.get("owner", null)
		if owner_value != null:
			owner_index = _player_index_by_id(str(owner_value))

		var level = int(raw_tile.get("level", 0))
		if owner_index != -1 and level == 0:
			level = 1

		map_tiles.append({
			"id": raw_tile["id"],
			"name": raw_tile["name"],
			"type": raw_tile["type"],
			"region": raw_tile.get("region", ""),
			"owner": owner_index,
			"level": level,
			"control": 50 if owner_index != -1 else 0,
			"neighbors": raw_tile.get("neighbors", [])
		})
	_normalize_map_numbers()


func _player_index_by_id(country_id):
	for i in range(players.size()):
		if players[i]["id"] == country_id:
			return i
	return -1


func _normalize_map_numbers():
	# JSON numbers are floats; Array.has must compare integer tile IDs from UI signals.
	for tile in map_tiles:
		for key in ["owner", "level", "control"]:
			tile[key] = int(tile[key])
		var neighbors = []
		for neighbor in tile["neighbors"]:
			neighbors.append(int(neighbor))
		tile["neighbors"] = neighbors
	for player in players:
		player["position"] = int(player["position"])


func _start_turn():
	if winner_text != "":
		return
	var player = get_current_player()
	phase = "roll"
	remaining_move = 0
	action_points = 0
	current_roll = [0, 0]
	player["cards_played"] = 0
	player["battle_bonus"] = 0
	if player["ceasefire"] > 0:
		player["ceasefire"] -= 1
	_progress_research(current_player_index)
	_collect_income(current_player_index)
	_draw_card(current_player_index)
	if _has_tech(current_player_index, "ai_decision") and turn_number % 3 == 0:
		player["reserved_move"] = min(_move_reserve_cap(player), player["reserved_move"] + 2)
		_add_log("%s 的 AI 决策提供 2 点预留移动点。" % player["name"], "tech")
	_update_all_progress()
	_check_victory()
	_add_log("第 %d 回合，轮到 %s。" % [turn_number, player["name"]], "turn")


func _finish_current_turn():
	var player = get_current_player()
	if remaining_move > 0:
		player["reserved_move"] = min(_move_reserve_cap(player), player["reserved_move"] + remaining_move)
	remaining_move = 0
	phase = "end"
	_update_all_progress()
	_check_victory(current_player_index)


func _advance_to_next_player():
	current_player_index = (current_player_index + 1) % players.size()
	if current_player_index == 0:
		turn_number += 1
		var max_rounds = int(ConfigLoader.get_config("victory").get("max_rounds", 60))
		if turn_number > max_rounds:
			_finish_time_victory()


func _run_ai_until_human():
	while winner_text == "" and current_player_index != HUMAN_INDEX:
		_ai_take_turn(current_player_index)
		_finish_current_turn()
		if winner_text != "":
			break
		_advance_to_next_player()
		_start_turn()


func _ai_take_turn(player_index):
	_roll_for_current_player()
	while phase == "move" and remaining_move > 0:
		var player = players[player_index]
		var neighbors = map_tiles[player["position"]]["neighbors"]
		var next_tile = neighbors[rng.randi_range(0, neighbors.size() - 1)]
		_move_current_player_to(next_tile)
		if remaining_move <= 0 or _is_forced_stop(next_tile):
			_land_current_player()

	var player = players[player_index]
	if phase != "action":
		_land_current_player()

	_ai_play_one_card(player_index)
	_ai_try_research(player_index)
	_ai_take_tile_action(player_index)


func _ai_play_one_card(player_index):
	var player = players[player_index]
	if player["hand"].is_empty():
		return
	var card_index = _ai_choose_card_index(player_index)
	if card_index == -1:
		return
	var card_id = player["hand"][card_index]
	var card = card_defs[card_id]
	player["hand"].remove_at(card_index)
	_add_log("%s 打出卡牌：%s。" % [player["name"], card["name"]], "card")
	_apply_card_effects(player_index, card, _choose_enemy_target(player_index))


func _ai_choose_card_index(player_index):
	var player = players[player_index]
	var best_index = -1
	var best_score = -999999.0
	for i in range(player["hand"].size()):
		var card = card_defs[player["hand"][i]]
		var score = _ai_score_card(player_index, card)
		if score > best_score:
			best_score = score
			best_index = i
	if best_score < 5.0:
		return -1
	return best_index


func _ai_score_card(player_index, card):
	var player = players[player_index]
	var target_index = _choose_enemy_target(player_index)
	var target = players[target_index] if target_index != -1 else {}
	var score = 0.0
	for effect in card.get("effects", []):
		match effect.get("kind", ""):
			"resource_delta":
				var resource_id = effect.get("resource", "")
				var amount = int(effect.get("amount", 0))
				if amount > 0:
					if resource_id == "money":
						score += amount / 60.0
						if player["resources"]["money"] < 500:
							score += 8.0
					elif resource_id == "industry" and player["resources"]["industry"] < 120:
						score += amount / 8.0
					elif resource_id == "food" and player["resources"]["food"] < 50:
						score += amount / 8.0
					elif resource_id == "influence":
						score += amount / 6.0
				elif resource_id == "money" and player["resources"]["money"] + amount < 150:
					score -= 20.0
			"military_delta":
				score += int(effect.get("amount", 0)) / 3.0
				if target_index != -1 and player["military"] < target["military"]:
					score += 8.0
			"deterrence_delta":
				score += int(effect.get("amount", 0)) / 4.0
			"morale_delta":
				if player["morale"] < 45 or int(effect.get("amount", 0)) > 0:
					score += abs(int(effect.get("amount", 0))) / 2.0
			"financial_attack", "percent_attack":
				if target_index != -1:
					score += 18.0 + target["resources"]["money"] / 200.0
			"add_shield":
				if player["resources"]["money"] > 600:
					score += 10.0
			"battle_bonus":
				var tile = map_tiles[player["position"]]
				score += 25.0 if tile["owner"] != -1 and tile["owner"] != player_index else 4.0
			"tile_takeover":
				var tile = map_tiles[player["position"]]
				score += 35.0 if tile["owner"] != -1 and tile["owner"] != player_index else -15.0
			"extra_move":
				score += 6.0
			"ceasefire":
				if target_index != -1 and player["military"] < target["military"]:
					score += 12.0
	return score


func _ai_try_research(player_index):
	if action_points <= 0:
		return
	var available = get_available_techs(player_index)
	var best_id = ""
	var best_score = -999999.0
	for tech in available:
		if not _can_afford_cost(player_index, tech.get("cost", {})):
			continue
		var score = _ai_score_tech(player_index, tech)
		if score > best_score:
			best_score = score
			best_id = tech["id"]
	if best_id != "" and _start_research_for_player(player_index, best_id):
		action_points -= 1


func _ai_score_tech(player_index, tech):
	var player = players[player_index]
	var score = 10.0
	match tech.get("branch", ""):
		"economy":
			score += 12.0 if player["resources"]["money"] < 900 else 6.0
		"military":
			score += 12.0 if player["military"] < 90 else 7.0
		"financial":
			score += 10.0 + player["financial_progress"] / 10.0
		"info":
			score += 8.0 + player["resources"]["influence"] / 20.0
	score -= int(tech.get("duration", 1)) * 1.5
	return score


func _start_research_for_player(player_index, tech_id):
	if not can_start_research(player_index, tech_id):
		if player_index == HUMAN_INDEX:
			_add_log("无法开始研发：科技已完成、正在研发其他科技，或资源不足。", "tech")
		return false
	var player = players[player_index]
	var tech = tech_defs[tech_id]
	var cost = tech.get("cost", {})
	for resource_id in cost.keys():
		player["resources"][resource_id] = max(0, int(player["resources"].get(resource_id, 0)) - int(cost[resource_id]))
	player["current_research"] = {
		"id": tech_id,
		"remaining": int(tech.get("duration", 1))
	}
	_add_log("%s 开始研发：%s。" % [player["name"], tech["name"]], "tech")
	return true


func _progress_research(player_index):
	var player = players[player_index]
	var research = player.get("current_research", {})
	if research.is_empty():
		return
	research["remaining"] = max(0, int(research.get("remaining", 0)) - 1)
	player["current_research"] = research
	if int(research["remaining"]) > 0:
		_add_log("%s 的研发继续推进：%s，剩余 %d 回合。" % [player["name"], tech_defs[research["id"]]["name"], research["remaining"]], "tech")
		return
	_complete_research(player_index, research["id"])


func _complete_research(player_index, tech_id):
	var player = players[player_index]
	if not player["researched_techs"].has(tech_id):
		player["researched_techs"].append(tech_id)
	player["current_research"] = {}
	var tech = tech_defs[tech_id]
	if tech_id == "strategic_deterrence":
		player["deterrence"] = clamp(player["deterrence"] + 20, 0, _deterrence_cap(player_index))
	_add_log("%s 完成科技：%s。" % [player["name"], tech["name"]], "tech")


func _can_afford_cost(player_index, cost):
	var player = players[player_index]
	for resource_id in cost.keys():
		if int(player["resources"].get(resource_id, 0)) < int(cost[resource_id]):
			return false
	return true


func _has_tech(player_index, tech_id):
	if player_index < 0 or player_index >= players.size():
		return false
	return players[player_index].get("researched_techs", []).has(tech_id)


func _ai_take_tile_action(player_index):
	var player = players[player_index]
	var tile = map_tiles[player["position"]]
	var tile_def = tile_defs[tile["type"]]
	var tags = tile_def.get("tags", [])

	if tags.has("auction") or tags.has("world_core"):
		_run_auction(player_index)
		return

	if tile["owner"] == -1 and not tags.has("special"):
		var cost = int(tile_def.get("cost", 0))
		if cost > 0 and player["resources"]["money"] >= cost:
			player["resources"]["money"] -= cost
			tile["owner"] = player_index
			tile["level"] = 1
			tile["control"] = 50
			_add_log("%s 购买了 %s。" % [player["name"], tile["name"]], "economy")
			return

	if tile["owner"] == player_index and tile["level"] > 0 and tile["level"] < 3:
		var costs = tile_def.get("upgrade_cost", [])
		if costs.size() >= tile["level"]:
			var upgrade_cost = int(costs[tile["level"] - 1])
			if player["resources"]["money"] >= upgrade_cost and rng.randf() < 0.55:
				player["resources"]["money"] -= upgrade_cost
				tile["level"] += 1
				_add_log("%s 升级了 %s。" % [player["name"], tile["name"]], "economy")
				return

	if tile["owner"] != -1 and tile["owner"] != player_index and player["military"] > players[tile["owner"]]["military"] * 0.45:
		_attack_tile_at_position(player_index)


func _roll_for_current_player():
	var player = get_current_player()
	var d1 = rng.randi_range(1, 6)
	var d2 = rng.randi_range(1, 6)
	current_roll = [d1, d2]
	remaining_move = d1 + d2 + player["reserved_move"]
	if d1 == d2:
		remaining_move += 2
	player["reserved_move"] = 0
	phase = "move"
	_add_log("%s 掷出 %d + %d，获得 %d 移动点。" % [player["name"], d1, d2, remaining_move], "move")


func _move_current_player_to(tile_index):
	var player = get_current_player()
	player["position"] = tile_index
	selected_tile_index = tile_index
	remaining_move -= 1
	_resolve_pass_tile(current_player_index, tile_index)


func _land_current_player():
	var player = get_current_player()
	phase = "action"
	action_points = _base_action_points(player)
	var tile = map_tiles[player["position"]]
	_add_log("%s 停留在 %s。" % [player["name"], tile["name"]], "move")
	_resolve_landing_effect(current_player_index, tile)


func _resolve_pass_tile(player_index, tile_index):
	var tile = map_tiles[tile_index]
	var owner = int(tile.get("owner", -1))
	if owner == -1:
		return
	if owner == player_index:
		var reward = int(_tile_money_yield(tile) * 0.2)
		if reward > 0:
			players[player_index]["resources"]["money"] += reward
		return

	var rent = min(150, int(_tile_money_yield(tile) * 0.5))
	if rent <= 0:
		return
	var payer = players[player_index]
	var receiver = players[owner]
	var actual = min(rent, payer["resources"]["money"])
	payer["resources"]["money"] -= actual
	receiver["resources"]["money"] += actual
	_add_log("%s 经过 %s，向 %s 支付过路费 %d。" % [payer["name"], tile["name"], receiver["name"], actual], "economy")


func _resolve_landing_effect(player_index, tile):
	var tile_type = tile["type"]
	if tile_type == "opportunity":
		_draw_card(player_index)
		_add_log("%s 获得 1 张机会卡。" % players[player_index]["name"], "card")
	elif tile_type == "event":
		var amount = rng.randi_range(80, 180)
		players[player_index]["resources"]["money"] += amount
		_add_log("事件结算：%s 获得临时资金 %d。" % [players[player_index]["name"], amount], "event")


func _collect_income(player_index):
	var player = players[player_index]
	var before = player["resources"].duplicate()
	var income = {"money": 0, "industry": 0, "food": 0, "population": 0, "influence": 0}
	var military_gain = 0
	var deterrence_gain = 0

	for tile in map_tiles:
		if tile["owner"] != player_index or tile["level"] <= 0:
			continue
		var tile_def = tile_defs[tile["type"]]
		var multiplier = LEVEL_MULTIPLIERS[min(tile["level"] - 1, LEVEL_MULTIPLIERS.size() - 1)]
		for resource_id in tile_def.get("yield", {}).keys():
			var amount = int(round(float(tile_def["yield"][resource_id]) * multiplier * _tech_yield_multiplier(player_index, tile, resource_id)))
			if resource_id == "military":
				military_gain += amount
			elif resource_id == "deterrence":
				deterrence_gain += amount
			else:
				income[resource_id] = income.get(resource_id, 0) + amount
		for resource_id in tile_def.get("upkeep", {}).keys():
			income[resource_id] = income.get(resource_id, 0) + int(tile_def["upkeep"][resource_id])

	if _has_tech(player_index, "market"):
		income["money"] = int(round(income["money"] * 1.1))
	if _has_tech(player_index, "industrialization"):
		income["industry"] = int(round(income["industry"] * 1.1))
	if _has_tech(player_index, "information"):
		income["influence"] = int(round(income["influence"] * 1.1))
	if _has_tech(player_index, "conscription"):
		military_gain = int(round(military_gain * 1.1))

	for resource_id in income.keys():
		player["resources"][resource_id] = max(0, int(player["resources"].get(resource_id, 0)) + int(income[resource_id]))

	player["military"] = max(0, player["military"] + military_gain)
	player["deterrence"] = clamp(player["deterrence"] + deterrence_gain - 1, 0, _deterrence_cap(player_index))

	var food_need = int(ceil(float(player["resources"]["population"]) * 0.5))
	if player["resources"]["food"] >= food_need:
		player["resources"]["food"] -= food_need
	else:
		player["resources"]["food"] = 0
		player["morale"] = max(0, player["morale"] - 5)
		_add_log("%s 粮食不足，民心下降。" % player["name"], "economy")
	var resource_names = {"money": "资金", "industry": "工业", "food": "粮食", "population": "人口", "influence": "影响力"}
	var changes = []
	for resource_id in resource_names:
		var delta = int(player["resources"][resource_id] - before[resource_id])
		changes.append("%s %s%d" % [resource_names[resource_id], "+" if delta >= 0 else "", delta])
	_add_log("%s 回合净收支（含维护与粮食消耗）：%s。" % [player["name"], "，".join(changes)], "economy")


func _draw_card(player_index):
	var card_ids = card_defs.keys()
	if card_ids.is_empty():
		return
	var player = players[player_index]
	if player["hand"].size() >= 9:
		return
	var random_id = card_ids[rng.randi_range(0, card_ids.size() - 1)]
	player["hand"].append(random_id)


func _apply_card_effects(player_index, card, target_player_index = -1):
	for effect in card.get("effects", []):
		_apply_effect(player_index, card, effect, target_player_index)


func _apply_effect(player_index, card, effect, target_player_index = -1):
	var player = players[player_index]
	var target_index = player_index
	if card.get("target", "self") == "enemy":
		target_index = target_player_index if _is_valid_enemy_target(player_index, target_player_index) else _choose_enemy_target(player_index)

	match effect.get("kind", ""):
		"resource_delta":
			var resource_id = effect["resource"]
			var amount = int(effect["amount"])
			player["resources"][resource_id] = max(0, int(player["resources"].get(resource_id, 0)) + amount)
		"military_delta":
			player["military"] = max(0, player["military"] + int(effect["amount"]))
		"deterrence_delta":
			player["deterrence"] = clamp(player["deterrence"] + int(effect["amount"]), 0, _deterrence_cap(player_index))
		"morale_delta":
			player["morale"] = clamp(player["morale"] + int(effect["amount"]), 0, 100)
		"draw_cards":
			for i in range(int(effect["amount"])):
				_draw_card(player_index)
		"extra_move":
			player["reserved_move"] = min(_move_reserve_cap(player), player["reserved_move"] + int(effect["amount"]))
		"battle_bonus":
			player["battle_bonus"] += int(effect["amount"])
		"add_shield":
			if effect.get("shield", "") == "reflect":
				player["financial_reflect"] = true
			else:
				player["financial_shield"] = true
		"financial_attack":
			_apply_financial_attack(player_index, target_index, int(effect["amount"]), int(effect.get("gain", 0)))
		"percent_attack":
			_apply_percent_attack(player_index, target_index, float(effect["percent"]), float(effect.get("self_percent", 0.0)))
		"tile_takeover":
			_try_tile_takeover(player_index, float(effect.get("chance", 0.0)))
		"ceasefire":
			player["ceasefire"] = max(player["ceasefire"], int(effect.get("turns", 1)))


func _apply_financial_attack(attacker_index, target_index, amount, gain):
	if target_index == -1:
		return
	if _has_tech(attacker_index, "leverage_tools"):
		amount = int(round(amount * 1.15))
		gain = int(round(gain * 1.15))
	var attacker = players[attacker_index]
	var target = players[target_index]
	if target["financial_reflect"]:
		target["financial_reflect"] = false
		var reflected = int(amount * 0.5)
		attacker["resources"]["money"] = max(0, attacker["resources"]["money"] - reflected)
		_add_log("%s 的央行干预反弹了金融攻击，%s 损失 %d。" % [target["name"], attacker["name"], reflected], "card")
		return
	if target["financial_shield"]:
		target["financial_shield"] = false
		amount = int(amount * 0.4)
	var actual = min(amount, target["resources"]["money"])
	target["resources"]["money"] -= actual
	attacker["resources"]["money"] += gain
	_add_log("%s 对 %s 发动金融打击：目标资金 -%d。" % [attacker["name"], target["name"], actual], "card")


func _apply_percent_attack(attacker_index, target_index, percent, self_percent):
	if target_index == -1:
		return
	var attacker = players[attacker_index]
	var target = players[target_index]
	var damage = int(target["resources"]["money"] * percent)
	var self_damage = int(attacker["resources"]["money"] * self_percent)
	target["resources"]["money"] = max(0, target["resources"]["money"] - damage)
	attacker["resources"]["money"] = max(0, attacker["resources"]["money"] - self_damage)
	_add_log("%s 引爆金融核弹：%s -%d 资金，自身 -%d。" % [attacker["name"], target["name"], damage, self_damage], "card")


func _try_tile_takeover(player_index, chance):
	var player = players[player_index]
	var tile = map_tiles[player["position"]]
	if tile["owner"] == -1 or tile["owner"] == player_index:
		_add_log("杠杆收购没有合适目标。", "card")
		return
	if rng.randf() <= chance:
		var old_owner = players[tile["owner"]]["name"]
		tile["owner"] = player_index
		tile["control"] = 35
		_add_log("%s 从 %s 手中收购了 %s。" % [player["name"], old_owner, tile["name"]], "card")
	else:
		_add_log("%s 的杠杆收购失败。" % player["name"], "card")


func _choose_enemy_target(player_index):
	var best_index = -1
	var best_score = -999999
	for i in range(players.size()):
		if i == player_index:
			continue
		var score = _score_player(i)
		if score > best_score:
			best_score = score
			best_index = i
	return best_index


func _is_valid_enemy_target(player_index, target_player_index):
	return target_player_index >= 0 and target_player_index < players.size() and target_player_index != player_index


func _attack_tile_at_position(attacker_index):
	var attacker = players[attacker_index]
	var tile = map_tiles[attacker["position"]]
	var defender_index = int(tile.get("owner", -1))
	if defender_index == -1 or defender_index == attacker_index:
		_add_log("当前地块没有敌方守军。", "battle")
		return
	var defender = players[defender_index]
	if attacker["ceasefire"] > 0:
		_add_log("%s 仍处于停火状态，不能主动开战。" % attacker["name"], "battle")
		return
	if attacker["military"] <= 0:
		_add_log("%s 没有可投入军力。" % attacker["name"], "battle")
		return

	var tile_def = tile_defs[tile["type"]]
	var attack_commit = min(attacker["military"], max(8, int(attacker["military"] * 0.35)))
	var defend_commit = min(defender["military"], max(6, int(defender["military"] * 0.25) + int(tile_def.get("defense", 0))))
	var attack_power = _roll_2d6() + attack_commit + attacker["battle_bonus"] + (1 if _has_tech(attacker_index, "mechanized") else 0)
	var defense_power = _roll_2d6() + defend_commit + int(tile_def.get("defense", 0)) + tile["level"] * 2 + int(defender["morale"] / 10) + (1 if _has_tech(defender_index, "mechanized") else 0)
	var delta = attack_power - defense_power
	var attacker_wins = delta > 0
	var abs_delta = abs(delta)
	var loss = _loss_rates(abs_delta)

	if attacker_wins:
		attacker["military"] = max(0, attacker["military"] - int(ceil(attack_commit * loss["winner"])))
		defender["military"] = max(0, defender["military"] - int(ceil(defend_commit * loss["loser"])))
		tile["owner"] = attacker_index
		tile["control"] = 40
		attacker["deterrence"] = clamp(attacker["deterrence"] + 5, 0, _deterrence_cap(attacker_index))
		defender["deterrence"] = max(0, defender["deterrence"] - 5)
		_add_log("%s 攻占 %s，战力差 %d。" % [attacker["name"], tile["name"], delta], "battle")
	else:
		attacker["military"] = max(0, attacker["military"] - int(ceil(attack_commit * loss["loser"])))
		defender["military"] = max(0, defender["military"] - int(ceil(defend_commit * loss["winner"])))
		defender["morale"] = clamp(defender["morale"] + 3, 0, 100)
		_add_log("%s 进攻 %s 失败，战力差 %d。" % [attacker["name"], tile["name"], delta], "battle")

	action_points = max(0, action_points - 1)
	attacker["battle_bonus"] = 0
	_update_all_progress()
	_check_victory()


func _loss_rates(abs_delta):
	var battle_config = ConfigLoader.get_config("battle").get("auto", {})
	for row in battle_config.get("loss_table", []):
		if abs_delta <= int(row["max_delta"]):
			return {"winner": float(row["winner_loss"]), "loser": float(row["loser_loss"])}
	return {"winner": 0.1, "loser": 0.7}


func _run_auction(initiator_index):
	var target_tile_index = _auction_target_tile()
	var target_tile = map_tiles[target_tile_index]
	var bids = []
	for i in range(players.size()):
		var player = players[i]
		var base = int(player["resources"]["money"] * rng.randf_range(0.18, 0.42))
		var influence_bid = int(player["resources"]["influence"] * 3 * rng.randf_range(0.3, 0.8))
		if i == initiator_index:
			base = int(base * 1.25)
		var bid = base + influence_bid
		if _has_tech(i, "big_data"):
			bid = int(round(bid * 1.1))
		bids.append({"player": i, "bid": max(0, bid)})

	bids.sort_custom(func(a, b): return a["bid"] > b["bid"])
	var winner = bids[0]["player"]
	for rank in range(bids.size()):
		var player_index = bids[rank]["player"]
		var bid = bids[rank]["bid"]
		var refund = 0.0
		if rank == 1:
			refund = 0.5
		elif rank >= 2:
			refund = 0.8
		var paid = int(bid * (1.0 - refund))
		players[player_index]["resources"]["money"] = max(0, players[player_index]["resources"]["money"] - paid)

	target_tile["owner"] = winner
	target_tile["level"] = 1
	target_tile["control"] = 50
	_add_log("竞标结算：%s 以 %d 控制 %s。" % [players[winner]["name"], bids[0]["bid"], target_tile["name"]], "auction")
	_update_all_progress()
	_check_victory()


func _auction_target_tile():
	var world_exchange_index = _tile_index_by_id("world_exchange")
	var world_military_index = _tile_index_by_id("world_military")
	if turn_number % 20 < 10:
		return world_exchange_index
	return world_military_index


func _tile_index_by_id(tile_id):
	for i in range(map_tiles.size()):
		if map_tiles[i]["id"] == tile_id:
			return i
	return 0


func _update_all_progress():
	for i in range(players.size()):
		var player = players[i]
		var financial_keys = 0
		var military_keys = 0
		var world_exchange_bonus = 0
		var world_military_bonus = 0
		for tile in map_tiles:
			if tile["owner"] != i:
				continue
			var tags = tile_defs[tile["type"]].get("tags", [])
			if tags.has("financial_key"):
				financial_keys += 1
			if tags.has("military_key"):
				military_keys += 1
			if tile["type"] == "world_exchange":
				world_exchange_bonus = 20
			if tile["type"] == "world_military_center":
				world_military_bonus = 20

		var tech_financial_bonus = 12 if _has_tech(i, "global_settlement") else 0
		var tech_military_bonus = 12 if _has_tech(i, "strategic_deterrence") else 0
		player["financial_progress"] = int(financial_keys * 12 + player["resources"]["money"] / 120 + player["resources"]["influence"] / 12 + world_exchange_bonus + tech_financial_bonus)
		player["military_progress"] = int(military_keys * 12 + player["military"] / 12 + player["deterrence"] / 12 + world_military_bonus + tech_military_bonus)


func _check_victory(ending_player_index = -1):
	if winner_text != "":
		return
	for player_index in range(players.size()):
		var player = players[player_index]
		if player["financial_progress"] >= 100 and player["military_progress"] >= 100:
			# Only the end of this country's turn advances its hold streak.
			if player_index == ending_player_index:
				player["center_hold"] += 1
			if player["center_hold"] >= 4:
				winner_text = "%s 达成双中心胜利。" % player["name"]
				_add_log(winner_text, "victory")
				return
		else:
			player["center_hold"] = 0


func _finish_time_victory():
	var best_index = 0
	var best_score = -999999
	for i in range(players.size()):
		var score = _score_player(i)
		if score > best_score:
			best_score = score
			best_index = i
	winner_text = "%s 达成时间胜利，积分 %d。" % [players[best_index]["name"], best_score]
	_add_log(winner_text, "victory")


func _score_player(player_index):
	var player = players[player_index]
	var tile_value = 0
	for tile in map_tiles:
		if tile["owner"] == player_index:
			tile_value += int(tile_defs[tile["type"]].get("cost", 120)) * max(1, tile["level"])
	return int(tile_value / 100 + player["financial_progress"] + player["military_progress"] + player["resources"]["money"] / 200)


func _tile_money_yield(tile):
	var tile_def = tile_defs[tile["type"]]
	var multiplier = LEVEL_MULTIPLIERS[min(max(tile["level"] - 1, 0), LEVEL_MULTIPLIERS.size() - 1)]
	return int(round(float(tile_def.get("yield", {}).get("money", 0)) * multiplier))


func _tech_yield_multiplier(player_index, tile, resource_id):
	var multiplier = 1.0
	if _has_tech(player_index, "urban_cluster") and (tile["type"] == "residential" or tile["type"] == "commercial"):
		multiplier *= 1.15
	if _has_tech(player_index, "securitization") and tile["type"] == "financial_district" and (resource_id == "money" or resource_id == "influence"):
		multiplier *= 1.15
	return multiplier


func _deterrence_cap(player_index):
	return 250 if _has_tech(player_index, "strategic_deterrence") else 200


func _roll_2d6():
	return rng.randi_range(1, 6) + rng.randi_range(1, 6)


func _is_forced_stop(tile_index):
	var tags = tile_defs[map_tiles[tile_index]["type"]].get("tags", [])
	return tags.has("special")


func _base_action_points(player):
	return 3


func _move_reserve_cap(player):
	return 6


func _add_log(message, category = "system"):
	var entry = {"category": category, "message": message, "round": turn_number, "player": current_player_index}
	log.append(entry)
	emit_signal("log_added", entry)
