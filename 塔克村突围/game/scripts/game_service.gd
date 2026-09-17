extends RefCounted

const Catalog = preload("res://scripts/catalog.gd")
const Battle = preload("res://scripts/battle.gd")
var cat = Catalog.new()
var battle = Battle.new()
var state: Dictionary = {}
var directory: String
var error = ""
var notice = ""

func _init(custom_directory: String = ""):
	directory = custom_directory
	if directory == "": directory = OS.get_environment("TUCKER_SAVE_DIR")
	if directory == "":
		directory = ProjectSettings.globalize_path("res://../.saves") if OS.has_feature("editor") else OS.get_executable_path().get_base_dir().path_join("saves")
	load_game()
	upgrade_additive_fields()

func blank() -> Dictionary:
	return {"schema":1,"created":false,"next_id":1,"next_run":1,"coins":1200,"owned":[],"team":[],
		"inventory":{"ball":6,"great":0,"medicine":2,"cure":0,"smoke":0},"warehouse":[],
		"seen":[],"caught":[],"registered":[],"wins":0,"run":{},"last_result":{},"transactions":[],
		"settings":{"muted":false},"rng":{"seed":maxi(1,int(Time.get_unix_time_from_system())%2147483646)}}

func upgrade_additive_fields():
	if not state.has("tutorial_complete"):
		state.tutorial_complete=int(state.wins)>0 and state.caught.size()>0
	if has_run() and not state.run.has("events"):
		var r=state.run
		r.events={"tutorial":not state.tutorial_complete and r.region=="meadow","assisted":false,"exit_checked":[false,false],
			"exit_rolls":[cat.roll(r.loot_rng)<0.25,cat.roll(r.loot_rng)<0.25],"warning":"","high_event":false}

func guide() -> String:
	if not has_run(): return "准备下一次出击"
	var r=state.run
	if not r.events.tutorial: return "新伙伴和战利品需要成功撤离才能入库"
	if r.captures.size()>0: return "04 返回左下入口，按E启动撤离"
	if r.phase=="battle":
		if r.battle.enemy.get("tutorial_guard",false):
			if int(r.battle.enemy.hp)>float(r.battle.enemy.max_hp)*0.35: return "02 用攻击技能削血；教学目标会保留1HP"
			return "03 可请荞施加眠粉，再投球（教学100%）"
		return "先完成这场遭遇，寻找有教学标记的精灵"
	if r.loot.is_empty() and r.safe.is_empty(): return "01 沿小径靠近木箱，按E搜刮"
	return "02 接近教学精灵，按E；先削血、后上状态"

func tutorial_species_id() -> String:
	# Every starter gets a species that is not already in the initial three-member party.
	return "sp_008" if state.owned[0].species=="sp_002" else "sp_002"

func valid(s) -> bool:
	if not s is Dictionary: return false
	for key in ["schema","created","next_id","next_run","coins","owned","team","inventory","warehouse","seen","caught","registered","wins","run","last_result","transactions","settings","rng"]:
		if not s.has(key): return false
	if int(s.schema)!=1 or int(s.coins)<0 or not s.owned is Array or not s.team is Array: return false
	if not s.run is Dictionary or not s.inventory is Dictionary: return false
	for id in cat.ITEMS:
		if not s.inventory.has(id) or int(s.inventory[id])<0: return false
	for mon in s.owned:
		if not mon is Dictionary or not cat.species.has(mon.get("species","")): return false
		for field in ["hp","max_hp","pp","level","uid","stages","status","duration","born","protect","guard","shield","def_chain","last_def","acted","hurt","reflect","hide_until","trapped","xp"]:
			if not mon.has(field): return false
		if int(mon.hp)<0 or int(mon.hp)>int(mon.max_hp) or mon.pp.size()!=4: return false
	for i in s.team:
		if int(i)<0 or int(i)>=s.owned.size(): return false
	if s.created and s.team.size()!=3: return false
	if not s.run.is_empty():
		for key in ["id","phase","region","energy","hazard","position","loot","safe","captures","supplies","free","encounters","chests","battle","battle_rng","capture_rng","loot_rng","experience","extraction","extract_total","guard_spawned","cooldown","world_clock","result_log"]:
			if not s.run.has(key): return false
		if not s.run.phase in ["explore","battle","pending"]: return false
	return true

