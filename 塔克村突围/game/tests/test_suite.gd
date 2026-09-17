extends SceneTree

const Catalog = preload("res://scripts/catalog.gd")
const Battle = preload("res://scripts/battle.gd")
const Game = preload("res://scripts/game_service.gd")
var checks = 0
var failures: Array = []
var directory: String

func check(value: bool, title: String):
	checks += 1
	if not value:
		failures.append(title)
		push_error("FAIL: "+title)
	else: print("PASS: "+title)

func _initialize():
	directory=ProjectSettings.globalize_path("res://../verification/tests_"+str(Time.get_ticks_usec()))
	var c=Catalog.new()
	check(c.validate().is_empty(),"8 species reference 25 valid skills and correct stat budgets")
	check(is_equal_approx(c.element_multiplier("metal",["wood","fire"]),1.125),"Dual element mixed matchup 1.125")
	check(is_equal_approx(c.element_multiplier("water",["metal","wood"]),1.0),"Water is neutral against copper boss elements")
	check(is_equal_approx(c.element_multiplier("fire",["metal","metal"]),1.5),"Dual effectiveness cap is 1.5")
	check(is_equal_approx(c.element_multiplier("wood",["metal","metal"]),0.75),"Dual resistance floor is 0.75")
	var b=Battle.new()
	b.cat.species.sp_002.attack=50
	b.cat.species.sp_001.defense=50
	var a=c.create_mon("sp_002",1,1)
	var e=c.create_mon("sp_001",1,2)
	var sk=c.skills.vine.duplicate(true)
	sk.element="neutral"
	check(b.damage(a,e,sk,"attack",1.0)==30,"Published neutral damage worked example")
	e.guard=0.45
	check(b.damage(a,e,sk,"attack",1.0)==13,"Guard versus attack produces 13 damage")
	e.guard=1.0
	sk.element="fire"
	check(b.damage(a,e,sk,"status",1.0)==56,"Element and stance bonus produce 56 damage")
	var target=c.create_mon("sp_015",3,3)
	c.species.sp_015.capture=35
	target.max_hp=100
	target.hp=10
	target.status="sleep"
	# Expert coefficient is not a playable item yet; test published ordinary/quality values.
	check(absf(c.capture_probability(target,"great")-0.30470588235)<0.000001,"Published gold-quality capture probability")
	var rng={"seed":72345}
	var successes=0
	for i in range(10000):
		if c.roll(rng)<c.capture_probability(target,"great"): successes+=1
	check(absf(float(successes)/10000.0-0.30470588235)<0.02,"10,000 deterministic capture draws within tolerance")
	test_combat()
	test_run()
	test_guidance_and_patrol()
	var result={"checks":checks,"failures":failures,"date":Time.get_datetime_string_from_system(),"engine":Engine.get_version_info().string}
	var out=FileAccess.open(ProjectSettings.globalize_path("res://../verification/test_results.json"),FileAccess.WRITE)
	out.store_string(JSON.stringify(result,"  "))
	out.close()
	print("RESULT: %d checks, %d failures"%[checks,failures.size()])
	quit(0 if failures.is_empty() else 1)

