extends SceneTree
const Simulation = preload("res://scripts/rts/simulation.gd")
const POINT = Vector2(640, 480)
var sim
var failures = []
var checks = 0

func _initialize():
	call_deferred("_run")

func _run():
	sim = Simulation.new()
	root.add_child(sim)
	sim.set_process(false)
	_test_claim_and_guards()
	_test_cycle_and_save()
	_test_cargo_and_building()
	for message in failures:
		push_error(message)
	print("RTS agriculture: %d checks, %d failures" % [checks, failures.size()])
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
	sim.next_event_in = 99999
	sim.order_move([4], POINT)
	_advance(8)
	sim.fog.refresh(sim)

func _plot():
	return sim.land_plot_by_id(sim.frontier_plot_at(POINT))

func _field():
	return sim.deposit_by_id(_plot().get("deposit_id", -1))

func _until_phase(phase, seconds):
	for i in range(int(seconds * 10)):
		if _field().get("phase", "") == phase:
			return true
		sim.step(0.1)
	return false

func _test_claim_and_guards():
	_fresh()
	var money = sim.resources[0].duplicate()
	var count = sim.land_plots.size()
	_check(sim.order_develop_land([4], POINT, 0, false), "free ground order rejected")
	_check(sim.order_develop_land([4, 5], POINT, 0, false), "second worker cannot join clearing")
	_check(sim.land_plots.size() == count + 1, "duplicate plot created by repeated command")
	sim.order_stop([5])
	_advance(25)
	_check(_plot().get("cleared", false) and _plot().get("owner", -1) == 0, "free ground did not become national land")
	_check(_field().is_empty(), "land-only command forced a farm")
	_check(sim.resources[0]["wood"] == money["wood"], "clearing consumed undocumented wood")
	for point in [Vector2(5, 5), Vector2(824, 480), Vector2(1330, 460), Vector2(200, 335), Vector2(420, 635), Vector2(600, 300)]:
		var worker = sim.entity_by_id(4)
		worker["pos"] = point
		sim.fog.refresh(sim)
		var before = sim.land_plots.size()
		_check(not sim.order_develop_land([4], point, 0, true), "invalid land accepted at %s" % point)
		_check(sim.land_plots.size() == before, "invalid command mutated land")
	worker_to(POINT)
	_check(sim.order_clear_land([4], _plot()["id"]), "cleared ground cannot be cultivated")
	_advance(21)
	_check(not _field().is_empty(), "cultivated ground did not become a farm")

func worker_to(point):
	sim.order_stop([4])
	sim.entity_by_id(4)["pos"] = point
	sim.fog.refresh(sim)

func _test_cycle_and_save():
	_fresh()
	sim.order_develop_land([4], POINT, 0, true)
	_check(_until_phase("sowing", 30), "new farm did not start sowing")
	if _field().is_empty():
		return
	sim.order_stop([4])
	var progress = _field()["phase_progress"]
	_advance(3)
	_check(_field()["phase"] == "sowing" and _field()["phase_progress"] == progress, "unattended field sowed itself")
	_check(sim.order_gather([4], _field()["id"]), "empty growing field refused assigned farmer")
	_check(_until_phase("growing", 12), "farmer did not finish sowing")
	sim.order_stop([4])
	_advance(2)
	progress = _field()["phase_progress"]
	_check(progress >= 2, "crops failed to grow without a present farmer")
	sim.paused = true
	_advance(3)
	_check(_field()["phase_progress"] == progress, "paused crops kept growing")
	_check(sim.save_game(), "crop save failed")
	sim.new_game(14, "practice")
	_check(sim.load_game(), "crop load failed")
	_check(sim.paused and _field().get("phase", "") == "growing" and _field().get("phase_progress", -1) == progress, "crop state or paused load was lost")
	sim.paused = false
	_check(_until_phase("harvest", 15), "restored crop failed to mature")
	_check(_field()["amount"] == 120, "season harvest yield incorrect")
	sim.order_gather([4], _field()["id"])
	var before_food = sim.resources[0]["food"]
	var deliveries = sim.entity_by_id(4).get("deliveries", 0)
	_advance(18)
	_check(sim.resources[0]["food"] > before_food and sim.entity_by_id(4).get("deliveries", 0) > deliveries, "farmer failed to transport food to HQ")
	_check(_until_phase("sowing", 180), "harvested farm did not start reseeding")
	sim.order_stop([4])
	progress = _field()["phase_progress"]
	_advance(2)
	_check(_field()["phase"] == "sowing" and _field()["phase_progress"] == progress, "reseed continued after stopping farmer")

func _test_cargo_and_building():
	_fresh()
	var worker = sim.entity_by_id(4)
	worker["cargo"] = 17
	worker["cargo_kind"] = "wood"
	var before_wood = sim.resources[0]["wood"]
	sim.order_develop_land([4], POINT, 0, false)
	_check(worker["cargo"] == 17 and worker["returning"], "land command discarded carried wood")
	_advance(60)
	_check(sim.resources[0]["wood"] == before_wood + 17 and worker["cargo"] == 0, "cargo was lost or duplicated during development")
	_check(_plot().get("cleared", false), "worker did not resume clearing after delivery")
	worker_to(Vector2(540, 480))
	_check(sim.construction_reason("tower", POINT, [4]) == "", "newly claimed land rejects building")
	var id = sim.place_building("tower", POINT, [4])
	_check(id > 0, "claimed national land could not host construction")
	_advance(25)
	_check(sim.entity_by_id(id).get("complete", false), "worker failed to build on newly claimed land")
	_check(not sim.order_develop_land([4], POINT, 0, true), "farm overlapped an existing building")
	var rect = Rect2(400, 430, 200, 100)
	sim.land_plots.append({"id": 9999, "name": "连接地", "area": Rect2(496, 400, 64, 160), "owner": 0, "cleared": true, "terrain": "wild", "deposit_id": -1, "progress": 0})
	_check(sim.frontier.owns_footprint(sim, rect, 0), "continuous national territory could not span adjacent claims")
	sim.land_plots[-1]["area"] = Rect2(500, 400, 48, 160)
	_check(sim.frontier.owns_footprint(sim, rect, 0), "ordinary ground still requires a national claim")