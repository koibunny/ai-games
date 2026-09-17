extends Control

const Game = preload("res://scripts/game_service.gd")
const Creature = preload("res://scripts/creature_view.gd")
const INK = Color("ecedd8")
const MUTED = Color("9cafa0")
const GOLD = Color("e4bd7b")
const GREEN = Color("b7d599")
var game: RefCounted
var ui: Control
var page = "title"
var modal = ""
var clock = 0.0
var save_timer = 0.0
var hint: Label
var status_label: Label
var message = ""
var message_timer = 0.0
var sound: AudioStreamPlayer
var encounter_art: Dictionary = {}

func _ready():
	game = Game.new()
	get_tree().auto_accept_quit = false
	var font = SystemFont.new()
	font.font_names = PackedStringArray(["Microsoft YaHei","Noto Sans CJK SC","Segoe UI"])
	var style = Theme.new()
	style.default_font = font
	style.default_font_size = 18
	theme = style
	sound = AudioStreamPlayer.new()
	add_child(sound)
	ui = Control.new()
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(ui)
	message = game.notice
	rebuild()
	if "--qa-capture" in OS.get_cmdline_user_args() and OS.has_feature("editor"):
		call_deferred("qa_capture")

func _notification(what):
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		if game != null and game.error == "": game.persist()
		get_tree().quit()
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and page in ["explore","battle"] and not (OS.has_feature("editor") and "--qa-ui" in OS.get_cmdline_user_args()):
		modal = "pause"
		rebuild()

func _process(delta):
	clock += delta
	message_timer = maxf(0,message_timer-delta)
	if page=="explore" and modal=="" and game.error=="":
		var movement = Vector2.ZERO
		if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT): movement.x -= 1
		if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT): movement.x += 1
		if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP): movement.y -= 1
		if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN): movement.y += 1
		if game.step(minf(delta,0.05),movement.normalized()):
			if not game.has_run():
				page = "town"
				modal = "result"
			elif game.state.run.phase=="battle": page="battle"
			elif game.state.run.phase=="pending": modal="pending"
			message = game.notice
			message_timer=6.0
			rebuild()
		save_timer += delta
		if save_timer>=3:
			save_timer = 0
			if not game.persist(): rebuild()
		if game.has_run():
			var near = game.nearby()
			if is_instance_valid(hint):
				hint.text = "E  ·  "+near.get("name","沿小径探索，或返回入口")
				if game.state.run.events.tutorial: hint.text+="  /  "+game.guide()
			if is_instance_valid(status_label):
				var r = game.state.run
				status_label.text = "能量  %s\n危险度  %02d / 100\n行囊  %d / 12 格\n临时伙伴  %d / 2" % ["● ".repeat(int(r.energy)),int(r.hazard),game.slots_used(),r.captures.size()]
				if float(r.extraction)>=0: status_label.text += "\n\n撤离通讯  %.1f 秒" % maxf(0,float(r.extract_total)-float(r.extraction))
			for enc in game.state.run.encounters:
				if encounter_art.has(int(enc.id)):
					var art=encounter_art[int(enc.id)]
					art.sprite.position=Vector2(enc.position[0]-31,enc.position[1]-50)
					art.caption.position=Vector2(enc.position[0]-57,enc.position[1]+19)
	if game.has_run() and game.state.run.phase=="pending" and page=="explore" and modal=="":
		modal="pending"
		rebuild()
	queue_redraw()

func _input(event):
	if not event is InputEventKey or not event.pressed or event.echo: return
	var key = event.physical_keycode
	if key==KEY_ESCAPE:
		modal = "" if modal!="" else "pause"
		rebuild()
		get_viewport().set_input_as_handled()
		return
	if modal!="": return
	if key==KEY_F1:
		modal="help"
		rebuild()
	if key==KEY_TAB and game.has_run():
		modal="bag"
		rebuild()
		get_viewport().set_input_as_handled()
	if key==KEY_E and page=="explore": action("interact")
	if page=="battle" and key>=KEY_1 and key<=KEY_4:
		action("battle",{"kind":"skill","index":key-KEY_1})

func action(command: String, args: Dictionary = {}):
	var had_run = game.has_run()
	var old_phase = game.state.run.get("phase","") if had_run else ""
	message = game.act(command,args)
	message_timer = 6.0
	beep(640 if command=="interact" else 430)
	if command=="new": page="town";modal="welcome"
	if command=="begin" and game.has_run():
		page="explore"
		modal=""
	if game.has_run():
		page = "battle" if game.state.run.phase=="battle" else "explore"
		if game.state.run.phase=="pending": modal="pending"
		elif old_phase=="battle" and game.state.run.phase=="explore": modal="report"
	elif had_run:
		page="town"
		modal="result"
	rebuild()

