extends Control

signal selection_changed

const TEAM_SOFT = [Color("79cbd7"), Color("ef9290"), Color("e8b06a"), Color("b9a4ea")]
const TEAM_BRIGHT = [Color("6bd4ec"), Color("ef797b"), Color("eda44c"), Color("a88ef2")]
const TEAM_HOME = [Color("7bcce0"), Color("ee9290"), Color("e5ab5e"), Color("b7a0e8")]
const TEAM_MINI = [Color("93e6f3"), Color("f18280"), Color("f0bd7a"), Color("c2aef7")]

var sim
var selected_ids = []
var selected_district = -1
var selected_deposit = -1
var selected_tree = -1
var focused_enemy_team = 0
var selected_plot = -1
var camera = Vector2(400, 470)
var zoom = 0.8
var placing = ""
var attack_moving = false
var input_blocked = false
var pointer = Vector2.ZERO
var dragging = false
var drag_start = Vector2.ZERO
var panning = false
var textures = {}
var terrain = []
var entity_visuals = preload("res://scripts/rts/entity_visuals.gd").new()
var terrain_renderer = preload("res://scripts/rts/terrain_renderer.gd").new()
var cursor_over_map = false
var audio = null
var font
var fog_texture
var fog_revision = -1


func _ready():
	clip_contents = true
	focus_mode = Control.FOCUS_ALL
	mouse_entered.connect(func(): cursor_over_map = true)
	mouse_exited.connect(func(): cursor_over_map = false)
	font = ThemeDB.fallback_font
	entity_visuals.load_assets()
	for kind in ["headquarters", "barracks", "market", "tower", "warehouse", "worker", "soldier", "archer", "cavalry", "siege", "mercenary", "guard", "raider", "tree", "ore", "farm"]:
		# Exported builds strip raw svg sources, so prefer the imported texture
		# and fall back to raw rasterization for editor/tests without import cache.
		var texture = ResourceLoader.load("res://assets/rts/%s.svg" % kind)
		if texture == null:
			var source = FileAccess.get_file_as_string("res://assets/rts/%s.svg" % kind)
			var bitmap = Image.new()
			if bitmap.load_svg_from_string(source) == OK:
				texture = ImageTexture.create_from_image(bitmap)
		if texture != null:
			textures[kind] = texture
	var rng = RandomNumberGenerator.new()
	rng.seed = 95
	var map = sim.world_size()
	for i in range(650):
		terrain.append({"pos": Vector2(rng.randf_range(0, map.x), rng.randf_range(0, map.y)), "radius": rng.randf_range(2, 8), "shade": rng.randf_range(0.85, 1.15)})


func reset_selection():
	focused_enemy_team = 0
	selected_ids.clear()
	selected_district = -1
	selected_deposit = -1
	selected_tree = -1
	selected_plot = -1
	placing = ""
	attack_moving = false
	selection_changed.emit()


func to_world(point):
	return (point - size / 2) / zoom + camera


func to_screen(point):
	return (point - camera) * zoom + size / 2


func _minimap_rect():
	return Rect2(Vector2(12, size.y - 120), Vector2(180, 108))


func _gui_input(event):
	if sim == null or input_blocked:
		return
	if event is InputEventMouseMotion:
		pointer = event.position
		if panning:
			camera -= event.relative / zoom
			_clamp_camera()
	if event is InputEventMouseButton:
		pointer = event.position
		if event.pressed and _minimap_rect().has_point(pointer) and event.button_index == MOUSE_BUTTON_LEFT:
			camera = (pointer - _minimap_rect().position) / _minimap_rect().size * sim.world_size()
			_clamp_camera()
			accept_event()
			return
		if event.button_index == MOUSE_BUTTON_WHEEL_UP or event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if event.pressed:
				var anchor = to_world(pointer)
				zoom = clampf(zoom * (1.12 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.12), 0.35 if sim.terrain_map.map_id == "highlands" else 0.55, 1.6)
				camera += anchor - to_world(pointer)
				_clamp_camera()
		elif event.button_index == MOUSE_BUTTON_MIDDLE:
			panning = event.pressed
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			if placing != "" or attack_moving:
				placing = ""
				attack_moving = false
			else:
				_issue_order(to_world(pointer), event.shift_pressed)
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				grab_focus()
				if attack_moving:
					if not sim.paused and sim.result == "":
						sim.order_move(selected_ids, to_world(pointer), 0, true)
						attack_moving = false
						_play("attack")
					return
				if placing != "":
					if not sim.paused and sim.result == "":
						if placing == "repair":
							var target = _entity_at(to_world(pointer))
							if sim.defense.order_repair(sim, selected_ids, target.get("id", -1), 0, event.shift_pressed):
								if not event.shift_pressed:
									placing = ""
								_play("build")
							else:
								sim.notice.emit(sim.defense.repair_reason(sim, target.get("id", -1)))
						elif placing in ["land", "farm"]:
							if sim.order_develop_land(selected_ids, to_world(pointer), 0, placing == "farm", event.shift_pressed):
								if not event.shift_pressed:
									placing = ""
								_play("build")
						else:
							var id = sim.place_building(placing, to_world(pointer), selected_ids, 0, event.shift_pressed)
							if id != -1:
								if not event.shift_pressed:
									placing = ""
								_play("build")
					return
				dragging = true
				drag_start = pointer
			elif dragging:
				dragging = false
				if pointer.distance_to(drag_start) > 8:
					_box_select(Rect2(to_world(drag_start), to_world(pointer) - to_world(drag_start)).abs(), event.shift_pressed)
				else:
					_click_select(to_world(pointer), event.shift_pressed)
		accept_event()
	queue_redraw()


