extends VBoxContainer

signal command_requested(command, tile_index)

const SETTINGS_PATH = "user://play_guide.cfg"
const HELP_PAGES = [
	["先完成一个回合", "你控制诺维亚（棋子 N），阿斯特拉 A 和赛伦 S 由电脑控制。\n\n1. 点击“掷骰”，获得移动点。\n2. 点击绿色地块或棋盘下方的路线按钮，每次前进一格。\n3. 到达想要的地块后，点击“停留/保留”。\n4. 中立地可以买，自己的地可以升级。\n5. 点击“结束回合”，两名电脑行动后就轮到你。\n\n第一次建议走到“蓝岸商业街”，停留并购买。顶部的“下一步”按钮会带你完成这些操作。"],
	["看懂棋盘与移动", "“你在此”是你的实际位置；N / A / S 是三国棋子，地块上的“诺 / 阿 / 赛”表示所有者，Lv 表示建筑等级。\n\n掷骰后，绿色地块才是能直接前往的邻接地。地图有环路和港口捷径，屏幕上靠在一起的格子不一定相连。\n\n每走一格消耗 1 移动点。你可以提前停留，将剩余点数保留到下回合（上限 6）。事件、机会、竞标格会强制停下。\n\n非移动阶段点击地块只是查看。购买、升级、攻击始终作用于棋子所在的地块。经过敌方产钱地块可能需要支付过路费。"],
	["经营、卡牌与科技", "停留后获得 3 行动点。购买、升级、攻击、竞标、开始研发各消耗 1 点；没有行动点也可以结束回合。\n\n购买商业区和金融区可增加资金来源；农业区供应粮食；工业区提供工业；军事基地增加军力和威慑。己方建筑每回合结算产出和维护费用，人口也会消耗粮食。\n\n在“行动”页向下滚动查看手牌，点击卡牌就会使用，每回合最多 3 张，不消耗行动点。敌方卡牌的国家目标在手牌上方选择；收购卡作用于脚下的敌方地块。\n\n打开“科技”页，选择科技查看费用和效果，再点击“开始研发”。研发会在后续本国回合推进。"],
	["对抗与获胜", "停在敌方地块时可以攻击，战斗自动结算，可能损失军力；胜利后地块归你。停火状态和没有军力时不能攻击。\n\n停在竞标格或世界中心可发起竞标。当前试玩版会自动计算三国出价并扣费，结果在“战报”中查看。\n\n主目标：金融中心与军事中心进度同时达到 100，并在本国回合结束时连续维持 4 次。失去任一条件，维持次数会清零。\n\n金融进度来自资金、影响力、关键金融地块等；军事进度来自军力、威慑、关键军事地块等。60 回合结束仍无人达标时，按综合积分决定胜者。"],
	["不知道下一步时", "看顶部的“下一步”提示，旁边按钮可以直接执行建议的操作；你也可以自行选择其他路线和行动。\n\n按钮变灰时，把鼠标停上去可查看原因。购买与升级需要足够资金，特殊地块不能直接购买。\n\n“战报”能按回合、类别和关键词查找收入、出牌、战斗与竞标记录，点击一条可查看全文。\n\n离开前点击“保存”，下次进入后点击“读取”。“新局”会重新开始当前对局。\n\n熟悉后可以取消顶部“操作提示”；“玩法说明”始终可以打开这些内容。"]
]

var heading = Label.new()
var description = Label.new()
var primary_button = Button.new()
var help_dialog = AcceptDialog.new()
var hint = {}
var page = 0
var previous_button
var next_button
var settings = ConfigFile.new()


func _ready():
	settings.load(SETTINGS_PATH)
	visible = settings.get_value("guide", "hints_enabled", true)
	var row = HBoxContainer.new()
	add_child(row)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	heading.add_theme_color_override("font_color", Color("8ee0b4"))
	row.add_child(heading)
	primary_button.custom_minimum_size = Vector2(220, 38)
	primary_button.pressed.connect(_on_primary_pressed)
	row.add_child(primary_button)
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(description)
	add_child(help_dialog)
	help_dialog.get_label().autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	previous_button = help_dialog.add_button("上一页", true, "previous")
	next_button = help_dialog.add_button("下一页", true, "next")
	help_dialog.custom_action.connect(_on_help_action)
	help_dialog.confirmed.connect(_remember_intro)
	help_dialog.canceled.connect(_remember_intro)


func show_intro_if_needed():
	if not settings.get_value("guide", "intro_seen", false):
		open_help()


func set_hints_enabled(enabled):
	visible = enabled
	settings.set_value("guide", "hints_enabled", enabled)
	settings.save(SETTINGS_PATH)


func open_help():
	page = 0
	_show_help_page()
	help_dialog.popup_centered_clamped(Vector2i(680, 520), 0.92)


func close_help():
	help_dialog.hide()
	_remember_intro()


func _remember_intro():
	settings.set_value("guide", "intro_seen", true)
	settings.save(SETTINGS_PATH)


func _on_help_action(action):
	page = clampi(page + (1 if action == "next" else -1), 0, HELP_PAGES.size() - 1)
	_show_help_page()


func _show_help_page():
	help_dialog.title = "玩法说明 %d / %d · %s" % [page + 1, HELP_PAGES.size(), HELP_PAGES[page][0]]
	help_dialog.dialog_text = HELP_PAGES[page][1]
	help_dialog.get_ok_button().text = "开始试玩" if not settings.get_value("guide", "intro_seen", false) else "返回对局"
	previous_button.disabled = page == 0
	next_button.disabled = page == HELP_PAGES.size() - 1


