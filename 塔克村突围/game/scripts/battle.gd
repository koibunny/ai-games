extends RefCounted

const Catalog = preload("res://scripts/catalog.gd")
var cat = Catalog.new()

func start(enemy: Dictionary, index: int, rng: Dictionary, kind: String = "wild", opponent: Dictionary = {}) -> Dictionary:
	var b = {"enemy":enemy,"active":index,"round":1,"locked":0,"hint":"attack","sniff":true,
		"revealed":false,"kind":kind,"escape_attempts":0,"outcome":"","log":[],"tie":int(cat.roll(rng)*2)}
	lock_enemy(b, rng, opponent)
	return b

func lock_enemy(b: Dictionary, rng: Dictionary, opponent: Dictionary = {}):
	var choices: Array = []
	var weights: Array = []
	var total = 0.0
	var enemy: Dictionary = b.enemy
	var counts = {"attack":0,"defense":0,"status":0}
	for i in range(4):
		if int(enemy.pp[i]) <= 0: continue
		var sk = cat.skill_of(enemy, i)
		if sk.effect == "photosynthesis" or sk.effect == "heal30":
			if int(enemy.hp) == int(enemy.max_hp): continue
		if sk.effect in ["sleep","cloud"]:
			if not opponent.is_empty() and (opponent.status!="" or int(opponent.protect)>0): continue
		if sk.effect=="wet85" and not opponent.is_empty() and opponent.status!="": continue
		if sk.effect in ["slow","sand"] and not opponent.is_empty() and int(opponent.stages.speed)<=-2: continue
		choices.append(i)
		counts[sk.stance] += 1
	if int(enemy.hp)<=float(enemy.max_hp)*0.4 and choices.size()>1:
		for index in choices.duplicate():
			if cat.skill_of(enemy,index).effect=="heal30":
				if cat.roll(rng)<0.3:
					choices=[index]
					counts={"attack":0,"defense":0,"status":1}
				else:
					choices.erase(index)
					counts.status-=1
				break
	for index in choices:
		var sk = cat.skill_of(enemy,index)
		var profile={"attack":0.4,"defense":0.2,"status":0.4}
		if enemy.species in ["sp_001","sp_004","sp_008"]: profile={"attack":0.4,"defense":0.4,"status":0.2}
		elif enemy.species in ["sp_003","sp_011"]: profile={"attack":0.6,"defense":0.15,"status":0.25}
		var weight = profile[sk.stance] / maxf(1.0,float(counts[sk.stance]))
		weights.append(weight)
		total += weight
	var selected = -1
	var value = cat.roll(rng)*total
	for i in range(choices.size()):
		value -= weights[i]
		if value <= 0:
			selected = choices[i]
			break
	b.locked = selected
	var actual = cat.skill_of(enemy,selected).stance
	b.hint = actual
	if cat.roll(rng) > (0.7 if b.kind=="wild" else 0.6):
		var other: Array = ["attack","defense","status"]
		other.erase(actual)
		b.hint = other[int(cat.roll(rng)*2)]
	b.revealed = false

func living(team: Array) -> int:
	for i in range(team.size()):
		if int(team[i].hp) > 0: return i
	return -1

func priority(action: Dictionary, mon: Dictionary) -> int:
	if action.kind == "switch": return 2
	if action.kind != "skill": return 1
	var sk = cat.skill_of(mon,int(action.index))
	if sk.effect == "burrow": return -1
	return 1 if sk.stance == "defense" else 0

func stance(action: Dictionary, mon: Dictionary) -> String:
	return cat.skill_of(mon,int(action.index)).stance if action.kind == "skill" else "none"

func damage(attacker: Dictionary, target: Dictionary, skill: Dictionary, other_stance: String, variance: float = 1.0) -> int:
	var power = float(skill.power)
	if skill.effect == "roll" and attacker.last_def: power += 10
	if skill.effect == "burrow" and attacker.hurt: power = 30
	var mult = cat.element_multiplier(skill.element, cat.species[target.species].elements)
	var rps = 1.25 if skill.stance == "attack" and other_stance == "status" else 1.0
	return maxi(1,int(floor(power*(cat.attribute(attacker,"attack")+40.0)/(cat.attribute(target,"defense")+40.0)*mult*rps*float(target.guard)*variance)))

