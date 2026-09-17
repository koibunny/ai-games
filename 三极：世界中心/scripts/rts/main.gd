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
var attack_move_button
var stop_button
var idle_worker_button
var help_dialog
var restart_dialog
var mode_selector
var nation_selector
var mode_description
var scale_selector
var setup_warning
const MODE_KEYS = ["practice", "relaxed", "standard"]
const NATION_KEYS = ["novia", "astra", "seren"]
var was_paused = false
var refresh_clock = 0.0


func _ready():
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
	selected_description.max_lines_visible = 5
	selection.add_child(selected_description)
	var quick = GridContainer.new()
	quick.columns = 2
	dock_row.add_child(quick)
	_button(quick, "全部工人", world.select_workers, "选中所有我方工人。")
	_button(quick, "全部部队", world.select_army, "选中我方步兵、射手、骑兵、投石车与特色兵种。")
	_button(quick, "回到基地", func(): world.camera = Vector2(400, 470), "将镜头移回我方基地。")
	idle_worker_button = _button(quick, "空闲工人", world.select_idle_worker, "句号键：依次定位空闲工人。携带资源不会因停止命令消失。")
	research_button = _button(quick, "研发科技", _show_research, "打开科技面板：四支科技树，同一时间研发一项。")
	var actions = GridContainer.new()
	actions.columns = 4
	actions.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dock_row.add_child(actions)
	build_barracks = _button(actions, "建兵营", func(): _begin_build("barracks"), "选工人后，在本土或自有领地左键放置。")
	build_market = _button(actions, "建市场", func(): _begin_build("market"), "建在购入地产内，每座完工市场增加 25 资金地租。")
	build_tower = _button(actions, "建哨塔", func(): _begin_build("tower"), "工人建造哨塔，完工后自动攻击可见敌军；右键或 Esc 取消放置。")
	purchase_button = _button(actions, "购买领地", _buy_selected_district, "先派单位抵达附近，再点击虚线领地购买。")
	train_worker = _button(actions, "训练工人", func(): sim.train(_selected_building_id(), "worker"), "在指挥中心训练工人。")
	develop_button = _button(actions, "扩建总部", func(): sim.develop(_selected_building_id()); _refresh_ui(), "选中指挥中心，扩建至下一级。")
	train_soldier = _button(actions, "训练步兵", func(): sim.train(_selected_building_id(), "soldier"), "在完工兵营训练步兵。")
	train_archer = _button(actions, "训练射手", func(): sim.train(_selected_building_id(), "archer"), "二级指挥中心解锁，兵营训练。")
	train_cavalry = _button(actions, "训练骑兵", func(): sim.train(_selected_building_id(), "cavalry"), "二级指挥中心解锁，兵营训练。")
	train_siege = _button(actions, "造投石车", func(): sim.train(_selected_building_id(), "siege"), "二级总部解锁，兵营生产；远程拆塔，需要部队护卫。")
	train_special = _button(actions, "特色兵种", func(): sim.train(_selected_building_id(), sim.signature_unit(0)), "国家专属兵种，二级总部解锁，兵营训练。")
	attack_move_button = _button(actions, "攻击移动", _begin_attack_move, "F：再左键目的地。部队沿途迎敌，战斗后继续前进；工人仅移动。")
	stop_button = _button(actions, "停止", _stop_selected, "X：取消移动、采集、施工或进攻。作战部队待命时仍会迎击近敌。")
	var reports = VBoxContainer.new()
	reports.custom_minimum_size.x = 185
	reports.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dock_row.add_child(reports)
	status_label = Label.new()
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.add_theme_font_size_override("font_size", 12)
	status_label.clip_text = true
	status_label.max_lines_visible = 2
	status_label.text = "先选中工人，右键点击矿石堆或农田。"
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
军事靠击杀、摧毁建筑与夺取地产，和平时期军事进度会缓慢回落。\n左键选择或拖框，右键地面移动、资源采集、可见敌人攻击。\nF 后左键攻击移动；X 停止；句号键定位空闲工人。\n选工人建兵营；生产建筑右键设集结点，总部右键资源点可自动派新工人采集。\n选总部“扩建总部”，25 秒后解锁射手、骑兵；扩建时不能训练工人。\n二级后可再扩至三级（60 秒）：人口上限与基础收入提升，解锁三级科技。\n步兵反骑兵，射手远程压制步兵，骑兵快速突袭射手。\n\n黑色是未探索区域，暗色是已探索但无视野；右键可派部队前往侦察。\n骑兵视野更远。敌军离开视野后会隐藏，建筑灰影只是上次侦察的位置。\n已发现地产保留公开归属与等级，视野外驻军和敌方经营情况不显示。\n\n单位抵达中立地产附近后点击购买，可升级至三级；租金每 10 秒结算。\n地产内完工市场增加收益。敌军进入使资金与粮食停产；清除守军与建筑后，\n驻留 15 秒夺地。守军返回暂停进度，进攻部队撤离清空进度。\n中键或 WASD 平移，滚轮缩放，小地图跳转；空格暂停，Esc 取消命令指针。"
	help_dialog.get_label().autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help_dialog.dialog_text += "\n选工人“建哨塔”自动守卫；工人右键受损建筑维修，X 停止。\n维修每人每秒消耗 1 工业、恢复 8 生命；工业不足时等待补给。"
	help_dialog.dialog_text += "\n二级总部解锁投石车：选兵营“造投石车”，右键敌塔远程拆除。\n投石车对建筑强、对部队弱；步兵护卫可抵挡前来突袭的骑兵。"
	help_dialog.dialog_text += "\n“研发科技”打开科技面板：经济、军事、防御、民生四支共八项；\n民生一级总部可研，其余需二级；研发实时进行，同一时间一项。"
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
	if help_dialog == null or help_dialog.visible or restart_dialog.visible:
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
	mode_selector.select(0 if first_launch else MODE_KEYS.find(sim.match_mode))
	nation_selector.select(0 if first_launch else NATION_KEYS.find(sim.nations[0]))
	scale_selector.select(0 if first_launch else clampi(sim.team_count - 2, 0, 2))
	setup_warning.text = "首次试玩建议选择新手练习，也可以读取已有存档。" if first_launch else "开始新局会放弃当前未保存的进度；取消可返回当前对局。"
	_refresh_mode_description()
	restart_dialog.popup_centered_clamped(Vector2i(600, 350), 0.94)
	_refresh_ui()