func refresh():
	hint = _current_hint()
	heading.text = hint.get("title", "")
	description.text = hint.get("body", "")
	primary_button.text = hint.get("button", "")
	primary_button.disabled = hint.get("command", "") == ""
	primary_button.tooltip_text = hint.get("body", "")


func _on_primary_pressed():
	if hint.get("command", "") != "":
		command_requested.emit(hint["command"], hint.get("tile", -1))


func _hint(title, body, button, command, tile_index = -1):
	return {"title": title, "body": body, "button": button, "command": command, "tile": tile_index}


func _current_hint():
	if GameState.winner_text != "":
		return _hint("本局结束", GameState.winner_text + " 可在战报中回顾本局。", "查看战报", "log")
	if not GameState.is_human_turn():
		return _hint("电脑正在行动", "两名电脑行动完毕后，自动回到你的回合。", "等待电脑", "")
	var human = GameState.players[0]
	var position = human["position"]
	var tile = GameState.map_tiles[position]
	var definition = GameState.tile_defs[tile["type"]]
	var tags = definition.get("tags", [])
	var money = human["resources"]["money"]
	if GameState.phase == "roll":
		var title = "第一步 · 掷骰，获得移动点" if GameState.turn_number == 1 else "第 %d 回合 · 再次出发" % GameState.turn_number
		return _hint(title, "你在 %02d %s。先掷骰，再选择相连的绿色地块移动；查看其他地块不会让棋子移动。" % [position, tile["name"]], "下一步：掷骰", "roll")
	if GameState.phase == "move":
		if tile["owner"] == -1 and not tags.has("special") and not tags.has("world_core") and money >= int(definition.get("cost", 0)):
			return _hint("第三步 · 可以在这里停留", "已到达 %s，购买需要 %d 资金。先停留才能购买；还可继续走绿色路线。剩余 %d 移动点最多保留 6 点。" % [tile["name"], int(definition.get("cost", 0)), GameState.remaining_move], "下一步：在这里停留", "hold")
		var destination = -1
		var lowest_cost = INF
		for index in tile["neighbors"]:
			var neighbor = GameState.map_tiles[index]
			var neighbor_def = GameState.tile_defs[neighbor["type"]]
			var neighbor_tags = neighbor_def.get("tags", [])
			var cost = int(neighbor_def.get("cost", 0))
			if neighbor["owner"] == -1 and not neighbor_tags.has("special") and not neighbor_tags.has("world_core") and cost <= money and cost < lowest_cost:
				lowest_cost = cost
				destination = index
		if destination != -1:
			return _hint("第二步 · 选择一条绿色路线", "还有 %d 移动点。建议前往 %02d %s（中立地，购买需 %d 资金）。点击一次只走一格，到达后可选择停留。" % [GameState.remaining_move, destination, GameState.map_tiles[destination]["name"], int(lowest_cost)], "下一步：移动一格", "move", destination)
		return _hint("第二步 · 继续走，或结束移动", "你在 %s。点击绿色地块继续移动，或在此停留进入行动阶段，最多保留 6 移动点。" % tile["name"], "下一步：在这里停留", "hold")
	if GameState.phase == "action":
		if GameState.action_points < 3:
			return _hint("第五步 · 完成行动，交给电脑", "本回合已执行行动，还剩 %d 行动点。你可以继续建设、在“科技”页研发，或在“行动”页向下滚动出牌；也可以现在结束回合。" % GameState.action_points, "下一步：结束回合", "end")
		if tags.has("auction") or tags.has("world_core"):
			return _hint("第三步 · 世界中心竞标", "这里不能直接购买。可点“竞标”争夺中心，试玩版自动计算三国出价并扣费；初次试玩也可以先结束回合。", "下一步：结束回合", "end")
		if tile["owner"] == -1 and not tags.has("special"):
			var cost = int(definition.get("cost", 0))
			if money >= cost:
				return _hint("第四步 · 买下脚下的地块", "停留成功。点击购买 %s，支付 %d 资金和 1 行动点；它会从后续本国回合开始产出资源。" % [tile["name"], cost], "下一步：购买（%d 资金）" % cost, "buy")
			return _hint("第三步 · 资金不足，暂缓购买", "%s 需要 %d 资金，你目前有 %d。可以查看手牌中的资源卡，或结束回合等待收入。" % [tile["name"], cost, money], "下一步：结束回合", "end")
		if tile["owner"] == 0:
			var costs = definition.get("upgrade_cost", [])
			var level = int(tile["level"])
			if level > 0 and level < 3 and costs.size() >= level and money >= int(costs[level - 1]):
				return _hint("第三步 · 升级自己的建筑", "你停在己方地块 %s。升级花费 %d 资金和 1 行动点，提高后续产出；也可选择研发或直接结束回合。" % [tile["name"], int(costs[level - 1])], "下一步：升级（%d 资金）" % int(costs[level - 1]), "upgrade")
			return _hint("第三步 · 安排其他行动", "当前建筑已满级或资金不足。可在“科技”页查看研发，在“行动”页向下滚动查看手牌，也可以结束回合。", "下一步：结束回合", "end")
		if tile["owner"] > 0:
			return _hint("第三步 · 你停在敌方领地", "这里不能购买或升级。可评估军力后点“攻击”（会有损失），或选择目标使用金融卡。初次试玩可以先结束回合。", "下一步：结束回合", "end")
		return _hint("第三步 · 特殊地块已结算", "事件或机会已在停留时自动结算，结果可到“战报”页查看。你仍可出牌或研发，然后结束回合。", "下一步：结束回合", "end")
	return _hint("回合结算中", "等待下一阶段。", "等待结算", "")