func panel(rect: Rect2, color: Color = Color("172d25"), border: Color = Color("354c3c"), radius: int = 14) -> Panel:
	var node = Panel.new()
	node.position=rect.position
	node.size=rect.size
	var box = StyleBoxFlat.new()
	box.bg_color=color
	box.border_color=border
	box.set_border_width_all(1)
	box.set_corner_radius_all(radius)
	node.add_theme_stylebox_override("panel",box)
	ui.add_child(node)
	return node

func label(text: String, rect: Rect2, font_size: int = 18, color: Color = INK) -> Label:
	var node=Label.new()
	node.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	node.clip_text=true
	node.text=text
	node.position=rect.position
	node.size=rect.size
	node.add_theme_font_size_override("font_size",font_size)
	node.add_theme_color_override("font_color",color)
	node.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	node.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
	node.mouse_filter=Control.MOUSE_FILTER_IGNORE
	ui.add_child(node)
	node.size=rect.size
	return node

func button(text: String, rect: Rect2, callback: Callable, accent: bool = false, disabled: bool = false, tooltip: String = "") -> Button:
	var node=Button.new()
	node.text=text
	node.position=rect.position
	node.size=rect.size
	node.disabled=disabled
	node.tooltip_text=tooltip
	node.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
	node.add_theme_font_size_override("font_size",18)
	for state_name in ["normal","hover","pressed","disabled","focus"]:
		var box=StyleBoxFlat.new()
		box.bg_color=Color("b6d493") if accent else Color("243e30")
		if state_name=="hover": box.bg_color=box.bg_color.lightened(0.12)
		if state_name=="pressed": box.bg_color=box.bg_color.darkened(0.12)
		if state_name=="disabled": box.bg_color=Color("202e27")
		box.border_color=GOLD if state_name=="focus" else Color("496046")
		box.set_border_width_all(2 if state_name=="focus" else 1)
		box.set_corner_radius_all(8)
		node.add_theme_stylebox_override(state_name,box)
	for key in ["font_color","font_hover_color","font_pressed_color","font_focus_color"]:
		node.add_theme_color_override(key,Color("172b20") if accent else INK)
	node.add_theme_color_override("font_disabled_color",Color("6f8071"))
	node.pressed.connect(callback)
	ui.add_child(node)
	return node

func portrait(id: String, rect: Rect2, face: float = 1.0, healthy: bool = true):
	var view=Creature.new()
	view.position=rect.position
	view.size=rect.size
	view.species_id=id
	view.tint=Color(game.cat.species[id].color)
	view.facing=face
	view.alive=healthy
	ui.add_child(view)
	return view

func hp_bar(mon: Dictionary, rect: Rect2):
	panel(rect,Color("0c1e17"),Color("0c1e17"),4)
	var ratio=float(mon.hp)/float(mon.max_hp)
	if ratio>0:
		panel(Rect2(rect.position,Vector2(maxf(2,rect.size.x*ratio),rect.size.y)),GREEN if ratio>0.3 else Color("d58c6a"),Color(0,0,0,0),4)

func rebuild():
	encounter_art={}
	for child in ui.get_children():
		ui.remove_child(child)
		child.queue_free()
	hint=null
	status_label=null
	match page:
		"title": title_page()
		"town": town_page()
		"explore": exploration_page()
		"battle": battle_page()
	if game.error!="":
		panel(Rect2(60,620,1160,140),Color("4c302b"))
		label("保存已暂停 · "+game.error,Rect2(82,638,1116,100),19)
	elif modal!="": modal_page()
	elif message_timer>0 and page in ["town","explore"]:
		panel(Rect2(52,740,1176,48),Color("10251f"))
		label(message.split("\n")[-1],Rect2(68,745,1144,38),16,GREEN)

func topbar(section: String, detail: String):
	label("塔克村突围",Rect2(36,20,240,44),27,INK)
	label(section,Rect2(285,24,470,36),17,GOLD)
	label(detail,Rect2(860,25,280,34),16,MUTED)
	button("?",Rect2(1178,24,52,36),func(): modal="help";rebuild())

func title_page():
	label("TUCKER VILLAGE  /  FIELD NOTES 01",Rect2(86,82,670,40),17,GOLD)
	label("塔克村\n突围",Rect2(80,160,650,230),88,INK)
	label("带着新伙伴，回到灯火里。",Rect2(88,410,620,50),25,GREEN)
	label("精灵收集  ·  回合策略  ·  战利品撤离",Rect2(88,474,600,34),18,MUTED)
	button("继续旅程" if game.state.created else "启程 · 返回塔克村",Rect2(88,555,318,60),func():
		if game.state.created:
			page="battle" if game.has_run() and game.state.run.phase=="battle" else ("explore" if game.has_run() else "town")
			if game.has_run() and game.state.run.phase=="pending": modal="pending"
		else: modal="starter"
		rebuild(),true,game.error!="")
	button("野外手册",Rect2(426,555,168,60),func():modal="help";rebuild())
	label("v0.2-dev  /  教学与巡逻内部版\n程序绘制临时美术 · 本地离线存档",Rect2(88,684,650,65),15,MUTED)
	portrait("sp_002",Rect2(835,375,245,240))
	portrait("sp_004",Rect2(988,495,160,155),-1)