func load_game():
	state = blank()
	var path = directory.path_join("save.json")
	if not FileAccess.file_exists(path): return
	var raw = read_json(path)
	if valid(raw):
		state = raw
		return
	var backup = directory.path_join("save.backup.json")
	if FileAccess.file_exists(backup):
		raw = read_json(backup)
		if valid(raw):
			state = raw
			notice = "主存档校验失败，已载入上一份有效备份。"
			return
	error = "存档无法读取，已保留原文件。请先备份存档目录，再修复或移走损坏文件。"

func read_json(path: String):
	var parser=JSON.new()
	if parser.parse(FileAccess.get_file_as_string(path))!=OK: return null
	return parser.data

func persist() -> bool:
	if error != "": return false
	if not valid(state):
		error = "状态校验失败，已阻止写入。"
		return false
	if DirAccess.make_dir_recursive_absolute(directory) != OK:
		error = "无法创建存档目录："+directory
		return false
	var path = directory.path_join("save.json")
	var tmp = directory.path_join("save.tmp.json")
	var backup = directory.path_join("save.backup.json")
	var file = FileAccess.open(tmp,FileAccess.WRITE)
	if file == null:
		error = "无法写入存档，请检查目录权限。"
		return false
	file.store_string(JSON.stringify(state))
	file.flush()
	file.close()
	if not valid(read_json(tmp)):
		error = "临时存档校验失败，原存档保持不变。"
		return false
	# Backup is only replaced with a validated main file.
	if FileAccess.file_exists(path) and valid(read_json(path)):
		if DirAccess.copy_absolute(path,backup) != OK:
			error = "无法保留存档备份，本次写入已中止。"
			return false
	if DirAccess.rename_absolute(tmp,path) != OK:
		error = "无法提交存档；临时文件与备份已保留。"
		return false
	return true

func act(command: String, args: Dictionary = {}) -> String:
	if error != "": return error
	var before = state.duplicate(true)
	var message = ""
	match command:
		"new": message = new_game(args.get("species","sp_002"))
		"begin": message = begin_run(args.get("region","meadow"))
		"interact": message = interact()
		"battle": message = battle_action(args)
		"sniff":
			if has_run() and not state.run.battle.is_empty() and state.run.battle.sniff:
				state.run.battle.sniff = false
				state.run.battle.revealed = true
				message = "嗅觉揭示了本回合真实姿态。"
		"assist":
			if has_run() and state.run.phase=="battle" and state.run.battle.enemy.get("tutorial_guard",false):
				var r=state.run
				if r.events.assisted: message="本次出击的教学协助已经使用。"
				elif int(r.battle.enemy.hp)>float(r.battle.enemy.max_hp)*0.35: message="荞：先削弱它。血量降到35%以下再叫我。"
				else:
					r.events.assisted=true
					r.battle.enemy.status="sleep"
					r.battle.enemy.duration=1
					r.battle.enemy.born=r.battle.round
					message="荞的同行精灵施加了眠粉。现在投球，教学捕获必定成功。"
					r.battle.log.append(message)
		"buy": message = buy(args.item)
		"sell": message = sell_warehouse()
		"heal":
			if not has_run():
				for mon in state.owned: cat.heal(mon)
				message = "棚屋已免费恢复全体伙伴的HP与PP。"
		"assign": message = assign(int(args.owned),int(args.slot))
		"safe": message = put_safe(int(args.index))
		"drop": message = drop_loot(int(args.index))
		"release":
			if has_run() and int(args.index)>=0 and int(args.index)<state.run.captures.size():
				state.run.captures.remove_at(int(args.index))
				message = "已放归本局临时捕获。"
		"field_item": message = field_item(args.item,int(args.target))
		"abandon":
			if has_run(): message = settle(false,"主动放弃出击")
		"pending":
			if has_run() and state.run.phase == "pending": message = settle(true,"成功撤离")
		"mute": state.settings.muted = not state.settings.muted
	if not persist():
		state = before
		return error
	notice = message
	return message

