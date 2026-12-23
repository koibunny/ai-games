extends SceneTree

const Simulation = preload("res://scripts/rts/simulation.gd")
const RtsAudio = preload("res://scripts/rts/audio.gd")
var sim
var audio
var failures = []
var heard = []


func _initialize():
	call_deferred("_run")


func _run():
	sim = Simulation.new()
	root.add_child(sim)
	sim.set_process(false)
	sim.ai_personality_locked = "balanced"
	sim.sfx.connect(func(name): heard.append(name))
	audio = RtsAudio.new()
	root.add_child(audio)
	_test_assets()
	_test_manager()
	_test_sim_hooks()
	for player in audio.players:
		player.stop()
		player.stream = null
	audio.queue_free()
	await create_timer(0.5).timeout
	if failures.is_empty():
		print("RTS audio passed: thirteen synthesized clips load, pool playback with rate limits and mute, and select/train/research/develop/build/cash/warning/combat/victory/defeat hooks fire for the player only.")
		quit(0)
	else:
		for message in failures:
			push_error(message)
		quit(1)


func _check(condition, message):
	if not condition:
		failures.append(message)


func _advance(seconds):
	heard.clear()
	for i in range(int(seconds * 10)):
		sim.step(0.1)


func _test_assets():
	for name in ["select", "move", "attack", "build", "train", "cash", "research", "develop", "combat", "warning", "victory", "defeat", "error"]:
		var path = "res://assets/audio/%s.wav" % name
		_check(FileAccess.file_exists(path), "missing clip %s" % path)
		var stream = AudioStreamWAV.load_from_file(path)
		_check(stream is AudioStreamWAV and stream.get_length() > 0.03, "clip %s did not load as wav" % name)


func _test_manager():
	for name in audio.streams.keys():
		_check(audio.streams[name] is AudioStreamWAV, "manager failed to preload %s" % name)
	_check(audio.play("select"), "manager refused select playback")
	_check(not audio.play("select"), "select rate limit missing")
	_check(not audio.play("unknown_clip"), "unknown clip played")
	audio.last_played.clear()
	_check(audio.play("cash") and not audio.play("cash"), "cash rate limit missing")
	audio.toggle_mute()
	audio.last_played.clear()
	_check(not audio.play("victory"), "mute did not block playback")
	audio.toggle_mute()
	_check(audio.play("victory"), "unmute did not restore playback")


func _test_sim_hooks():
	sim.new_game()
	sim.resources[0] = {"money": 5000, "industry": 5000, "food": 5000}
	heard.clear()
	sim.develop(1)
	_check(heard.has("develop"), "development start silent")
	sim.entity_by_id(1).erase("development_remaining")
	sim.train(1, "worker")
	_advance(6)
	_check(heard.has("train"), "training completion silent")
	heard.clear()
	sim.research("cartography")
	_advance(16)
	_check(heard.has("research"), "research completion silent")
	heard.clear()
	sim.districts[0]["owner"] = 0
	_advance(11)
	_check(heard.has("cash"), "rent payout silent")
	heard.clear()
	sim.victory["military"][0] = 79.0
	sim.award_military(0, 2)
	_check(heard.has("warning"), "victory warning silent")
	heard.clear()
	var soldier = sim._add_entity("soldier", 0, Vector2(480, 820))
	var worker = sim._add_entity("worker", 1, Vector2(530, 820))
	worker["hp"] = 5.0
	sim.order_attack([soldier["id"]], worker["id"])
	sim._combat(soldier, 0.1)
	_check(heard.has("combat"), "player kill silent")
	heard.clear()
	var enemy_soldier = sim._add_entity("soldier", 1, Vector2(530, 820))
	var enemy_worker = sim._add_entity("worker", 1, Vector2(580, 820))
	enemy_worker["hp"] = 5.0
	sim.order_attack([enemy_soldier["id"]], enemy_worker["id"])
	sim._combat(enemy_soldier, 0.1)
	_check(not heard.has("combat"), "AI-only kill leaked to player audio")
	heard.clear()
	sim.entity_by_id(2)["hp"] = 0.0
	sim.step(0.1)
	_check(heard.has("victory") and sim.result.contains("胜利"), "conquest victory silent")
	sim.new_game()
	heard.clear()
	sim.entity_by_id(1)["hp"] = 0.0
	sim.step(0.1)
	_check(heard.has("defeat") and sim.result.contains("失败"), "defeat silent")