func test_combat():
	var c=Catalog.new()
	var b=Battle.new()
	var rng={"seed":1234567}
	var cap={"seed":84745}
	var p=c.create_mon("sp_002",3,1)
	var enemy=c.create_mon("sp_001",2,2)
	var state=b.start(enemy,0,rng)
	state.locked=1 # enemy harden
	p.status="sleep"
	var pp=int(p.pp[0])
	b.resolve(state,[p],{"kind":"skill","index":0},rng,cap)
	check(int(p.pp[0])==pp and p.status=="" and int(p.protect)==2,"Sleep skips exactly one skill without consuming PP")
	check(not b.apply_status(p,"sleep",1.0,state,rng),"Recovery protection blocks immediate sleep")
	b.tick_opportunity(p)
	b.tick_opportunity(p)
	check(int(p.protect)==0,"Recovery protection ends after two opportunities")
	p=c.create_mon("sp_004",3,1)
	enemy=c.create_mon("sp_001",3,2)
	state=b.start(enemy,0,rng)
	for i in range(3):
		state.locked=1
		b.resolve(state,[p],{"kind":"skill","index":0},rng,cap)
	check(int(p.stages.defense)==2 and int(p.def_chain)==3,"Third consecutive defense does not stack bonus")
	p=c.create_mon("sp_002",3,1)
	enemy=c.create_mon("sp_001",1,2)
	enemy.hp=1
	state=b.start(enemy,0,rng)
	state.locked=0
	b.resolve(state,[p],{"kind":"skill","index":3},rng,cap)
	check(int(enemy.hp)==1,"Leaf clasp leaves at least 1 HP")
	p=c.create_mon("sp_002",3,1)
	var reserve=c.create_mon("sp_008",3,4)
	enemy=c.create_mon("sp_001",3,2)
	state=b.start(enemy,0,rng)
	state.locked=0
	var original=int(p.hp)
	b.resolve(state,[p,reserve],{"kind":"switch","index":1},rng,cap)
	check(int(p.hp)==original and int(reserve.hp)<int(reserve.max_hp),"Voluntary switch targets incoming creature once")
	check(int(enemy.pp[0])==15,"Switch does not grant a second enemy action")
	p=c.create_mon("sp_002",3,1)
	p.hp=1
	reserve=c.create_mon("sp_004",3,4)
	enemy=c.create_mon("sp_015",15,2)
	state=b.start(enemy,0,rng)
	state.locked=1
	b.resolve(state,[p,reserve],{"kind":"skill","index":0},rng,cap)
	check(int(state.active)==1 and int(reserve.hp)==int(reserve.max_hp),"Forced switch does not grant a free attack")
	check(int(p.pp[0])==16,"Fainted creature cancels its queued action")
	var poison=c.create_mon("sp_001",1,3)
	state={"round":1,"log":[]}
	b.apply_status(poison,"poison",1.0,state,rng)
	var hp=int(poison.hp)
	b.tick_end(poison,state)
	check(int(poison.hp)==hp,"New poison does not tick on application round")
	state.round=2
	b.tick_end(poison,state)
	check(int(poison.hp)==hp-maxi(1,int(float(poison.max_hp)*0.04)),"Poison begins at 4 percent next round")
	var p1=c.create_mon("sp_002",3,1)
	var enemy1=c.create_mon("sp_001",3,2)
	var r1={"seed":42147}
	var cr1={"seed":91911}
	var battle1=b.start(enemy1,0,r1)
	var p2=JSON.parse_string(JSON.stringify(p1))
	var battle2=JSON.parse_string(JSON.stringify(battle1))
	var r2=JSON.parse_string(JSON.stringify(r1))
	var cr2=JSON.parse_string(JSON.stringify(cr1))
	b.resolve(battle1,[p1],{"kind":"skill","index":0},r1,cr1)
	b.resolve(battle2,[p2],{"kind":"skill","index":0},r2,cr2)
	if JSON.parse_string(JSON.stringify(battle1))!=JSON.parse_string(JSON.stringify(battle2)):
		print("REPLAY A: ",JSON.stringify(battle1))
		print("REPLAY B: ",JSON.stringify(battle2))
	check(JSON.parse_string(JSON.stringify(battle1))==JSON.parse_string(JSON.stringify(battle2)) and p1.hp==p2.hp and int(r1.seed)==int(r2.seed),"Serialized battle snapshot replays deterministically")

