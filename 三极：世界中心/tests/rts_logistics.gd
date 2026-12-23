extends SceneTree

const Simulation = preload("res://scripts/rts/simulation.gd")
var sim
var failures = []
var checks = 0

func _initialize():
	call_deferred("_run")

func _run():
	sim = Simulation.new()
	root.add_child(sim)
	sim.set_process(false)
	_test_delivery_and_filter()
	_test_reachable_routes()
	_test_loss_and_wait()
	_test_orders_and_save()
	_test_clearing_and_construction()
	_test_busy_warehouse()
	_test_ai_warehouse()
	for message in failures:
		push_error(message)
	print("RTS logistics: %d checks, %d failures" % [checks, failures.size()])
	quit(0 if failures.is_empty() else 1)

func _check(condition, message):
	checks += 1
	if not condition:
		failures.append(message)
	return condition

func _advance(seconds):
	for i in range(ceili(seconds * 10)):
		sim.step(0.1)

func _fresh():
	sim.new_game(14, "practice")
	sim.entities = sim.entities.filter(func(e): return not sim.is_unit(e) or e["id"] == 4)
	sim.next_event_in = 99999
	sim.income_clock = -10000
	var worker = sim.entity_by_id(4)
	worker["pos"] = Vector2(680, 480)
	sim.rebuild_navigation()
	sim.fog.refresh(sim)
	return worker

func _warehouse(point, team = 0, complete = true):
	var result = sim._add_entity("warehouse", team, point, complete)
	sim.rebuild_navigation()
	sim.fog.refresh(sim)
	return result

func _carry(worker, kind = "wood", amount = 13):
	worker["cargo"] = amount
	worker["cargo_kind"] = kind

func _until_unloaded(worker, limit = 30):
	for i in range(limit * 10):
		if worker["cargo"] == 0:
			return true
		sim.step(0.1)
	return false

func _test_delivery_and_filter():
	for kind in ["wood", "food", "industry"]:
		var worker = _fresh()
		var store = _warehouse(Vector2(520, 480))
		var before = sim.resources[0][kind]
		_carry(worker, kind)
		_check(sim.order_gather([4], 201), "gather with cargo rejected")
		_check(worker.get("dropoff_id") == store["id"], "did not select nearby warehouse for " + kind)
		_check(sim.resources[0][kind] == before, "cargo remotely credited when command issued")
		_check(_until_unloaded(worker), "worker could not deliver " + kind)
		_check(sim.resources[0][kind] == before + 13 and worker.get("deliveries") == 1, "delivery did not conserve " + kind)
		_check(store.get("received_batches") == 1 and sim._near_building(worker["pos"], store), "warehouse credited before arrival")
		_check(worker["order"] == "gather" and worker["target"] == 201, "delivery replaced work target")
	var worker = _fresh()
	_warehouse(Vector2(560, 400), 1)
	_warehouse(Vector2(560, 580), 0, false)
	var dead = _warehouse(Vector2(600, 720))
	dead["hp"] = 0
	_check(sim.logistics.find_route(sim, worker).get("id") == sim._hq(0)["id"], "enemy, incomplete or dead warehouse accepted cargo")
	_check(not sim.logistics.order_return(sim, [4], 0, dead["id"]), "dead manual drop-off accepted")

func _test_reachable_routes():
	var worker = _fresh()
	worker["pos"] = Vector2(744, 1000)
	_warehouse(Vector2(920, 1000))
	var route = sim.logistics.find_route(sim, worker)
	_check(route.get("id") == sim._hq(0)["id"], "straight-line nearest warehouse ignored river detour")
	worker = _fresh()
	var enclosed = _warehouse(Vector2(600, 650))
	for y in range(32, 50):
		for x in range(29, 46):
			if x in [29, 30, 44, 45] or y in [32, 33, 48, 49]:
				sim.navigation.set_point_solid(Vector2i(x, y))
	sim.navigation_revision += 1
	route = sim.logistics.find_route(sim, worker)
	_check(route.get("id") == sim._hq(0)["id"] and route.get("id") != enclosed["id"], "unreachable warehouse trapped delivery")

