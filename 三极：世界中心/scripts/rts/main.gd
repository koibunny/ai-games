extends Control

const Simulation = preload("res://scripts/rts/simulation.gd")
const WorldView = preload("res://scripts/rts/world_view.gd")
const RtsAudio = preload("res://scripts/rts/audio.gd")

var sim
var world
var audio
var resource_label
var income_label
var victory_label
var clock_label
var objective_label
var objective_button
var objective_row
var selected_title
var selected_description
var log_text
var status_label
var pause_button
var audio_button
var build_barracks
var build_market
var build_tower
var build_warehouse
var return_cargo_button
var clear_land_button
var farm_button
var task_panel
var task_label
var clear_tasks_button
var repair_button
var train_worker
var train_soldier
var train_archer
var train_cavalry
var train_siege
var train_special
var research_button
var research_dialog
var research_status
var research_buttons = {}
var research_close
var develop_button
var purchase_button
var trade_buttons = {}
var attack_move_button
var stop_button
var idle_worker_button
var enemy_base_button
var help_dialog
var restart_dialog
var map_selector
var mode_selector
var nation_selector
var mode_description
var scale_selector
var challenge_input
var challenge_info_label
var setup_warning
var results_dialog
var results_title
var results_stats
var results_medals
var results_record
var last_result = ""
var last_money = -1
var money_flash = 0.0
const MODE_KEYS = ["practice", "relaxed", "standard", "hard"]
const NATION_KEYS = ["novia", "astra", "seren"]
const TRADE_IDS = ["sell_food", "sell_industry", "sell_wood", "buy_food", "buy_industry", "buy_wood"]
var was_paused = false
var refresh_clock = 0.0


func _ready():
	get_window().title = "三极：世界中心 · 0.4.1 城镇与村民"
	sim = Simulation.new()
	add_child(sim)
	audio = RtsAudio.new()
	add_child(audio)
	_build_ui()
	world.audio = audio
	sim.notice.connect(_on_notice)
	sim.sfx.connect(audio.play)
	sim.restarted.connect(world.reset_selection)
	world.selection_changed.connect(_on_selection_changed)
	_refresh_ui()
	_ask_restart(true)
	if OS.get_cmdline_user_args().has("--verify-highlands"):
		call_deferred("_verify_highlands_package")


func _glass(corner = 0):
	var style = StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.1, 0.1, 0.86)
	style.set_corner_radius_all(corner)
	return style


func _build_ui():
	var theme = Theme.new()
	theme.default_font_size = 15
	var background = StyleBoxFlat.new()
	background.bg_color = Color("282d31")
	theme.set_stylebox("panel", "PanelContainer", background)
	self.theme = theme
	# 地图铺满整个窗口，界面以半透明浮层覆盖。
	world = WorldView.new()
	world.sim = sim
	world.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(world)
	var top_bar = PanelContainer.new()
	top_bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	top_bar.add_theme_stylebox_override("panel", _glass())
	add_child(top_bar)
	var top_margin = MarginContainer.new()
	top_margin.add_theme_constant_override("margin_left", 10)
	top_margin.add_theme_constant_override("margin_right", 10)
	top_margin.add_theme_constant_override("margin_top", 4)
	top_margin.add_theme_constant_override("margin_bottom", 4)
	top_bar.add_child(top_margin)
	var top_rows = VBoxContainer.new()
	top_rows.add_theme_constant_override("separation", 2)
	top_margin.add_child(top_rows)
	var stats = HBoxContainer.new()
	top_rows.add_child(stats)
	resource_label = Label.new()
	resource_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	resource_label.add_theme_color_override("font_color", Color("e7d986"))
	stats.add_child(resource_label)
	income_label = Label.new()
	income_label.add_theme_font_size_override("font_size", 13)
	stats.add_child(income_label)
	var systems = HBoxContainer.new()
	systems.add_theme_constant_override("separation", 6)
	top_rows.add_child(systems)
	victory_label = Label.new()
	victory_label.add_theme_font_size_override("font_size", 13)
	victory_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	systems.add_child(victory_label)
	clock_label = Label.new()
	systems.add_child(clock_label)
	pause_button = _button(systems, "暂停", _toggle_pause, "空格：暂停或继续，可在暂停时查看局面。")
	_button(systems, "保存", func(): sim.save_game(), "保存当前实时对局。")
	_button(systems, "读取", func(): sim.load_game(), "读取实时对局，读取后暂停。")
	_button(systems, "玩法", _show_help, "查看实时战略操作与本次试玩目标。")
	audio_button = _button(systems, "音效：开", _toggle_audio, "切换音效播放。")
	_button(systems, "新局", _ask_restart, "重新开始前会询问是否放弃当前进度。")
	objective_row = HBoxContainer.new()
	objective_row.add_theme_constant_override("separation", 8)
	top_rows.add_child(objective_row)
	objective_label = Label.new()
	objective_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	objective_label.add_theme_font_size_override("font_size", 13)
	objective_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	objective_row.add_child(objective_label)
	objective_button = _button(objective_row, "选中工人", _objective_action, "聚焦当前目标相关的单位或领地。")
	task_panel = PanelContainer.new()
	task_panel.position = Vector2(12, 142)
	task_panel.size = Vector2(308, 0)
	task_panel.add_theme_stylebox_override("panel", _glass(6))
	add_child(task_panel)
	var task_margin = MarginContainer.new()
	for edge in ["left", "right", "top", "bottom"]:
		task_margin.add_theme_constant_override("margin_" + edge, 8)
	task_panel.add_child(task_margin)
	var task_rows = VBoxContainer.new()
	task_margin.add_child(task_rows)
	task_label = Label.new()
	task_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	task_label.add_theme_font_size_override("font_size", 13)
	task_label.add_theme_color_override("font_color", Color("c9dfdc"))
	task_rows.add_child(task_label)
	clear_tasks_button = _button(task_rows, "清除后续任务", _clear_worker_tasks, "只取消尚未开始的任务，保留当前工作与携货。已付费工地会保留，可重新派工。")
	var dock = PanelContainer.new()
	dock.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	dock.offset_left = 204
	dock.offset_right = -8
	dock.offset_top = -124
	dock.offset_bottom = -8
	dock.add_theme_stylebox_override("panel", _glass(8))
	add_child(dock)
	var dock_margin = MarginContainer.new()
	dock_margin.add_theme_constant_override("margin_left", 8)
	dock_margin.add_theme_constant_override("margin_right", 8)
	dock_margin.add_theme_constant_override("margin_top", 6)
	dock_margin.add_theme_constant_override("margin_bottom", 6)
	dock.add_child(dock_margin)
	var dock_row = HBoxContainer.new()
	dock_row.add_theme_constant_override("separation", 8)
	dock_margin.add_child(dock_row)
	var selection = VBoxContainer.new()
	selection.custom_minimum_size.x = 200
	selection.clip_contents = true
	dock_row.add_child(selection)
	selected_title = Label.new()
	selected_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	selected_title.add_theme_color_override("font_color", Color("95dfdf"))
	selection.add_child(selected_title)
	selected_description = Label.new()
	selected_description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	selected_description.add_theme_font_size_override("font_size", 12)
	selected_description.clip_text = true
	selected_description.size_flags_vertical = Control.SIZE_EXPAND_FILL
	selected_description.max_lines_visible = 5
	selection.add_child(selected_description)
	var quick = GridContainer.new()
	quick.columns = 2
	dock_row.add_child(quick)
	_button(quick, "全部工人", world.select_workers, "选中所有我方工人。")
	_button(quick, "全部部队", world.select_army, "选中我方步兵、射手、骑兵、投石车与特色兵种。")
	_button(quick, "回到基地", func(): world.camera = sim._hq(0).get("pos", Vector2(400, 470)), "将镜头移回我方基地。")
	idle_worker_button = _button(quick, "空闲工人", world.select_idle_worker, "句号键：依次定位空闲工人。携带资源不会因停止命令消失。")
	research_button = _button(quick, "研发科技", _show_research, "打开科技面板：四支科技树，同一时间研发一项。")
	enemy_base_button = _button(quick, "敌国方位", _focus_enemy_base, "轮流定位敌国：未发现时提示开局大致方位；发现后定位上次侦察到的总部。不会揭开迷雾。")
	var actions = GridContainer.new()
	actions.columns = 4
	actions.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dock_row.add_child(actions)
	build_barracks = _button(actions, "建兵营", func(): _begin_build("barracks"), "选工人后，在已侦察的合规空地左键放置；收租地产须先购入。")
	build_market = _button(actions, "建市场", func(): _begin_build("market"), "建在购入地产内，每座完工市场增加 25 资金地租。")
	build_tower = _button(actions, "建哨塔", func(): _begin_build("tower"), "工人建造哨塔，完工后自动攻击可见敌军；右键或 Esc 取消放置。")
	build_warehouse = _button(actions, "建仓库", func(): _begin_build("warehouse"), "就近存放粮食、木材和工业；工人完工后恢复原采集任务。")
	return_cargo_button = _button(actions, "立即交货", func(): sim.logistics.order_return(sim, world.selected_ids); _refresh_ui(), "将携带资源送至就近可达的仓库或总部，再继续原采集、开垦或施工任务。")
	clear_land_button = _button(actions, "开垦土地", func(): _begin_land(false), "选择已侦察空地。农民抵达并开垦后成为国有建设用地；森林须先伐木。")
	farm_button = _button(actions, "开垦种田", func(): _begin_land(true), "在点击位置开垦一块农田，不吸附旧地块。普通空地自由选址；播种、生长、收获、运粮后自动补种。")
	repair_button = _button(actions, "修复建筑", _begin_repair, "R：左键选择受损的己方建筑。工人抵达后修复；也可直接右键受损建筑。")
	purchase_button = _button(actions, "购买领地", _buy_selected_district, "先派单位抵达附近，再点击虚线领地购买。")
	for offer_id in TRADE_IDS:
		var offer = sim.config["trade"][offer_id]
		var give_key = offer["give"].keys()[0]
		var get_key = offer["get"].keys()[0]
		var tip = "%s：%d %s → %d %s。需要一座完工的市场。" % [offer["name"], offer["give"][give_key], _res_name(give_key), offer["get"][get_key], _res_name(get_key)]
		trade_buttons[offer_id] = _button(actions, str(offer["name"]), func(): _do_trade(offer_id), tip)
	train_worker = _button(actions, "训练工人", func(): sim.train(_selected_building_id(), "worker"), "在指挥中心训练工人。")
	develop_button = _button(actions, "扩建总部", func(): sim.develop(_selected_building_id()); _refresh_ui(), "选中指挥中心，扩建至下一级。")
	train_soldier = _button(actions, "训练步兵", func(): sim.train(_selected_building_id(), "soldier"), "在完工兵营训练步兵。")
	train_archer = _button(actions, "训练射手", func(): sim.train(_selected_building_id(), "archer"), "二级指挥中心解锁，兵营训练。")
	train_cavalry = _button(actions, "训练骑兵", func(): sim.train(_selected_building_id(), "cavalry"), "二级指挥中心解锁，兵营训练。")
	train_siege = _button(actions, "造投石车", func(): sim.train(_selected_building_id(), "siege"), "二级总部解锁，兵营生产；远程拆塔，需要部队护卫。")
	train_special = _button(actions, "特色兵种", func(): sim.train(_selected_building_id(), sim.signature_unit(0)), "国家专属兵种，二级总部解锁，兵营训练。")
	attack_move_button = _button(actions, "攻击移动", _begin_attack_move, "F：再左键目的地。部队沿途迎敌，战斗后继续前进；工人仅移动。")
	stop_button = _button(actions, "停止", _stop_selected, "X：停止当前工作并清空后续任务，保留携货与已付费工地。作战部队待命仍会迎敌。")
	var reports = VBoxContainer.new()
	reports.custom_minimum_size.x = 185
	reports.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dock_row.add_child(reports)
	status_label = Label.new()
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.add_theme_font_size_override("font_size", 12)
	status_label.clip_text = true
	status_label.max_lines_visible = 2
	status_label.text = "普通空地可自由建造和种田；右键受损的己方建筑可维修。"
	reports.add_child(status_label)
	log_text = RichTextLabel.new()
	log_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_text.add_theme_font_size_override("normal_font_size", 12)
	reports.add_child(log_text)
	help_dialog = AcceptDialog.new()
	help_dialog.title = "实时战略试玩 · 操作与目标"
	help_dialog.dialog_text = "蓝色由你控制，AI 对手会经营、回防并反攻（三国同场或四国混战时，敌国之间也会互相征战）。