func _play(name):
	if audio != null:
		audio.play(name)


func _entity_at(point):
	var best = {}
	var distance = INF
	for e in sim.entities:
		if not sim.fog.sees_entity(sim, e):
			continue
		var d = e["pos"].distance_to(point)
		var radius = 22 if sim.is_unit(e) else float(sim.config["buildings"][e["kind"]]["radius"]) + 8
		if d < radius and d < distance:
			best = e
			distance = d
	if best.is_empty():
		var ordered = sim.entities.duplicate()
		ordered.sort_custom(func(a,b): return a["pos"].y > b["pos"].y)
		for e in ordered:
			if sim.is_unit(e) or not sim.fog.sees_entity(sim,e): continue
			var area = entity_visuals.building_rect(e["kind"],sim.building_tier(e),e["pos"])
			if area.has_point(point):
				var texture = entity_visuals.buildings.get(entity_visuals.building_key(e["kind"],sim.building_tier(e)))
				var uv = (point-area.position)/area.size
				if texture != null and texture.get_image().get_pixel(clampi(int(uv.x*texture.get_width()),0,texture.get_width()-1),clampi(int(uv.y*texture.get_height()),0,texture.get_height()-1)).a>0.2:
					return e
	return best


func _tree_at(point):
	var tree_shapes = sim.frontier.active_trees(sim)
	tree_shapes.reverse()
	for tree in tree_shapes:
		var shape = sim.forestry.tree_rect(tree)
		if shape.has_point(point) and sim.forestry.is_known(sim, tree):
			return tree
	return {}

func _tree_deposit_at(point):
	var tree = _tree_at(point)
	return sim.deposit_by_id(tree.get("deposit_id", -1))


func _click_select(point, additive = false):
	if not additive:
		reset_selection()
		for d in sim.districts:
			if _district_label_rect(d).has_point(point):
				selected_district = d["id"]
				selection_changed.emit()
				return
	var entity = _entity_at(point)
	if not entity.is_empty():
		if not selected_ids.has(entity["id"]):
			selected_ids.append(entity["id"])
	else:
		var tree = _tree_at(point)
		if not tree.is_empty():
			selected_deposit = tree["deposit_id"]
			selected_tree = tree["index"]
			selection_changed.emit()
			return
		for d in sim.deposits:
			if sim.forestry.is_forest(d): continue
			if point.distance_to(d["pos"]) < 48 and sim.fog.explored_point(sim, d["pos"]):
				selected_deposit = d["id"]
		for d in sim.districts:
			if d["area"].has_point(point) and sim.fog.knows_district(sim, d):
				selected_district = d["id"]
	selection_changed.emit()


func _box_select(area, additive = false):
	if not additive:
		reset_selection()
	for e in sim.entities:
		if e["team"] == 0 and sim.is_unit(e) and area.has_point(e["pos"]) and not selected_ids.has(e["id"]):
			selected_ids.append(e["id"])
	selection_changed.emit()


