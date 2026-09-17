extends Control

var header_label
var selected_label
const BoardView = preload("res://scripts/ui/board_view.gd")
const BattleLog = preload("res://scripts/ui/battle_log.gd")
const PlayGuide = preload("res://scripts/ui/play_guide.gd")

var battle_log
var play_guide
var help_button
var hints_toggle
var board_view
var tabs
var hand_box
var roll_button
var hold_button
var buy_button
var upgrade_button
var attack_button
var auction_button
var end_button
var new_game_button
var save_button
var load_button
var action_hint_label
var target_selector
var tech_status_label
var tech_detail_label
var tech_selector
var research_button
var visible_tech_ids = []


func _ready():
	_build_ui()
	GameState.changed.connect(_refresh)
	GameState.start_new_game()
	_refresh()
	play_guide.call_deferred("show_intro_if_needed")


func _build_ui():
	var margin = MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for edge in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + edge, 14)
	add_child(margin)
	var root = VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	margin.add_child(root)
	var title_row = HBoxContainer.new()
	root.add_child(title_row)
	var icon = TextureRect.new()
	icon.texture = preload("res://assets/icon.svg")
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(32, 32)
	title_row.add_child(icon)
	var title = Label.new()
	title.text = "三极：世界中心"
	title.add_theme_font_size_override("font_size", 22)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(title)
	hints_toggle = CheckBox.new()
	hints_toggle.text = "操作提示"
	title_row.add_child(hints_toggle)
	help_button = _make_action_button("玩法说明", _on_help_pressed)
	title_row.add_child(help_button)
	header_label = Label.new()
	header_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(header_label)
	play_guide = PlayGuide.new()
	play_guide.command_requested.connect(_on_guide_command)
	root.add_child(play_guide)
	hints_toggle.button_pressed = play_guide.visible
	hints_toggle.toggled.connect(play_guide.set_hints_enabled)
	var main_row = HBoxContainer.new()
	main_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main_row.add_theme_constant_override("separation", 12)
	root.add_child(main_row)
	board_view = BoardView.new()
	board_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	board_view.tile_pressed.connect(_on_tile_pressed)
	main_row.add_child(board_view)
	tabs = TabContainer.new()
	tabs.custom_minimum_size.x = 350
	main_row.add_child(tabs)
	var action_scroll = ScrollContainer.new()
	action_scroll.name = "行动"
	action_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(action_scroll)
	var side = VBoxContainer.new()
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side.add_theme_constant_override("separation", 8)
	action_scroll.add_child(side)
	selected_label = Label.new()
	selected_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side.add_child(selected_label)
	var actions = GridContainer.new()
	actions.columns = 2
	side.add_child(actions)
	new_game_button = _make_action_button("新局", _on_new_game_pressed)
	save_button = _make_action_button("保存", _on_save_pressed)
	load_button = _make_action_button("读取", _on_load_pressed)
	roll_button = _make_action_button("掷骰", _on_roll_pressed)
	hold_button = _make_action_button("停留/保留", _on_hold_pressed)
	buy_button = _make_action_button("购买", _on_buy_pressed)
	upgrade_button = _make_action_button("升级", _on_upgrade_pressed)
	attack_button = _make_action_button("攻击", _on_attack_pressed)
	auction_button = _make_action_button("竞标", _on_auction_pressed)
	end_button = _make_action_button("结束回合", _on_end_pressed)
	for button in [new_game_button, save_button, load_button, roll_button, hold_button, buy_button, upgrade_button, attack_button, auction_button, end_button]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		actions.add_child(button)
	action_hint_label = Label.new()
	action_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side.add_child(action_hint_label)
	var target_title = Label.new()
	target_title.text = "敌方卡牌目标"
	side.add_child(target_title)
	target_selector = OptionButton.new()
	target_selector.item_selected.connect(func(_index): _refresh_hand())
	side.add_child(target_selector)
	var hand_title = Label.new()
	hand_title.text = "手牌"
	side.add_child(hand_title)
	hand_box = VBoxContainer.new()
	hand_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side.add_child(hand_box)
	var tech_panel = VBoxContainer.new()
	tech_panel.name = "科技"
	tabs.add_child(tech_panel)
	tech_status_label = Label.new()
	tech_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tech_panel.add_child(tech_status_label)
	tech_selector = OptionButton.new()
	tech_selector.fit_to_longest_item = false
	tech_selector.item_selected.connect(func(_index): _refresh_research_button())
	tech_panel.add_child(tech_selector)
	tech_detail_label = Label.new()
	tech_detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tech_panel.add_child(tech_detail_label)
	research_button = _make_action_button("开始研发", _on_research_pressed)
	tech_panel.add_child(research_button)
	battle_log = BattleLog.new()
	battle_log.name = "战报"
	tabs.add_child(battle_log)