摧毁敌方总部，或以双中心霸权获胜：
金融与军事进度均达 100 并维持 60 秒；金融靠地产、市场与资金积累，
军事靠击杀、摧毁建筑与夺取地产，和平时期军事进度会缓慢回落。\n左键选择或拖框，右键地面移动、资源采集、可见敌人攻击。\nF 后左键攻击移动；X 停止并清空后续任务；句号键定位空闲工人。\n工人按住 Shift 右键可追加移动、采集、施工、维修；放置建筑或农田时 Shift 左键追加。\n每人最多 8 项后续任务；采集交完一批后转下一项，无后续则持续采集。\n农田开垦完有后续任务会离开，无后续则留田生产；左侧显示任务顺序。\n普通新命令替换旧任务；“清除后续任务”保留当前工作。排队建筑放置时付费，取消工人任务不拆工地。\n普通土地没有国界或预设地块限制，可直接安排建筑；“开垦种田”在点击处安排农田。\n农民开垦后播种，作物生长成熟才能收割；送至就近仓库或总部入库，收完自动补种。\n右键具体树木伐木，砍空后自动找附近可达树木；树干阻挡通行，砍空后腾地可建造或种田。仅收租地产保留圈定边界。\n选中市场可买卖粮食、工业、木材，每30秒按各国库存与随机波动调价。\n选工人建兵营；生产建筑右键设集结点，总部右键资源点可自动派新工人采集。\n选总部“扩建总部”，25 秒后解锁射手、骑兵；扩建时不能训练工人。\n二级后可再扩至三级（60 秒）：人口上限与基础收入提升，解锁三级科技。\n步兵反骑兵，射手远程压制步兵，骑兵快速突袭射手。\n\n黑色是未探索区域，暗色是已探索但无视野；右键可派部队前往侦察。\n骑兵视野更远。敌军离开视野后会隐藏，建筑灰影只是上次侦察的位置。\n已发现地产保留公开归属与等级，视野外驻军和敌方经营情况不显示。\n\n单位抵达中立地产附近后点击购买，可升级至三级；租金每 10 秒结算。\n地产内完工市场增加收益。敌军进入使资金与粮食停产；清除守军与建筑后，\n驻留 15 秒夺地。守军返回暂停进度，进攻部队撤离清空进度。\n中键或 WASD 平移，滚轮缩放，小地图跳转；空格暂停，Esc 取消命令指针。"
	help_dialog.get_label().autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help_dialog.dialog_text += "\n选工人“建哨塔”自动守卫；工人右键受损的己方建筑维修（携货也优先维修）；或按 R 后左键指定，X 停止。\n维修每人每秒消耗 1 工业、恢复 8 生命；工业不足时等待补给。"
	help_dialog.dialog_text += "\n指挥中心三成血触发背水一战（训练加速）；攻击霸权维持中的敌军可动摇倒计时。"
	help_dialog.dialog_text += "\n二级总部解锁投石车：选兵营“造投石车”，右键敌塔远程拆除。\n投石车对建筑强、对部队弱；步兵护卫可抵挡前来突袭的骑兵。"
	help_dialog.dialog_text += "\n“研发科技”打开科技面板：经济、军事、防御、民生四支共十二项；\n科技面板显示各项所需总部等级；研发实时进行，同一时间一项。"
	help_dialog.dialog_text += "\n选工人“建仓库”：80 资金、60 木材，12 秒施工。完工后就近收取粮食、木材和工业。\n“立即交货”可交出携货后继续工作；携货工人右键完好的己方仓库或总部可指定交货点；受损时优先维修。\n采集工人建完仓库自动恢复原采集；运输途中仓库被毁会保留货物并寻找其他交货点。"
	var instructions = help_dialog.dialog_text
	help_dialog.dialog_text = ""
	help_dialog.get_label().hide()
	var help_scroll = RichTextLabel.new()
	help_scroll.custom_minimum_size = Vector2(700, 430)
	help_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	help_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	help_scroll.text = instructions
	help_scroll.scroll_active = true
	help_dialog.add_child(help_scroll)
	help_dialog.confirmed.connect(_restore_pause)
	help_dialog.canceled.connect(_restore_pause)
	add_child(help_dialog)
	restart_dialog = ConfirmationDialog.new()
	restart_dialog.title = "选择对局"
	restart_dialog.get_ok_button().text = "开始新局"
	restart_dialog.get_cancel_button().text = "取消"
	var setup = VBoxContainer.new()
	setup.custom_minimum_size = Vector2(560, 250)
	setup.add_theme_constant_override("separation", 14)
	restart_dialog.add_child(setup)
	setup_warning = Label.new()
	setup_warning.custom_minimum_size.x = 540
	setup_warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	setup.add_child(setup_warning)
	mode_selector = OptionButton.new()
	for key in MODE_KEYS:
		mode_selector.add_item(sim.config["match_modes"][key]["name"])
	mode_selector.custom_minimum_size.y = 36
	mode_selector.item_selected.connect(func(_index): _refresh_mode_description())
	setup.add_child(mode_selector)
	map_selector = OptionButton.new()
	map_selector.add_item("山河大陆 · 6400×3840 · 丘陵 / 山脊 / 河谷")
	map_selector.add_item("经典平原 · 2400×1440 · 原版地图")
	map_selector.custom_minimum_size.y = 36
	map_selector.item_selected.connect(func(_index): _refresh_mode_description())
	setup.add_child(map_selector)
	nation_selector = OptionButton.new()
	for key in NATION_KEYS:
		nation_selector.add_item(sim.config["nations"][key]["name"])
	nation_selector.custom_minimum_size.y = 36
	nation_selector.item_selected.connect(func(_index): _refresh_mode_description())
	setup.add_child(nation_selector)
	scale_selector = OptionButton.new()
	scale_selector.add_item("1 个 AI 对手")
	scale_selector.add_item("2 个 AI · 三国同场")
	scale_selector.add_item("3 个 AI · 四国混战")
	scale_selector.custom_minimum_size.y = 36
	scale_selector.item_selected.connect(func(_index): _refresh_mode_description())
	setup.add_child(scale_selector)
	var challenge_row = HBoxContainer.new()
	challenge_row.add_theme_constant_override("separation", 8)
	setup.add_child(challenge_row)
	challenge_input = LineEdit.new()
	challenge_input.placeholder_text = "8 位挑战种子码（可选，固定地图与规则修饰）"
	challenge_input.custom_minimum_size = Vector2(280, 36)
	challenge_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	challenge_input.text_changed.connect(func(_t): _refresh_mode_description())
	challenge_row.add_child(challenge_input)
	var daily_button = _button(challenge_row, "今日挑战", _fill_daily_challenge, "使用今天日期生成挑战种子，同一台机器今天固定。")
	daily_button.custom_minimum_size = Vector2(90, 36)
	challenge_info_label = Label.new()
	challenge_info_label.add_theme_font_size_override("font_size", 12)
	challenge_info_label.add_theme_color_override("font_color", Color("9fb8c8"))
	setup.add_child(challenge_info_label)
	mode_description = Label.new()
	mode_description.custom_minimum_size.x = 540
	mode_description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	setup.add_child(mode_description)
	restart_dialog.add_button("读取存档", false, "load")
	restart_dialog.custom_action.connect(_load_from_picker)
	restart_dialog.confirmed.connect(_start_selected_match)
	restart_dialog.canceled.connect(_restore_pause)
	add_child(restart_dialog)
	research_dialog = PopupPanel.new()
	var panel = VBoxContainer.new()
	panel.custom_minimum_size = Vector2(600, 380)
	panel.add_theme_constant_override("separation", 10)
	research_dialog.add_child(panel)
	var tech_title = Label.new()
	tech_title.text = "研发科技"
	tech_title.add_theme_font_size_override("font_size", 18)
	panel.add_child(tech_title)
	research_status = Label.new()
	research_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(research_status)
	var tech_grid = GridContainer.new()
	tech_grid.columns = 2
	panel.add_child(tech_grid)
	for id in sim.config["techs"]:
		var button = Button.new()
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = Vector2(280, 60)
		button.pressed.connect(func(): _research_pick(id))
		tech_grid.add_child(button)
		research_buttons[id] = button
	research_close = _button(panel, "关闭", _close_research, "关闭科技面板，返回对局。")
	research_dialog.popup_hide.connect(_close_research)
	add_child(research_dialog)
	results_dialog = AcceptDialog.new()
	results_dialog.title = "对局结算"
	results_dialog.get_ok_button().text = "返回战场"
	var results_box = VBoxContainer.new()
	results_box.custom_minimum_size = Vector2(500, 280)
	results_box.add_theme_constant_override("separation", 10)
	results_dialog.add_child(results_box)
	results_title = Label.new()
	results_title.add_theme_font_size_override("font_size", 18)
	results_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	results_box.add_child(results_title)
	results_stats = Label.new()
	results_stats.add_theme_font_size_override("font_size", 14)
	results_box.add_child(results_stats)
	results_medals = Label.new()
	results_medals.add_theme_font_size_override("font_size", 15)
	results_medals.add_theme_color_override("font_color", Color("e8c96a"))
	results_box.add_child(results_medals)
	results_record = Label.new()
	results_record.add_theme_font_size_override("font_size", 13)
	results_record.add_theme_color_override("font_color", Color("9fb8c8"))
	results_box.add_child(results_record)
	results_dialog.add_button("再来一局", true, "rematch")
	results_dialog.add_button("调整配置", true, "settings")
	results_dialog.custom_action.connect(_on_results_action)
	add_child(results_dialog)