func _issue_order(point, append = false):
	if sim.paused or sim.result != "":
		sim.notice.emit("当前暂停或对局已结束。")
		return
	if selected_ids.is_empty():
		sim.notice.emit("先左键选择工人或士兵，也可以按住左键框选。")
		return
	if selected_ids.size() == 1:
		var building = sim.entity_by_id(selected_ids[0])
		if not building.is_empty() and not sim.is_unit(building):
			if building["kind"] == "tower":
				sim.notice.emit("哨塔完工后自动迎敌，不能移动或设置集结点。")
				return
			var rally_tree = _tree_at(point)
			var deposit_id = rally_tree.get("deposit_id", -1)
			for d in sim.deposits:
				if sim.forestry.is_forest(d): continue
				if point.distance_to(d["pos"]) < 48 and sim.fog.explored_point(sim, d["pos"]):
					deposit_id = d["id"]
			if not sim.set_rally(building["id"], rally_tree.get("pos", point), deposit_id, 0, rally_tree.get("index", -1)):
				sim.notice.emit("只有我方完工的指挥中心或兵营可以设置集结点。")
			return
	var target = _entity_at(point)
	if not target.is_empty() and target["team"] != 0:
		sim.order_attack(selected_ids, target["id"])
		_play("attack")
		return
	if not target.is_empty() and target["team"] == 0 and not target["complete"]:
		sim.order_build(selected_ids, target["id"], 0, append)
		_play("move")
		return
	if not target.is_empty() and sim.defense.order_repair(sim, selected_ids, target["id"], 0, append):
		sim.notice.emit("工人前往维修；每人每秒消耗 1 工业，恢复 8 生命。X 可停止维修。")
		_play("move")
		return
	if sim.logistics.accepts(sim, target, 0):
		var carriers = selected_ids.filter(func(id): return sim.entity_by_id(id).get("kind", "") == "worker" and sim.entity_by_id(id).get("cargo", 0) > 0)
		if sim.logistics.order_return(sim, carriers, 0, target["id"], append):
			var others = selected_ids.filter(func(id): return not carriers.has(id))
			if not sim.defense.order_repair(sim, others, target["id"], 0, append):
				sim.order_move(others, point, 0, false, append)
			_play("move")
			return
	var workers = selected_ids.filter(func(id): return sim.entity_by_id(id).get("kind", "") == "worker")
	var tree = _tree_at(point)
	if not workers.is_empty() and not tree.is_empty() and sim.order_gather(workers, tree["deposit_id"], 0, append, tree["index"]):
		sim.order_move(selected_ids.filter(func(id): return not workers.has(id)), point, 0, false, append)
		_play("move")
		return
	for d in sim.deposits:
		if sim.forestry.is_forest(d): continue
		if not workers.is_empty() and point.distance_to(d["pos"]) < 48 and sim.order_gather(workers, d["id"], 0, append):
			sim.order_move(selected_ids.filter(func(id): return not workers.has(id)), point, 0, false, append)
			_play("move")
			return
	sim.order_move(selected_ids, point, 0, false, append)
	_play("move")


func select_workers():
	reset_selection()
	for e in sim.entities:
		if e["team"] == 0 and e["kind"] == "worker":
			selected_ids.append(e["id"])
	selection_changed.emit()


func select_army():
	reset_selection()
	for e in sim.entities:
		if e["team"] == 0 and sim.is_combat_unit(e):
			selected_ids.append(e["id"])
	selection_changed.emit()


func idle_worker_ids():
	var ids = []
	for e in sim.entities:
		if e["hp"] > 0 and e["team"] == 0 and e["kind"] == "worker" and e["order"] == "idle" and not sim.tasks.has_pending(e):
			ids.append(e["id"])
	return ids


func select_idle_worker():
	var ids = idle_worker_ids()
	if ids.is_empty():
		sim.notice.emit("没有空闲工人。")
		return
	var index = ids.find(selected_ids[0]) if selected_ids.size() == 1 else -1
	var id = ids[(index + 1) % ids.size()]
	reset_selection()
	selected_ids = [id]
	camera = sim.entity_by_id(id)["pos"]
	selection_changed.emit()


func _process(delta):
	var retained = selected_ids.filter(func(id): return sim.fog.sees_entity(sim, sim.entity_by_id(id)))
	if retained != selected_ids:
		selected_ids = retained
		selection_changed.emit()
	var direction = Vector2.ZERO
	if not input_blocked:
		if Input.is_physical_key_pressed(KEY_A): direction.x -= 1
		if Input.is_physical_key_pressed(KEY_D): direction.x += 1
		if Input.is_physical_key_pressed(KEY_W): direction.y -= 1
		if Input.is_physical_key_pressed(KEY_S): direction.y += 1
	camera += direction * delta * 500 / zoom
	_clamp_camera()
	queue_redraw()