func new_game(starter: String) -> String:
	if state.created: return "已有存档，不会覆盖现有伙伴。"
	if not starter in ["sp_002","sp_003","sp_008"]: return "初始伙伴无效。"
	for id in [starter,"sp_001","sp_004"]:
		var mon = cat.create_mon(id,3,int(state.next_id))
		state.next_id += 1
		state.owned.append(mon)
		state.registered.append(id)
		state.seen.append(id)
	state.team = [0,1,2]
	state.created = true
	return "荞：先去草甸。抓到了，就带回来。"

func has_run() -> bool:
	return not state.run.is_empty()

func team() -> Array:
	var list: Array = []
	for index in state.team: list.append(state.owned[int(index)])
	return list

func begin_run(region: String) -> String:
	if has_run(): return "本次出击尚未结算。"
	if not state.created: return "请先选择伙伴。"
	if region == "wheat" and int(state.wins)<1: return "先从草甸成功撤离一次。"
	if not region in ["meadow","wheat"]: return "区域无效。"
	for mon in team(): cat.heal(mon)
	var id = int(state.next_run)
	state.next_run += 1
	var seed_value = maxi(1,int(cat.roll(state.rng)*2000000000))
	var r = {"id":id,"phase":"explore","region":region,"energy":3,"hazard":0.0,"position":[130.0,540.0],
		"loot":[],"safe":{},"captures":[],"supplies":{},"free":{"ball":2,"medicine":1},
		"encounters":[],"chests":[],"battle":{},"battle_rng":{"seed":seed_value},
		"capture_rng":{"seed":maxi(1,(seed_value+5317)%2147483647)},"loot_rng":{"seed":maxi(1,(seed_value+7727)%2147483647)},
		"experience":0,"extraction":-1.0,"extract_total":10.0,"guard_spawned":false,"cooldown":0.0,"world_clock":0.0,"result_log":[]}
	var desired = {"ball":4,"great":2,"medicine":2,"cure":1,"smoke":1}
	for item in cat.ITEMS:
		var count = mini(int(state.inventory[item]),desired[item])
		r.supplies[item] = count
		state.inventory[item] -= count
	var pool = ["sp_001","sp_002","sp_003","sp_004","sp_008"] if region=="meadow" else ["sp_006","sp_006","sp_011","sp_011","sp_015"]
	var positions = [[300,480],[445,280],[700,230],[720,490],[440,570]]
	for i in range(5):
		# First map guarantees the five ecological slots; later map uses a fixed shuffled lineup.
		var sp = pool[i]
		var level = (2+i%3) if region=="meadow" else (4+i%3)
		r.encounters.append({"id":i,"species":sp,"level":level,"position":positions[i],"origin":positions[i].duplicate(),"done":false,"guard":false})
	for pos in [[230,390],[360,170],[525,420],[770,140],[830,530],[590,600]]:
		var value = cat.roll(r.loot_rng)
		var rare = value>0.85 if region=="meadow" else value>0.5
		var label = "风干草药" if not rare else "完好的铜铃"
		var price = 300 if not rare else 650
		if region=="wheat" and value>0.95:
			label = "风车轴芯"
			price = 1600
		r.chests.append({"position":pos,"opened":false,"item":{"name":label,"value":price,"slots":2 if price==1600 else 1,"rarity":"blue" if price==1600 else ("green" if rare else "white")}})
	state.run = r
	upgrade_additive_fields()
	if not r.events.tutorial:
		add_patrol(r,Vector2(768,379),"patrol")
	return "已进入%s。E 互动；Tab 行囊。返回入口即可撤离。" % ("起始草甸" if region=="meadow" else "风车麦田")

func add_patrol(r: Dictionary, pos: Vector2, mode: String):
	var id=r.encounters.size()
	r.encounters.append({"id":id,"species":"sp_011" if r.region=="wheat" else "sp_003","level":5 if r.region=="wheat" else 3,
		"position":[pos.x,pos.y],"origin":[pos.x,pos.y],"done":false,"guard":true,"mode":mode,"waypoint":0,"lost_sight":0.0})