func _show_results():
	if not sim.stats.get("finalized", false):
		sim._finalize_match()
	var summary = sim.results_summary()
	results_title.text = summary["result"]
	results_title.add_theme_color_override("font_color", Color("9fd3a8") if summary["won"] else Color("e08a8a"))
	var lines = [
		"评级 %s    用时 %02d:%02d" % [summary["grade"], int(summary["duration"]) / 60, int(summary["duration"]) % 60],
		"击杀 %d    损失 %d    购地 %d    夺地 %d" % [summary["kills"], summary["losses"], summary["purchased"], summary["captured"]],
		"峰值人口 %d    经济总量 %d 资金" % [summary["peak_population"], summary["earned_money"]],
		"霸权峰值 · 金融 %d    军事 %d" % [summary["max_financial"], summary["max_military"]]
	]
	results_stats.text = "\n".join(lines)
	var medal_list = summary["medals"]
	results_medals.text = "勋章：" + ("、".join(medal_list) if not medal_list.is_empty() else "无")
	var rec = sim.current_record()
	results_record.text = ""
	if not rec.is_empty():
		results_record.text = "本配置战绩：%d 战 %d 胜" % [int(rec.get("plays", 0)), int(rec.get("wins", 0))]
		if float(rec.get("best_time", 0.0)) > 0:
			results_record.text += " · 最快 %02d:%02d · 最佳评级 %s" % [int(rec["best_time"]) / 60, int(rec["best_time"]) % 60, rec.get("best_grade", "-")]
	if sim.stats.get("unlocked_hard", false):
		results_record.text += "\n新解锁：困难对战模式！"
	var total = sim.total_record()
	results_record.text += "\n全部战绩：%d 战 %d 胜" % [total["plays"], total["wins"]]
	results_dialog.popup_centered_clamped(Vector2i(540, 400), 0.9)


func _on_results_action(action):
	if action == "rematch":
		results_dialog.hide()
		sim.new_game(14, sim.match_mode, sim.nations[0], sim.team_count - 1, sim.challenge_code, sim.terrain_map.map_id)
		world.input_blocked = false
		var hq = sim._hq(0)
		world.camera = hq["pos"] if not hq.is_empty() else Vector2(400, 470)
		last_money = -1
		_refresh_ui()
	elif action == "settings":
		results_dialog.hide()
		_ask_restart()

func _band(parent):
	var panel = PanelContainer.new()
	parent.add_child(panel)
	var margin = MarginContainer.new()
	for edge in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + edge, 8)
	panel.add_child(margin)
	var box = VBoxContainer.new()
	margin.add_child(box)
	return box


func _button(parent, text, callback, tip):
	var button = Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.tooltip_text = tip
	button.add_theme_font_size_override("font_size", 13)
	button.custom_minimum_size = Vector2(64, 28)
	if parent is GridContainer:
		button.custom_minimum_size = Vector2(0, 30)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	else:
		button.size_flags_horizontal = Control.SIZE_FILL
	button.pressed.connect(callback)
	parent.add_child(button)
	return button


func _process(delta):
	refresh_clock += delta
	if refresh_clock > 0.2:
		refresh_clock = 0.0
		_refresh_ui()