func _clamp_camera():
	var map = sim.world_size()
	var margin = size / zoom / 2 if sim.terrain_map.map_id == "highlands" else Vector2(180, 160)
	margin = margin.min(map / 2)
	camera = camera.clamp(margin, map - margin)


func _draw():
	if sim == null or font == null:
		return
	draw_rect(Rect2(Vector2.ZERO, size), Color("658269"))
	draw_set_transform(size / 2 - camera * zoom, 0, Vector2.ONE * zoom)
	var map = sim.world_size()
	if sim.terrain_map.map_id == "highlands":
		terrain_renderer.draw(self)
	else:
		draw_rect(Rect2(Vector2.ZERO, map), Color("718e6b"))
		for patch in terrain:
			draw_circle(patch["pos"], patch["radius"], Color(0.43, 0.53, 0.36, 0.16 * patch["shade"]))
		draw_rect(Rect2(774, 0, 100, map.y), Color("a5b69b"))
		draw_rect(Rect2(784, 0, 80, map.y), Color("4d8e9c"))
		draw_rect(Rect2(806, 0, 35, map.y), Color("63a8b1"))
		for y in range(0, int(map.y), 45):
			var offset = sin(sim.elapsed * 0.8 + y) * 6
			draw_line(Vector2(800 + offset, y), Vector2(829 + offset, y + 5), Color("91c4c1"), 2)
		var roads = [PackedVector2Array([Vector2(80, 480), Vector2(350, 480), Vector2(600, 310), Vector2(1060, 310), Vector2(1320, 460), Vector2(1520, 470)]), PackedVector2Array([Vector2(300, 570), Vector2(620, 655), Vector2(1060, 655), Vector2(1380, 570)])]
		for road in roads:
			draw_polyline(road, Color("a4a180"), 29, true)
			draw_polyline(road, Color("b3b395"), 19, true)
		for y in [286, 620]:
			draw_rect(Rect2(770, y, 108, 56), Color("727970"))
			for x in range(772, 879, 12):
				draw_line(Vector2(x, y), Vector2(x, y + 56), Color("b7b9a1"), 8)
			draw_line(Vector2(768, y), Vector2(880, y), Color("465955"), 4)
			draw_line(Vector2(768, y + 56), Vector2(880, y + 56), Color("465955"), 4)
	for d in sim.districts:
		if not sim.fog.knows_district(sim, d):
			continue
		var area = d["area"]
		var color = Color("e7d98d") if d["owner"] == -1 else _team_color(d["owner"], TEAM_SOFT)
		draw_rect(area, Color(color, 0.07))
		_dashed_rect(area, color)
		entity_visuals.draw_building(self, "estate", d["level"], area.get_center() + Vector2(0, 25), Color(1,1,1,0.8))
		if d["id"] == selected_district:
			draw_rect(area.grow(4), Color("fff3b1"), false, 3)
	for worker in sim.entities:
		if worker["order"] == "clear" and sim.fog.sees_point(sim, worker["pos"]):
			var site = sim.land_plot_by_id(worker["target"])
			if not site.is_empty():
				var center = site["area"].get_center()
				draw_rect(sim.frontier.area_at(sim, center), Color(0.4, 0.3, 0.2, 0.6))
				_world_text(center + Vector2(-38, -46), "整地 %.0f%%" % site["progress"], Color("f6edbe"), 13)
	for d in sim.deposits:
		if sim.forestry.is_forest(d): continue
		if not sim.fog.explored_point(sim, d["pos"]) or (d["amount"] <= 0 and not d.get("renewable", false)):
			continue
		if d.get("renewable", false):
			_draw_farmland(d)
		else:
			_sprite("ore" if d["kind"] == "industry" else ("tree" if d["kind"] == "wood" else "farm"), d["pos"], 1.0)
		_world_text(d["pos"] + Vector2(-35, 54 if d.get("renewable", false) else 34), d["name"], Color("f6edbe"), 15)
		if d["id"] == selected_deposit:
			draw_arc(d["pos"], 45, 0, TAU, 40, Color("f5e3a2"), 2)
	var visible_ground = Rect2(to_world(Vector2.ZERO), size / zoom).grow(160)
	for tree in sim.frontier.active_trees(sim):
		if not visible_ground.has_point(tree["pos"]): continue
		_sprite("tree", tree["pos"], tree["scale"])
		var targeted = selected_ids.any(func(id):
			var worker = sim.entity_by_id(id)
			return worker.get("order", "") == "gather" and not worker.get("returning", false) and worker.get("tree_deposit", -1) == tree["deposit_id"] and worker.get("tree_index", -1) == tree["index"])
		if targeted or (tree["deposit_id"] == selected_deposit and tree["index"] == selected_tree):
			draw_arc(tree["pos"], 16, 0, TAU, 24, Color("f5e3a2"), 2)
	_update_fog_texture()
	draw_texture_rect(fog_texture, Rect2(Vector2.ZERO, sim.world_size()), false)
	for known in sim.fog.buildings[0].values():
		if not sim.fog.sees_point(sim, known["pos"]):
			entity_visuals.draw_building(self, known["kind"], known.get("tier", 1), known["pos"], Color(0.6, 0.65, 0.65, 0.65))
			_world_text(known["pos"] + Vector2(-36, 24), "上次侦察", Color("a6b4b2"), 13)
	var sorted = sim.entities.duplicate()
	sorted.sort_custom(func(a, b): return a["pos"].y < b["pos"].y)
	for e in sorted:
		if sim.fog.sees_entity(sim, e):
			_draw_entity(e)
	for d in sim.districts:
		_draw_district_label(d)
	for effect in sim.effects:
		if effect["kind"] == "order" and effect.get("team", 0) != 0:
			continue
		if effect["kind"] in ["shot", "strike", "bombard"] and (not sim.fog.sees_point(sim, effect["pos"]) or not sim.fog.sees_point(sim, effect["end"])):
			continue
		if effect["kind"] == "woodcut":
			if sim.fog.sees_point(sim, effect["pos"]):
				for offset in [-1, 1]:
					draw_line(effect["pos"] + Vector2(offset * 6, -14), effect["pos"] + Vector2(offset * 13, -22), Color("edc78e"), 2)
		elif effect["kind"] == "shot":
			draw_line(effect["pos"] + Vector2(0, -20), effect["end"] + Vector2(0, -20), Color("ffe8a2"), 2.5)
		elif effect["kind"] == "strike":
			draw_arc(effect["end"] + Vector2(0, -20), 12, -1.2, 1.2, 12, Color("fff0c0"), 3)
		elif effect["kind"] == "bombard":
			var fade = clampf(effect["time"] / 0.35, 0, 1)
			var trail = PackedVector2Array()
			for i in range(13):
				var t = i / 12.0
				trail.append(effect["pos"].lerp(effect["end"], t) + Vector2(0, -20 - 160 * t * (1 - t)))
			draw_polyline(trail, Color(0.85, 0.87, 0.8, fade * 0.6), 2, true)
			var impact = effect["end"] + Vector2(0, -20)
			draw_circle(impact, 5, Color(0.7, 0.76, 0.73, fade))
			draw_arc(impact, 8 + (1 - fade) * 20, 0, TAU, 24, Color(0.96, 0.82, 0.55, fade), 2)
		elif effect["kind"] == "text":
			if effect.get("team", 0) != 0:
				continue
			if not sim.fog.sees_point(sim, effect["pos"]):
				continue
			var progress = 1.0 - clampf(float(effect["time"]) / float(effect.get("duration", 1.4)), 0, 1)
			var rise = Vector2(0, -28 - progress * 26)
			_world_text(effect["pos"] + rise + Vector2(-14, 0), str(effect["text"]), Color(effect.get("color", "ffe9a8"), 1.0 - progress), 15)
		else:
			draw_arc(effect["pos"], 12 + (1.0 - effect["time"]) * 18, 0, TAU, 32, Color(0.8, 1.0, 0.85, effect["time"]), 2)
	if placing != "" and placing != "repair" and cursor_over_map:
		var position = to_world(pointer)
		var is_land = placing in ["land", "farm"]
		var reason = sim.development_land_reason(position, selected_ids, 0, placing == "farm") if is_land else sim.construction_reason(placing, position, selected_ids)
		var tint = Color(0.5, 1, 0.7, 0.6) if reason == "" else Color(1, 0.4, 0.4, 0.6)
		if is_land:
			var area = sim.frontier.area_at(sim, position)
			draw_rect(area, Color(tint, 0.18))
			draw_rect(area, tint, false, 3)
			_world_text(area.position + Vector2(4, -10), "开垦种田" if placing == "farm" else "开垦土地", tint, 18)
		else:
			entity_visuals.draw_building(self, placing, sim.development_tier(0), position, tint)
			draw_arc(position, 42, 0, TAU, 40, tint, 2)
	if placing == "repair" and cursor_over_map:
		var target = _entity_at(to_world(pointer))
		var valid = sim.defense.repair_reason(sim, target.get("id", -1)) == ""
		draw_arc(target.get("pos", to_world(pointer)), 48, 0, TAU, 40, Color("8de0bd") if valid else Color("e88f83"), 2)
	if attack_moving and cursor_over_map:
		var position = to_world(pointer)
		draw_arc(position, 20, 0, TAU, 32, Color("f5ad88"), 2)
		draw_line(position - Vector2(28, 0), position + Vector2(28, 0), Color("f5ad88"), 2)
		draw_line(position - Vector2(0, 28), position + Vector2(0, 28), Color("f5ad88"), 2)
	draw_set_transform(Vector2.ZERO)
	if dragging and pointer.distance_to(drag_start) > 8:
		var box = Rect2(drag_start, pointer - drag_start).abs()
		draw_rect(box, Color(0.5, 0.9, 0.9, 0.15))
		draw_rect(box, Color("a2e8e1"), false, 1)
	_draw_minimap()


