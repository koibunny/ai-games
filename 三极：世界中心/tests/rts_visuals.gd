extends SceneTree
var ui
var sim
var checks=0
var failures=[]
class Gallery extends Control:
 var visuals
 func _draw():
  draw_rect(Rect2(Vector2.ZERO,size),Color("171e22"))
  var font=ThemeDB.fallback_font
  draw_string(font,Vector2(38,45),"三极：世界中心  /  建筑升级与村民动作",HORIZONTAL_ALIGNMENT_LEFT,-1,27,Color("e8d7ab"))
  var names=["指挥中心","兵营","市场","哨塔","仓库","收租地产"]
  var kinds=["hq","barracks","market","tower","warehouse","estate"]
  for col in range(6):
   var x=128+col*233
   draw_string(font,Vector2(x-88,90),names[col],HORIZONTAL_ALIGNMENT_CENTER,176,16,Color("c7c7bb"))
   for tier in range(1,4):
    var y=120+(tier-1)*218
    draw_style_box(_tile(),Rect2(x-106,y,212,206))
    var texture=visuals.buildings[visuals.building_key(kinds[col],tier)]
    if texture!=null:draw_texture_rect(texture,Rect2(x-99,y+12,198,184.8),false)
    draw_string(font,Vector2(x-85,y+193),["一级 · 木构","二级 · 石砌","三级 · 城镇"][tier-1],HORIZONTAL_ALIGNMENT_LEFT,-1,15,Color("d6bc80"))
  draw_string(font,Vector2(38,808),"村民  /  工具、劳动与运输",HORIZONTAL_ALIGNMENT_LEFT,-1,23,Color("e8d7ab"))
  var poses=["idle","walk_0","wood_0","wood_1","industry_1","food_1","build_1","carry_wood_1","carry_sack_1"]
  var labels=["待命","行走","伐木起手","伐木落斧","采矿","耕作","施工 / 维修","运送木材","运送粮食"]
  for i in range(poses.size()):
   var x=75+i*158
   var texture=visuals.workers[poses[i]]
   if texture!=null:draw_texture_rect(texture,Rect2(x-46,833,92,92),false)
   draw_string(font,Vector2(x-63,959),labels[i],HORIZONTAL_ALIGNMENT_CENTER,126,15,Color("c7c7bb"))
 func _tile():
  var style=StyleBoxFlat.new()
  style.bg_color=Color("25332f")
  style.set_corner_radius_all(8)
  return style
func _initialize():call_deferred("_run")
func _check(ok,message):
 checks+=1
 if not ok:failures.append(message)
func _settle():
 for i in range(5):await process_frame
func _run():
 ui=load("res://scenes/rts/World.tscn").instantiate()
 root.add_child(ui)
 sim=ui.sim
 sim.set_process(false)
 ui.restart_dialog.hide()
 ui.world.input_blocked=false
 await _settle()
 var art=ui.world.entity_visuals
 _check(art.buildings.size()==18 and art.buildings.values().all(func(t):return t!=null),"not all 18 building textures loaded")
 _check(art.workers.size()==15 and art.workers.values().all(func(t):return t!=null),"not all 15 worker poses loaded")
 for kind in ["hq","barracks","market","tower","warehouse","estate"]:
  var previous=PackedByteArray()
  for tier in range(1,4):
   var texture=art.buildings.get(art.building_key(kind,tier))
   if texture==null:continue
   var pixels=texture.get_image().get_data()
   _check(pixels!=previous,"adjacent tiers have identical art: "+kind)
   previous=pixels
 _test_development(art)
 _test_workers(art)
 await _test_guidance()
 if DisplayServer.get_name()!="headless" and failures.is_empty():
  ui.hide()
  root.content_scale_size=Vector2i.ZERO
  root.size=Vector2i(1440,1000)
  var gallery=Gallery.new()
  gallery.visuals=art
  gallery.size=Vector2(1440,1000)
  root.add_child(gallery)
  await _settle()
  await RenderingServer.frame_post_draw
  _check(root.get_texture().get_image().save_png("res://.godot_user/medieval_art_0.4.1.png")==OK,"gallery capture failed")
 for player in ui.audio.players:player.stop()
 await create_timer(0.25).timeout
 for message in failures:push_error(message)
 print("RTS visuals: %d checks, %d failures"%[checks,failures.size()])
 quit(0 if failures.is_empty() else 1)
