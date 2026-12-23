extends RefCounted
const CACHE_STEP = 32.0
const NAV_STEP = 16.0
const HOME_POINTS = [Vector2(700,900), Vector2(5700,900), Vector2(5700,2940), Vector2(700,2940)]
var map_id = "classic"
var revision = 0
var map_size = Vector2(2400,1440)
var bridges = []
var ridges = []
var solid_cells = []
var _hills = []
var _cache_size = Vector2i.ZERO
var _height_samples = PackedFloat32Array()
var _grades = PackedFloat32Array()
var _cliff_flags = PackedByteArray()
var _land_colors = PackedColorArray()

func configure(id):
	var selected = "highlands" if id == "highlands" else "classic"
	if selected == map_id and not _height_samples.is_empty(): return
	map_id = selected
	map_size = Vector2(6400,3840) if map_id == "highlands" else Vector2(2400,1440)
	bridges.clear()
	ridges.clear()
	solid_cells.clear()
	_hills.clear()
	_height_samples.clear()
	_grades.clear()
	_cliff_flags.clear()
	_land_colors.clear()
	if map_id == "highlands":
		for y in [730.0,1920.0,3120.0]:
			bridges.append(Rect2(_river_center(y)-270,y-54,540,108))
		for row in [[1400,850,560,160,58],[4980,860,590,180,64],[1400,2920,570,180,62],[5010,2890,550,160,56],[2420,1480,620,210,84],[4160,2210,650,220,90],[2210,2810,470,160,64],[4330,1040,520,190,78]]:
			_hills.append({"center":Vector2(row[0],row[1]),"radius":float(row[2]),"plateau":float(row[3]),"height":float(row[4])})
		for row in [[2020,180,2440,520,70,140],[1980,2000,2430,2320,80,148],[4260,400,4520,670,72,140],[4100,3070,4570,3390,84,150]]:
			ridges.append({"a":Vector2(row[0],row[1]),"b":Vector2(row[2],row[3]),"width":float(row[4]),"height":float(row[5])})
	else:
		bridges = [Rect2(768,276,112,68),Rect2(768,610,112,76)]
	_build_surface_cache()
	_build_solid_cells()
	revision += 1

func height_at(p):
	if map_id != "highlands" or _height_samples.is_empty() or _inside_home_radius(p,300): return 0.0
	var gx = clampf(p.x / CACHE_STEP,0,_cache_size.x)
	var gy = clampf(p.y / CACHE_STEP,0,_cache_size.y)
	var x = clampi(floori(gx),0,_cache_size.x-1)
	var y = clampi(floori(gy),0,_cache_size.y-1)
	return lerpf(lerpf(_height_samples[_sample_index(x,y)],_height_samples[_sample_index(x+1,y)],gx-x),lerpf(_height_samples[_sample_index(x,y+1)],_height_samples[_sample_index(x+1,y+1)],gx-x),gy-y)

func is_water(p):
	if _outside_map(p) or is_bridge(p): return false
	if map_id == "classic": return p.x > 784 and p.x < 864
	if _inside_home_radius(p,650): return false
	return absf(p.x-_river_center(p.y)) <= _river_half_width(p.y)

func is_cliff(p):
	if _outside_map(p): return true
	if map_id != "highlands" or _cliff_flags.is_empty() or is_bridge(p) or _inside_home_radius(p,650): return false
	return _cliff_flags[_cell_index(p)] != 0

func is_bridge(p):
	return bridges.any(func(b): return p.x >= b.position.x and p.x <= b.end.x and p.y >= b.position.y and p.y <= b.end.y)

func movement_factor(p):
	if map_id != "highlands" or _grades.is_empty() or is_bridge(p) or _inside_home_radius(p,300): return 1.0
	return lerpf(1.0,0.78,clampf(_grades[_cell_index(p)]/0.30,0,1))

func footprint_reason(area):
	if map_id != "highlands": return ""
	if not Rect2(Vector2.ZERO,map_size).encloses(area): return "建筑占地超出地图边界。"
	for bridge in bridges:
		if area.intersects(bridge): return "桥梁通道不能建设，请保持过河通路。"
	var low = INF
	var high = -INF
	for y in range(ceili(area.size.y/NAV_STEP)+1):
		for x in range(ceili(area.size.x/NAV_STEP)+1):
			var p = area.position + Vector2(minf(x*NAV_STEP,area.size.x),minf(y*NAV_STEP,area.size.y))
			if is_water(p): return "此处跨越河道，请选择陆地。"
			if is_cliff(p): return "此处是陡峭山脊，无法建设。"
			var h = height_at(p)
			low = minf(low,h)
			high = maxf(high,h)
			if high-low > 10: return "地面高差过大，请移到山顶平台或平地。"
	return ""