func test_run():
	var g=Game.new(directory)
	check(g.error=="","Fresh portable save directory")
	g.act("new",{"species":"sp_002"})
	check(g.state.owned.size()==3 and g.state.registered.size()==3,"Starter creates three registered teammates")
	g.act("begin",{"region":"meadow"})
	check(g.has_run() and int(g.state.inventory.ball)==2 and g.item_count("ball")==6,"Paid supplies transfer once and free kit is separate")
	g.state.run.position=[230,390]
	g.act("interact")
	check(g.state.run.loot.size()==1,"Search box adds one persisted loot item")
	g.act("safe",{"index":0})
	check(not g.state.run.safe.is_empty() and g.state.run.loot.is_empty(),"Safety pouch has distinct ownership")
	g.state.run.position=[300,480]
	g.act("interact")
	check(g.state.run.phase=="battle","Map encounter starts real battle")
	var snapshot=JSON.stringify(g.state)
	g.act("battle",{"kind":"skill","index":99})
	check(JSON.stringify(g.state)==snapshot,"Invalid command leaves resources and RNG unchanged")
	g.state.run.battle.enemy.hp=10
	g.state.run.battle.enemy.status="sleep"
	g.state.run.capture_rng.seed=1
	var balls=g.item_count("ball")
	g.act("battle",{"kind":"capture","item":"ball"})
	check(g.state.run.captures.size()==1 and g.item_count("ball")==balls-1,"Capture spends one ball and creates a temporary partner")
	check(g.state.owned.size()==3,"Temporary partner is not registered before extraction")
	var reloaded=Game.new(directory)
	check(reloaded.error=="" and reloaded.state.run.captures.size()==1,"Save reload keeps resolved capture, no reroll")
	g=reloaded
	g.state.run.position=[115,575]
	g.act("interact")
	for i in range(11): g.step(1.0,Vector2.ZERO)
	check(not g.has_run() and g.state.owned.size()==4,"Extraction deposits partner and clears active run")
	check(g.state.warehouse.size()==1,"Safety pouch deposits once on successful extraction")
	reloaded=Game.new(directory)
	check(reloaded.state.owned.size()==4 and reloaded.state.transactions.size()==1,"Reload cannot duplicate extraction rewards")
	g=reloaded
	g.act("sell")
	check(g.state.warehouse.is_empty() and int(g.state.coins)>1200,"Village sale credits actual warehouse goods")
	g.act("begin",{"region":"meadow"})
	for wipe in range(3):
		g.state.run.position=[300,480]
		g.act("interact")
		for mon in g.team(): mon.hp=0
		var active=g.team()[int(g.state.run.battle.active)]
		active.hp=1
		g.state.run.battle.enemy.level=15
		g.state.run.battle.locked=0
		g.act("battle",{"kind":"skill","index":0})
		if wipe<2: check(g.has_run() and int(g.state.run.energy)==2-wipe,"Rescue %d uses exactly one energy"%(wipe+1))
	check(not g.has_run() and not g.state.last_result.success,"Third full-team wipe triggers exhaustion settlement")
	check(g.state.owned.size()==4,"Registered partners survive exhaustion")
	g.state.coins=0
	for item in g.state.inventory: g.state.inventory[item]=0
	g.act("begin",{"region":"meadow"})
	check(g.has_run() and g.item_count("ball")==2 and g.item_count("medicine")==1,"Zero-currency empty-inventory player can still start")
	g.act("abandon")
	check(int(g.state.inventory.ball)==0,"Free kit cannot accumulate across runs")
	var file=FileAccess.open(directory.path_join("save.json"),FileAccess.WRITE)
	file.store_string("broken test file")
	file.close()
	reloaded=Game.new(directory)
	check(reloaded.error=="" and reloaded.notice.contains("备份"),"Corrupt main save restores valid backup with notice")

