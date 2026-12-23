extends SceneTree
const Simulation=preload("res://scripts/rts/simulation.gd")
var sim
var checks=0
var failures=[]
func _initialize():call_deferred("_run")
func _check(ok,message):
 checks+=1
 if not ok:failures.append(message)
func _advance(seconds):
 for i in range(ceili(seconds*10)):sim.step(0.1)
func _new(mode="standard",opponents=1):
 sim.new_game(14,mode,"novia",opponents,"","highlands")
 sim.next_event_in=999999
func _run():
 sim=Simulation.new()
 root.add_child(sim)
 sim.set_process(false)
 _test_conquest()
 _test_intel()
 _test_production()
 for message in failures:push_error(message)
 print("RTS conquest and origins: %d checks, %d failures" % [checks,failures.size()])
 quit(0 if failures.is_empty() else 1)
func _test_conquest():
 for mode in ["relaxed","standard","hard"]:
  for opponents in [1,2,3]:
   _new(mode,opponents)
   _check(sim.entities.filter(func(e):return e["kind"]=="hq").size()==opponents+1,"missing headquarters at start")
   var hq_positions=sim.entities.filter(func(e):return e["kind"]=="hq").map(func(e):return e["pos"])
   _check(hq_positions.all(func(p):return Rect2(Vector2.ZERO,sim.world_size()).has_point(p)),"HQ outside map")
   for team in range(1,sim.team_count):
    var barracks=sim.entities.filter(func(e):return e["team"]==team and e["kind"]=="barracks")[0]
    barracks["queue"]=[{"kind":"soldier","remaining":0.0}]
    # Reproduce HQ already removed from a save rather than killed in this frame.
    sim.entities=sim.entities.filter(func(e):return not (e["team"]==team and e["kind"]=="hq"))
    sim.step(0.1)
    _check(sim.eliminated[team],"headquarters-free country remained active")
    _check(sim.entities.all(func(e):return e["team"]!=team or e["hp"]<=0),"defeated country retained units/queued production")
    _check(sim.result.begins_with("胜利") if team==sim.team_count-1 else sim.result=="","conquest ended too early or never ended")
   var elapsed=sim.elapsed
   var next_id=sim.next_id
   _advance(10)
   _check(sim.elapsed==elapsed and sim.next_id==next_id,"units kept spawning after victory")
 _new()
 sim.entities=sim.entities.filter(func(e):return not(e["kind"]=="hq" and e["team"]==1))
 _check(sim.save_game() and sim.load_game(),"HQ-free save cannot load")
 sim.paused=false
 sim.step(0.1)
 _check(sim.result.begins_with("胜利"),"headquarters-free loaded match stayed endless")
 for reverse in [false,true]:
  _new()
  for e in sim.entities:
   if e["kind"]=="hq":e["hp"]=0
  if reverse:sim.entities.reverse()
  sim.step(0.1)
  _check(sim.result.begins_with("失败"),"simultaneous HQ deaths depend on iteration order")
func _test_intel():
 _new()
 var hq=sim._hq(1)
 var report=sim.enemy_base_intel(1)
 _check(report["state"]=="unknown" and report["pos"]!=hq["pos"] and not sim.fog.explored_point(sim,hq["pos"]),"initial guidance revealed live enemy HQ")
 var scout=sim._add_entity("cavalry",0,hq["pos"]+Vector2(0,170))
 sim.fog.refresh(sim)
 _check(sim.enemy_base_intel(1)["state"]=="discovered","scouted HQ not recorded")
 var seen=sim.enemy_base_intel(1)["pos"]
 scout["pos"]=sim._hq(0)["pos"]+Vector2(0,170)
 sim.fog.refresh(sim)
 _check(sim.enemy_base_intel(1)["pos"]==seen and not sim.enemy_base_intel(1)["visible"],"retreat forgot base marker")
 hq["tier"]=3
 _check(sim.fog.buildings[0][hq["id"]]["tier"]==1,"fog memory leaked unseen upgrade")
 _check(sim.save_game() and sim.load_game(),"intel save/load failed")
 _check(sim.enemy_base_intel(1)["pos"]==seen,"loaded intel lost base location")
func _test_production():
 for mode in ["relaxed","standard","hard"]:
  _new(mode,3)
  # Keep the observation target alive for a full ten minutes. Only its HP is
  # restored in this test; AI production, costs, orders and navigation are unchanged.
  var known={}
  for e in sim.entities:known[e["id"]]=true
  var births=0
  var origin_ok=true
  var movement_ok=true
  for tick in range(6000):
   var before={}
   for e in sim.entities:
    if sim.is_unit(e):before[e["id"]]=e["pos"]
   sim._hq(0)["hp"]=sim.config["buildings"]["hq"]["hp"]
   sim.step(0.1)
   for e in sim.entities:
    if not sim.is_unit(e):continue
    if not known.has(e["id"]):
     known[e["id"]]=true
     if e["team"]>0:
      births+=1
      var building=sim.entity_by_id(e.get("trained_at",-1))
      if building.is_empty() or not building["complete"] or building["team"]!=e["team"] or building["kind"] not in ["barracks","hq"] or e["pos"].distance_to(building["pos"]+Vector2(0,70))>97:origin_ok=false
    elif before.has(e["id"]):
     var allowed=float(sim.config["units"][e["kind"]]["speed"])*0.1+0.1
     if e["pos"].distance_to(before[e["id"]])>allowed:movement_ok=false
  _check(sim.elapsed>=599.9,"observation ended before ten simulated minutes: "+mode)
  _check(births>0 and origin_ok,"AI reinforcements lack real production origin: "+mode)
  _check(movement_ok,"existing unit teleported during normal match: "+mode)
  print("AI origin audit ",mode,": ",births," recruits, elapsed=",sim.elapsed," result=",sim.result," origin=",origin_ok," movement=",movement_ok)