func town_page():
	topbar("01 / 村庄 · 安全区","余额  %d   ·   登记  %d/8" % [int(game.state.coins),game.state.registered.size()])
	label("风从草甸吹来。",Rect2(50,108,670,64),42)
	label("荞：出去看看。记住，抓到了，也要带得回来。",Rect2(53,178,840,42),19,MUTED)
	label("出击队伍",Rect2(52,238,450,35),20,GOLD)
	var t=game.team()
	for i in range(t.size()):
		var mon=t[i]
		var x=52+i*286
		panel(Rect2(x,288,264,282))
		label("0%d   %s / Lv.%d" % [i+1,game.cat.ELEMENT_NAMES[game.cat.species[mon.species].elements[0]],int(mon.level)],Rect2(x+18,298,230,30),15,MUTED)
		portrait(mon.species,Rect2(x+34,336,195,151))
		label(game.cat.name_of(mon),Rect2(x+20,478,225,34),25)
		hp_bar(mon,Rect2(x+20,531,224,6))
		label("HP %d/%d"%[int(mon.hp),int(mon.max_hp)],Rect2(x+20,539,224,22),13,MUTED)
	panel(Rect2(938,112,292,544),Color("203c2b"))
	label("下一次出击",Rect2(960,132,248,42),25,GREEN)
	label("起始草甸\n柔软的草丛里，藏着还没认识的伙伴。",Rect2(960,186,246,95),19)
	label("携带：3只伙伴\n免费：2普通球＋1喷雾\n另带少量仓库补给\n风险：新捕获与局内物品",Rect2(960,294,246,125),16,MUTED)
	button("出发 · 起始草甸",Rect2(958,453,252,52),func():action("begin",{"region":"meadow"}),true)
	button("风车麦田  →",Rect2(958,519,252,50),func():action("begin",{"region":"wheat"}),false,int(game.state.wins)<1,"草甸成功撤离一次后解锁")
	label("首次目标：成功撤离\n后续目标：登记全部8种",Rect2(960,583,250,53),16,MUTED)
	button("棚屋 · 免费恢复",Rect2(52,600,264,52),func():action("heal"))
	button("杂货铺与仓库",Rect2(338,600,264,52),func():modal="shop";rebuild())
	button("图鉴与队伍",Rect2(624,600,264,52),func():modal="codex";rebuild())
	label("已登记的伙伴永久保留。新的收服与搜获，需要一次成功撤离。",Rect2(54,678,1050,42),16,MUTED)

func exploration_page():
	var r=game.state.run
	topbar("02 / "+("起始草甸" if r.region=="meadow" else "风车麦田"),"WASD 移动  ·  E 互动")
	panel(Rect2(948,98,282,578))
	label("教学出击" if r.events.tutorial else "野外记录",Rect2(968,111,238,40),25,GOLD)
	status_label=label("",Rect2(970,159,240,155),20)
	var t=game.team()
	for i in range(t.size()):
		var mon=t[i]
		var y=330+i*75
		label("%s   %d/%d"%[game.cat.name_of(mon),int(mon.hp),int(mon.max_hp)],Rect2(970,y,236,29),17)
		hp_bar(mon,Rect2(970,y+36,235,5))
	button("行囊 / 治疗  Tab",Rect2(968,571,242,43),func():modal="bag";rebuild())
	button("暂停 / 保存  Esc",Rect2(968,626,242,36),func():modal="pause";rebuild())
	panel(Rect2(52,676,852,54),Color("162d23"))
	hint=label("E · 靠近目标互动",Rect2(72,683,812,40),19,GREEN)
	for enc in r.encounters:
		if enc.done: continue
		var sprite=portrait(enc.species,Rect2(float(enc.position[0])-31,float(enc.position[1])-50,62,66))
		var caption=label(("巡逻 · " if enc.guard else "")+game.cat.species[enc.species].name,Rect2(float(enc.position[0])-57,float(enc.position[1])+19,140,24),12,GOLD if enc.guard else Color("dbebc5"))
		encounter_art[int(enc.id)]={"sprite":sprite,"caption":caption}
		var teaching_species=game.tutorial_species_id()
		if r.events.tutorial and enc.species==teaching_species and r.captures.is_empty():
			label("教学目标",Rect2(float(enc.position[0])-36,float(enc.position[1])-76,100,24),13,GOLD)
	label("入口撤离",Rect2(68,612,132,26),15,GREEN)
	label("旧直升机坪",Rect2(786,118,142,26),15,GREEN)