func test_guidance_and_patrol():
	var g=Game.new(directory+"_guide")
	g.act("new",{"species":"sp_003"})
	g.act("begin",{"region":"meadow"})
	check(g.state.run.events.tutorial and g.state.run.encounters.size()==5,"First teaching run has no patrol team")
	g.state.run.position=[445,280]
	g.act("interact")
	check(g.state.run.battle.enemy.get("tutorial_guard",false),"Starter-specific teaching encounter has explicit protection")
	check(is_equal_approx(g.cat.capture_probability(g.state.run.battle.enemy,"ball"),1.0),"Teaching capture is explicitly guaranteed")
	g.act("assist")
	check(not g.state.run.events.assisted,"Teaching assist asks player to weaken enemy first")
	g.state.run.battle.enemy.hp=20
	g.act("assist")
	check(g.state.run.events.assisted and g.state.run.battle.enemy.status=="sleep","One teaching assistance creates the capture window")
	var snapshot=JSON.stringify(g.state)
	g.act("assist")
	check(JSON.stringify(g.state)==snapshot,"Teaching assistance cannot be repeated")
	g.act("battle",{"kind":"capture","item":"ball"})
	g.state.run.position=[115,575]
	g.act("interact")
	for i in range(11): g.step(1.0,Vector2.ZERO)
	check(g.state.tutorial_complete,"Tutorial completes after bringing a captured partner home")
	g.act("begin",{"region":"meadow"})
	check(not g.state.run.events.tutorial and g.state.run.encounters.size()==6,"Later runs enable one patrol team")
	g.state.run.events.exit_rolls=[true,false]
	g.state.run.position=[115,575]
	var warning=g.act("interact")
	check(warning.contains("6秒") and g.state.run.encounters.size()==7,"Extraction guard is announced and spawned at a distance")
	for i in range(5): g.step(1.0,Vector2.ZERO)
	check(g.state.run.phase=="explore","Stationary player gets at least six seconds of guard warning")
	g.state.run.position=[210,575]
	g.step(0.1,Vector2.ZERO)
	check(float(g.state.run.extraction)<0,"Leaving extraction radius interrupts countdown")
	g.state.run.position=[115,575]
	g.act("interact")
	check(g.state.run.encounters.size()==7,"Restarting extraction never duplicates the guard")
	var reload=Game.new(directory+"_guide")
	check(reload.state.run.encounters.size()==7 and reload.state.run.events.exit_checked[0],"Guard event and once-only trigger survive save reload")
	g=reload
	for i in range(100):
		if g.state.run.phase=="battle": break
		g.step(0.1,Vector2.ZERO)
	check(g.state.run.phase=="battle" and g.state.run.battle.kind=="guard","Approaching guard causes a real squad encounter")
	check(float(g.state.run.extraction)<0,"Guard contact cancels extraction")
	var balls=g.item_count("ball")
	g.act("battle",{"kind":"capture","item":"ball"})
	check(g.item_count("ball")==balls,"Squad capture rejection cannot consume a ball")
	g.act("abandon")
	g.act("begin",{"region":"meadow"})
	g.state.run.hazard=70
	g.state.run.position=[100,500]
	g.step(0.1,Vector2.ZERO)
	var count=g.state.run.encounters.size()
	g.step(0.1,Vector2.ZERO)
	check(count==7 and g.state.run.encounters.size()==7,"Danger 70 spawns only one additional team")
	g.state.run.events.exit_rolls=[false,false]
	g.state.run.hazard=90
	g.state.run.position=[115,575]
	g.act("interact")
	check(float(g.state.run.extract_total)==15,"Danger 90 increases only newly started extraction duration")
	var c=Catalog.new()
	var b=Battle.new()
	var p=c.create_mon("sp_001",3,1)
	p.protect=2
	var e=c.create_mon("sp_006",3,2)
	var rng={"seed":312454}
	var valid_choices=true
	var fight=b.start(e,0,rng,"wild",p)
	for i in range(60):
		b.lock_enemy(fight,rng,p)
		if c.skill_of(e,int(fight.locked)).effect in ["sleep","cloud"]: valid_choices=false
	check(valid_choices,"AI excludes hard-control skills against protected targets")
	# Simulate an older v0.1 save with no added guidance/event fields.
	g.act("abandon")
	g.act("begin",{"region":"meadow"})
	g.state.erase("tutorial_complete")
	g.state.run.erase("events")
	g.persist()
	reload=Game.new(directory+"_guide")
	check(reload.error=="" and reload.state.run.has("events") and reload.state.has("tutorial_complete"),"Existing v0.1 saves gain additive event defaults")