func _input(event):
	if help_dialog == null or help_dialog.visible or restart_dialog.visible or (results_dialog != null and results_dialog.visible):
		return
	if event is InputEventKey and event.pressed and not event.echo and not event.ctrl_pressed and not event.alt_pressed and not event.meta_pressed:
		match event.keycode:
			KEY_SPACE:
				_toggle_pause()
			KEY_ESCAPE:
				world.placing = ""
				world.attack_moving = false
			KEY_F:
				_begin_attack_move()
			KEY_R:
				_begin_repair()
			KEY_X:
				_stop_selected()
			KEY_PERIOD:
				world.select_idle_worker()
			_:
				return
		get_viewport().set_input_as_handled()


func _toggle_pause():
	if sim.result == "":
		sim.paused = not sim.paused
	_refresh_ui()


func _show_help():
	was_paused = sim.paused
	sim.paused = true
	world.input_blocked = true
	help_dialog.popup_centered_clamped(Vector2i(750, 520), 0.94)


func _ask_restart(first_launch = false):
	was_paused = true if first_launch else sim.paused
	sim.paused = true
	world.input_blocked = true
	mode_selector.set_item_disabled(3, not sim.hard_unlocked())
	var mode_index = MODE_KEYS.find(sim.match_mode)
	mode_selector.select(0 if first_launch else (2 if mode_index < 0 else mode_index))
	map_selector.select(0 if first_launch or sim.terrain_map.map_id == "highlands" else 1)
	nation_selector.select(0 if first_launch else NATION_KEYS.find(sim.nations[0]))
	scale_selector.select(0 if first_launch else clampi(sim.team_count - 2, 0, 2))
	setup_warning.text = "首次试玩建议选择新手练习，也可以读取已有存档。" if first_launch else "开始新局会放弃当前未保存的进度；取消可返回当前对局。"
	_refresh_mode_description()
	restart_dialog.popup_centered_clamped(Vector2i(600, 350), 0.94)
	_refresh_ui()


func _fill_daily_challenge():
	challenge_input.text = sim.daily_challenge_code()
	_refresh_mode_description()


func _refresh_mode_description():
	var key = MODE_KEYS[mode_selector.selected]
	var descriptions = {
		"practice": "九步练习：采集、建军、收租、防守、攻城。\n无自动进攻与敌方扩军；准备好后手动发起两人防守演练。\n练习初始资源：1000 资金、350 工业、300 粮食。敌方基地有固定哨塔。",
		"relaxed": "首次定时出征 240 秒，之后每 75 秒检查；每 30 秒尝试出兵。\n敌方作战单位与排队合计最多 8 名；仍会经营、回防和攻城。\n双方生命、伤害与生产费用不变，基地被毁仍会失败。",
		"standard": "保留原对战：首次定时出征 120 秒，之后每 45 秒检查；每 18 秒尝试出兵。\n敌方正常经营、扩建、回防与进攻，遵守资源和人口限制。",
		"hard": "困难对战：敌方 90 秒首攻、36 秒出征间隔、14 秒出兵、资金储备更低。\n通关一次标准对战后解锁。"
	}
	descriptions[key] += "\n山河大陆面积为经典图约 7.1 倍：山脊不可穿越，缓坡行军稍慢，平整高地可建设。" if map_selector.selected == 0 else "\n经典平原保留原地图布局，可继续熟悉原版节奏。"
	var nation = sim.config["nations"][NATION_KEYS[nation_selector.selected]]
	mode_description.text = descriptions[key] + "\n%s（%s）：%s 对手为%s。" % [nation["name"], nation["summary"], nation["description"], sim.config["nations"][nation["ai_opponent"]]["name"]]
	if scale_selector != null:
		var practice_locked = key == "practice"
		scale_selector.disabled = practice_locked
		if practice_locked and scale_selector.selected != 0:
			scale_selector.select(0)
		if practice_locked:
			mode_description.text += "\n练习模式固定为单一对手；需要多个 AI 对手请选择轻松或标准对战。"
		elif scale_selector.selected == 1:
			mode_description.text += "\n三国同场：另两个国家都由 AI 控制并互相征战；征服全部敌国或达成双中心霸权获胜。"
		elif scale_selector.selected == 2:
			mode_description.text += "\n四国混战：三个 AI 敌国互相征战；首个 AI 国家会派出两支队伍（以颜色区分）；征服全部敌国或达成双中心霸权获胜。"


	var code0 = challenge_input.text.strip_edges().to_upper()
	if code0 == "":
		challenge_info_label.text = ""
	else:
		var info = sim.challenge_info(code0)
		challenge_info_label.text = ("挑战：" + str(info["name"]) + "——" + str(info["description"])) if not info.is_empty() else "无效种子码：需要 8 位字母数字。"


func _start_selected_match():
	restart_dialog.hide()
	results_dialog.hide()
	var code = challenge_input.text.strip_edges().to_upper()
	var picked_mode = MODE_KEYS[mode_selector.selected]
	if picked_mode == "hard" and not sim.hard_unlocked():
		picked_mode = "standard"
	sim.new_game(14, picked_mode, NATION_KEYS[nation_selector.selected], scale_selector.selected + 1, code, "highlands" if map_selector.selected == 0 else "classic")
	world.input_blocked = false
	var hq = sim._hq(0)
	world.camera = hq["pos"] if not hq.is_empty() else Vector2(400, 470)
	last_money = -1
	_refresh_ui()


func _load_from_picker(action):
	if action != "load":
		return
	if sim.load_game():
		restart_dialog.hide()
		results_dialog.hide()
		world.input_blocked = false
		var hq = sim._hq(0)
		world.camera = hq["pos"] if not hq.is_empty() else Vector2(400, 470)
		last_money = -1
		_refresh_ui()
	else:
		setup_warning.text = "未能读取存档；可选择模式开始新局，或取消返回。"


func _restore_pause():
	sim.paused = was_paused
	world.input_blocked = false


func _show_research():
	world.input_blocked = true
	_refresh_research_dialog()
	var viewport_size = Vector2(get_viewport().get_visible_rect().size)
	var dialog_size = Vector2(620, 460).min(viewport_size * 0.94)
	research_dialog.popup(Rect2i(((viewport_size - dialog_size) / 2).floor(), dialog_size))


func _close_research():
	research_dialog.hide()
	world.input_blocked = false


func _research_pick(id):
	sim.research(id)
	_refresh_research_dialog()
	_refresh_ui()


func _refresh_research_dialog():
	if sim.researching[0] != "":
		research_status.text = "正在研发%s：剩余 %.1f 秒。同一时间只能进行一项研发，对局不会暂停。" % [sim.config["techs"][sim.researching[0]]["name"], sim.research_remaining[0]]
	elif sim.techs[0].is_empty():
		research_status.text = "选择一项科技开始研发；民生分支一级总部即可，其余分支需要二级总部。"
	else:
		research_status.text = "已研发 %d 项：%s。" % [sim.techs[0].size(), "、".join(sim.techs[0].map(func(id): return sim.config["techs"][id]["name"]))]
	for id in research_buttons:
		var tech = sim.config["techs"][id]
		var button = research_buttons[id]
		var reason = sim.research_reason(id)
		var state = reason
		if sim.techs[0].has(id):
			state = "已研发"
		elif sim.researching[0] == id:
			state = "研发中 %.1f 秒" % sim.research_remaining[0]
		button.text = "%s · %s
%s · %.0f 秒%s" % [tech["name"], tech["branch"], _cost_text(tech["cost"]), float(tech["duration"]), "" if state == "" else "\n" + state]
		button.disabled = sim.result != "" or sim.techs[0].has(id) or reason != ""
		button.tooltip_text = tech["description"] if reason == "" or sim.techs[0].has(id) else "%s\n%s" % [tech["description"], reason]


func _on_selection_changed():
	if world.selected_ids.size() > 0:
		audio.play("select")
	_refresh_ui()


func _toggle_audio():
	audio_button.text = "音效：关" if audio.toggle_mute() else "音效：开"


func _on_notice(message):
	if status_label != null:
		status_label.text = message


func _selected_building_id():
	if world.selected_ids.size() == 1:
		var e = sim.entity_by_id(world.selected_ids[0])
		if not e.is_empty() and not sim.is_unit(e) and e["team"] == 0:
			return e["id"]
	return -1


func _cost_text(cost):
	var parts = []
	for key in ["money", "industry", "food", "wood"]:
		if cost.has(key):
			parts.append("%s%d" % [_res_name(key), cost[key]])
	return " / ".join(parts)