func _make_action_button(text, callable):
	var button = Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(120, 38)
	button.pressed.connect(callable)
	return button


func _refresh():
	if GameState.players.is_empty():
		return
	_refresh_header()
	board_view.refresh()
	_refresh_selected()
	_refresh_actions()
	_refresh_target_selector()
	_refresh_tech()
	_refresh_hand()
	battle_log.refresh()
	play_guide.refresh()


func _refresh_header():
	var player = GameState.get_current_player()
	var human = GameState.players[0]
	var winner = ""
	if GameState.winner_text != "":
		winner = " | 结局：%s" % GameState.winner_text
	header_label.text = "第 %d 回合 | 当前：%s | 阶段：%s | 移动点：%d | 行动点：%d%s\n玩家资源：%s | 军力 %d | 威慑 %d | 民心 %d | 金融中心 %d | 军事中心 %d | 维持 %d/4" % [
		GameState.turn_number,
		player["name"],
		{"roll": "掷骰", "move": "移动", "action": "行动", "end": "结算"}.get(GameState.phase, GameState.phase),
		GameState.remaining_move,
		GameState.action_points,
		winner,
		_format_resources(human),
		human["military"],
		human["deterrence"],
		human["morale"],
		human["financial_progress"],
		human["military_progress"],
		human["center_hold"]
	]


func _refresh_selected():
	var tile = GameState.get_selected_tile()
	if tile.is_empty():
		selected_label.text = ""
		return
	var tile_def = GameState.tile_defs[tile["type"]]
	var owner = "中立"
	if tile["owner"] != -1:
		owner = GameState.players[tile["owner"]]["name"]
	var is_current = GameState.selected_tile_index == GameState.players[0]["position"]
	selected_label.text = "%s：%s\n类型：%s\n归属：%s | Lv%d | 控制度 %d\n基础产出：%s\n区域：%s" % [
		"你在此" if is_current else "正在查看（尚未到达）",
		tile["name"],
		tile_def["name"],
		owner,
		tile["level"],
		tile["control"],
		_format_yield(tile_def.get("yield", {})),
		BoardView.REGION_NAMES.get(tile.get("region", ""), "旧版棋盘")
	]


func _refresh_actions():
	var human_turn = GameState.is_human_turn()
	var phase = GameState.phase
	var current_tile = {}
	var current_tile_def = {}
	if not GameState.players.is_empty():
		current_tile = GameState.map_tiles[GameState.players[0]["position"]]
		current_tile_def = GameState.tile_defs[current_tile["type"]]
	var tags = current_tile_def.get("tags", []) if not current_tile_def.is_empty() else []
	buy_button.text = "购买 · %d资金" % _buy_cost(current_tile) if not tags.has("special") and not tags.has("world_core") else "购买"
	var upgrade_cost = _upgrade_cost(current_tile)
	upgrade_button.text = "升级 · %d资金" % upgrade_cost if upgrade_cost >= 0 else "升级"

	_set_button_state(new_game_button, false, "重新开始一局。")
	_set_button_state(save_button, GameState.players.is_empty(), "保存当前对局。")
	_set_button_state(load_button, not GameState.has_save_game(), "读取最近保存的对局。")
	_set_button_state(roll_button, not human_turn or phase != "roll", _reason_for_basic_action(human_turn, phase, "roll", "需要在掷骰阶段使用。"))
	_set_button_state(hold_button, not human_turn or phase != "move", _reason_for_basic_action(human_turn, phase, "move", "需要在移动阶段使用。"))
	_set_button_state(buy_button, _buy_disabled(current_tile, tags, human_turn, phase), _buy_reason(current_tile, tags, human_turn, phase))
	_set_button_state(upgrade_button, _upgrade_disabled(current_tile, human_turn, phase), _upgrade_reason(current_tile, human_turn, phase))
	_set_button_state(attack_button, _attack_disabled(current_tile, human_turn, phase), _attack_reason(current_tile, human_turn, phase))
	_set_button_state(auction_button, _auction_disabled(tags, human_turn, phase), _auction_reason(tags, human_turn, phase))
	_set_button_state(end_button, not human_turn or phase == "move", _reason_for_basic_action(human_turn, phase, "action", "移动阶段需要先停留或走完移动点。"))
	action_hint_label.text = "操作对象：%s\n购买、升级、攻击只作用于你脚下的地块。" % current_tile.get("name", "")