func _refresh_mode_description():
	var key = MODE_KEYS[mode_selector.selected]
	var descriptions = {
		"practice": "九步练习：采集、建军、收租、防守、攻城。\n无自动进攻与敌方扩军；准备好后手动发起两人防守演练。\n练习初始资源：1000 资金、350 工业、300 粮食。敌方基地有固定哨塔。",
		"relaxed": "首次定时出征 240 秒，之后每 75 秒检查；每 30 秒尝试出兵。\n敌方作战单位与排队合计最多 8 名；仍会经营、回防和攻城。\n双方生命、伤害与生产费用不变，基地被毁仍会失败。",
		"standard": "保留原对战：首次定时出征 120 秒，之后每 45 秒检查；每 18 秒尝试出兵。\n敌方正常经营、扩建、回防与进攻，遵守资源和人口限制。"
	}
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


func _start_selected_match():
	restart_dialog.hide()
	sim.new_game(14, MODE_KEYS[mode_selector.selected], NATION_KEYS[nation_selector.selected], scale_selector.selected + 1)
	world.input_blocked = false
	var hq = sim._hq(0)
	world.camera = hq["pos"] if not hq.is_empty() else Vector2(400, 470)
	_refresh_ui()


func _load_from_picker(action):
	if action != "load":
		return
	if sim.load_game():
		restart_dialog.hide()
		world.input_blocked = false
		var hq = sim._hq(0)
		world.camera = hq["pos"] if not hq.is_empty() else Vector2(400, 470)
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
	for key in ["money", "industry", "food"]:
		if cost.has(key):
			parts.append("%s%d" % [{"money": "资金", "industry": "工业", "food": "粮食"}[key], cost[key]])
	return " / ".join(parts)