func line_clear(from: Vector2, to: Vector2) -> bool:
	for rect in [Rect2(490,230,125,100),Rect2(230,210,80,70)]:
		var corners=[rect.position,rect.position+Vector2(rect.size.x,0),rect.end,rect.position+Vector2(0,rect.size.y)]
		for i in range(4):
			if Geometry2D.segment_intersects_segment(from,to,corners[i],corners[(i+1)%4])!=null: return false
	return true

func item_count(item: String) -> int:
	if not has_run(): return int(state.inventory.get(item,0))
	return int(state.run.supplies.get(item,0))+int(state.run.free.get(item,0))

func consume(item: String):
	if int(state.run.free.get(item,0))>0: state.run.free[item] -= 1
	else: state.run.supplies[item] -= 1

func slots_used() -> int:
	if not has_run(): return 0
	var used = 0
	for item in cat.ITEMS:
		used += int(ceil(float(item_count(item))/float(cat.ITEMS[item].stack)))
	for item in state.run.loot: used += int(item.slots)
	return used

func nearby() -> Dictionary:
	if not has_run(): return {}
	var r = state.run
	var pos = Vector2(float(r.position[0]),float(r.position[1]))
	for target in [{"position":[115,575],"kind":"exit","name":"入口撤离","index":0},{"position":[850,185],"kind":"exit","name":"旧直升机坪","index":1}]:
		if pos.distance_to(Vector2(target.position[0],target.position[1]))<66: return target
	for i in range(r.chests.size()):
		var chest = r.chests[i]
		if not chest.opened and pos.distance_to(Vector2(chest.position[0],chest.position[1]))<52:
			return {"kind":"chest","index":i,"name":"拾取遗落物" if chest.get("dropped",false) else "搜索木箱"}
	for i in range(r.encounters.size()):
		var enc = r.encounters[i]
		if not enc.done and pos.distance_to(Vector2(enc.position[0],enc.position[1]))<60:
			return {"kind":"encounter","index":i,"name":("挑战巡逻队 · " if enc.guard else "接近 ")+cat.species[enc.species].name}
	return {}

func interact() -> String:
	if not has_run() or state.run.phase!="explore": return ""
	var near = nearby()
	if near.is_empty(): return "靠近木箱、精灵或撤离点，再按 E。"
	var r = state.run
	match near.kind:
		"exit":
			if float(r.extraction)>=0: return "通讯进行中，请留在撤离范围。"
			r.extraction = 0.0
			r.extract_total = 15.0 if float(r.hazard)>=90 else 10.0
			var exit_index=int(near.index)
			if not r.events.exit_checked[exit_index]:
				r.events.exit_checked[exit_index]=true
				if r.events.exit_rolls[exit_index] and not r.events.tutorial:
					add_patrol(r,Vector2(700,575) if exit_index==0 else Vector2(250,185),"guard")
					r.events.warning="通讯被截听：守卫正从%s赶来，至少还有6秒！"%("东侧" if exit_index==0 else "西侧")
					return r.events.warning
			return "撤离通讯已启动。离开范围或进入战斗会中断。"
		"chest":
			var chest = r.chests[int(near.index)]
			if slots_used()+int(chest.item.slots)>12: return "背包已满，先打开行囊整理。"
			chest.opened = true
			r.loot.append(chest.item.duplicate(true))
			if not chest.get("dropped",false): r.hazard = minf(100,float(r.hazard)+2)
			return "找到「%s」，预计卖价 %d。记得成功撤离。" % [chest.item.name,int(chest.item.value)]
		"encounter": return enter_battle(int(near.index))
	return ""