func battle_page():
	var b=game.state.run.battle
	var mon=game.team()[int(b.active)]
	var enemy=b.enemy
	topbar("03 / %s · 回合 %02d"%["野外遭遇" if b.kind=="wild" else "巡逻小队",int(b.round)],"世界已暂停 · 思考不限时")
	panel(Rect2(50,108,855,362),Color("294332"))
	panel(Rect2(947,108,283,504))
	label("战场记录",Rect2(968,125,240,35),22,GOLD)
	var log_label=label("\n".join(b.log) if b.log.size()>0 else "观察敌方意图。\n\n攻克状 · 状克防 · 防克攻\n\n五行克制决定队伍选择，姿态决定这一回合。",Rect2(968,173,240,401),16,MUTED)
	log_label.vertical_alignment=VERTICAL_ALIGNMENT_TOP
	var actual=game.cat.skill_of(enemy,int(b.locked)).stance
	var intention=actual if b.revealed else b.hint
	label("敌方倾向："+game.cat.STANCE_NAMES[intention]+("  ·  已确认" if b.revealed else ("  ·  可靠度70%" if b.kind=="wild" else "  ·  可靠度60%")),Rect2(428,118,454,44),19,GOLD)
	portrait(mon.species,Rect2(96,191,302,253),1,int(mon.hp)>0)
	portrait(enemy.species,Rect2(550,186,268,246),-1,int(enemy.hp)>0)
	label(game.cat.name_of(mon)+"  Lv.%d"%int(mon.level),Rect2(86,132,326,42),25)
	label(game.cat.name_of(enemy)+"  Lv.%d"%int(enemy.level),Rect2(558,166,315,38),25)
	label("%s · %s · HP %d/%d"%[game.cat.ELEMENT_NAMES[game.cat.species[mon.species].elements[0]],game.cat.STATUS_NAMES[mon.status],int(mon.hp),int(mon.max_hp)],Rect2(86,418,363,29),16,INK)
	hp_bar(mon,Rect2(85,456,330,7))
	label("%s · %s · HP %d/%d"%[game.cat.ELEMENT_NAMES[game.cat.species[enemy.species].elements[0]],game.cat.STATUS_NAMES[enemy.status],int(enemy.hp),int(enemy.max_hp)],Rect2(557,418,330,29),16,INK)
	hp_bar(enemy,Rect2(554,456,321,7))
	label("选择技能",Rect2(52,483,300,32),18,GOLD)
	if enemy.get("tutorial_guard",false): label(game.guide(),Rect2(251,482,639,39),16,GREEN)
	for i in range(4):
		var sk=game.cat.skill_of(mon,i)
		var text="%d  %s   [%s]   PP %d/%d"%[i+1,sk.name,game.cat.STANCE_NAMES[sk.stance],int(mon.pp[i]),int(sk.pp)]
		var details=sk.description+"\n元素："+game.cat.ELEMENT_NAMES[sk.element]+"；威力："+str(int(sk.power))
		if int(sk.power)>0:
			var preview=mon.duplicate(true)
			preview.hurt=false
			details+="\n预计基础伤害：%d—%d\n未包含敌方本回合姿态、防御与护盾。"%[game.battle.damage(preview,enemy,sk,"none",0.95),game.battle.damage(preview,enemy,sk,"none",1.05)]
		button(text,Rect2(52+(i%2)*428,528+int(i/2)*66,410,54),func():action("battle",{"kind":"skill","index":i}),false,int(mon.pp[i])<=0,details)
	var any_pp=false
	for pp in mon.pp:
		if int(pp)>0: any_pp=true
	if not any_pp: button("喘息 · 无PP后备行动",Rect2(52,658,410,46),func():action("battle",{"kind":"skill","index":-1}),true)
	elif enemy.get("tutorial_guard",false) and not game.state.run.events.assisted:
		button("请荞协助 · 施加眠粉",Rect2(52,658,268,46),func():action("assist"),false,int(enemy.hp)>float(enemy.max_hp)*0.35,"先将目标HP降至35%以下。")
	else: button("战场嗅觉 · 每场一次",Rect2(52,658,268,46),func():action("sniff"),false,not b.sniff)
	button("换人",Rect2(339,658,174,46),func():modal="switch";rebuild())
	button("治疗",Rect2(532,658,173,46),func():modal="battle_items";rebuild())
	button("逃跑",Rect2(724,658,167,46),func():action("battle",{"kind":"escape"}))
	for i in range(2):
		var item="ball" if i==0 else "great"
		var chance=game.cat.capture_probability(enemy,item)
		var text="%s ×%d  ·  %d%%"%[game.cat.ITEMS[item].name,game.item_count(item),roundi(chance*100)]
		if enemy.get("tutorial_guard",false): text="%s ×%d · 教学100%%"%[game.cat.ITEMS[item].name,game.item_count(item)]
		if b.kind!="wild": text="小队精灵不可捕获"
		button(text,Rect2(948,630+i*58,282,46),func():action("battle",{"kind":"capture","item":item}),i==0,game.item_count(item)<=0 or game.state.run.captures.size()>=2 or b.kind!="wild")
	label("悬停查看技能效果 · 1—4选择技能 · 敌方已提前锁定本回合指令",Rect2(52,742,1160,28),15,MUTED)