func _refresh_ui():
	if world == null or research_dialog == null:
		return
	if sim.result != last_result:
		last_result = sim.result
		if last_result != "":
			_show_results()
	var r = sim.resources[0]
	if last_money >= 0 and int(r["money"]) > last_money:
		money_flash = 0.6
	if money_flash > 0:
		money_flash -= 0.2
		resource_label.modulate = Color(1.4, 1.3, 0.85)
	else:
		resource_label.modulate = Color.WHITE
	last_money = int(r["money"])
	if last_money >= 0 and int(r["money"]) > last_money:
		money_flash = 0.6
	if money_flash > 0:
		money_flash -= 0.2
		resource_label.modulate = Color(1.4, 1.3, 0.85)
	else:
		resource_label.modulate = Color.WHITE
	last_money = int(r["money"])
	resource_label.text = "资金 %d    工业 %d    粮食 %d    木材 %d    人口 %d / %d    总部 %d 级" % [r["money"], r["industry"], r["food"], r.get("wood", 0), sim.population(0), sim.population_cap(0), sim.development_tier(0)]
	var income = 0
	var stopped_districts = 0
	var land_food = 0
	for d in sim.districts:
		if d["owner"] == 0:
			var report = sim.territory.report(sim, d)
			income += report["money"]
			land_food += report["food"]
			stopped_districts += 1 if report["blocked"] else 0
	income_label.text = "结算 %.0f 秒 · 基础 +%d · 地产 +%d/+%d · 停产 %d 处" % [maxf(0, sim.config["income_interval"] - sim.income_clock), sim.base_income(0), income, land_food, stopped_districts]
	var enemies_left = range(1, sim.team_count).filter(func(t): return not sim.eliminated[t]).size()
	enemy_base_button.text = "敌国方位 %d" % enemies_left
	enemy_base_button.disabled = enemies_left == 0 or sim.result != ""
	clock_label.text = "%s · %s · %02d:%02d" % [sim.team_name(0), sim.mode_value("name", "标准对战"), int(sim.elapsed) / 60, int(sim.elapsed) % 60]
	if sim.victory_enabled():
		var vc = sim.config["victory"]
		var threshold = int(vc["threshold"])
		var hold_seconds = float(vc["hold_seconds"])
		var parts = ["金融霸权 %d/%d" % [int(sim.victory["financial"][0]), threshold], "军事霸权 %d/%d" % [int(sim.victory["military"][0]), threshold]]
		var enemy_alert = false
		if sim.victory["hold"][0] > 0:
			parts.append("我方霸权维持中：还剩 %d 秒" % int(ceil(hold_seconds - sim.victory["hold"][0])))
		var leading = -1
		for t in range(1, sim.team_count):
			if sim.eliminated[t]:
				continue
			if sim.victory["hold"][t] > 0:
				leading = t
				break
			if leading == -1 and (sim.victory["financial"][t] >= float(vc["warning"]) or sim.victory["military"][t] >= float(vc["warning"])):
				leading = t
		if leading != -1:
			enemy_alert = true
			if sim.victory["hold"][leading] > 0:
				parts.append("%s霸权维持中：还剩 %d 秒，立即打断！" % [sim.team_name(leading), int(ceil(hold_seconds - sim.victory["hold"][leading]))])
			else:
				parts.append("%s进度：金融 %d · 军事 %d" % [sim.team_name(leading), int(sim.victory["financial"][leading]), int(sim.victory["military"][leading])])
		victory_label.text = "  ·  ".join(parts)
		victory_label.add_theme_color_override("font_color", Color("e08a8a") if enemy_alert else Color("9fd3a8"))
		if enemy_alert:
			var pulse = 0.75 + 0.25 * sin(sim.elapsed * 6.0)
			victory_label.modulate = Color(1.0, pulse, pulse)
		elif sim.victory["hold"][0] > 0:
			victory_label.modulate = Color(0.8, 1.1, 0.9)
		else:
			victory_label.modulate = Color.WHITE
	else:
		victory_label.text = ""
	pause_button.text = "继续" if sim.paused else "暂停"
	var stopped = sim.paused or sim.result != ""
	var workers = 0
	var soldiers = 0
	var chosen = []
	for id in world.selected_ids:
		var e = sim.entity_by_id(id)
		if sim.fog.sees_entity(sim, e):
			chosen.append(e)
			if e["team"] == 0:
				workers += 1 if e["kind"] == "worker" else 0
				soldiers += 1 if sim.is_combat_unit(e) else 0
	selected_title.text = "未选中单位"
	selected_description.text = "工人负责采集和建造。\n步兵 / 射手 / 骑兵负责作战。\n扩建总部后解锁新兵种。"
	if chosen.size() == 1:
		var e = chosen[0]
		var def = sim.config["units"].get(e["kind"], sim.config["buildings"].get(e["kind"], {}))
		selected_title.text = "%s · %s" % [def["name"], sim.team_name(e["team"])]
		selected_description.text = "生命 %d / %d" % [e["hp"], def["hp"]]
		if sim.is_unit(e):
			if sim.terrain_map.map_id == "highlands":
				selected_title.text += " · 高地" if sim.terrain_map.height_at(e["pos"]) >= 40 else ""
			selected_description.text += "\n状态：%s" % {"idle": "待命", "move": "移动", "attack_move": "攻击移动", "gather": "采集与运输", "clear": "开垦荒地", "build": "施工", "repair": "维修", "deliver": "交货", "attack": "攻击"}.get(e["order"], e["order"])
			if e["kind"] == "worker" and e["order"] == "gather":
				var field = sim.deposit_by_id(e["target"])
				if sim.forestry.is_forest(field) and not e["returning"]:
					var tree = sim.forestry.tree_by_index(field, e.get("tree_index", -1))
					selected_description.text += "\n伐木 · 树木%d · 剩余%d木材" % [tree.get("index", -1) + 1, tree.get("amount", 0)] if not tree.is_empty() else "\n等待可达树木"
				if field.get("renewable", false) and not e["returning"]:
					selected_description.text += "\n" + sim.frontier.farm_status(sim, field)
			if e["order"] == "repair":
				selected_description.text += "\n工业不足，等待补给" if e.get("repair_starved", false) else "\n维修消耗工业；修好后待命"
			if e.get("traffic_blocked", false) and e["order"] != "idle":
				selected_description.text += "（受阻绕行）"
			if e["cargo"] > 0:
				selected_description.text += "\n携带%s：%d" % [_res_name(e["cargo_kind"]), e["cargo"]]
				if e["returning"] and e["order"] in ["gather", "clear", "build", "deliver"]:
					var store = sim.entity_by_id(e.get("dropoff_id", -1))
					selected_description.text += " → " + (sim.config["buildings"][store["kind"]]["name"] if not store.is_empty() else "等待可达交货点")
			if e["kind"] == "worker" and e.get("deliveries", 0) > 0:
				selected_description.text += "\n已运回 %d 批资源" % e["deliveries"]
			if sim.is_combat_unit(e):
				selected_description.text += "\n" + def["role"] + "\n攻击 %d · 射程 %d · 移速 %d" % [def["damage"], def["range"], def["speed"]]
				if def.has("building_bonus"):
					selected_description.text += "\n对建筑 %d · 装填 %.1f 秒" % [def["damage"] * def["building_bonus"], def["cooldown"]]
		elif not e["complete"]:
			selected_description.text += "\n施工进度 %d%%\n右键派工人继续施工。" % (e["progress"] / def["duration"] * 100)
		elif e["team"] == 0 and not e["queue"].is_empty():
			selected_description.text += "\n训练队列 %d / 3\n%s：剩余 %.1f 秒" % [e["queue"].size(), sim.config["units"][e["queue"][0]["kind"]]["name"], e["queue"][0]["remaining"]]
			if e.get("spawn_blocked", false):
				selected_description.text += "\n出口拥堵，请移开附近单位。"
		if not sim.is_unit(e) and e["team"] == 0 and e["complete"]:
			var repairers = sim.entities.filter(func(unit): return unit["hp"] > 0 and unit["team"] == 0 and unit["order"] == "repair" and unit["target"] == e["id"])
			if not repairers.is_empty():
				selected_description.text += "\n维修中：%d 名工人%s" % [repairers.size(), "（缺工业，等待补给）" if not sim.can_afford(0, sim.config["repair"]["cost"]) else ""]
		if e["kind"] in ["hq", "barracks"] and e["complete"] and e["team"] == 0:
			selected_description.text += "\n右键设置集结点" + ("（已设置）" if e.has("rally") else "")
		if e["kind"] == "warehouse" and e["complete"]:
			selected_description.text += "\n工人就近交货：粮食 / 木材 / 工业\n已接收运货 %d 次" % e.get("received_batches", 0)
		if e["kind"] == "tower" and e["complete"]:
			selected_description.text += "\n自动警戒 · 优先攻击敌方部队\n攻击 %d · 射程 %d" % [def["damage"], def["range"]]
		if not sim.is_unit(e) and e["team"] == 0 and e["complete"] and e["hp"] < def["hp"]:
			selected_description.text += "\n选工人右键维修；携带的资源会保留" if e["kind"] in ["hq", "warehouse"] else "\n选工人右键这里维修"
		if not sim.is_unit(e):
			selected_title.text += " · %d级" % sim.building_tier(e)
		if e["kind"] == "hq" and e["team"] == 0:
			if e.has("development_remaining"):
				selected_description.text += "\n扩建剩余 %.1f 秒" % e["development_remaining"]
			elif int(e.get("tier", 1)) >= 3:
				selected_description.text += "\n已达最高三级：人口上限与基础收入提升"
			elif int(e.get("tier", 1)) == 2:
				selected_description.text += "\n射手、骑兵已解锁；扩建三级解锁高级科技"
				selected_description.text += "\n" + _cost_text(sim.development_cost(3))
			else:
				selected_description.text += "\n扩建解锁射手、骑兵"
				selected_description.text += "\n" + _cost_text(sim.config["development"]["cost"])
	elif chosen.size() > 1:
		selected_title.text = "已选 %d 个单位" % chosen.size()
		selected_description.text = "工人 %d · 作战部队 %d\n右键地面：编队移动。\n右键敌人：作战部队进攻。" % [workers, soldiers]
	elif world.selected_district >= 0:
		var d = sim.districts[world.selected_district]
		var report = sim.territory.report(sim, d)
		selected_title.text = "%s · %d 级" % [d["name"], d["level"]]
		selected_description.text = "%s · %s\n基础 %d + 市场 %d + 事件 %d + 国家 %d\n每 %d 秒实收 %d 资金 / %d 粮食" % [sim.team_name(d["owner"]), sim.territory.state_text(sim, d), report["base"], report["market"], report["event"], report["nation"], sim.config["income_interval"], report["money"], report["food"]]
		if d["owner"] == -1:
			selected_description.text += "\n购买 %d 资金" % d["price"]
		elif d["owner"] == 0 and d["level"] < 3:
			selected_description.text += "\n升至 %d 级：%d 资金" % [d["level"] + 1, sim.territory.upgrade_cost(sim, d)]
		elif d["owner"] == 1:
			selected_description.text += "\n清除守军与建筑，部队驻留夺取。"
		if d["owner"] != 0 and not sim.fog.sees_point(sim, d["area"].get_center()):
			selected_description.text = "%s · 地籍信息\n基础租金 %d · 购买价 %d\n当前无视野，经营与驻军未知。" % [sim.team_name(d["owner"]), report["base"], d["price"]]
	elif world.selected_plot >= 0:
		var plot = sim.land_plot_by_id(world.selected_plot)
		selected_title.text = plot.get("name", "拓荒土地")
		selected_description.text = "普通空地可自由安排建筑和农田。\n选工人，点击“开垦种田”指定位置。"
		if plot.get("progress", 0.0) > 0:
			selected_description.text += "\n开垦进度 %.0f%%" % plot["progress"]
	elif world.selected_deposit >= 0:
		var d = sim.deposit_by_id(world.selected_deposit)
		selected_title.text = d.get("name", "资源点")
		var resource_label_text = _res_name(d.get("kind", "resource"))
		selected_description.text = "%s · %s\n选工人后右键这里采集。" % [resource_label_text, sim.frontier.farm_status(sim, d) if d.get("renewable", false) else "剩余资源 %d" % d.get("amount", 0)]
		var resource_point = d.get("pos", Vector2.ZERO)
		if sim.forestry.is_forest(d):
			var tree = sim.forestry.tree_by_index(d, world.selected_tree)
			if not tree.is_empty():
				resource_point = tree["pos"]
				selected_title.text = "%s · 树木%d" % [d["name"], tree["index"] + 1]
				selected_description.text = "本树剩余 %d 木材 · 林区共 %d\n选工人右键此树伐木；砍空后自动换树。\n树干清除后可通行、建造或种田。" % [tree["amount"], d["amount"]]
		if not sim.fog.sees_point(sim, resource_point):
			selected_description.text = "已探明资源点 · 当前无视野\n剩余数量需要再次侦察。"
	build_barracks.disabled = stopped or workers == 0 or not sim.can_afford(0, sim.config["buildings"]["barracks"]["cost"])
	attack_move_button.disabled = stopped or soldiers == 0
	stop_button.disabled = stopped or workers + soldiers == 0
	var idle_count = world.idle_worker_ids().size()
	idle_worker_button.text = "空闲工人 %d" % idle_count
	idle_worker_button.disabled = idle_count == 0
	build_market.disabled = stopped or workers == 0 or not sim.can_afford(0, sim.config["buildings"]["market"]["cost"])
	build_tower.disabled = stopped or workers == 0 or not sim.can_afford(0, sim.config["buildings"]["tower"]["cost"])
	build_tower.tooltip_text = _action_tooltip("哨塔", sim.config["buildings"]["tower"]["cost"], "%.0f 秒施工。完工后自动攻击敌方单位，不攻击建筑。" % sim.config["buildings"]["tower"]["duration"], workers)
	build_barracks.tooltip_text = _action_tooltip("兵营", sim.config["buildings"]["barracks"]["cost"], "12 秒施工。先选工人，再左键放置。", workers)
	build_market.tooltip_text = _action_tooltip("市场", sim.config["buildings"]["market"]["cost"], "10 秒施工。建在购入地产内增加租金。", workers)
	var id = _selected_building_id()
	var selected_building = sim.entity_by_id(id)
	var hq_selected = not selected_building.is_empty() and selected_building["kind"] == "hq" and selected_building["team"] == 0
	var barracks_selected = not selected_building.is_empty() and selected_building["kind"] == "barracks" and selected_building["team"] == 0
	build_barracks.visible = workers > 0
	build_market.visible = workers > 0
	build_tower.visible = workers > 0
	build_warehouse.visible = workers > 0
	build_warehouse.disabled = stopped or workers == 0 or not sim.can_afford(0, sim.config["buildings"]["warehouse"]["cost"])
	build_warehouse.tooltip_text = _action_tooltip("资源仓库", sim.config["buildings"]["warehouse"]["cost"], "12 秒施工。收取粮食、木材和工业；完工后工人自动就近交货。", workers)
	return_cargo_button.visible = workers > 0
	var has_cargo = chosen.any(func(e): return e["team"] == 0 and e["kind"] == "worker" and e["cargo"] > 0)
	return_cargo_button.disabled = stopped or not has_cargo
	return_cargo_button.tooltip_text = "先送回当前携带资源，再继续原采集、开垦或施工任务。" + ("\n当前暂停或对局已结束。" if stopped else ("\n当前未携带资源。" if not has_cargo else ""))
	clear_land_button.visible = false
	repair_button.visible = workers > 0
	repair_button.disabled = stopped or workers == 0
	repair_button.tooltip_text = "R：左键选择受损的己方建筑；也可直接右键维修。\n每人每秒消耗 1 工业，基础恢复 8 生命，修满自动停止。" + ("\n" + sim.resource_reason(0, sim.config["repair"]["cost"]) + "；工人会等待补给。" if not sim.can_afford(0, sim.config["repair"]["cost"]) else "")
	farm_button.visible = workers > 0
	clear_land_button.disabled = stopped or workers == 0
	farm_button.disabled = stopped or workers == 0
	attack_move_button.visible = soldiers > 0
	stop_button.visible = workers + soldiers > 0
	train_worker.visible = hq_selected
	develop_button.visible = hq_selected
	train_soldier.visible = barracks_selected
	train_archer.visible = barracks_selected
	train_cavalry.visible = barracks_selected
	train_siege.visible = barracks_selected
	train_special.visible = barracks_selected
	purchase_button.visible = world.selected_district >= 0
	var market_selected = not selected_building.is_empty() and selected_building["kind"] == "market" and selected_building["team"] == 0 and selected_building["complete"]
	for offer_id in trade_buttons:
		var offer = sim.market_offer(offer_id)
		var reason = sim.trade_reason(offer_id, 0)
		var gk = offer["give"].keys()[0]
		var tk = offer["get"].keys()[0]
		trade_buttons[offer_id].visible = market_selected
		trade_buttons[offer_id].disabled = stopped or reason != ""
		trade_buttons[offer_id].text = "%s\n%d → %d" % [offer["name"], offer["give"][gk], offer["get"][tk]]
		trade_buttons[offer_id].tooltip_text = "%s：%s\n下次行情更新：%.0f 秒%s" % [offer["name"], sim.market_price_text(offer_id), ceil(30.0 - sim.market_clock), ("\n" + reason) if reason != "" else ""]
	var worker_reason = sim.training_reason(id, "worker")
	var soldier_reason = sim.training_reason(id, "soldier")
	train_worker.disabled = stopped or worker_reason != ""
	train_soldier.disabled = stopped or soldier_reason != ""
	train_worker.tooltip_text = worker_reason if worker_reason != "" else _cost_text(sim.config["units"]["worker"]["cost"])
	train_soldier.tooltip_text = soldier_reason if soldier_reason != "" else _cost_text(sim.config["units"]["soldier"]["cost"])
	var special_kind = sim.signature_unit(0)
	train_special.text = "训练%s" % sim.config["units"][special_kind]["name"]
	for entry in [[train_archer, "archer"], [train_cavalry, "cavalry"], [train_siege, "siege"], [train_special, special_kind]]:
		var reason = sim.training_reason(id, entry[1])
		entry[0].disabled = stopped or reason != ""
		entry[0].tooltip_text = reason if reason != "" else "%s；%s" % [_cost_text(sim.config["units"][entry[1]]["cost"]), sim.config["units"][entry[1]]["role"]]
	research_button.disabled = stopped
	if research_dialog.visible:
		_refresh_research_dialog()
	var develop_reason = sim.development_reason(id)
	develop_button.disabled = stopped or develop_reason != ""
	var target_tier = mini(sim.development_tier(0) + 1, 3)
	develop_button.text = "扩建至三级" if target_tier >= 3 else "扩建总部"
	develop_button.tooltip_text = "%s；%.0f 秒扩建。%s" % [_cost_text(sim.development_cost(target_tier)), sim.development_duration(target_tier), develop_reason]
	var purchase_reason = sim.purchase_reason(world.selected_district)
	purchase_button.text = "购买领地"
	if world.selected_district >= 0:
		var d = sim.districts[world.selected_district]
		if d["owner"] == 0:
			purchase_button.text = "升级地产" if d["level"] < 3 else "地产已满级"
			purchase_reason = sim.territory.upgrade_reason(sim, d["id"])
		elif d["owner"] == 1:
			purchase_button.text = "敌方地产"
			purchase_reason = "不能购买敌方地产。派作战部队进入，清除守军与建筑后持续驻留 15 秒夺取。"
	purchase_button.disabled = stopped or purchase_reason != ""
	purchase_button.tooltip_text = purchase_reason if purchase_reason != "" else "投资后从下一次结算起按新等级发放租金；敌军进入会使收益暂停。"
	_refresh_worker_tasks(chosen, stopped)
	log_text.text = "\n".join(sim.history.slice(maxi(0, sim.history.size() - 4)))
	_refresh_objective()