func enter_battle(index: int) -> String:
	var r = state.run
	var enc = r.encounters[index]
	if enc.done: return "这个遭遇已经结束。"
	for mon in team(): cat.clear_combat(mon)
	var enemy = cat.create_mon(enc.species,int(enc.level),-1)
	var tutorial_species=tutorial_species_id()
	if r.events.tutorial and enc.species==tutorial_species and not enc.guard and r.captures.is_empty(): enemy.tutorial_guard=true
	r.battle = battle.start(enemy,battle.living(team()),r.battle_rng,"guard" if enc.guard else "wild",team()[battle.living(team())])
	r.battle.encounter = index
	r.phase = "battle"
	r.extraction = -1.0
	if not enc.species in state.seen: state.seen.append(enc.species)
	return "遭遇 "+cat.name_of(enemy)+"。回合中世界暂停，可以慢慢选择。"

func battle_action(action: Dictionary) -> String:
	if not has_run() or state.run.phase!="battle": return "当前没有战斗。"
	var r = state.run
	var b = r.battle
	var t = team()
	var active = t[int(b.active)]
	var kind = action.get("kind","")
	if not kind in ["skill","capture","item","switch","escape"]: return "无效指令。"
	if kind=="skill":
		var index = int(action.get("index",-2))
		if index < -1 or index>3: return "技能无效。"
		if index>=0 and int(active.pp[index])<=0: return "这个技能没有PP了。"
		if index==-1:
			for pp in active.pp:
				if int(pp)>0: return "还有可用技能，暂不开放喘息。"
	if kind=="capture":
		if b.kind!="wild": return "巡逻队精灵不能捕获。"
		if r.captures.size()>=2: return "临时收容位已满，请先整理行囊。"
		if not action.get("item","") in ["ball","great"]: return "球种无效。"
	if kind=="item":
		if not action.get("item","") in ["medicine","cure"]: return "道具无效。"
		var target = int(action.get("target",b.active))
		if target<0 or target>=t.size() or int(t[target].hp)<=0: return "目标必须是存活伙伴。"
		if action.item=="medicine" and int(t[target].hp)>=int(t[target].max_hp): return "目标HP已满。"
		if action.item=="cure" and t[target].status=="": return "目标没有异常状态。"
	if kind=="escape" and not action.get("item","") in ["","smoke"]: return "逃跑物品无效。"
	if kind in ["capture","item"] or (kind=="escape" and action.get("item","")=="smoke"):
		if item_count(action.item)<=0: return "该物品已用完。"
	if kind=="switch":
		var index = int(action.get("index",-1))
		if index<0 or index>=t.size() or index==int(b.active) or int(t[index].hp)<=0: return "不能换到这位伙伴。"
	var events = battle.resolve(b,t,action,r.battle_rng,r.capture_rng)
	for event in events:
		if event.kind=="consume": consume(event.item)
	r.hazard = minf(100,float(r.hazard)+1)
	var message = "\n".join(b.log)
	if b.outcome=="": return message
	r.result_log = b.log.duplicate()
	var enc = r.encounters[int(b.encounter)]
	match b.outcome:
		"captured":
			var mon = cat.create_mon(b.enemy.species,int(b.enemy.level),int(state.next_id))
			state.next_id += 1
			r.captures.append(mon)
			if not mon.species in state.caught: state.caught.append(mon.species)
			r.experience += 10+4*int(b.enemy.level)
			enc.done = true
		"won":
			r.experience += 10+4*int(b.enemy.level)
			enc.done = true
			if enc.guard:
				var reward={"name":"巡逻物资箱","value":650,"slots":1,"rarity":"green"}
				if slots_used()<12: r.loot.append(reward)
				else: r.chests.append({"position":r.position.duplicate(),"opened":false,"item":reward,"dropped":true})
			message += "\n遭遇结束，经验将在回村后入账。"
		"escaped": r.cooldown = 8.0
		"wiped":
			r.energy -= 1
			if int(r.energy)<=0: return settle(false,"全队力竭，能量归零")
			r.position = [130.0,540.0]
			r.hazard = minf(100,float(r.hazard)+15)
			r.cooldown = 20.0
			for mon in t:
				var old_pp = mon.pp.duplicate()
				cat.heal(mon)
				mon.hp = int(ceil(float(mon.max_hp)*0.4))
				for i in range(4): mon.pp[i] = maxi(int(old_pp[i]),int(ceil(float(mon.pp[i])*0.25)))
			message += "\n救援返回入口。剩余能量 %d；携带物仍在。" % int(r.energy)
	for mon in t: cat.clear_combat(mon)
	r.battle = {}
	r.phase = "explore"
	r.cooldown = maxf(2.0,float(r.cooldown))
	return message