func overlay(title: String, subtitle: String = ""):
	var shade=ColorRect.new()
	shade.color=Color(0.02,0.06,0.04,0.86)
	shade.size=Vector2(1280,800)
	ui.add_child(shade)
	panel(Rect2(110,62,1060,677),Color("172f25"),Color("526849"),18)
	label(title,Rect2(142,85,910,49),32)
	label(subtitle,Rect2(143,140,950,45),17,MUTED)
	button("关闭",Rect2(1054,87,84,38),func():modal="";rebuild())

func modal_page():
	match modal:
		"welcome":
			overlay("荞：第一次出去，我陪你。","这一趟没有追击和撤离守卫。你可以慢慢了解伙伴与村外的路。")
			label("01  搜索小径旁的木箱\n\n02  接近带有「教学目标」标记的精灵\n\n03  先削血，再请荞施放眠粉，最后投球\n\n04  返回左下入口，按E，带着新伙伴撤离",Rect2(168,205,930,330),25)
			label("教学目标至少保留1HP，投球明确显示教学100%。之后的野生捕获恢复正常概率。",Rect2(168,552,920,64),17,MUTED)
			button("明白了 · 准备出击",Rect2(168,647,939,49),func():modal="";rebuild(),true)
		"starter":
			overlay("选择你的第一个伙伴","荞：跟哪一只走，都可以。螨隐和球铠兽会一同出发。")
			var ids=["sp_008","sp_003","sp_002"]
			var nicknames=["溯溪","燎野","茸角"]
			var descriptions=["水 · 耐久支援\n用水幕保护队伍，稳稳走过第一段路。","火 · 稳健进攻\n火焰压制金系敌人，适合直接交锋。","木 · 捕获辅助\n合叶扣留住1HP，眠粉创造投球机会。"]
			for i in range(3):
				var x=143+i*333
				panel(Rect2(x,213,312,436),Color("233d2d"))
				portrait(ids[i],Rect2(x+40,220,230,230))
				label(nicknames[i]+" · "+game.cat.species[ids[i]].name,Rect2(x+18,447,277,40),22)
				label(descriptions[i],Rect2(x+18,497,278,79),16,MUTED)
				button("与它同行",Rect2(x+18,590,276,44),func():modal="";action("new",{"species":ids[i]}),true)
		"shop":
			overlay("杂货铺与旧谷仓","余额 %d · 仓库贵重物 %d件 · 出击自动携带少量补给，其余保留在村庄。"%[int(game.state.coins),game.state.warehouse.size()])
			var i=0
			for item in game.cat.ITEMS:
				var entry=game.cat.ITEMS[item]
				label(entry.name+"   库存 %d"%int(game.state.inventory[item]),Rect2(152,214+i*69,600,48),22)
				button("购买  %d"%int(entry.price),Rect2(850,218+i*69,272,44),func():action("buy",{"item":item}),false,int(game.state.coins)<int(entry.price))
				i+=1
			button("出售全部仓库贵重物",Rect2(154,608,967,53),func():action("sell"),true,game.state.warehouse.is_empty())
		"codex":
			overlay("野外图鉴与队伍","登记 %d / 8 · 捕获后要带回村庄，才会成为可编队的伙伴。"%game.state.registered.size())
			var i=0
			for id in game.cat.species:
				var x=143+(i%4)*250
				var y=209+int(i/4)*230
				panel(Rect2(x,y,237,212),Color("213b2c"))
				var owned_index=-1
				for j in range(game.state.owned.size()):
					if game.state.owned[j].species==id: owned_index=j;break
				if id in game.state.seen: portrait(id,Rect2(x+72,y+8,102,93))
				else: label("?",Rect2(x+98,y+15,80,75),42,MUTED)
				label(game.cat.species[id].name if id in game.state.seen else "尚未遇见",Rect2(x+16,y+105,206,31),21)
				var status="已登记" if id in game.state.registered else ("曾捕获，未带回" if id in game.state.caught else ("已见" if id in game.state.seen else "探索解锁"))
				label(status,Rect2(x+16,y+140,206,27),14,GREEN)
				if owned_index>=0 and not owned_index in game.state.team:
					button("替换队伍第3位",Rect2(x+12,y+171,213,31),func():action("assign",{"owned":owned_index,"slot":2}))
				i+=1
		"bag": bag_page()
		"switch", "battle_items":
			overlay("切换伙伴" if modal=="switch" else "使用补给","主动换人占用本回合；敌方执行原定的一次行动。" if modal=="switch" else "使用道具占用本回合，敌方仍会行动。")
			for i in range(3):
				var mon=game.team()[i]
				var y=226+i*116
				portrait(mon.species,Rect2(143,y-8,96,91))
				label(game.cat.name_of(mon)+"   %d/%d HP · %s"%[int(mon.hp),int(mon.max_hp),game.cat.STATUS_NAMES[mon.status]],Rect2(256,y,514,45),22)
				if modal=="switch":
					button("换上",Rect2(884,y,224,45),func():modal="";action("battle",{"kind":"switch","index":i}),true,i==int(game.state.run.battle.active) or int(mon.hp)<=0)
				else:
					button("治疗 ×%d"%game.item_count("medicine"),Rect2(793,y,154,45),func():modal="";action("battle",{"kind":"item","item":"medicine","target":i}),false,game.item_count("medicine")<=0 or int(mon.hp)<=0 or int(mon.hp)==int(mon.max_hp))
					button("解异常 ×%d"%game.item_count("cure"),Rect2(958,y,168,45),func():modal="";action("battle",{"kind":"item","item":"cure","target":i}),false,game.item_count("cure")<=0 or mon.status=="")
			button("烟雾弹逃离 ×%d"%game.item_count("smoke"),Rect2(153,631,970,47),func():modal="";action("battle",{"kind":"escape","item":"smoke"}),false,game.item_count("smoke")<=0)
		"pause":
			overlay("暂停 · 安心思考","世界与撤离倒计时都已暂停。关闭游戏会保留当前出击。")
			button("继续旅程",Rect2(302,240,678,55),func():modal="";rebuild(),true)
			button("野外手册",Rect2(302,310,678,55),func():modal="help";rebuild())
			button("音效："+("关闭" if game.state.settings.muted else "开启"),Rect2(302,380,678,55),func():action("mute"))
			button("保存并返回标题",Rect2(302,450,678,55),func():
				if game.persist(): modal="";page="title";rebuild())
			if game.has_run(): button("放弃本次出击…",Rect2(302,542,678,55),func():modal="abandon";rebuild())
		"abandon":
			overlay("放弃本次出击？","已登记伙伴永久保留；本局临时捕获、普通行囊和带入补给将失去。")
			label("安全袋中的物品仍会保留。\n只想暂时离开，请使用「保存并返回标题」。",Rect2(193,253,872,160),26)
			button("继续当前出击",Rect2(193,490,405,57),func():modal="";rebuild(),true)
			button("确认放弃并回村",Rect2(638,490,405,57),func():modal="";action("abandon"))
		"report":
			overlay("遭遇结束","回到地图后，时间才会继续流动。")
			label(message,Rect2(155,215,960,364),22)
			button("继续探索",Rect2(155,623,968,52),func():modal="";rebuild(),true)
		"result": result_page()
		"pending":
			overlay("等待整理后入库","本次已撤离。容量不足时保留全部待结算物，不会自动丢弃。")
			label("仓库 %d / 60 件\n收容所 %d / 60 只"%[game.state.warehouse.size(),game.state.owned.size()],Rect2(155,220,900,100),24)
			button("出售已有仓库贵重物",Rect2(155,355,960,56),func():action("sell"))
			button("整理本局行囊 / 放归临时捕获",Rect2(155,435,960,56),func():modal="bag";rebuild())
			button("继续入库",Rect2(155,540,960,56),func():action("pending"),true)
		"help":
			overlay("野外手册","首个内部版本 · 把一次冒险，变成带得回去的收获。")
			var sections=[
				["01  探索","WASD / 方向键移动，靠近目标按E。\nTab打开行囊；Esc暂停并保存。"],
				["02  战斗","1—4选择技能。攻克状、状克防、防克攻。\n金克木、木克土、土克水、水克火、火克金。"],
				["03  捕获","先削血，再上状态，然后投球。\n投球概率公开；新伙伴占2个临时收容位。"],
				["04  撤离","返回左下入口或右上直升机坪，按E等待。\n三次全队濒死会力竭；安全袋保留一件白绿物。"]]
			for i in range(4):
				var x=155+(i%2)*503
				var y=214+int(i/2)*196
				label(sections[i][0],Rect2(x,y,467,44),24,GOLD)
				label(sections[i][1],Rect2(x,y+50,464,104),19)
			label("已接入教学协助与巡逻守卫。六区主线、BOSS、正式美术和完整平衡仍在制作。",Rect2(155,646,967,45),16,MUTED)