func _clear_worker_tasks():
	if sim.paused or sim.result != "":
		return
	for id in sim.frontier.workers(sim, world.selected_ids, 0):
		sim.tasks.clear_pending(sim.entity_by_id(id))
	_on_notice("已清除后续任务；当前工作继续，已付费工地保留。")
	_refresh_ui()


func _refresh_worker_tasks(chosen, stopped):
	var workers = chosen.filter(func(e): return e["team"] == 0 and e["kind"] == "worker")
	task_panel.visible = not workers.is_empty()
	if workers.is_empty():
		return
	var total = 0
	for e in workers:
		total += e.get("task_queue", []).size()
	clear_tasks_button.disabled = stopped or total == 0
	if workers.size() == 1:
		var e = workers[0]
		var pending = e.get("task_queue", [])
		var lines = ["工人%d · 当前：%s" % [e["id"], sim.tasks.current_title(sim, e)]]
		var waiting = e.get("task_wait_reason", "")
		if e.get("repair_starved", false) and e["order"] == "repair":
			waiting = "工业不足，等待补给"
		elif e.get("dropoff_waiting", false) and e["cargo"] > 0 and e["returning"]:
			waiting = "携货等待可达的仓库或总部"
		if waiting != "":
			lines.append(waiting)
		lines.append("后续任务 %d / 8" % pending.size())
		var full = []
		for index in range(pending.size()):
			var line = "%d. %s" % [index + 1, sim.tasks.title(sim, pending[index])]
			full.append(line)
			if index < 4:
				lines.append(line)
		if pending.size() > 4:
			lines.append("另有%d项；悬停查看全部" % (pending.size() - 4))
		if e["order"] == "gather" and not pending.is_empty():
			lines.append("本批资源交货后继续后续任务")
		lines.append("Shift追加任务 · X全部停止")
		task_label.text = "\n".join(lines)
		task_label.tooltip_text = "\n".join(full)
	else:
		task_label.text = "已选%d名工人 · 共%d项后续任务\n单选工人查看执行顺序。\nShift追加任务 · X全部停止" % [workers.size(), total]
		task_label.tooltip_text = ""
	task_panel.size.y = 0


