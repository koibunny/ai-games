extends SceneTree

var main: Control
var checks: Array = []
var failures: Array = []
var output: String

func _initialize():
	call_deferred("run_flow")

func confirm(ok: bool, description: String) -> bool:
	checks.append({"description":description,"passed":ok})
	if not ok:
		failures.append(description)
		push_error(description)
	else: print("UI PASS: "+description)
	return ok

func click(pos: Vector2):
	var motion=InputEventMouseMotion.new()
	motion.position=pos
	motion.global_position=pos
	Input.parse_input_event(motion)
	await process_frame
	for pressed in [true,false]:
		var event=InputEventMouseButton.new()
		event.position=pos
		event.global_position=pos
		event.button_index=MOUSE_BUTTON_LEFT
		event.pressed=pressed
		Input.parse_input_event(event)
		await process_frame
	await create_timer(0.06).timeout

func key(code: Key, duration: float = 0.07):
	var down=InputEventKey.new()
	down.keycode=code
	down.physical_keycode=code
	down.pressed=true
	Input.parse_input_event(down)
	await create_timer(duration).timeout
	var up=InputEventKey.new()
	up.keycode=code
	up.physical_keycode=code
	up.pressed=false
	Input.parse_input_event(up)
	await process_frame

func capture(name: String):
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(output.path_join(name+".png"))

func run_flow():
	output=ProjectSettings.globalize_path("res://../verification/v02-ui")
	DirAccess.make_dir_recursive_absolute(output)
	main=load("res://main.tscn").instantiate()
	root.add_child(main)
	await create_timer(0.3).timeout
	await capture("01-title")
	await click(Vector2(248,583))
	if not confirm(main.modal=="starter","Title button opens starter picker"): finish();return
	await click(Vector2(960,612))
	if not confirm(main.page=="town" and main.modal=="welcome","Choosing grass starter opens actual onboarding"): finish();return
	await capture("02-onboarding")
	await click(Vector2(638,668))
	await capture("03-village")
	await click(Vector2(1080,481))
	if not confirm(main.page=="explore","Village button starts a teaching expedition"): finish();return
	await key(KEY_W,1.0)
	await key(KEY_D,0.96)
	var pos=main.game.state.run.position
	if not confirm(float(pos[0])>190 and float(pos[1])<480,"Physical-key events move the player in the actual world"): finish();return
	await key(KEY_E)
	if not confirm(main.game.state.run.loot.size()>0,"E key searches a nearby chest"): finish();return
	await key(KEY_TAB)
	if not confirm(main.modal=="bag","Tab opens inventory"): finish();return
	await click(Vector2(516,261))
	confirm(not main.game.state.run.safe.is_empty(),"Inventory button transfers item to safety pouch")
	await click(Vector2(1098,107))
	# Walk south of the pond to the teaching water creature at (440, 570).
	await key(KEY_D,1.86)
	await key(KEY_S,1.23)
	await capture("04-exploration")
	await key(KEY_E)
	if not confirm(main.page=="battle" and main.game.state.run.battle.enemy.get("tutorial_guard",false),"E starts the designated teaching battle"): finish();return
	await capture("05-battle")
	for turn in range(24):
		if main.page!="battle": break
		var b=main.game.state.run.battle
		if int(b.enemy.hp)<=float(b.enemy.max_hp)*0.35: break
		var active=main.game.team()[int(b.active)]
		if int(active.hp)<35 and main.game.item_count("medicine")>0 and int(active.hp)<int(active.max_hp):
			await click(Vector2(608,680))
			await click(Vector2(867,245+int(b.active)*116))
		else:
			var selected=-1
			for index in range(4):
				if int(active.pp[index])>0 and int(main.game.cat.skill_of(active,index).power)>0: selected=index
			if selected<0: await click(Vector2(250,680))
			else: await click(Vector2(245+(selected%2)*428,550+int(selected/2)*66))
	if not confirm(main.page=="battle" and int(main.game.state.run.battle.enemy.hp)<=float(main.game.state.run.battle.enemy.max_hp)*0.35,"Actual skill buttons weaken the protected teaching target"): finish();return
	await click(Vector2(184,680))
	confirm(main.game.state.run.battle.enemy.status=="sleep","Onboarding assistance button applies sleep")
	await click(Vector2(1088,654))
	if not confirm(main.page=="explore" and main.modal=="report" and main.game.state.run.captures.size()==1,"Capture button creates temporary partner and encounter report"): finish();return
	await capture("06-capture-report")
	await click(Vector2(640,648))
	await key(KEY_A,2.99)
	await key(KEY_E)
	if not confirm(float(main.game.state.run.extraction)>=0,"Walk back and E start real extraction countdown"): finish();return
	await key(KEY_ESCAPE)
	var paused=float(main.game.state.run.extraction)
	await create_timer(0.5).timeout
	confirm(is_equal_approx(paused,float(main.game.state.run.extraction)),"Pause UI freezes the real extraction timer")
	await key(KEY_ESCAPE)
	await create_timer(11.0).timeout
	if not confirm(main.page=="town" and main.modal=="result","Countdown completes and shows settlement UI"): finish();return
	confirm(main.game.state.registered.size()==4,"Teaching capture adds a new species rather than a duplicate starter")
	await capture("07-settlement")
	await click(Vector2(640,663))
	await click(Vector2(472,626))
	var balance=int(main.game.state.coins)
	await click(Vector2(997,240))
	confirm(int(main.game.state.coins)==balance-120,"Shop purchase button deducts displayed price")
	await capture("08-shop")
	await click(Vector2(1097,106))
	await click(Vector2(750,626))
	confirm(main.modal=="codex","Codex button opens collected species view")
	await capture("09-codex")
	await click(Vector2(1097,106))
	await click(Vector2(1081,543))
	confirm(main.page=="explore" and main.game.state.run.region=="wheat","Unlocked region button starts the next expedition")
	var patrol=main.game.state.run.encounters[-1]
	var previous=patrol.position.duplicate()
	await create_timer(0.6).timeout
	confirm(patrol.position!=previous and main.encounter_art.has(int(patrol.id)),"Patrol moves and has a live map sprite")
	await capture("10-wheat-patrol")
	finish()

func finish():
	var file=FileAccess.open(output.path_join("ui_results.json"),FileAccess.WRITE)
	file.store_string(JSON.stringify({"checks":checks,"failures":failures,"date":Time.get_datetime_string_from_system()},"  "))
	file.close()
	print("UI RESULT: %d checks, %d failures"%[checks.size(),failures.size()])
	quit(0 if failures.is_empty() else 1)
