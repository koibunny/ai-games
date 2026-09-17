extends RefCounted

const ELEMENT_NAMES = {"neutral":"中性", "metal":"金", "wood":"木", "water":"水", "fire":"火", "earth":"土"}
const STANCE_NAMES = {"attack":"攻击", "defense":"防御", "status":"状态", "none":"行动"}
const STATUS_NAMES = {"":"正常", "sleep":"睡眠", "burn":"灼烧", "poison":"中毒", "bleed":"割裂", "wet":"浸透", "paralysis":"麻痹", "freeze":"冰冻"}
const RARITY_NAMES = {"white":"常见", "green":"少见", "blue":"稀有"}
const BEATS = {"metal":"wood", "wood":"earth", "earth":"water", "water":"fire", "fire":"metal"}
const ITEMS = {
	"ball":{"name":"普通球", "price":120, "stack":5, "mult":1.0},
	"great":{"name":"优质球", "price":300, "stack":5, "mult":1.5},
	"medicine":{"name":"治疗喷雾", "price":180, "stack":3},
	"cure":{"name":"状态解除剂", "price":150, "stack":3},
	"smoke":{"name":"烟雾弹", "price":250, "stack":2}
}
var species: Dictionary = {}
var skills: Dictionary = {}

func _init():
	for entry in JSON.parse_string(FileAccess.get_file_as_string("res://data/species.json")):
		species[entry.id] = entry
	for entry in JSON.parse_string(FileAccess.get_file_as_string("res://data/skills.json")):
		skills[entry.id] = entry
	skills["struggle"] = {"id":"struggle","name":"喘息","element":"neutral","stance":"attack","power":15,"pp":0,"effect":"struggle","description":"无PP时的后备行动；损失5%最大HP，最低保留1HP。"}

func create_mon(id: String, level: int, uid: int) -> Dictionary:
	var sp: Dictionary = species[id]
	var pp: Array = []
	for skill in sp.skills:
		pp.append(int(skills[skill].pp))
	var hp = 60 + int(floor(0.6 * float(sp.defense))) + 4 * (level - 1)
	return {"uid":uid,"species":id,"level":level,"xp":0,"hp":hp,"max_hp":hp,
		"pp":pp,"stages":{"attack":0,"defense":0,"speed":0},"status":"","duration":0,
		"born":-1,"protect":0,"guard":1.0,"shield":0,"def_chain":0,"last_def":false,
		"acted":false,"hurt":false,"reflect":false,"hide_until":-1,"trapped":false}

func heal(mon: Dictionary):
	var fresh = create_mon(mon.species, int(mon.level), int(mon.uid))
	fresh.xp = mon.get("xp", 0)
	mon.merge(fresh, true)

func clear_combat(mon: Dictionary):
	mon.stages = {"attack":0,"defense":0,"speed":0}
	mon.guard = 1.0
	mon.shield = 0
	mon.def_chain = 0
	mon.last_def = false
	mon.reflect = false
	mon.hide_until = -1
	mon.trapped = false
	mon.born = -1

func name_of(mon: Dictionary) -> String:
	return str(species[mon.species].name)

func attribute(mon: Dictionary, key: String) -> float:
	var base = float(species[mon.species][key]) + (int(mon.level)-1) * (1 if key == "speed" else 2)
	var stage = clampi(int(mon.stages[key]), -2, 2)
	base *= [0.75,0.875,1.0,1.125,1.25][stage+2]
	if key == "attack" and mon.status == "burn": base *= 0.9
	if key == "speed" and mon.status == "wet": base *= 0.8
	if key == "speed" and mon.status == "paralysis": base *= 0.75
	return base

func element_multiplier(element: String, target_elements: Array) -> float:
	var value = 1.0
	for defending in target_elements:
		if BEATS.get(element, "") == defending: value *= 1.5
		elif BEATS.get(defending, "") == element: value *= 0.75
	return clampf(value, 0.75, 1.5)

func capture_probability(mon: Dictionary, ball: String) -> float:
	if mon.get("tutorial_guard",false): return 1.0
	var health = 0.25 + 0.75 * (1.0 - float(mon.hp) / float(mon.max_hp))
	var status_mult = 1.0
	if mon.status in ["sleep","freeze"]: status_mult = 1.6
	elif mon.status in ["wet","paralysis"]: status_mult = 1.3
	elif mon.status != "": status_mult = 1.25
	return clampf(float(species[mon.species].capture)/255.0 * health * float(ITEMS[ball].mult) * status_mult, 0.02, 0.95)

func roll(stream: Dictionary) -> float:
	# Small integer PRNG: JSON round trips preserve every bit (no uint64 precision loss).
	stream.seed = (int(stream.seed) * 48271) % 2147483647
	return float(stream.seed) / 2147483647.0

func skill_of(mon: Dictionary, index: int) -> Dictionary:
	if index < 0: return skills.struggle
	return skills[species[mon.species].skills[index]]

func validate() -> Array:
	var errors: Array = []
	for sp in species.values():
		if sp.skills.size() != 4: errors.append(sp.id + ":技能槽数量")
		for id in sp.skills:
			if not skills.has(id): errors.append(sp.id + ":缺少技能 " + id)
		var budget = 155 if sp.rarity == "blue" else 150
		if int(sp.attack+sp.defense+sp.speed) != budget: errors.append(sp.id + ":属性预算")
	return errors