func _res_name(key):
	return {"money": "资金", "industry": "工业", "food": "粮食", "wood": "木材"}.get(key, key)


func _action_tooltip(name, cost, details, worker_count):
	var reason = ""
	if worker_count <= 0:
		reason = "先选中至少一名工人。"
	else:
		reason = sim.resource_reason(0, cost)
	return "%s：%s；%s%s" % [name, _cost_text(cost), details, ("\n当前不可用：" + reason) if reason != "" else ""]


func _do_trade(offer_id):
	sim.trade(offer_id, 0)
	_refresh_ui()


func _begin_repair():
	if sim.paused or sim.result != "" or sim.frontier.workers(sim, world.selected_ids, 0).is_empty():
		return
	world.attack_moving = false
	world.placing = "repair"
	_on_notice("左键受损己方建筑开始维修；按住 Shift 点击追加维修。右键或 Esc 取消指针。")
	_refresh_ui()


func _begin_land(farm):
	if sim.paused or sim.result != "":
		return
	world.attack_moving = false
	world.placing = "farm" if farm else "land"
	_on_notice("左键选择已侦察空地；按住 Shift 点击追加开垦。红色预览说明不可用；右键或 Esc 取消。")
	_refresh_ui()


func _begin_build(kind):
	world.attack_moving = false
	world.placing = kind
	_on_notice("左键在已侦察的空地放置%s；收租地产须先购入。Shift点击可追加施工（放置时付费）；红色预览代表不可建造，右键或 Esc 取消。" % sim.config["buildings"][kind]["name"])


func _begin_attack_move():
	if sim.paused or sim.result != "":
		return
	for id in world.selected_ids:
		var e = sim.entity_by_id(id)
		if not e.is_empty() and e["team"] == 0 and sim.is_combat_unit(e):
			world.placing = ""
			world.attack_moving = true
			_on_notice("左键目的地：部队沿途迎敌，战斗结束后继续前进；右键或 Esc 取消。")
			return
	_on_notice("先选中至少一名我方作战单位。")


func _stop_selected():
	if sim.paused or sim.result != "":
		return
	world.placing = ""
	world.attack_moving = false
	sim.order_stop(world.selected_ids)
	_refresh_ui()


func _buy_selected_district():
	if world.selected_district >= 0 and sim.districts[world.selected_district]["owner"] == 0:
		sim.territory.upgrade(sim, world.selected_district)
	else:
		sim.buy_district(world.selected_district)
	_refresh_ui()