func bag_page():
	var r=game.state.run
	overlay("随身行囊","占用 %d/12 格 · 临时捕获 %d/2 · 本界面暂停世界。"%[game.slots_used(),r.captures.size()])
	label("战利品",Rect2(147,203,500,36),21,GOLD)
	for i in range(mini(r.loot.size(),7)):
		var item=r.loot[i]
		var y=246+i*49
		label("%s · %d"%[item.name,int(item.value)],Rect2(150,y,296,35),17)
		button("安全袋",Rect2(459,y,112,34),func():action("safe",{"index":i}),false,not item.rarity in ["white","green"])
		button("丢弃",Rect2(583,y,76,34),func():action("drop",{"index":i}))
	if r.loot.size()==0: label("还没有战利品，试着搜索木箱。",Rect2(150,250,500,50),18,MUTED)
	label("安全袋："+("空" if r.safe.is_empty() else r.safe.name),Rect2(150,615,507,42),18,GREEN)
	label("补给与伙伴",Rect2(707,203,416,36),21,GOLD)
	label("普通球 ×%d   优质球 ×%d\n喷雾 ×%d   解异常 ×%d"%[game.item_count("ball"),game.item_count("great"),game.item_count("medicine"),game.item_count("cure")],Rect2(707,247,414,74),18)
	for i in range(3):
		var mon=game.team()[i]
		label(game.cat.name_of(mon)+" %d/%d"%[int(mon.hp),int(mon.max_hp)],Rect2(707,347+i*45,251,34),16)
		button("治疗",Rect2(982,347+i*45,134,33),func():action("field_item",{"item":"medicine","target":i}),false,r.phase!="explore" or game.item_count("medicine")<=0 or int(mon.hp)<=0 or int(mon.hp)==int(mon.max_hp))
	for i in range(r.captures.size()):
		label("临时 · "+game.cat.name_of(r.captures[i]),Rect2(707,514+i*52,277,38),18,GREEN)
		button("放归",Rect2(993,516+i*52,122,34),func():action("release",{"index":i}))
	if r.phase=="pending": button("继续入库",Rect2(707,632,409,43),func():action("pending"),true)