func _district_label_rect(d):
	if not sim.fog.knows_district(sim, d):
		return Rect2()
	var report = sim.territory.report(sim, d)
	var area = d["area"]
	var visible_area = Rect2(to_world(Vector2.ZERO), size / zoom)
	if not visible_area.intersects(area):
		return Rect2()
	var height = 72 if report["blocked"] and (d["owner"] == 0 or sim.fog.sees_point(sim, area.get_center())) else 46
	var origin = area.position - Vector2(0, height + 3)
	origin.x = clampf(origin.x, visible_area.position.x + 4 / zoom, visible_area.end.x - area.size.x - 4 / zoom)
	origin.y = clampf(origin.y, visible_area.position.y + 4 / zoom, visible_area.end.y - height - 4 / zoom)
	return Rect2(origin, Vector2(area.size.x, height))


func _draw_district_label(d):
	var label_rect = _district_label_rect(d)
	if not label_rect.has_area():
		return
	var report = sim.territory.report(sim, d)
	var area = d["area"]
	var origin = label_rect.position
	draw_rect(label_rect, Color(0.14, 0.19, 0.17, 0.85))
	_world_text(origin + Vector2(7, 19), "%s · %d级" % [d["name"], d["level"]], Color("f8f4dd"), 17)
	var observed = d["owner"] == 0 or sim.fog.sees_point(sim, area.get_center())
	var detail = "%s · 暂无视野" % sim.team_name(d["owner"])
	if observed:
		detail = "%d资金 · 租金%d" % [d["price"], d["rent"]] if d["owner"] == -1 else "%s · 收益%d/%d秒" % [sim.team_name(d["owner"]), report["money"], sim.config["income_interval"]]
	_world_text(origin + Vector2(7, 39), detail, Color("e6e7d3"), 14)
	if report["blocked"] and observed:
		_world_text(origin + Vector2(7, 56), sim.territory.state_text(sim, d), Color("ffe1a1"), 12)
		var bar = Rect2(origin + Vector2(7, 62), Vector2(area.size.x - 14, 5))
		draw_rect(bar, Color("3c4541"))
		bar.size.x *= clampf(d["capture_progress"] / sim.config["territory"]["capture_seconds"], 0, 1)
		draw_rect(bar, _team_color(d["capture_team"], TEAM_SOFT))