func step(seconds: float, movement: Vector2) -> bool:
	if not has_run() or state.run.phase!="explore" or error!="": return false
	var r = state.run
	var pos = Vector2(float(r.position[0]),float(r.position[1]))
	var candidate = pos+movement*108.0*seconds
	candidate.x = clampf(candidate.x,72,888)
	candidate.y = clampf(candidate.y,120,660)
	# Scenic pond and ruins are genuinely impassable, with two walking routes around them.
	for obstacle in [Rect2(490,230,125,100),Rect2(230,210,80,70)]:
		if obstacle.grow(12).has_point(candidate): candidate = pos
	r.position = [candidate.x,candidate.y]
	r.hazard = minf(100,float(r.hazard)+seconds/15.0)
	r.world_clock += seconds
	r.cooldown = maxf(0,float(r.cooldown)-seconds)
	if float(r.extraction)>=0:
		var near = nearby()
		if near.get("kind","")!="exit":
			r.extraction = -1.0
			notice = "已离开撤离范围，通讯中断。"
			persist()
			return true
		r.extraction += seconds
		if float(r.extraction)>=float(r.extract_total):
			act_internal_settle()
			return true
	if not r.events.tutorial and float(r.hazard)>=70 and not r.events.high_event:
		r.events.high_event=true
		add_patrol(r,Vector2(840,425),"patrol")
		notice="危险度达到70：东侧出现额外巡逻队。入口撤离仍然可用。"
		persist()
		return true
	var waypoints=[Vector2(735,345),Vector2(839,410),Vector2(786,529),Vector2(651,460)]
	for enc in r.encounters:
		if enc.done or not enc.guard or not enc.has("mode"): continue
		var here=Vector2(enc.position[0],enc.position[1])
		var origin=Vector2(enc.origin[0],enc.origin[1])
		var visible=here.distance_to(candidate)<216 and line_clear(here,candidate)
		enc.lost_sight=0.0 if visible else float(enc.lost_sight)+seconds
		if enc.mode=="patrol" and visible and float(r.cooldown)<=0: enc.mode="chase"
		if enc.mode=="chase" and (here.distance_to(origin)>360 or float(enc.lost_sight)>3): enc.mode="return"
		var target=candidate
		if enc.mode=="patrol": target=waypoints[int(enc.waypoint)%waypoints.size()]
		if enc.mode=="return": target=origin
		var direction=(target-here).normalized()
		var next=here+direction*72.0*seconds
		if line_clear(here,next): enc.position=[next.x,next.y]
		if here.distance_to(target)<10:
			if enc.mode=="patrol": enc.waypoint=(int(enc.waypoint)+1)%waypoints.size()
			if enc.mode=="return": enc.mode="patrol"
		if here.distance_to(candidate)<25 and float(r.cooldown)<=0 and enc.mode in ["chase","guard"]:
			notice=enter_battle(int(enc.id))
			persist()
			return true
	return false

func act_internal_settle():
	var old = state.duplicate(true)
	notice = settle(true,"成功撤离")
	if not persist(): state = old