func result_page():
	var result=game.state.last_result
	if result.is_empty(): modal="";return
	overlay("带着收获回来了。" if result.success else "灯火还在等你。",result.reason)
	label("%d"%int(result.value),Rect2(155,223,500,97),72,GOLD)
	label("带回物资的可售价值 · 到杂货铺出售后入账",Rect2(159,326,879,39),18,MUTED)
	label("本次经验  %d\n新登记伙伴  %s\n带回物品  %s"%[int(result.xp),"、".join(result.captured) if result.captured.size()>0 else "无","、".join(result.loot) if result.loot.size()>0 else "无"],Rect2(159,390,956,169),23)
	if not result.success: label("未带回的临时伙伴：%d只。已登记伙伴永久保留。"%int(result.lost_captures),Rect2(159,557,950,48),18,MUTED)
	button("回到村庄",Rect2(157,639,966,51),func():modal="";rebuild(),true)

func beep(frequency: float):
	if game.state.settings.muted: return
	var wav=AudioStreamWAV.new()
	wav.format=AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate=22050
	var bytes=PackedByteArray()
	var count=1764
	bytes.resize(count*2)
	for i in range(count):
		var sample=int(sin(float(i)*TAU*frequency/22050.0)*1700*(1.0-float(i)/count))
		bytes.encode_s16(i*2,sample)
	wav.data=bytes
	sound.stream=wav
	sound.play()

func _draw():
	draw_rect(Rect2(0,0,1280,800),Color("0e211b"))
	if page=="title":
		for i in range(7):
			var x=690+i*86
			var points=PackedVector2Array([Vector2(x-140,720),Vector2(x+30,180+i*29),Vector2(x+180,720)])
			draw_colored_polygon(points,Color("1c362b").lightened(i*0.007))
		draw_circle(Vector2(1046,172),53,Color("dcc89a"))
		draw_rect(Rect2(714,620,566,180),Color("233d2b"))
		for i in range(26):
			var x=720+fmod(i*79.3,520)
			var y=260+fmod(i*61.0,425)+sin(clock+i)*5
			draw_circle(Vector2(x,y),1.5,Color(0.85,0.83,0.53,0.35+0.3*sin(clock+i)))
	else:
		draw_line(Vector2(34,82),Vector2(1230,82),Color("314839"),1)
	if page=="explore" and game.has_run(): draw_world()
	if page=="battle":
		for i in range(40): draw_circle(Vector2(90+i*30,780),24,Color("152b21"))