func _draw_entity(e):
	var selected = selected_ids.has(e["id"])
	var tint = _team_color(e["team"], TEAM_BRIGHT)
	var unit = sim.is_unit(e)
	var radius = 14 if unit else 45
	if selected:
		draw_arc(e["pos"], radius + 4, 0, TAU, 40, Color("fcf1a5"), 2.5)
		if sim.is_combat_unit(e) and selected_ids.size() == 1:
			draw_arc(e["pos"], sim.config["units"][e["kind"]]["range"], 0, TAU, 80, Color(tint, 0.45), 1.5)
		if e["kind"] == "tower" and e["complete"]:
			draw_arc(e["pos"], sim.tower_range(e["team"]), 0, TAU, 80, Color(tint, 0.45), 1.5)
		if not unit and e["team"] == 0 and e.has("rally"):
			var rally = e["rally"]
			draw_line(e["pos"], rally, Color(0.9, 0.9, 0.65, 0.5), 2)
			draw_arc(rally, 12, 0, TAU, 24, Color("fcf1a5"), 2)
			draw_line(rally, rally + Vector2(0, -42), Color("fcf1a5"), 2)
			draw_polygon(PackedVector2Array([rally + Vector2(0, -42), rally + Vector2(24, -34), rally + Vector2(0, -26)]), PackedColorArray([tint]))
	if e["kind"] == "worker":
		entity_visuals.draw_worker(self, e)
	elif unit:
		draw_circle(e["pos"] + Vector2(0, -8), 12, Color(tint, 0.40))
		_sprite(e["kind"], e["pos"], 1.0)
	else:
		entity_visuals.draw_building(self, e["kind"], sim.building_tier(e), e["pos"], Color(1, 1, 1, 1 if e["complete"] else 0.5))
	if not unit:
		draw_line(e["pos"] + Vector2(30, -35), e["pos"] + Vector2(30, -95), Color("d6dbcf"), 2)
		draw_polygon(PackedVector2Array([e["pos"] + Vector2(30, -94), e["pos"] + Vector2(57, -86), e["pos"] + Vector2(30, -77)]), PackedColorArray([tint]))
		_world_text(e["pos"] + Vector2(-40, 23), sim.config["buildings"][e["kind"]]["name"] if e["complete"] else "施工中 %d%%" % (e["progress"] / sim.config["buildings"][e["kind"]]["duration"] * 100), Color("f5f3e4"), 14)
		if e["kind"] == "hq":
			_world_text(e["pos"] + Vector2(-40, 41), "扩建 %.0f秒" % e["development_remaining"] if e.has("development_remaining") else "%d级" % e.get("tier", 1), Color("f5e5a0"), 13)
	var definition = sim.config["units"].get(e["kind"], sim.config["buildings"].get(e["kind"], {}))
	if selected or e["hp"] < definition["hp"] or not unit:
		var width = 14 if unit else 44
		var bar_y = -57.0 if unit else minf(-48.0, entity_visuals.building_rect(e["kind"], sim.building_tier(e), e["pos"]).position.y - e["pos"].y - 6.0)
		var bar = Rect2(e["pos"] + Vector2(-width / 2.0, bar_y), Vector2(width, 4))
		draw_rect(bar, Color("2e3938"))
		bar.size.x *= maxf(0, e["hp"] / definition["hp"])
		draw_rect(bar, tint)
	if e["order"] == "repair":
		_world_text(e["pos"] + Vector2(-8, -37), "修", Color("8ff0ba"), 13)
	if e["cargo"] > 0 and e["kind"] != "worker":
		draw_rect(Rect2(e["pos"] + Vector2(8, -24), Vector2(8, 9)), Color("e2c867"))
	if selected and e["team"] == 0 and not e["path"].is_empty():
		var line = PackedVector2Array([e["pos"]])
		line.append_array(e["path"])
		draw_polyline(line, Color(0.8, 1, 0.9, 0.3), 1.5, true)