func resolve(b: Dictionary, team: Array, action: Dictionary, rng: Dictionary, capture_rng: Dictionary) -> Array:
	var events: Array = []
	var enemy: Dictionary = b.enemy
	var player: Dictionary = team[int(b.active)]
	var enemy_action = {"kind":"skill","index":b.locked}
	var ps = stance(action,player)
	var es = stance(enemy_action,enemy)
	b.log = ["第 %d 回合 · 你方%s / 对方%s" % [int(b.round),cat.STANCE_NAMES[ps],cat.STANCE_NAMES[es]]]
	for mon in [player,enemy]:
		mon.guard = 1.0
		mon.shield = 0
		mon.reflect = false
		mon.hurt = false
		mon.acted = false
	var pprio = priority(action,player)
	var eprio = priority(enemy_action,enemy)
	var first = pprio > eprio
	if pprio == eprio:
		var a = cat.attribute(player,"speed")
		var d = cat.attribute(enemy,"speed")
		first = a > d or (is_equal_approx(a,d) and (int(b.tie)+int(b.round))%2 == 0)
	var order: Array = [true,false] if first else [false,true]
	for is_player in order:
		if b.outcome != "": break
		player = team[int(b.active)]
		var actor: Dictionary = player if is_player else enemy
		var target: Dictionary = enemy if is_player else player
		var cmd: Dictionary = action if is_player else enemy_action
		if int(actor.hp) <= 0: continue
		if cmd.kind == "skill":
			if actor.status in ["sleep","freeze"]:
				b.log.append(cat.name_of(actor)+"暂时无法使用技能。")
				clear_status(actor,true)
				actor.protect = 2
				actor.def_chain = 0
				actor.last_def = false
				actor.acted = true
			else:
				use_skill(b,actor,target,int(cmd.index),es if is_player else ps,rng)
				tick_opportunity(actor)
		elif is_player:
			actor.def_chain = 0
			actor.last_def = false
			match cmd.kind:
				"switch":
					cat.clear_combat(actor)
					b.active = int(cmd.index)
					b.log.append("换上了 "+cat.name_of(team[int(b.active)]))
				"capture":
					var p = cat.capture_probability(enemy,cmd.item)
					events.append({"kind":"consume","item":cmd.item})
					if cat.roll(capture_rng) < p:
						b.outcome = "captured"
						b.log.append("收服成功！成功撤离后，伙伴才会登记入队。")
					else: b.log.append("投球失败（本次概率 %d%%）。" % roundi(p*100))
				"item":
					events.append({"kind":"consume","item":cmd.item})
					var recipient: Dictionary = team[int(cmd.get("target",b.active))]
					if cmd.item == "medicine": heal(recipient,0.35,b)
					if cmd.item == "cure": clear_status(recipient, recipient.status in ["sleep","freeze"])
				"escape":
					b.escape_attempts += 1
					var guaranteed = cmd.get("item","") == "smoke" or int(actor.hide_until) >= int(b.round)
					if cmd.get("item","") == "smoke": events.append({"kind":"consume","item":"smoke"})
					if guaranteed or (not actor.trapped and (int(b.escape_attempts)>1 or cat.roll(rng)<0.7)):
						b.outcome = "escaped"
						b.log.append("脱离战斗，沿安全路线撤回。")
					else:
						actor.trapped = false
						b.log.append("逃跑失败，下次普通逃跑将成功。")
			if cmd.kind != "switch": tick_opportunity(actor)
		player = team[int(b.active)]
		if living(team) < 0: b.outcome = "wiped"
		elif int(enemy.hp) <= 0: b.outcome = "won"
		# Active fainting cancels its queued action; force swap is after the round.
	if b.outcome == "":
		for mon in [team[int(b.active)],enemy]: tick_end(mon,b)
		if living(team) < 0: b.outcome = "wiped"
		elif int(enemy.hp) <= 0: b.outcome = "won"
		elif int(team[int(b.active)].hp) <= 0:
			b.active = living(team)
			b.log.append("强制换上 "+cat.name_of(team[int(b.active)])+"，不额外承受攻击。")
	for mon in [team[int(b.active)],enemy]:
		mon.guard = 1.0
		mon.shield = 0
	b.round += 1
	if b.outcome == "": lock_enemy(b,rng,team[int(b.active)])
	return events

func heal(mon: Dictionary, ratio: float, b: Dictionary):
	var amount = mini(int(mon.max_hp)-int(mon.hp), maxi(1,int(floor(float(mon.max_hp)*ratio))))
	mon.hp += amount
	b.log.append(cat.name_of(mon)+"恢复 %d HP。" % amount)

func clear_status(mon: Dictionary, protection: bool = false):
	mon.status = ""
	mon.duration = 0
	if protection: mon.protect = 2 if mon.acted else 3

func apply_status(mon: Dictionary, status: String, chance: float, b: Dictionary, rng: Dictionary) -> bool:
	if mon.status != "" or (status in ["sleep","freeze"] and int(mon.protect)>0):
		b.log.append(cat.name_of(mon)+"已有异常或处于恢复保护，附着无效。")
		return false
	if cat.roll(rng) >= minf(1.0,chance):
		b.log.append("异常未附着。")
		return false
	mon.status = status
	mon.duration = 1 if status in ["sleep","freeze"] else 3
	mon.born = int(b.round)
	b.log.append(cat.name_of(mon)+"进入"+cat.STATUS_NAMES[status]+"。")
	return true