func draw_world():
	var r=game.state.run
	var base=Color("354d32") if r.region=="meadow" else Color("5c5935")
	draw_rect(Rect2(48,98,862,566),base)
	for row in range(18):
		for col in range(27):
			var x=55+col*32
			var y=101+row*31
			var n=posmod(row*71+col*39,17)
			if n<9:
				draw_line(Vector2(x+8,y+16),Vector2(x+6,y+10),base.lightened(0.08),1)
				draw_line(Vector2(x+9,y+16),Vector2(x+12,y+9),base.lightened(0.08),1)
	var road=PackedVector2Array([Vector2(115,580),Vector2(225,488),Vector2(373,405),Vector2(425,286),Vector2(415,177),Vector2(725,176),Vector2(850,185)])
	draw_polyline(road,Color("857f52"),35,true)
	draw_polyline(PackedVector2Array([Vector2(225,488),Vector2(445,593),Vector2(727,579),Vector2(836,427),Vector2(850,185)]),Color("77764b"),24,true)
	draw_rect(Rect2(490,230,125,100),Color("254b48"))
	draw_rect(Rect2(501,239,104,81),Color("366c61"))
	for i in range(5): draw_line(Vector2(516+i*8,259+i*10),Vector2(563+i*8,259+i*10),Color("608a74"),2)
	draw_rect(Rect2(230,210,80,70),Color("6c725a"))
	draw_rect(Rect2(243,222,54,45),Color("3b4737"))
	for i in range(16):
		var x=66+i*54
		draw_circle(Vector2(x,105),18,Color("263e2b"))
		draw_circle(Vector2(x+7,104),13,Color("3a5733"))
	for exit_pos in [Vector2(115,575),Vector2(850,185)]:
		draw_circle(exit_pos,44,Color(0.72,0.85,0.57,0.11))
		draw_arc(exit_pos,43,0,TAU,48,GREEN,2)
		draw_line(exit_pos+Vector2(-13,0),exit_pos+Vector2(13,0),GREEN,3)
		draw_line(exit_pos+Vector2(0,-13),exit_pos+Vector2(0,13),GREEN,3)
	for chest in r.chests:
		var pos=Vector2(chest.position[0],chest.position[1])
		draw_rect(Rect2(pos-Vector2(16,11),Vector2(32,25)),Color("59482d") if chest.opened else Color("bd9354"))
		draw_rect(Rect2(pos-Vector2(17,15),Vector2(34,7)),Color("756144") if chest.opened else Color("dfb878"))
		if not chest.opened: draw_rect(Rect2(pos-Vector2(3,4),Vector2(6,9)),Color("3f4b34"))
	for enc in r.encounters:
		if enc.guard and not enc.done:
			var pos=Vector2(enc.position[0],enc.position[1])
			draw_arc(pos,25,0,TAU,32,Color("d19b6b"),2)
			if enc.get("mode","") in ["chase","guard"]:
				draw_circle(pos+Vector2(0,-62),7,Color("d19b6b"))
	var p=Vector2(r.position[0],r.position[1])
	draw_circle(p+Vector2(0,12),14,Color(0,0,0,0.2))
	draw_line(p+Vector2(-5,6),p+Vector2(-5,17),Color("2b3127"),6)
	draw_line(p+Vector2(6,6),p+Vector2(6,17),Color("2b3127"),6)
	draw_rect(Rect2(p-Vector2(10,7),Vector2(20,22)),Color("d1c7a2"))
	draw_rect(Rect2(p+Vector2(6,-5),Vector2(10,17)),Color("926d45"))
	draw_circle(p-Vector2(0,11),10,Color("e5bd92"))
	draw_line(p+Vector2(-14,-17),p+Vector2(14,-17),Color("c49c5b"),6)
	draw_rect(Rect2(p-Vector2(9,25),Vector2(18,9)),Color("b18b4e"))
	if float(r.extraction)>=0:
		draw_arc(p,33,-PI/2,-PI/2+TAU*clampf(float(r.extraction)/float(r.extract_total),0,1),48,GOLD,5)

func qa_capture():
	var output=ProjectSettings.globalize_path("res://../verification")
	DirAccess.make_dir_recursive_absolute(output)
	await capture_frame(output.path_join("01-title.png"))
	if not game.state.created: game.act("new",{"species":"sp_002"})
	page="town";modal="";rebuild()
	await capture_frame(output.path_join("02-village.png"))
	game.act("begin",{"region":"meadow"})
	page="explore";modal="pause";rebuild()
	modal="";rebuild()
	await capture_frame(output.path_join("03-exploration.png"))
	game.state.run.position=[300,480]
	game.act("interact")
	page="battle";rebuild()
	await capture_frame(output.path_join("04-battle.png"))
	modal="bag";rebuild()
	await capture_frame(output.path_join("05-bag.png"))
	get_tree().quit()

func capture_frame(path: String):
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