func _team_color(team, palette):
	return palette[clampi(team, 0, palette.size() - 1)]


func _sprite(kind, position, scale_value, tint = Color.WHITE):
	if not textures.has(kind):
		return
	var texture = textures[kind]
	var dimensions = texture.get_size() * scale_value
	draw_texture_rect(texture, Rect2(position - Vector2(dimensions.x / 2, dimensions.y * 0.84), dimensions), false, tint)


func _world_text(position, text, color, font_size):
	draw_string(font, position + Vector2(1, 2), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(0.1, 0.17, 0.13, 0.7))
	draw_string(font, position, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


func _dashed_rect(area, color):
	for x in range(int(area.position.x), int(area.end.x), 18):
		draw_line(Vector2(x, area.position.y), Vector2(minf(x + 10, area.end.x), area.position.y), color, 1.5)
		draw_line(Vector2(x, area.end.y), Vector2(minf(x + 10, area.end.x), area.end.y), color, 1.5)
	for y in range(int(area.position.y), int(area.end.y), 18):
		draw_line(Vector2(area.position.x, y), Vector2(area.position.x, minf(y + 10, area.end.y)), color, 1.5)
		draw_line(Vector2(area.end.x, y), Vector2(area.end.x, minf(y + 10, area.end.y)), color, 1.5)


func _draw_minimap():
	var area = _minimap_rect()
	var map = sim.world_size()
	draw_rect(area.grow(4), Color("293b36"))
	if sim.terrain_map.map_id == "highlands":
		terrain_renderer.draw_minimap(self, area)
	else:
		draw_rect(area, Color("779574"))
		draw_rect(Rect2(area.position + Vector2(784.0 / map.x * area.size.x, 0), Vector2(80.0 / map.x * area.size.x, area.size.y)), Color("65b3c0"))
	_update_fog_texture()
	draw_texture_rect(fog_texture, area, false)
	for d in sim.districts:
		if not sim.fog.knows_district(sim, d):
			continue
		var district_rect = Rect2(area.position + d["area"].position / map * area.size, d["area"].size / map * area.size)
		var tint = Color("e7d98d") if d["owner"] == -1 else _team_color(d["owner"], TEAM_SOFT)
		draw_rect(district_rect, Color(tint, 0.35))
		draw_rect(district_rect, tint, false, 1)
	for e in sim.entities:
		if not sim.fog.sees_entity(sim, e):
			continue
		var p = area.position + e["pos"] / map * area.size
		draw_circle(p, 2 if sim.is_unit(e) else 4, _team_color(e["team"], TEAM_MINI))
	for team in range(1, sim.team_count):
		var report = sim.enemy_base_intel(team)
		if report["state"] == "defeated": continue
		var point = area.position + report["pos"] / map * area.size
		var tint = _team_color(team, TEAM_MINI)
		if report["state"] == "unknown":
			_world_text(point + Vector2(-3, 4), "?", Color(tint, 0.7), 12)
		else:
			draw_rect(Rect2(point - Vector2(4, 3), Vector2(8, 7)), tint, report.get("visible", false), -1 if report.get("visible", false) else 1.4)
			draw_polyline(PackedVector2Array([point+Vector2(-5,-3),point+Vector2(0,-7),point+Vector2(5,-3)]), tint, 1.5, true)
	var viewport = Rect2(camera - size / zoom / 2, size / zoom).intersection(Rect2(Vector2.ZERO, map))
	draw_rect(Rect2(area.position + viewport.position / map * area.size, viewport.size / map * area.size), Color("f5f1ce"), false, 1)


func _update_fog_texture():
	if fog_revision == sim.fog.revision:
		return
	var bitmap = Image.create(sim.fog.GRID.x, sim.fog.GRID.y, false, Image.FORMAT_RGBA8)
	for y in range(sim.fog.GRID.y):
		for x in range(sim.fog.GRID.x):
			var index = y * sim.fog.GRID.x + x
			bitmap.set_pixel(x, y, Color(0.07, 0.09, 0.09, 0 if sim.fog.visible[0][index] else (0.62 if sim.fog.explored[0][index] else 1.0)))
	if fog_texture == null or fog_texture.get_width() != bitmap.get_width() or fog_texture.get_height() != bitmap.get_height():
		fog_texture = ImageTexture.create_from_image(bitmap)
	else:
		fog_texture.update(bitmap)
	fog_revision = sim.fog.revision


func _draw_farmland(d):
	var center = d["pos"]
	var phase = d.get("phase", "harvest")
	draw_rect(Rect2(center - Vector2(44, 40), Vector2(88, 80)), Color("685037"))
	var color = Color("dac36d") if phase == "harvest" else Color("8eb56a")
	for row in range(6):
		var y = center.y - 32 + row * 12
		draw_line(Vector2(center.x - 38, y), Vector2(center.x + 38, y), Color("493c2d"), 3)
		if phase != "sowing":
			for col in range(6):
				var stem = Vector2(center.x - 32 + col * 12, y)
				var height = 9.0 if phase == "harvest" else 3.0 + 5.0 * clampf(float(d.get("phase_progress", 0.0)) / float(sim.config["agriculture"]["grow_seconds"]), 0, 1)
				draw_line(stem, stem - Vector2(0, height), color, 2)
	draw_rect(Rect2(center - Vector2(44, 40), Vector2(88, 80)), Color("b6a57a"), false, 1)
	if d.get("owner", -1) == 0 or sim.fog.sees_point(sim, center):
		_world_text(center + Vector2(-44, -47), sim.frontier.farm_status(sim, d), Color("f6edbe"), 12)

func focus_enemy_base():
	var active = range(1, sim.team_count).filter(func(team): return not sim.eliminated[team])
	if active.is_empty(): return {}
	var index = active.find(focused_enemy_team)
	focused_enemy_team = active[(index + 1) % active.size()]
	var report = sim.enemy_base_intel(focused_enemy_team)
	camera = report["pos"]
	_clamp_camera()
	return report