func _refresh_hand():
	for child in hand_box.get_children():
		hand_box.remove_child(child)
		child.queue_free()
	var human = GameState.players[0]
	for i in range(human["hand"].size()):
		var card_id = human["hand"][i]
		var card = GameState.card_defs[card_id]
		var button = Button.new()
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size.y = 90
		var target_line = ""
		if card.get("target", "self") == "enemy":
			target_line = "\n目标：%s" % _selected_target_name()
		button.text = "%s%s\n%s" % [card["name"], target_line, card.get("description", "")]
		button.disabled = not GameState.is_human_turn() or human["cards_played"] >= 3 or GameState.winner_text != ""
		button.tooltip_text = "每回合最多打出 3 张卡。" if human["cards_played"] >= 3 else card.get("description", "")
		button.pressed.connect(_on_card_pressed.bind(i))
		hand_box.add_child(button)


func _refresh_target_selector():
	if target_selector == null or GameState.players.is_empty():
		return
	var previous_id = target_selector.get_selected_id() if target_selector.get_item_count() > 0 else -1
	target_selector.clear()
	for i in range(GameState.players.size()):
		if i == 0:
			continue
		target_selector.add_item(GameState.players[i]["name"], i)
	if target_selector.get_item_count() > 0:
		var select_index = 0
		for item_index in range(target_selector.get_item_count()):
			if target_selector.get_item_id(item_index) == previous_id:
				select_index = item_index
				break
		target_selector.select(select_index)
	target_selector.disabled = not GameState.is_human_turn() or GameState.winner_text != ""
	target_selector.tooltip_text = "选择敌方卡牌的目标国家。"


func _refresh_tech():
	if tech_selector == null or GameState.players.is_empty():
		return
	var human = GameState.players[0]
	var current = human.get("current_research", {})
	var status = "已完成科技：%d/%d" % [human.get("researched_techs", []).size(), GameState.tech_defs.size()]
	if not current.is_empty() and GameState.tech_defs.has(current["id"]):
		status += "\n当前研发：%s，剩余 %d 回合" % [GameState.tech_defs[current["id"]]["name"], int(current.get("remaining", 0))]
	else:
		status += "\n当前研发：无"
	tech_status_label.text = status

	var previous_index = tech_selector.selected
	tech_selector.clear()
	visible_tech_ids.clear()
	for tech in GameState.get_available_techs(0):
		var label = "%s [%s]" % [
			tech["name"],
			{"economy": "经济", "military": "军事", "financial": "金融", "info": "信息"}.get(tech.get("branch", ""), "科技")
		]
		tech_selector.add_item(label)
		visible_tech_ids.append(tech["id"])
	if tech_selector.get_item_count() > 0:
		tech_selector.select(int(clamp(previous_index, 0, tech_selector.get_item_count() - 1)))
	tech_selector.disabled = tech_selector.get_item_count() == 0 or not GameState.is_human_turn() or GameState.winner_text != ""

	_refresh_research_button()


