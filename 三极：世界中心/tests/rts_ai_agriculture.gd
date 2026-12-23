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
	for opponents in [1, 2, 3]:
		sim.new_game(14, "standard", "novia", opponents)
		sim.set_next_attack(INF)
		# Isolate economic competence from AI nations eliminating each other.
		sim.entities = sim.entities.filter(func(e): return not sim.is_combat_unit(e))
		sim.ai_clock = -10000
		sim.rebuild_navigation()
		sim.fog.refresh(sim)
		for i in range(4200):
			sim.step(0.1)
		for team in range(1, sim.team_count):
			var farms = sim.deposits.filter(func(d): return d.get("renewable", false) and d.get("owner", -1) == team)
			var farmers = sim.entities.filter(func(e): return e["team"] == team and e["kind"] == "worker" and e.get("ai_farmer", false))
			print("AI agriculture ", opponents, " opponents team ", team, ": ", farms.size(), " farms, ", farmers.size(), " farmers")
			if farms.is_empty():
				failures.append("AI team %d never cultivated a farm in %d-opponent match" % [team, opponents])
			elif not farms.any(func(d): return d.get("cycles", 0) > 0):
				failures.append("AI crops never matured for team %d" % team)
			if not farmers.any(func(e): return e.get("deliveries", 0) > 0):
				failures.append("AI farmer never delivered produce for team %d" % team)
		for bundle in sim.resources:
			if not bundle.values().all(func(value): return value >= 0):
				failures.append("AI spent negative resources")
	for failure in failures:
		push_error(failure)
	if failures.is_empty():
		print("RTS AI agriculture passed: paid worker expansion, cultivation and harvest in two/three/four-country matches.")
	quit(0 if failures.is_empty() else 1)