func _test_development(art):
 sim.new_game(14,"practice")
 sim.resources[0]={"money":5000,"industry":5000,"food":5000,"wood":5000}
 var hq=sim._hq(0)
 var barn=sim._add_entity("warehouse",0,Vector2(640,900))
 var point=barn["pos"]
 var enemy=sim._hq(1)
 for tier in [2,3]:
  _check(sim.develop(hq["id"]),"paid upgrade rejected")
  for i in range(ceil(sim.development_duration(tier)*10)+2):sim.step(0.1)
  _check(sim.building_tier(hq)==tier and sim.building_tier(barn)==tier,"upgrade failed to change country building tier")
  _check(barn["pos"]==point and sim.building_tier(enemy)==1,"cosmetic tier changed placement or enemy tier")
 _check(sim.save_game() and sim.load_game() and sim.building_tier(sim.entity_by_id(barn["id"]))==3,"tier appearance lost after save")
 var roof=art.building_rect("hq",3,sim._hq(0)["pos"])
 var tex=art.buildings.get("headquarters_3")
 if tex!=null:
  var found=false
  for y in range(5,65,4):
   for x in range(55,125,4):
    if tex.get_image().get_pixel(x,y).a>0.5:
     var p=roof.position+Vector2(x,y)*art.SCALES["hq"]
     if p.distance_to(sim._hq(0)["pos"])>68:
      _check(ui.world._entity_at(p).get("id",-1)==sim._hq(0)["id"],"solid upper roof cannot select HQ")
      found=true
      break
   if found:break
  _check(found,"no upper roof hit-test fixture")
 var worker=sim.entity_by_id(4)
 worker["pos"]=sim._hq(0)["pos"]+Vector2(0,20)
 _check(ui.world._entity_at(worker["pos"]).get("id",-1)==worker["id"],"building swallowed foreground worker selection")
func _test_workers(art):
 sim.new_game(14,"practice","novia",1,"","highlands")
 var worker=sim.entity_by_id(4)
 _check(sim.order_gather([worker["id"]],304,0,false,4),"visible tree logging fixture rejected")
 var poses={}
 for i in range(1800):
  sim.step(0.1)
  poses[art.worker_pose(sim,worker)]=true
 _check(poses.keys().any(func(p):return p.begins_with("walk")),"logging worker never walked")
 _check(poses.has("wood_0") and poses.has("wood_1"),"actual tree gathering never animated axe")
 _check(poses.keys().any(func(p):return p.begins_with("carry_wood")) and worker.get("deliveries",0)>0,"logging delivery has no visible carried wood")
 var frozen=art.worker_pose(sim,worker)
 sim.paused=true
 sim.step(5)
 _check(art.worker_pose(sim,worker)==frozen,"worker animation advances while paused")
 var before=worker.duplicate(true)
 for i in range(10):art.worker_pose(sim,worker)
 _check(worker==before,"cosmetic pose mutated simulation")
 worker["path"]=[]
 worker["cargo"]=0
 worker["order"]="repair"
 worker["target"]=sim._hq(0)["id"]
 worker["pos"]=sim._hq(0)["pos"]+Vector2(0,65)
 worker.erase("task_wait_reason")
 worker.erase("repair_starved")
 _check(art.worker_pose(sim,worker).begins_with("build"),"repair uses no hammer pose")
 worker["repair_starved"]=true
 _check(art.worker_pose(sim,worker)=="idle","resource-starved repair still swings tool")
 # Actual sowing and growing use the same gather command but different animation.
 worker.erase("repair_starved")
 worker["order"]="gather"
 worker["returning"]=false
 var farm={"id":99999,"kind":"food","pos":worker["pos"],"amount":0,"renewable":true,"owner":0,"phase":"sowing","phase_progress":0.0}
 sim.deposits.append(farm)
 worker["target"]=farm["id"]
 worker["harvest"]=0
 _check(art.worker_pose(sim,worker).begins_with("food"),"sowing farmer has no tool animation")
 farm["phase"]="growing"
 _check(art.worker_pose(sim,worker)=="idle","farmer swings tool while waiting for crop growth")
func _test_guidance():
 for dimensions in [Vector2i(1280,720),Vector2i(1024,768)]:
  sim.new_game(14,"standard","novia",3,"","highlands")
  sim.paused=true
  for key in sim.milestones:sim.milestones[key]=true
  ui.world.reset_selection()
  root.content_scale_size=Vector2i.ZERO
  root.size=dimensions
  await _settle()
  ui._refresh_ui()
  await _settle()
  _check(ui.objective_row.visible and ui.objective_label.text.contains("最终目标"),"final win objective hidden")
  _check(ui.enemy_base_button.visible and not ui.enemy_base_button.disabled,"enemy guidance button inaccessible")
  _check(ui.enemy_base_button.get_global_rect().end.y<=dimensions.y and ui.log_text.get_global_rect().end.y<=dimensions.y,"guidance dock exceeds viewport")
  var explored=sim.fog.explored[0].duplicate()
  var report=ui.world.focus_enemy_base()
  _check(report["state"]=="unknown" and ui.world.camera.distance_to(report["pos"])<2,"unknown HQ camera guidance failed")
  _check(sim.fog.explored[0]==explored,"guidance revealed terrain")
  ui.world.camera=sim._hq(0)["pos"]
  ui.world.select_workers()
  if DisplayServer.get_name()!="headless":
   await _settle()
   await RenderingServer.frame_post_draw
   root.get_texture().get_image().save_png("res://.godot_user/medieval_game_%dx%d.png"%[dimensions.x,dimensions.y])