func _refresh_research_button():
	var tech_id = _selected_tech_id()
	tech_detail_label.text = ""
	if tech_id != "":
		var tech = GameState.tech_defs[tech_id]
		tech_detail_label.text = "%s\n费用：%s\n研发时间：%d 回合" % [tech.get("effect", ""), _format_yield(tech.get("cost", {})), int(tech.get("duration", 1))]
	var disabled = not GameState.is_human_turn() or GameState.phase != "action" or GameState.action_points <= 0 or tech_id == "" or not GameState.can_start_research(0, tech_id)
	_set_button_state(research_button, disabled, _research_reason(tech_id))


func _set_button_state(button, disabled, tooltip):
	button.disabled = disabled
	button.tooltip_text = tooltip


func _reason_for_basic_action(human_turn, phase, required_phase, default_reason):
	if GameState.winner_text != "":
		return "对局已结束，可以点击“新局”重新开始。"
	if not human_turn:
		return "当前不是玩家回合。"
	if phase != required_phase:
		return default_reason
	return "可执行。"


func _buy_disabled(tile, tags, human_turn, phase):
	return not human_turn or phase != "action" or GameState.action_points <= 0 or tile.get("owner", -1) != -1 or tags.has("special") or tags.has("world_core") or GameState.players[0]["resources"]["money"] < _buy_cost(tile)


func _buy_reason(tile, tags, human_turn, phase):
	if GameState.winner_text != "":
		return "对局已结束。"
	if not human_turn:
		return "当前不是玩家回合。"
	if phase != "action":
		return "需要停留后进入行动阶段。"
	if GameState.action_points <= 0:
		return "行动点不足。"
	if tile.get("owner", -1) != -1:
		return "该地块已有归属。"
	if tags.has("special") or tags.has("world_core"):
		return "特殊格和世界中心不能直接购买。"
	if GameState.players[0]["resources"]["money"] < _buy_cost(tile):
		return "资金不足：购买需要 %d 资金，当前有 %d。" % [_buy_cost(tile), GameState.players[0]["resources"]["money"]]
	return "支付 %d 资金和 1 行动点，购买脚下的 %s。" % [_buy_cost(tile), tile["name"]]


func _upgrade_disabled(tile, human_turn, phase):
	var cost = _upgrade_cost(tile)
	return not human_turn or phase != "action" or GameState.action_points <= 0 or tile.get("owner", -1) != 0 or cost < 0 or GameState.players[0]["resources"]["money"] < cost


func _upgrade_reason(tile, human_turn, phase):
	if GameState.winner_text != "":
		return "对局已结束。"
	if not human_turn:
		return "当前不是玩家回合。"
	if phase != "action":
		return "需要停留后进入行动阶段。"
	if GameState.action_points <= 0:
		return "行动点不足。"
	if tile.get("owner", -1) != 0:
		return "只能升级自己的当前地块。"
	if tile.get("level", 0) >= 3:
		return "该地块已满级。"
	var cost = _upgrade_cost(tile)
	if cost < 0:
		return "该地块不能升级。"
	if GameState.players[0]["resources"]["money"] < cost:
		return "资金不足：升级需要 %d 资金，当前有 %d。" % [cost, GameState.players[0]["resources"]["money"]]
	return "支付 %d 资金和 1 行动点，升级脚下的 %s。" % [cost, tile["name"]]


func _buy_cost(tile):
	return int(GameState.tile_defs.get(tile.get("type", ""), {}).get("cost", 0))


func _upgrade_cost(tile):
	var level = int(tile.get("level", 0))
	var costs = GameState.tile_defs.get(tile.get("type", ""), {}).get("upgrade_cost", [])
	return int(costs[level - 1]) if level > 0 and level < 3 and costs.size() >= level else -1


func _attack_disabled(tile, human_turn, phase):
	return not human_turn or phase != "action" or GameState.action_points <= 0 or tile.get("owner", -1) in [-1, 0] or GameState.players[0]["ceasefire"] > 0 or GameState.players[0]["military"] <= 0


func _attack_reason(tile, human_turn, phase):
	if GameState.winner_text != "":
		return "对局已结束。"
	if not human_turn:
		return "当前不是玩家回合。"
	if phase != "action":
		return "需要停留后进入行动阶段。"
	if GameState.action_points <= 0:
		return "行动点不足。"
	if tile.get("owner", -1) == -1:
		return "中立地块无需攻击，可以购买。"
	if tile.get("owner", -1) == 0:
		return "不能攻击自己的地块。"
	if GameState.players[0]["ceasefire"] > 0:
		return "停火期间不能主动攻击。"
	if GameState.players[0]["military"] <= 0:
		return "没有可投入的军力。"
	return "攻击当前敌方地块。"


