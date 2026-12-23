extends RefCounted

const MAX_PENDING = 8
var applying_id = -1


func has_pending(e):
	return not e.get("task_queue", []).is_empty()


func clear_pending(e):
	e["task_queue"] = []
	e.erase("task_wait_reason")
	e.erase("task_retry_at")


func replace(e):
	clear_pending(e)
	for key in ["build_resume_deposit", "build_resume_site", "return_order", "return_target", "gather_batch_ready", "tree_index", "tree_deposit", "tree_goal", "tree_revision", "tree_retry_at"]:
		e.erase(key)
	e["returning"] = false


func available_ids(sim, ids, team, append):
	var available = []
	for id in ids:
		var e = sim.entity_by_id(id)
		if e.is_empty() or e["kind"] != "worker" or e["team"] != team:
			continue
		if not append or e.get("task_queue", []).size() < MAX_PENDING:
			if not available.has(id):
				available.append(id)
	if available.is_empty() and append and team == 0:
		sim.notice.emit("工人的后续任务已满（最多8项），请先清除后续任务或选其他工人。")
	return available


# 0 = rejected, 1 = apply now, 2 = appended without touching the current job.
func prepare(sim, e, task, append):
	if e["kind"] != "worker" or applying_id == e["id"]:
		return 1
	if append and (e["order"] != "idle" or has_pending(e)):
		if e.get("task_queue", []).size() >= MAX_PENDING:
			if e["team"] == 0:
				sim.notice.emit("后续任务已满（最多8项）。")
			return 0
		if not e.has("task_queue"):
			e["task_queue"] = []
		e["task_queue"].append(task.duplicate(true))
		return 2
	replace(e)
	return 1


func finish(sim, e, reason = ""):
	sim.order_stop([e["id"]], e["team"], true)
	for key in ["return_order", "return_target", "build_resume_deposit", "build_resume_site"]:
		e.erase(key)
	if reason != "" and e["team"] == 0:
		sim.notice.emit("工人%d：%s；继续后续任务。" % [e["id"], reason] if has_pending(e) else "工人%d：%s。" % [e["id"], reason])


func invalid_reason(sim, e, task):
	var target = int(task.get("target", -1))
	match task.get("kind", ""):
		"move":
			if not task.get("position", null) is Vector2 or not task["position"].is_finite():
				return "移动目的地无效"
		"gather":
			var d = sim.deposit_by_id(target)
			if d.is_empty() or (d["amount"] <= 0 and not d.get("renewable", false)):
				return "资源已耗尽或消失"
			if d.get("owner", e["team"]) not in [-1, e["team"]]:
				return "资源已不属于本国"
		"build", "repair":
			var building = sim.entity_by_id(target)
			if building.is_empty() or building["team"] != e["team"] or sim.is_unit(building):
				return "建筑已被摧毁或易主"
			if task["kind"] == "build" and building["complete"]:
				return "工地已由其他工人完成"
			if task["kind"] == "repair" and sim.defense.repair_reason(sim, target, e["team"]) != "":
				return "建筑已无需维修"
		"deliver":
			if e["cargo"] <= 0:
				return "当前没有携带资源"
			if target >= 0 and not sim.logistics.accepts(sim, sim.entity_by_id(target), e["team"]):
				return "指定交货建筑已失效"
		"clear":
			var plot = sim.land_plot_by_id(target)
			if plot.is_empty() or plot.get("working_team", e["team"]) != e["team"] or plot["owner"] not in [-1, e["team"]]:
				return "农田工地已失效"
			if plot.get("deposit_id", -1) >= 0 or (plot["cleared"] and not plot.get("cultivating", false)):
				return "土地已由其他工人整理完成"
			var reason = sim.frontier.footprint_reason(sim, sim.frontier.area_at(sim, plot["area"].get_center()), e["team"], true, target)
			if reason != "":
				return reason
		_:
			return "任务类型无效"
	return ""


# Start/restart a work intention without erasing its pending tasks.
func resume(sim, e, task):
	applying_id = e["id"]
	var applied = false
	match task.get("kind", ""):
		"move":
			applied = sim.order_move([e["id"]], task["position"], e["team"])
		"gather":
			applied = sim.order_gather([e["id"]], task["target"], e["team"], false, task.get("tree_index", -1))
		"build":
			applied = sim.order_build([e["id"]], task["target"], e["team"])
		"repair":
			applied = sim.defense.order_repair(sim, [e["id"]], task["target"], e["team"])
		"deliver":
			applied = sim.logistics.order_return(sim, [e["id"]], e["team"], task.get("target", -1))
		"clear":
			var plot = sim.land_plot_by_id(task["target"])
			if not plot.is_empty():
				applied = sim.order_develop_land([e["id"]], plot["area"].get_center(), e["team"], plot.get("cultivating", true))
	applying_id = -1
	return applied


func advance(sim, e):
	if e["kind"] != "worker" or e["order"] != "idle" or not has_pending(e) or sim.paused or sim.result != "":
		return
	if sim.elapsed < e.get("task_retry_at", 0.0):
		return
	# Bound invalid-target skipping; starting a valid task ends this step.
	for i in range(MAX_PENDING):
		if not has_pending(e):
			return
		var task = e["task_queue"].pop_front()
		var reason = invalid_reason(sim, e, task)
		if reason != "":
			if e["team"] == 0:
				sim.notice.emit("工人%d跳过%s：%s。" % [e["id"], title(sim, task), reason])
			continue
		if resume(sim, e, task):
			e.erase("task_wait_reason")
			e.erase("task_retry_at")
			return
		e["task_queue"].push_front(task)
		e["task_wait_reason"] = "暂无可用工作位置，等待重试"
		e["task_retry_at"] = sim.elapsed + 1.0
		return


func working_plot(sim, plot_id, team = -1):
	return sim.entities.any(func(e): return e["hp"] > 0 and e["kind"] == "worker" and (team < 0 or e["team"] == team) and (
		(e["order"] == "clear" and e["target"] == plot_id)
		or (e["order"] == "deliver" and e.get("return_order", "") == "clear" and e.get("return_target", -1) == plot_id)
		or e.get("task_queue", []).any(func(t): return t.get("kind", "") == "clear" and t.get("target", -1) == plot_id)))


func title(sim, task):
	var target = int(task.get("target", -1))
	match task.get("kind", ""):
		"move":
			var point = task.get("position", Vector2.ZERO)
			return "移动 (%d,%d)" % [point.x, point.y]
		"gather":
			var d = sim.deposit_by_id(target)
			return "采集" + sim._resource_name(d.get("kind", "")) if not d.is_empty() else "采集（目标失效）"
		"build", "repair":
			var building = sim.entity_by_id(target)
			return ("施工" if task["kind"] == "build" else "维修") + (sim.config["buildings"][building["kind"]]["name"] if not building.is_empty() else "（目标失效）")
		"clear":
			return "开垦农田"
		"deliver":
			return "交货后继续原任务"
	return "待命"


func current_title(sim, e):
	return title(sim, {"kind": e["order"], "target": e["target"], "position": e.get("march_goal", e["pos"])})


func normalize(e):
	if e["kind"] != "worker":
		return
	var saved = e.get("task_queue", [])
	e["task_queue"] = []
	if saved is Array:
		for task in saved:
			if task is Dictionary and task.get("kind", "") in ["move", "gather", "build", "repair", "clear", "deliver"]:
				if e["task_queue"].size() < MAX_PENDING:
					e["task_queue"].append(task.duplicate(true))
	e.erase("task_retry_at")