func _test_loss_and_wait():
	var worker = _fresh()
	var store = _warehouse(Vector2(520, 480))
	var before = sim.resources[0]["wood"]
	_carry(worker)
	sim.logistics.order_return(sim, [4])
	_advance(0.2)
	store["hp"] = 0
	_advance(0.1)
	_check(worker["cargo"] == 13 and sim.resources[0]["wood"] == before, "warehouse destruction erased or remotely deposited cargo")
	_check(worker.get("dropoff_id") == sim._hq(0)["id"], "destroyed warehouse did not reroute")
	_check(_until_unloaded(worker), "fallback HQ delivery failed")
	_advance(2)
	_check(sim.resources[0]["wood"] == before + 13 and worker.get("deliveries") == 1, "reroute double credited cargo")
	worker = _fresh()
	store = _warehouse(Vector2(520, 480), 0, false)
	sim._hq(0)["complete"] = false
	before = sim.resources[0]["wood"]
	var position = worker["pos"]
	_carry(worker)
	sim.logistics.order_return(sim, [4])
	_advance(2.2)
	_check(worker["cargo"] == 13 and worker["pos"] == position and worker.get("dropoff_waiting"), "no-store wait lost cargo or continued stale path")
	_check(sim.resources[0]["wood"] == before, "no-store wait altered inventory")
	store["complete"] = true
	_check(_until_unloaded(worker), "newly finished store did not recover waiting delivery")
	_check(sim.resources[0]["wood"] == before + 13, "recovered delivery failed conservation")

func _test_orders_and_save():
	var worker = _fresh()
	var store = _warehouse(Vector2(520, 480))
	sim.order_gather([4], 201)
	_carry(worker, "wood", 17)
	var before = sim.resources[0]["wood"]
	sim.logistics.order_return(sim, [4])
	sim.logistics.order_return(sim, [4])
	_check(worker.get("return_order") == "gather" and worker.get("return_target") == 201, "repeat manual delivery overwrote resume task")
	var snapshot = sim.entities.duplicate(true)
	sim.paused = true
	_advance(5)
	_check(sim.entities == snapshot and sim.resources[0]["wood"] == before, "paused delivery changed cargo or movement")
	_check(not sim.logistics.order_return(sim, [4]), "paused delivery command accepted")
	worker["dropoff_id"] = 999999
	_check(sim.save_game() and sim.load_game(), "transport save/load failed")
	worker = sim.entity_by_id(4)
	_check(sim.paused and worker["cargo"] == 17 and worker.get("return_target") == 201, "save lost cargo or resume task")
	sim.paused = false
	_check(_until_unloaded(worker), "loaded stale drop-off did not recover")
	_check(sim.resources[0]["wood"] == before + 17 and worker["order"] == "gather" and worker["target"] == 201, "loaded delivery duplicated cargo or failed to resume")
	worker = _fresh()
	store = _warehouse(Vector2(520, 480))
	_carry(worker)
	worker["order"] = "gather"
	worker["target"] = 201
	worker["returning"] = true
	_check(sim.save_game() and sim.load_game(), "legacy cargo state without drop-off fields failed to load")
	worker = sim.entity_by_id(4)
	sim.paused = false
	_check(_until_unloaded(worker), "legacy cargo state failed to choose a store")
	worker = _fresh()
	store = _warehouse(Vector2(520, 480))
	_carry(worker)
	sim.logistics.order_return(sim, [4])
	sim.order_stop([4])
	_advance(2)
	_check(worker["cargo"] == 13 and worker["order"] == "idle", "stop did not preserve cargo and cancel transport")
	sim.logistics.order_return(sim, [4])
	sim.order_gather([4], 202)
	_check(worker["cargo_kind"] == "wood", "new food order changed existing wood cargo")
	_check(_until_unloaded(worker) and worker["order"] == "gather" and worker["target"] == 202, "last work command was overwritten after delivery")

