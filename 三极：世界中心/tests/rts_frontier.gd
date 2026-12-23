extends SceneTree

const Simulation = preload("res://scripts/rts/simulation.gd")
var sim
var failures = []


func _initialize():
	call_deferred("_run")


func _run():
	sim = Simulation.new()
	root.add_child(sim)
	sim.set_process(false)
	sim.ai_personality_locked = "balanced"
	_test_world_and_wood()
	_test_clear_and_farm()
	_test_dynamic_market()
	_test_legacy_save()
	_test_ai_forestry()
	if failures.is_empty():
		print("RTS frontier passed: expanded map, forestry, worker land clearing, owned farmland, renewable harvest, dynamic supply/demand prices and resource reasons.")
		quit(0)
	else:
		for message in failures:
			push_error(message)
		quit(1)


func _advance(seconds):
	for i in range(int(seconds * 10)):
		sim.step(0.1)


func _check(condition, message):
	if not condition:
		failures.append(message)


func _test_world_and_wood():
	sim.new_game()
	_check(sim.world_size().x >= 2000 and sim.world_size().y >= 1200, "world was not expanded")
	_check(sim.navigation.is_in_boundsv(sim._walkable_cell(Vector2(1900, 1100))), "expanded navigation has no frontier cells")
	var before = int(sim.resources[0].get("wood", 0))
	sim.order_gather([4], 301)
	_advance(20)
	_check(int(sim.resources[0].get("wood", 0)) > before, "worker did not harvest wood from forest")
	_check(sim.entity_by_id(4)["cargo_kind"] == "wood" or sim.entity_by_id(4).get("deliveries", 0) > 0, "wood gathering state missing")


func _test_clear_and_farm():
	sim.new_game()
	var plot = sim.land_plot_by_id(0)
	var forest = sim.deposit_by_id(plot["forest_id"])
	forest["amount"] = 24
	var wood_before = sim.resources[0]["wood"]
	_check(sim.clear_land_reason(0, [4]) == "", "visible forest plot could not be cleared")
	_check(sim.order_clear_land([4], 0), "worker clear order rejected")
	_check(sim.entity_by_id(4)["order"] == "gather", "forest clearing bypassed actual logging")
	_advance(40)
	plot = sim.land_plot_by_id(0)
	_check(plot["owner"] == 0 and plot["cleared"], "clearing did not claim national land")
	_check(sim.resources[0]["wood"] == wood_before + 24 and plot["deposit_id"] == -1, "logging lost cargo or forced a farm onto building land")
	sim.entity_by_id(4)["pos"] = Vector2(340, 155)
	sim.fog.refresh(sim)
	_check(sim.construction_reason("tower", forest["pos"], [4]) == "", "exhausted forest still blocks building on cleared ground")
	_check(sim.order_clear_land([4, 5], 0), "cleared forest could not be cultivated")
	_advance(25)
	var farm = sim.deposit_by_id(plot["deposit_id"])
	_check(not farm.is_empty() and farm["kind"] == "food" and farm.get("renewable", false), "cleared plot did not become renewable farmland")
	var before = int(sim.resources[0]["food"])
	_advance(25)
	_check(int(sim.resources[0]["food"]) > before, "farmer did not harvest renewable farmland")
	sim.entity_by_id(4)["pos"] = Vector2(200, 160)
	sim.fog.refresh(sim)
	var building_id = sim.place_building("barracks", Vector2(110, 120), [6])
	_check(building_id > 0, "cleared national land rejected building placement: %s" % sim.construction_reason("barracks", Vector2(110, 120), [6]))
	_check(sim.save_game() and sim.load_game(), "frontier save/load failed")
	_check(sim.land_plot_by_id(0)["cleared"] and sim.land_plot_by_id(0)["owner"] == 0, "frontier ownership was lost after load")
	sim.paused = false
	_check(not sim.order_gather([11], farm["id"], 1), "foreign worker could harvest owned farmland")
	sim.new_game()
	plot = sim.land_plot_by_id(1)
	sim.entity_by_id(4)["pos"] = plot["area"].get_center()
	sim.fog.refresh(sim)
	_check(sim.order_clear_land([4], 1), "wild land clear order rejected")
	_advance(24)
	_check(plot["owner"] == 0 and plot["deposit_id"] >= 0, "wild land never became owned farmland")