func settle(success: bool, reason: String) -> String:
	if not has_run(): return "没有待结算的出击。"
	var r = state.run
	var tx = "run_%d" % int(r.id)
	if tx in state.transactions: return "这次出击已结算。"
	var incoming = r.loot.size()+(0 if r.safe.is_empty() else 1) if success else (0 if r.safe.is_empty() else 1)
	if success and (state.warehouse.size()+incoming>60 or state.owned.size()+r.captures.size()>60):
		r.phase = "pending"
		return "仓库或收容所容量不足。可出售仓库物品，或整理本局战利品后继续结算。"
	var result = {"success":success,"reason":reason,"value":0,"loot":[],"captured":[],"lost_captures":0,"xp":0,"run":r.id}
	var retained: Array = r.loot.duplicate(true) if success else []
	if not r.safe.is_empty(): retained.append(r.safe.duplicate(true))
	for item in retained:
		state.warehouse.append(item)
		result.loot.append(item.name)
		result.value += int(item.value)
	if success:
		if r.events.tutorial and r.captures.size()>0: state.tutorial_complete=true
		for item in cat.ITEMS: state.inventory[item] += int(r.supplies.get(item,0))
		for mon in r.captures:
			cat.heal(mon)
			state.owned.append(mon)
			result.captured.append(cat.name_of(mon))
			if not mon.species in state.registered: state.registered.append(mon.species)
		state.wins += 1
	else: result.lost_captures = r.captures.size()
	result.xp = int(floor(float(r.experience)*(1.0 if success else 0.25)))
	for mon in team():
		mon.xp += int(floor(float(result.xp)/3.0))
		while int(mon.level)<8 and int(mon.xp)>=40+20*int(mon.level):
			mon.xp -= 40+20*int(mon.level)
			mon.level += 1
		cat.heal(mon)
	state.last_result = result
	state.transactions.append(tx)
	state.run = {}
	return reason+"。登记伙伴永久保留，村庄已为队伍恢复。"

func buy(item: String) -> String:
	if has_run() or not cat.ITEMS.has(item): return "只能在村庄购买。"
	var price = int(cat.ITEMS[item].price)
	if int(state.coins)<price: return "余额不足。出击仍可领取免费基础包。"
	state.coins -= price
	state.inventory[item] += 1
	return "购入 "+cat.ITEMS[item].name

func sell_warehouse() -> String:
	if has_run() and state.run.phase!="pending": return "回村后可以出售仓库物品。"
	var amount = 0
	for item in state.warehouse: amount += int(item.value)
	state.coins += amount
	state.warehouse = []
	return "出售仓库贵重物，获得 %d。" % amount

func assign(index: int, slot: int) -> String:
	if has_run(): return "只能回村编队。"
	if index<0 or index>=state.owned.size() or slot<0 or slot>2: return "无效伙伴。"
	if index in state.team: return "这位伙伴已经在队伍里。"
	state.team[slot] = index
	return "已调整出击队伍。"

func put_safe(index: int) -> String:
	if not has_run() or index<0 or index>=state.run.loot.size(): return "物品不存在。"
	var item = state.run.loot[index]
	if not item.rarity in ["white","green"]: return "安全袋只能放一件白／绿物品。"
	var old = state.run.safe
	state.run.safe = item
	state.run.loot.remove_at(index)
	if not old.is_empty(): state.run.loot.append(old)
	return "已放入安全袋，力竭时也能带回。"

func drop_loot(index: int) -> String:
	if not has_run() or index<0 or index>=state.run.loot.size(): return "物品不存在。"
	state.run.chests.append({"position":state.run.position.duplicate(),"opened":false,"item":state.run.loot[index].duplicate(true),"dropped":true})
	state.run.loot.remove_at(index)
	return "物品留在脚边，离开地图前仍可重新捡回。"

func field_item(item: String, index: int) -> String:
	if not has_run() or state.run.phase!="explore": return "仅可在探索时直接治疗。"
	if item_count(item)<=0 or index<0 or index>2: return "物品或目标无效。"
	var mon = team()[index]
	if int(mon.hp)<=0: return "濒死伙伴需回村或全队救援恢复。"
	if item=="medicine":
		if int(mon.hp)>=int(mon.max_hp): return "目标HP已满。"
		mon.hp = mini(int(mon.max_hp),int(mon.hp)+int(float(mon.max_hp)*0.35))
	elif item=="cure":
		if mon.status=="": return "目标没有异常。"
		battle.clear_status(mon,mon.status in ["sleep","freeze"])
	else: return "物品无效。"
	consume(item)
	return "已为%s使用%s。" % [cat.name_of(mon),cat.ITEMS[item].name]
