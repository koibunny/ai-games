extends RefCounted
const BUILDINGS = ["headquarters", "barracks", "market", "tower", "warehouse", "estate"]
const SCALES = {"hq":1.20,"barracks":1.05,"market":0.95,"tower":0.90,"warehouse":1.0,"estate":0.70}
var buildings = {}
var workers = {}
func _load_svg(path):
 var texture = load(path) if ResourceLoader.exists(path) else null
 if texture == null and FileAccess.file_exists(path):
  var bitmap = Image.new()
  if bitmap.load_svg_from_string(FileAccess.get_file_as_string(path)) == OK:
   texture = ImageTexture.create_from_image(bitmap)
 return texture
func load_assets():
 for kind in BUILDINGS:
  for tier in range(1,4):
   var key = "%s_%d" % [kind,tier]
   buildings[key] = _load_svg("res://assets/rts/buildings/%s.svg" % key)
 for pose in ["idle","walk_0","walk_1","wood_0","wood_1","industry_0","industry_1","food_0","food_1","build_0","build_1","carry_wood_0","carry_wood_1","carry_sack_0","carry_sack_1"]:
  workers[pose] = _load_svg("res://assets/rts/workers/%s.svg" % pose)
func building_key(kind,tier):
 return "%s_%d" % ["headquarters" if kind=="hq" else kind,clampi(int(tier),1,3)]
func building_rect(kind,tier,point):
 var texture = buildings.get(building_key(kind,tier))
 if texture==null:return Rect2()
 var dimensions = texture.get_size()*float(SCALES.get(kind,0.8))
 return Rect2(point-Vector2(dimensions.x/2,dimensions.y*0.84),dimensions)
func draw_building(view,kind,tier,point,tint=Color.WHITE):
 var texture = buildings.get(building_key(kind,tier))
 if texture!=null:view.draw_texture_rect(texture,building_rect(kind,tier,point),false,tint)
func worker_pose(sim,e):
 var moving = not e["path"].is_empty() and not e.get("traffic_blocked",false)
 var frame = int(sim.elapsed*5.0+e["id"]*0.37)%2 if moving else 0
 if e["cargo"]>0 and (e.get("returning",false) or e["order"] in ["move","deliver","idle"]):
  return "carry_%s_%d" % ["wood" if e["cargo_kind"]=="wood" else "sack",frame]
 if moving:return "walk_%d" % frame
 if e.has("task_wait_reason") or e.get("repair_starved",false):return "idle"
 var job = ""
 if e["order"] in ["build","repair"]:
  var target = sim.entity_by_id(e["target"])
  if not target.is_empty() and sim._near_building(e["pos"],target):job="build"
 elif e["order"]=="clear":
  var plot = sim.land_plot_by_id(e["target"])
  if not plot.is_empty() and e["pos"].distance_to(plot["area"].get_center())<42:job="food"
 elif e["order"]=="gather" and not e["returning"]:
  var deposit = sim.deposit_by_id(e["target"])
  if deposit.get("renewable",false):
   if deposit.get("phase","")=="sowing" and e["pos"].distance_to(deposit["pos"])<32:job="food"
   elif deposit.get("phase","")=="harvest" and e["harvest"]>0:job="food"
  elif e["harvest"]>0:job=deposit.get("kind","")
 if job in ["wood","industry","food","build"]:
  return "%s_%d" % [job,int(sim.elapsed*3.0+e["id"]*0.37)%2]
 return "idle"
func draw_worker(view,e):
 var texture = workers.get(worker_pose(view.sim,e),workers.get("idle"))
 if texture==null:return
 var dimensions = texture.get_size()*0.85
 var area = Rect2(e["pos"]-Vector2(dimensions.x/2,dimensions.y*0.92),dimensions)
 view.draw_texture_rect(texture,area,false)
 # Small team-colour shoulder sash keeps natural cloth colours readable.
 view.draw_line(e["pos"]+Vector2(3,-29),e["pos"]+Vector2(5,-24),view._team_color(e["team"],view.TEAM_BRIGHT),2.5,true)