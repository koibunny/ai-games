extends RefCounted


func initialize(sim):
	sim.practice = {"step": 0, "delivered": {}, "wave_started": false, "wave_ids": []}
	if sim.match_mode != "practice":
		return
	# Leave the farm-to-HQ lane open while the third worker waits for construction.
	sim.entity_by_id(6)["pos"] = sim._hq(0)["pos"] + Vector2(-50, 180)
	# Practice opponents are scenario fixtures, not free production in a normal match.
	sim._add_entity("tower", 1, sim._hq(1)["pos"] + Vector2(-114, 52))
	sim.practice["wave_ids"] = sim.entities.filter(func(e): return e["team"] == 1 and sim.is_combat_unit(e)).map(func(e): return e["id"])


func has_completed(sim, kind):
	return sim.entities.any(func(e): return e["hp"] > 0 and e["team"] == 0 and e["kind"] == kind and e["complete"])


func advance(sim):
	if sim.match_mode != "practice":
		return
	var checks = [
		sim.practice["delivered"].get("industry", false) and sim.practice["delivered"].get("food", false),
		sim.milestones["build"], sim.milestones["train"],
		sim.milestones["land"] and sim.milestones["rent"],
		has_completed(sim, "tower"),
		sim.practice["wave_started"] and sim.practice["wave_ids"].all(func(id): return sim.entity_by_id(id).is_empty()),
		sim.development_tier(0) >= 2, has_completed(sim, "siege")
	]
	var previous = int(sim.practice["step"])
	while sim.practice["step"] < checks.size() and checks[sim.practice["step"]]:
		sim.practice["step"] += 1
	if previous != sim.practice["step"]:
		sim._log("练习进度 %d / 9：%s" % [sim.practice["step"] + 1, objective(sim)["title"]])


func start_wave(sim):
	if sim.match_mode != "practice" or sim.paused or sim.result != "" or sim.practice["step"] != 5 or sim.practice["wave_started"]:
		return false
	sim.practice["wave_started"] = true
	sim.order_move(sim.practice["wave_ids"], sim.home_areas[0].get_center(), 1, true)
	sim._log("防守演练开始：东岸两名步兵跨河来袭。用哨塔和部队迎击；工人可维修受损建筑。")
	return true


func objective(sim):
	var steps = [
		{"title": "建立采集", "text": "选一名工人右键矿石，再选另一名右键农田；两种资源都送至总部或仓库入库。", "button": "定位工人", "kind": "worker"},
		{"title": "建设兵营", "text": "选工人点击“建兵营”，在已侦察空地自由放置；等待施工完成。", "button": "定位工人", "kind": "worker"},
		{"title": "训练部队", "text": "选完工兵营，点击“训练步兵”，等待新兵出营。工人不算作战部队。", "button": "定位兵营", "kind": "barracks"},
		{"title": "购地收租", "text": "派部队到河湾农庄，点击地产再购买；等一次租金到账，工人继续采集。", "button": "查看农庄", "kind": "land"},
		{"title": "建立防线", "text": "选工人点击“建哨塔”，在基地靠东的空地放置。完工前不会发动演练。", "button": "定位工人", "kind": "worker"},
		{"title": "防守演练", "text": "准备好后点击“开始演练”。仅两名敌方步兵来袭；用哨塔和部队迎击。", "button": "开始演练", "kind": "wave"},
		{"title": "扩建总部", "text": "选总部点击“扩建总部”；需 200 资金、100 工业、80 粮食，等待 25 秒。", "button": "定位总部", "kind": "hq"},
		{"title": "生产投石车", "text": "选兵营点击“造投石车”；需 120 资金、80 工业、20 粮食，等待 14 秒。", "button": "定位兵营", "kind": "barracks"},
		{"title": "攻城取胜", "text": "部队与投石车跨河侦察。投石车远程拆塔，再摧毁敌方总部；不要丢下护卫。", "button": "定位部队", "kind": "army"}
	]
	var item = steps[clampi(int(sim.practice["step"]), 0, steps.size() - 1)].duplicate()
	if sim.practice["step"] == 5 and sim.practice["wave_started"]:
		item["text"] = "迎击跨河步兵，保护总部；选工人右键受损建筑维修。消灭演练部队后继续。"
		item["button"] = "回到防线"
	return item