func _test_dynamic_market():
	sim.new_game()
	var market = sim._add_entity("market", 0, Vector2(560, 300))
	var base = sim.market_offer("sell_food")["get"]["money"]
	var buy_base = sim.market_offer("buy_food")["give"]["money"]
	sim.resources[0]["food"] = 900
	sim.resources[1]["food"] = 900
	sim._refresh_market_prices(false)
	var oversupply = sim.market_offer("sell_food")["get"]["money"]
	var cheap_buy = sim.market_offer("buy_food")["give"]["money"]
	sim.resources[0]["food"] = 2
	sim.resources[1]["food"] = 2
	sim._refresh_market_prices(false)
	var scarcity = sim.market_offer("sell_food")["get"]["money"]
	_check(oversupply < base and scarcity > oversupply, "market price did not react to national supply")
	_check(cheap_buy < buy_base and sim.market_offer("buy_food")["give"]["money"] > buy_base, "buy-side scarcity direction is inverted")
	_check(sim.market_prices["sell_food"] == sim.market_prices["buy_food"], "buy and sell prices have different market multipliers")
	var money = sim.resources[0]["money"]
	var cost = sim.market_offer("buy_food")["give"]["money"]
	_check(sim.trade("buy_food") and sim.resources[0]["money"] == money - cost and sim.resources[0]["food"] == 42, "purchase did not charge its live quote")
	sim.resources[0]["food"] = 50
	money = sim.resources[0]["money"]
	_check(sim.trade("sell_food") and sim.resources[0]["money"] == money + scarcity, "sale did not pay its live quote")
	sim.resources[0]["wood"] = 0
	_check(sim.trade_reason("sell_wood", 0).contains("木材"), "shortage reason did not identify wood")
	_check(market["complete"], "market fixture was not complete")
	_check(sim.save_game() and sim.load_game(), "market save/load failed")
	_check(sim.market_prices.has("sell_food") and sim.market_offer("sell_food")["get"]["money"] == scarcity, "market prices were not restored")
	sim.paused = false
	sim.resources[0]["food"] = 150
	sim.resources[1]["food"] = 150
	var quotes = {}
	for i in range(10):
		sim.elapsed = i * 30.0
		sim._refresh_market_prices(false)
		quotes[sim.market_prices["sell_food"]] = true
	_check(quotes.size() > 1, "constant inventories never receive random fluctuations")
	sim.new_game()
	sim.resources[0]["food"] = 2000
	sim.market_clock = 29.8
	sim.paused = true
	sim.step(1.0)
	_check(sim.market_clock == 29.8 and sim.market_prices["sell_food"] == 1.0, "paused market changed quotes")
	sim.paused = false
	sim.step(0.3)
	_check(sim.market_prices["sell_food"] < 1.0 and sim.market_clock < 1.0, "30-second market refresh did not fire")
	for resource_key in ["food", "industry", "wood"]:
		var buy = sim.market_offer("buy_" + resource_key)
		var sell = sim.market_offer("sell_" + resource_key)
		_check(float(buy["give"]["money"]) / buy["get"][resource_key] > float(sell["get"]["money"]) / sell["give"][resource_key], "immediate market arbitrage for " + resource_key)
	sim.resources[0]["money"] = 0
	sim.resources[0]["industry"] = 0
	_check(sim.resource_reason(0, {"money": 40, "industry": 20}).contains("资金还缺40") and sim.resource_reason(0, {"money": 40, "industry": 20}).contains("工业还缺20"), "multi-resource deficits omitted exact quantities")


func _test_legacy_save():
	sim.new_game(209)
	sim.save_game()
	var reader = FileAccess.open(sim.SAVE_PATH, FileAccess.READ)
	var state = reader.get_var(false)
	reader.close()
	state["version"] = 1
	for key in ["land_plots", "market_prices", "market_clock", "market_seed"]:
		state.erase(key)
	for bundle in state["resources"]:
		bundle.erase("wood")
	state["deposits"] = state["deposits"].filter(func(d): return d["kind"] != "wood")
	var old_explored = PackedByteArray()
	old_explored.resize(1500)
	old_explored[27 * 50 + 47] = 1
	state["fog"] = {"explored": [old_explored, old_explored.duplicate()], "buildings": [{}, {}]}
	var writer = FileAccess.open(sim.SAVE_PATH, FileAccess.WRITE)
	writer.store_var(state)
	writer.close()
	_check(sim.load_game(), "version-one save migration rejected")
	_check(sim.resources[0].has("wood") and not sim.deposit_by_id(301).is_empty(), "legacy save lacks collectable wood")
	_check(sim.fog.explored[0][27 * sim.fog.GRID.x + 47] == 1, "old exploration grid shifted or disappeared")
	sim.paused = false
	_check(sim.order_gather([4], 301), "migrated game cannot issue logging order")
	sim.save_game()
	_check(sim.load_game() and sim.entity_by_id(4)["order"] == "gather", "logging order lost after save")


func _test_ai_forestry():
	sim.new_game()
	sim.set_next_attack(INF)
	sim.resources[1]["wood"] = 0
	_advance(170)
	_check(sim.deposits.any(func(d): return d["kind"] == "wood" and d["amount"] < d.get("initial_amount", 480)), "AI never cut a tree with empty wood reserves")
	_check(sim.resources[1]["wood"] >= 0, "AI overdrew wood reserves")