func _auction_disabled(tags, human_turn, phase):
	return not human_turn or phase != "action" or GameState.action_points <= 0 or (not tags.has("auction") and not tags.has("world_core"))


func _auction_reason(tags, human_turn, phase):
	if GameState.winner_text != "":
		return "对局已结束。"
	if not human_turn:
		return "当前不是玩家回合。"
	if phase != "action":
		return "需要停留后进入行动阶段。"
	if GameState.action_points <= 0:
		return "行动点不足。"
	if not tags.has("auction") and not tags.has("world_core"):
		return "只有竞标格或世界中心可发起竞标。"
	return "发起世界中心竞标。"




func _format_resources(player):
	var r = player["resources"]
	return "资金 %d / 工业 %d / 粮食 %d / 人口 %d / 影响力 %d" % [r["money"], r["industry"], r["food"], r["population"], r["influence"]]


func _format_yield(values):
	var names = {"money": "资金", "industry": "工业", "food": "粮食", "population": "人口", "influence": "影响力", "military": "军力", "deterrence": "威慑"}
	var parts = []
	for key in values:
		parts.append("%s %d" % [names.get(key, key), int(values[key])])
	return " / ".join(parts) if not parts.is_empty() else "无"


func _selected_target_index():
	if target_selector == null or target_selector.get_item_count() == 0:
		return -1
	return target_selector.get_selected_id()


func _selected_target_name():
	var target_index = _selected_target_index()
	if target_index >= 0 and target_index < GameState.players.size():
		return GameState.players[target_index]["name"]
	return "自动"


func _selected_tech_id():
	if tech_selector == null or tech_selector.selected < 0 or tech_selector.selected >= visible_tech_ids.size():
		return ""
	return visible_tech_ids[tech_selector.selected]


func _research_reason(tech_id):
	if GameState.winner_text != "":
		return "对局已结束。"
	if not GameState.is_human_turn():
		return "当前不是玩家回合。"
	if GameState.phase != "action":
		return "需要停留后进入行动阶段。"
	if GameState.action_points <= 0:
		return "行动点不足。"
	if tech_id == "":
		return "没有可研发科技，或当前已有研发项目。"
	if not GameState.can_start_research(0, tech_id):
		return "资源不足、科技已完成，或已有研发项目。"
	return "支付资源并开始研发。"


func _on_tile_pressed(tile_index):
	if GameState.phase == "move" and GameState.is_human_turn():
		GameState.move_to_tile(tile_index)
	else:
		GameState.select_tile(tile_index)


func _on_help_pressed():
	play_guide.open_help()


func _on_guide_command(command, tile_index):
	match command:
		"roll": _on_roll_pressed()
		"move": _on_tile_pressed(tile_index)
		"hold": _on_hold_pressed()
		"buy": _on_buy_pressed()
		"upgrade": _on_upgrade_pressed()
		"end": _on_end_pressed()
		"log": tabs.current_tab = 2


func _on_roll_pressed():
	GameState.roll_dice()


func _on_hold_pressed():
	GameState.hold_remaining_move()


func _on_buy_pressed():
	GameState.buy_current_tile()


func _on_upgrade_pressed():
	GameState.upgrade_current_tile()


func _on_attack_pressed():
	GameState.attack_current_tile()


func _on_auction_pressed():
	GameState.run_auction_from_current_tile()


func _on_end_pressed():
	GameState.end_turn()


func _on_card_pressed(card_index):
	GameState.play_card(card_index, _selected_target_index())


func _on_research_pressed():
	GameState.start_research(_selected_tech_id())


func _on_new_game_pressed():
	GameState.start_new_game()
	battle_log.reset_filters()


func _on_save_pressed():
	GameState.save_game()


func _on_load_pressed():
	if GameState.load_game():
		battle_log.reset_filters()
