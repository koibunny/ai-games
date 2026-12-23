extends SceneTree
# Exercise real forest layouts through the same mouse input as a player.
var ui
var sim
var checks = 0
var failures = []
func _initialize(): call_deferred("_run")
func _check(ok, message):
 checks += 1
 if not ok: failures.append(message)
func _fresh(map_id):
 sim.new_game(14, "practice", "novia", 1, "", map_id)
 sim.next_event_in = 999999
 ui.restart_dialog.hide()
 ui.world.input_blocked = false
 ui.world.reset_selection()
func _click(point, button = MOUSE_BUTTON_RIGHT, append = false):
 var event = InputEventMouseButton.new()
 event.position = ui.world.to_screen(point)
 event.button_index = button
 event.pressed = true
 event.shift_pressed = append
 ui.world._gui_input(event)
 event.pressed = false
 ui.world._gui_input(event)
func _advance(seconds, delta = 0.1):
 for i in range(ceili(seconds / delta)): sim.step(delta)
func _run():
 ui = load("res://scenes/rts/World.tscn").instantiate()
 root.add_child(ui)
 sim = ui.sim
 sim.set_process(false)
 for i in range(10): await process_frame
 for dimensions in [Vector2i(1280,720),Vector2i(1024,768)]:
  root.content_scale_size = Vector2i.ZERO
  root.size = dimensions
  for i in range(3): await process_frame
  _test_crown()
 for sample in [["classic",308,20,0.1],["classic",308,3,0.1],["highlands",303,21,0.1],["highlands",301,21,0.1],["highlands",303,21,1.0/60.0]]:
  _test_real_tree(sample)
 _test_saved_stall()
 _test_group_queue()
 for player in ui.audio.players: player.stop()
 for message in failures: push_error(message)
 print("RTS logging regression: %d checks, %d failures" % [checks,failures.size()])
 quit(0 if failures.is_empty() else 1)
func _test_crown():
 _fresh("highlands")
 var tree = sim.forestry.tree_by_index(sim.deposit_by_id(304),4)
 var point = tree["pos"] + Vector2(0,-25)*tree["scale"]
 _check(not sim.fog.explored_point(sim,tree["pos"]) and sim.fog.explored_point(sim,point), "crown fixture no longer straddles fog")
 ui.world.camera = point
 ui.world.zoom = 0.8
 _click(point,MOUSE_BUTTON_LEFT)
 _check(ui.world.selected_deposit == 304, "visible crown cannot be selected at %s" % root.size)
 ui.world.selected_ids = [4]
 _click(point)
 var w = sim.entity_by_id(4)
 _check(w["order"] == "gather" and w["target"] == 304, "visible crown right-click became movement")
 var wood = sim.resources[0]["wood"]
 _advance(75)
 _check(sim.resources[0]["wood"] > wood, "visible crown order never delivered wood")
 var hidden = sim.deposit_by_id(314)["trees"][0]
 var prior = w["target"]
 _check(ui.world._tree_at(hidden["pos"]).is_empty(), "unexplored forest leaked through fog")
 _check(not sim.order_gather([4],314,0,false,hidden["index"]) and w["target"] == prior, "unexplored tree accepted a gathering order")
func _test_real_tree(sample):
 _fresh(sample[0])
 # These forests are explored in this fixture, as after scouting in a real match.
 sim.fog.explored[0].fill(1)
 var tree = sim.forestry.tree_by_index(sim.deposit_by_id(sample[1]),sample[2])
 var point = tree["pos"] - Vector2(0,25)*tree["scale"]
 ui.world.camera = point
 ui.world.selected_ids = [4]
 var hit = ui.world._tree_at(point)
 _click(point)
 var w = sim.entity_by_id(4)
 var wood = sim.resources[0]["wood"]
 _check(w["order"] == "gather" and w["target"] == hit.get("deposit_id",-1), "real tree command failed: %s" % [sample])
 var original = hit.get("amount",0)
 _advance(100,sample[3])
 _check(hit.get("amount",0) < original, "clicked tree never harvested: %s" % [sample])
 _check(sim.resources[0]["wood"] > wood and w.get("deliveries",0) >= 2, "real lumberjack stalled before repeated delivery: %s pos=%s goal=%s" % [sample,w["pos"],w.get("tree_goal")])
 _check(sim.traffic.can_stand(sim,w["pos"]), "lumberjack walked into a solid trunk")
func _test_saved_stall():
 _fresh("classic")
 sim.fog.explored[0].fill(1)
 var d = sim.deposit_by_id(308)
 sim.order_gather([4],308,0,false,20)
 _advance(1)
 var w = sim.entity_by_id(4)
 # A genuine reachable work slot from the reported deadlock, as saved by 0.4.0.
 w["pos"] = Vector2(123.5549,443.5549)
 w["tree_index"] = 20
 w["tree_deposit"] = 308
 w["tree_goal"] = Vector2(120,440)
 w["nav_goal"] = w["tree_goal"]
 w["tree_revision"] = sim.navigation_revision
 w["path"] = PackedVector2Array([w["tree_goal"]])
 w["cargo"] = 0
 w["returning"] = false
 w["harvest"] = 0.0
 var tree = sim.forestry.tree_by_index(d,20)
 var original = tree["amount"]
 _check(w["pos"].distance_to(w["tree_goal"]) < 6 and w["pos"].distance_to(tree["pos"]) > sim.forestry.REACH, "saved deadlock fixture is invalid")
 _check(sim.save_game() and sim.load_game(), "stalled worker save/load failed")
 sim.paused = false
 var wood = sim.resources[0]["wood"]
 _advance(50)
 _check(sim.resources[0]["wood"] > wood and sim.forestry.tree_by_index(sim.deposit_by_id(308),20)["amount"] < original, "saved stalled worker did not resume without reissuing command")
func _test_group_queue():
 _fresh("highlands")
 sim.fog.explored[0].fill(1)
 var ids = sim.entities.filter(func(e): return e["kind"] == "worker" and e["team"] == 0).map(func(e): return e["id"])
 var tree = sim.forestry.tree_by_index(sim.deposit_by_id(301),21)
 ui.world.selected_ids = ids
 ui.world.camera = tree["pos"]
 var wood = sim.resources[0]["wood"]
 _click(tree["pos"]-Vector2(0,25)*tree["scale"])
 var destination = sim._hq(0)["pos"] + Vector2(0,160)
 sim.order_move(ids,destination,0,false,true)
 _advance(100)
 _check(sim.resources[0]["wood"] > wood, "group logging delivered no timber")
 _check(ids.all(func(id): return sim.entity_by_id(id).get("deliveries",0) > 0), "one worker in group never delivered timber")
 _check(ids.all(func(id): return sim.entity_by_id(id)["order"] == "idle" and not sim.tasks.has_pending(sim.entity_by_id(id)) and sim.entity_by_id(id)["pos"].distance_to(destination) < 100), "logging did not finish the batch and execute queued movement")