func _refresh_objective():
	objective_row.visible = true
	if sim.result != "":
		objective_label.text = sim.result
		objective_button.text = "回到基地"
	elif world.placing == "repair":
		var target = world._entity_at(world.to_world(world.pointer))
		var reason = sim.defense.repair_reason(sim, target.get("id", -1)) if world.cursor_over_map else ""
		objective_label.text = "修复建筑：" + (reason if reason != "" else "左键受损的己方建筑；右键取消。")
		objective_button.text = "取消维修"
	elif world.placing in ["land", "farm"]:
		var reason = sim.development_land_reason(world.to_world(world.pointer), world.selected_ids, 0, world.placing == "farm") if world.cursor_over_map else ""
		objective_label.text = "%s：%s" % ["开垦种田" if world.placing == "farm" else "开垦土地", reason if reason != "" else "在已侦察空地左键确认；工人到达后开始开垦。"]
		objective_button.text = "取消开垦"
	elif world.placing != "":
		var reason = sim.construction_reason(world.placing, world.to_world(world.pointer), world.selected_ids) if world.cursor_over_map else ""
		objective_label.text = "正在放置%s：%s" % [sim.config["buildings"][world.placing]["name"], reason if reason != "" else "在合规空地左键确认，右键取消。"]
		objective_button.text = "取消建造"
	elif world.attack_moving:
		objective_label.text = "攻击移动 · 左键目的地，部队沿途迎敌，战后继续前进；右键取消。"
		objective_button.text = "取消命令"
	elif sim.match_mode == "practice":
		var lesson = sim.guide.objective(sim)
		objective_label.text = "练习 %d / 9 · %s\n%s" % [sim.practice["step"] + 1, lesson["title"], lesson["text"]]
		objective_button.text = lesson["button"]
	elif not sim.milestones["gather"]:
		objective_label.text = "目标 1 · 选中工人，右键矿石堆或农田，等待资源运回指挥中心。"
		objective_button.text = "选中工人"
	elif not sim.milestones["build"]:
		objective_label.text = "目标 2 · 选一名工人，点击“建兵营”，在已侦察的合规空地自由放置。"
		objective_button.text = "选中工人"
	elif not sim.milestones["train"]:
		objective_label.text = "目标 3 · 选中已完工的兵营，点击“训练步兵”。"
		objective_button.text = "选中兵营"
	elif not sim.milestones["land"]:
		objective_label.text = "目标 4 · 派部队到黄色领地附近，点击领地并购买，建立租金收入。"
		objective_button.text = "查看河湾农庄"
	else:
		var vc = sim.config["victory"]
		if sim.team_count >= 3:
			var enemies = []
			for t in range(1, sim.team_count):
				enemies.append(sim.team_name(t))
			objective_label.text = "最终目标 · 征服%s的指挥中心；或经营地产、持续作战，金融与军事霸权均达 %d 并维持 %d 秒。" % ["、".join(enemies), int(vc["threshold"]), int(vc["hold_seconds"])]
		else:
			objective_label.text = "最终目标 · 跨河摧毁敌方指挥中心；或经营地产、持续作战，金融与军事霸权均达 %d 并维持 %d 秒，达成双中心霸权。" % [int(vc["threshold"]), int(vc["hold_seconds"])]
		objective_button.text = "选中部队"


func _objective_action():
	if sim.result != "":
		world.camera = sim._hq(0).get("pos", Vector2(400, 470))
	elif world.placing != "":
		world.placing = ""
	elif world.attack_moving:
		world.attack_moving = false
	elif sim.match_mode == "practice":
		_practice_action()
	elif not sim.milestones["gather"] or not sim.milestones["build"]:
		world.select_workers()
		world.camera = sim._hq(0).get("pos", Vector2(400, 470))
	elif not sim.milestones["train"]:
		for e in sim.entities:
			if e["team"] == 0 and e["kind"] == "barracks" and e["complete"]:
				world.reset_selection()
				world.selected_ids = [e["id"]]
				world.camera = e["pos"]
				break
	elif not sim.milestones["land"]:
		world.reset_selection()
		world.selected_district = 0
		world.camera = sim.districts[0]["area"].get_center()
	else:
		world.select_army()
	_refresh_ui()


func _practice_action():
	var kind = sim.guide.objective(sim)["kind"]
	if kind == "wave":
		if not sim.practice["wave_started"] and not sim.guide.start_wave(sim):
			_on_notice("先继续对局，再开始防守演练。")
		world.camera = sim._hq(0).get("pos", Vector2(420, 450))
	elif kind == "land":
		world.reset_selection()
		world.camera = sim.districts[0]["area"].get_center()
		if sim.fog.knows_district(sim, sim.districts[0]):
			world.selected_district = 0
	elif kind == "army":
		world.select_army()
		if not world.selected_ids.is_empty():
			world.camera = sim.entity_by_id(world.selected_ids[0])["pos"]
	else:
		var candidates = sim.entities.filter(func(e): return e["team"] == 0 and e["kind"] == kind and e["hp"] > 0)
		if candidates.is_empty():
			world.camera = sim._hq(0).get("pos", Vector2(400, 470))
			_on_notice("需要重新建造%s。选工人施工；缺少工人时可在总部训练。" % sim.config["buildings"].get(kind, {"name": "生产建筑"})["name"])
			return
		var chosen = candidates[0]
		if kind == "worker":
			var available = candidates.filter(func(e): return e["order"] == "idle")
			if not available.is_empty():
				chosen = available[0]
		world.reset_selection()
		world.selected_ids = [chosen["id"]]
		world.camera = sim._hq(0).get("pos", Vector2(400, 470)) if sim.home_areas[0].has_point(chosen["pos"]) else chosen["pos"]

# Package validation uses the shipped entry scene and embedded resources.
# Only an explicit developer command-line argument invokes this bounded check.
func _verify_highlands_package():
	sim.set_process(false)
	_start_selected_match()
	for i in range(120):
		await get_tree().process_frame
	var valid = sim.terrain_map.map_id == "highlands" and sim.world_size() == Vector2(6400,3840)
	valid = valid and world.textures.size() == 16 and sim.fog.GRID == Vector2i(200,120)
	valid = valid and world.fog_texture != null and world.fog_texture.get_width() == 200
	if valid:
		print("Packaged highlands verified: 6400x3840, embedded terrain and assets, dynamic fog, 120 rendered frames.")
	else:
		push_error("Packaged highlands verification failed.")
	# Verify both real player-reported logging failures inside the exported game.
	var logging_valid = true
	for sample in [[304, 4], [303, 21]]:
		sim.new_game(14, "practice", "novia", 1, "", "highlands")
		sim.next_event_in = 999999
		if sample[0] == 303: sim.fog.explored[0].fill(1)
		var tree = sim.forestry.tree_by_index(sim.deposit_by_id(sample[0]), sample[1])
		var point = tree["pos"] - Vector2(0, 25) * tree["scale"]
		world.camera = point
		world.selected_ids = [4]
		var event = InputEventMouseButton.new()
		event.position = world.to_screen(point)
		event.button_index = MOUSE_BUTTON_RIGHT
		event.pressed = true
		world._gui_input(event)
		var worker = sim.entity_by_id(4)
		logging_valid = logging_valid and worker["order"] == "gather" and worker["target"] == sample[0]
		var wood = sim.resources[0]["wood"]
		for i in range(1000): sim.step(0.1)
		logging_valid = logging_valid and sim.resources[0]["wood"] > wood and worker.get("deliveries", 0) >= 2
	if logging_valid:
		print("Packaged logging verified: visible canopy, edge approach, repeated wood delivery.")
	else:
		push_error("Packaged logging verification failed.")
	valid = valid and logging_valid
	var art = world.entity_visuals
	var art_valid = art.buildings.size() == 18 and art.workers.size() == 15
	art_valid = art_valid and art.buildings.values().all(func(t): return t != null) and art.workers.values().all(func(t): return t != null)
	if art_valid: print("Packaged medieval art verified: 18 building tiers, 15 villager poses.")
	else: push_error("Packaged medieval art verification failed.")
	sim.new_game(14, "standard", "novia", 3, "", "highlands")
	var conquest_valid = sim.enemy_base_intel(1).get("state") == "unknown"
	for team in range(1, sim.team_count): sim._hq(team)["hp"] = 0
	sim.step(0.1)
	conquest_valid = conquest_valid and sim.result.begins_with("胜利")
	if conquest_valid: print("Packaged conquest verified: enemy guidance and four-country victory.")
	else: push_error("Packaged conquest verification failed.")
	valid = valid and art_valid and conquest_valid
	for player in audio.players: player.stop()
	await get_tree().create_timer(0.25).timeout
	get_tree().quit(0 if valid else 1)


func _focus_enemy_base():
	var report = world.focus_enemy_base()
	if report.is_empty(): return
	if report["state"] == "discovered":
		_on_notice("%s总部：已定位上次侦察位置。选部队按 F，再左键附近地面，沿途迎敌。" % report["name"])
	else:
		_on_notice("%s开局位于地图%s区域（?）。请派部队探索黑色区域；消灭全部敌国总部才算征服胜利。" % [report["name"], report["direction"]])