func _refresh_ui():
	if world == null or research_dialog == null:
		return
	var r = sim.resources[0]
	resource_label.text = "资金 %d    工业 %d    粮食 %d    人口 %d / %d    总部 %d 级" % [r["money"], r["industry"], r["food"], sim.population(0), sim.population_cap(0), sim.development_tier(0)]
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
			selected_description.text += "\n状态：%s" % {"idle": "待命", "move": "移动", "attack_move": "攻击移动", "gather": "采集与运输", "build": "施工", "repair": "维修", "attack": "攻击"}.get(e["order"], e["order"])
			if e["order"] == "repair":
				selected_description.text += "\n工业不足，等待补给" if e.get("repair_starved", false) else "\n维修消耗工业；修好后待命"
			if e.get("traffic_blocked", false) and e["order"] != "idle":
				selected_description.text += "（受阻绕行）"
			if e["cargo"] > 0:
				selected_description.text += "\n携带资源：%d" % e["cargo"]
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
		if e["kind"] in ["hq", "barracks"] and e["complete"] and e["team"] == 0:
			selected_description.text += "\n右键设置集结点" + ("（已设置）" if e.has("rally") else "")
		if e["kind"] == "tower" and e["complete"]:
			selected_description.text += "\n自动警戒 · 优先攻击敌方部队\n攻击 %d · 射程 %d" % [def["damage"], def["range"]]
		if not sim.is_unit(e) and e["team"] == 0 and e["complete"] and e["hp"] < def["hp"]:
			selected_description.text += "\n选工人右键这里维修"
		if e["kind"] == "hq" and e["team"] == 0:
			selected_title.text += " · %d级" % e.get("tier", 1)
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
	elif world.selected_deposit >= 0:
		var d = sim.deposit_by_id(world.selected_deposit)
		selected_title.text = d.get("name", "资源点")
		selected_description.text = "剩余资源 %d\n选工人后右键这里采集。" % d.get("amount", 0)
		if not sim.fog.sees_point(sim, d["pos"]):
			selected_description.text = "已探明资源点 · 当前无视野\n剩余数量需要再次侦察。"
	build_barracks.disabled = stopped or workers == 0 or not sim.can_afford(0, sim.config["buildings"]["barracks"]["cost"])
	attack_move_button.disabled = stopped or soldiers == 0
	stop_button.disabled = stopped or workers + soldiers == 0
	var idle_count = world.idle_worker_ids().size()
	idle_worker_button.text = "空闲工人 %d" % idle_count
	idle_worker_button.disabled = idle_count == 0
	build_market.disabled = stopped or workers == 0 or not sim.can_afford(0, sim.config["buildings"]["market"]["cost"])
	build_tower.disabled = stopped or workers == 0 or not sim.can_afford(0, sim.config["buildings"]["tower"]["cost"])
	build_tower.tooltip_text = "哨塔：%s；%.0f 秒施工。完工后自动攻击敌方单位，不攻击建筑。" % [_cost_text(sim.config["buildings"]["tower"]["cost"]), sim.config["buildings"]["tower"]["duration"]]
	build_barracks.tooltip_text = "兵营：%s；12 秒施工。先选工人，再左键放置。" % _cost_text(sim.config["buildings"]["barracks"]["cost"])
	build_market.tooltip_text = "市场：%s；10 秒施工。建在购入地产内增加租金。" % _cost_text(sim.config["buildings"]["market"]["cost"])
	var id = _selected_building_id()
	var selected_building = sim.entity_by_id(id)
	var hq_selected = not selected_building.is_empty() and selected_building["kind"] == "hq" and selected_building["team"] == 0
	var barracks_selected = not selected_building.is_empty() and selected_building["kind"] == "barracks" and selected_building["team"] == 0
	build_barracks.visible = workers > 0
	build_market.visible = workers > 0
	build_tower.visible = workers > 0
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
	log_text.text = "\n".join(sim.history.slice(maxi(0, sim.history.size() - 4)))
	_refresh_objective()


func _begin_build(kind):
	world.attack_moving = false
	world.placing = kind
	_on_notice("左键在蓝色本土或自有地产内放置%s。红色预览代表不可建造；右键或 Esc 取消。" % sim.config["buildings"][kind]["name"])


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
	objective_row.visible = sim.result != "" or world.placing != "" or world.attack_moving or sim.match_mode == "practice" or not (sim.milestones["gather"] and sim.milestones["build"] and sim.milestones["train"] and sim.milestones["land"])
	if sim.result != "":
		objective_label.text = sim.result
		objective_button.text = "回到基地"
	elif world.placing != "":
		var reason = sim.construction_reason(world.placing, world.to_world(world.pointer).snapped(Vector2(16, 16)), world.selected_ids) if world.cursor_over_map else ""
		objective_label.text = "正在放置%s：%s" % [sim.config["buildings"][world.placing]["name"], reason if reason != "" else "在己方领地左键确认，右键取消。"]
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
		objective_label.text = "目标 2 · 选一名工人，点击“建兵营”，在蓝色本土范围内放置。"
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
		world.camera = Vector2(400, 470)
	elif world.placing != "":
		world.placing = ""
	elif world.attack_moving:
		world.attack_moving = false
	elif sim.match_mode == "practice":
		_practice_action()
	elif not sim.milestones["gather"] or not sim.milestones["build"]:
		world.select_workers()
		world.camera = Vector2(400, 470)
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
		world.camera = Vector2(420, 450)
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
			world.camera = Vector2(400, 470)
			_on_notice("需要重新建造%s。选工人施工；缺少工人时可在总部训练。" % sim.config["buildings"].get(kind, {"name": "生产建筑"})["name"])
			return
		var chosen = candidates[0]
		if kind == "worker":
			var available = candidates.filter(func(e): return e["order"] == "idle")
			if not available.is_empty():
				chosen = available[0]
		world.reset_selection()
		world.selected_ids = [chosen["id"]]
		world.camera = Vector2(400, 470) if sim.HOME_AREAS[0].has_point(chosen["pos"]) else chosen["pos"]