func paint_color(p):
	var noise = _texture_noise(floori(p.x/8),floori(p.y/8))
	if is_water(p): return Color(0.17+noise*0.018,0.36+noise*0.022,0.43+noise*0.022)
	if _land_colors.is_empty(): return Color(0.30,0.40,0.24)
	var gx = clampf(p.x/CACHE_STEP-0.5,0,_cache_size.x-1)
	var gy = clampf(p.y/CACHE_STEP-0.5,0,_cache_size.y-1)
	var x = clampi(floori(gx),0,_cache_size.x-2)
	var y = clampi(floori(gy),0,_cache_size.y-2)
	var i = y*_cache_size.x+x
	var c = _land_colors[i].lerp(_land_colors[i+1],gx-x).lerp(_land_colors[i+_cache_size.x].lerp(_land_colors[i+_cache_size.x+1],gx-x),gy-y)
	return Color(clampf(c.r+noise*0.012,0,1),clampf(c.g+noise*0.012,0,1),clampf(c.b+noise*0.012,0,1))

func _build_surface_cache():
	_cache_size = Vector2i(ceili(map_size.x/CACHE_STEP),ceili(map_size.y/CACHE_STEP))
	_height_samples.resize((_cache_size.x+1)*(_cache_size.y+1))
	_grades.resize(_cache_size.x*_cache_size.y)
	_cliff_flags.resize(_grades.size())
	_land_colors.resize(_grades.size())
	for y in range(_cache_size.y+1):
		for x in range(_cache_size.x+1): _height_samples[_sample_index(x,y)] = _raw_height(Vector2(x,y)*CACHE_STEP)
	for y in range(_cache_size.y):
		for x in range(_cache_size.x):
			var i = y*_cache_size.x+x
			var center = Vector2(x+0.5,y+0.5)*CACHE_STEP
			var h00 = _height_samples[_sample_index(x,y)]
			var h10 = _height_samples[_sample_index(x+1,y)]
			var h01 = _height_samples[_sample_index(x,y+1)]
			var h11 = _height_samples[_sample_index(x+1,y+1)]
			var dx = ((h10+h11)-(h00+h01))/(2*CACHE_STEP)
			var dy = ((h01+h11)-(h00+h10))/(2*CACHE_STEP)
			var grade = Vector2(dx,dy).length()
			var height = (h00+h10+h01+h11)*0.25
			_grades[i] = grade
			var cliff = map_id == "highlands" and not _inside_home_radius(center,650) and not is_bridge(center) and (_inside_ridge_spine(center) or grade > 0.65)
			_cliff_flags[i] = int(cliff)
			var c = Color(0.30,0.40,0.24).lerp(Color(0.45,0.44,0.30),clampf(height/150,0,1)*0.75)
			if cliff: c = c.lerp(Color(0.43,0.43,0.38),0.8)
			var shade = clampf(0.98+dx*0.21+dy*0.29,0.70,1.16)
			var noise = _texture_noise(x,y)*0.025
			_land_colors[i] = Color(clampf(c.r*shade+noise,0,1),clampf(c.g*shade+noise,0,1),clampf(c.b*shade+noise,0,1))

func _build_solid_cells():
	for y in range(ceili(map_size.y/NAV_STEP)):
		for x in range(ceili(map_size.x/NAV_STEP)):
			var p = Vector2(x+0.5,y+0.5)*NAV_STEP
			if is_water(p) or is_cliff(p): solid_cells.append(Vector2i(x,y))

func _raw_height(p):
	if map_id != "highlands": return 0.0
	var home_distance = INF
	for home in HOME_POINTS: home_distance = minf(home_distance,p.distance_to(home))
	if home_distance <= 300 or is_bridge(p): return 0.0
	var height = 0.0
	for hill in _hills:
		var distance = p.distance_to(hill["center"])
		if distance < hill["radius"]: height = maxf(height,hill["height"]*(1-_smooth(hill["plateau"],hill["radius"],distance)))
	for ridge in ridges:
		var distance = _segment_distance(p,ridge["a"],ridge["b"])
		height = maxf(height,ridge["height"]*(1-_smooth(ridge["width"]*0.25,ridge["width"]*2.5,distance)))
	var river_distance = absf(p.x-_river_center(p.y))
	var width = _river_half_width(p.y)
	return clampf(height*_smooth(width+12,width+120,river_distance)*_smooth(300,450,home_distance),0,150)

func _inside_ridge_spine(p):
	return ridges.any(func(r): return _segment_distance(p,r["a"],r["b"]) <= r["width"]*1.18)
func _river_center(y): return 3200+sin(y*0.0019+0.20)*210+sin(y*0.0053+0.65)*90
func _river_half_width(y): return 76+sin(y*0.0032+1.1)*15+sin(y*0.0077)*8
func _inside_home_radius(p,radius):
	return HOME_POINTS.any(func(home): return p.distance_squared_to(home) <= radius*radius)
func _outside_map(p): return p.x < 0 or p.y < 0 or p.x > map_size.x or p.y > map_size.y
func _sample_index(x,y): return y*(_cache_size.x+1)+x
func _cell_index(p): return clampi(floori(p.y/CACHE_STEP),0,_cache_size.y-1)*_cache_size.x+clampi(floori(p.x/CACHE_STEP),0,_cache_size.x-1)
func _segment_distance(p,a,b): return p.distance_to(Geometry2D.get_closest_point_to_segment(p,a,b))
func _smooth(a,b,value):
	var t = clampf((value-a)/(b-a),0,1)
	return t*t*(3-2*t)
func _texture_noise(x,y): return float((x*73+y*151+x*y*17+95)%257)/256-0.5