func stage(mon: Dictionary, key: String, amount: int):
	mon.stages[key] = clampi(int(mon.stages[key])+amount,-2,2)

func use_skill(b: Dictionary, actor: Dictionary, target: Dictionary, index: int, other_stance: String, rng: Dictionary):
	var sk = cat.skill_of(actor,index)
	if index >= 0:
		if int(actor.pp[index]) <= 0: return
		actor.pp[index] -= 1
	b.log.append(cat.name_of(actor)+"使用「"+sk.name+"」。")
	var def = sk.stance == "defense"
	actor.def_chain = int(actor.def_chain)+1 if def else 0
	var old_last = actor.last_def
	if def:
		actor.guard = 0.45 if other_stance == "attack" and int(actor.def_chain)<=2 else 0.75
		if int(actor.def_chain)>=3:
			b.log.append("连续防御衰减：仅保留25%减伤。")
			actor.last_def = true
			return
	if int(sk.power)>0:
		actor.last_def = old_last
		var variance = [0.95,1.0,1.05][int(cat.roll(rng)*3)]
		var value = damage(actor,target,sk,other_stance,variance)
		var shield_loss = mini(int(target.shield),value)
		target.shield -= shield_loss
		value -= shield_loss
		if sk.effect == "mercy" or target.get("tutorial_guard",false): value = mini(value,maxi(0,int(target.hp)-1))
		value = mini(value,int(target.hp))
		target.hp -= value
		target.hurt = value>0
		var mult = cat.element_multiplier(sk.element,cat.species[target.species].elements)
		b.log.append("属性 ×%.2f / 防御 ×%.2f → %d HP 伤害%s" % [mult,float(target.guard),value,"，护盾吸收%d"%shield_loss if shield_loss else ""])
		if value>0 and (target.status == "sleep" or (target.status=="freeze" and sk.element=="fire")): clear_status(target,true)
		if target.reflect and value>0:
			actor.hp = maxi(0,int(actor.hp)-maxi(1,int(floor(value*0.3))))
			target.reflect = false
			b.log.append("鳞片反弹了部分伤害。")
	actor.last_def = def
	if int(actor.hp)<=0 or int(target.hp)<=0: return
	var bonus = 0.2 if sk.stance == "status" and other_stance == "defense" else 0.0
	match sk.effect:
		"def_up": stage(actor,"defense",1)
		"shield15": actor.shield = int(float(actor.max_hp)*0.15)
		"shield20": actor.shield = int(float(actor.max_hp)*0.20)
		"sleep": apply_status(target,"sleep",0.7+bonus,b,rng)
		"burn20": apply_status(target,"burn",0.2,b,rng)
		"poison40": apply_status(target,"poison",0.4,b,rng)
		"heal30": heal(actor,0.3,b)
		"clean":
			if actor.status in ["burn","bleed"]: clear_status(actor)
		"bleed30": apply_status(target,"bleed",0.3,b,rng)
		"sand":
			stage(target,"speed",-1)
			target.trapped = true
		"wet85": apply_status(target,"wet",0.85+bonus,b,rng)
		"slow": stage(target,"speed",-1)
		"reflect": actor.reflect = true
		"carry":
			stage(actor,"defense",1)
			if actor.status == "wet": clear_status(actor)
		"cloud":
			if apply_status(target,"sleep",0.6+bonus,b,rng): stage(target,"defense",-1)
		"hide": actor.hide_until = int(b.round)+1
		"electric":
			var chance = 0.45
			if target.status == "wet":
				clear_status(target)
				chance = 0.8
			apply_status(target,"paralysis",chance,b,rng)
		"struggle": actor.hp = maxi(1,int(actor.hp)-maxi(1,int(float(actor.max_hp)*0.05)))

func tick_opportunity(mon: Dictionary):
	mon.acted = true
	if int(mon.protect)>0: mon.protect -= 1
	if mon.status in ["sleep","freeze"]:
		clear_status(mon,true)
		mon.protect = 2
	elif mon.status in ["wet","paralysis"]:
		mon.duration -= 1
		if int(mon.duration)<=0: clear_status(mon)

func tick_end(mon: Dictionary, b: Dictionary):
	if int(mon.hp)<=0 or int(mon.born)>=int(b.round): return
	if mon.status in ["burn","poison","bleed"]:
		var ratio = 0.04
		if mon.status == "bleed": ratio = 0.06
		if mon.status == "poison": ratio = 0.04+(3-int(mon.duration))*0.02
		var value = maxi(1,int(floor(float(mon.max_hp)*ratio)))
		mon.hp = maxi(0,int(mon.hp)-value)
		if mon.get("tutorial_guard",false): mon.hp=maxi(1,int(mon.hp))
		b.log.append(cat.name_of(mon)+"因"+cat.STATUS_NAMES[mon.status]+"损失%d HP。"%value)
		mon.duration -= 1
		if int(mon.duration)<=0: clear_status(mon)