func _test_clearing_and_construction():
	var worker = _fresh()
	var store = _warehouse(Vector2(432, 480))
	_carry(worker, "wood", 17)
	var before = sim.resources[0]["wood"]
	_check(sim.order_develop_land([4], Vector2(640, 480), 0, false), "carrying worker cannot clear")
	_check(worker.get("dropoff_id") == store["id"], "clearing still hard-codes headquarters")
	_check(_until_unloaded(worker) and sim.resources[0]["wood"] == before + 17, "clearing delivery lost cargo")
	_advance(27)
	var plot = sim.land_plot_by_id(sim.frontier_plot_at(Vector2(640, 480)))
	_check(plot.get("owner") == 0 and plot.get("cleared"), "clearing did not resume after warehouse delivery")
	worker = _fresh()
	worker["pos"] = Vector2(250, 560)
	sim.fog.refresh(sim)
	sim.resources[0]["wood"] = 0
	var money = sim.resources[0]["money"]
	_check(sim.construction_reason("warehouse", Vector2(432, 528), [4]).contains("木材还缺60"), "warehouse lacks exact resource shortage")
	_check(sim.place_building("warehouse", Vector2(432, 528), [4]) == -1 and sim.resources[0]["money"] == money, "invalid warehouse charged money")
	sim.resources[0]["wood"] = 200
	sim.order_gather([4], 201)
	_carry(worker, "wood", 9)
	var id = sim.place_building("warehouse", Vector2(432, 528), [4])
	_check(id >= 0, "legal warehouse construction rejected")
	_check(sim.resources[0]["money"] == money - 80 and sim.resources[0]["wood"] == 140, "warehouse charged wrong cost")
	sim.logistics.order_return(sim, [4])
	_check(worker.get("return_order") == "build", "manual delivery lost construction continuation")
	_advance(25)
	store = sim.entity_by_id(id)
	_check(store.get("complete", false), "workers did not finish warehouse")
	_check(worker["order"] == "gather" and worker["target"] == 201, "warehouse builder did not resume original resource")
	_check(sim.resources[0]["wood"] == 149, "carried wood during construction disappeared")

func _test_busy_warehouse():
	_fresh()
	sim.entities = sim.entities.filter(func(e): return not sim.is_unit(e))
	var store = _warehouse(Vector2(520, 720))
	sim.deposits.append({"id": 999, "kind": "wood", "pos": Vector2(680, 720), "amount": 2000})
	var workers = []
	for i in range(8):
		var e = sim._add_entity("worker", 0, Vector2(610 + (i % 4) * 24, 830 + int(i / 4) * 24))
		workers.append(e["id"])
	# Hand-placed fixtures obey the same new/load terrain normalization as players.
	sim.traffic.restore_standing_positions(sim)
	sim.fog.refresh(sim)
	sim.order_gather(workers, 999)
	_advance(70)
	var productive = workers.filter(func(id): return sim.entity_by_id(id).get("deliveries", 0) > 0).size()
	_check(productive == 8 and store.get("received_batches", 0) >= 8, "warehouse congestion starved one or more of eight workers")
	print("Warehouse traffic: %d/8 workers delivered" % productive)

func _test_ai_warehouse():
	_fresh()
	sim.land_plots = [{"id": 888, "name": "AI logistics test", "area": Rect2(1500, 400, 400, 400), "terrain": "wild", "owner": 1, "cleared": true, "progress": 0.0, "deposit_id": -1}]
	sim.deposits.append({"id": 999, "kind": "industry", "pos": Vector2(1680, 560), "amount": 2000})
	var worker = sim._add_entity("worker", 1, Vector2(1640, 560))
	sim.fog.refresh(sim)
	sim.order_gather([worker["id"]], 999, 1)
	sim.elapsed = 240
	sim.resources[1] = {"money": 1000, "wood": 200, "food": 200, "industry": 200}
	sim.logistics.ai_step(sim, 1)
	var stores = sim.entities.filter(func(e): return e["kind"] == "warehouse" and e["team"] == 1)
	_check(stores.size() == 1, "AI did not build a remote resource warehouse")
	_check(sim.resources[1]["money"] == 920 and sim.resources[1]["wood"] == 140, "AI warehouse was free or charged twice")
	_advance(35)
	_check(stores.size() == 1 and stores[0]["complete"] and worker["order"] == "gather" and worker.get("deliveries", 0) > 0, "AI warehouse did not complete and restore production")
	sim.logistics.ai_step(sim, 1)
	_check(sim.entities.filter(func(e): return e["kind"] == "warehouse" and e["team"] == 1).size() == 1, "AI built duplicate warehouses")
