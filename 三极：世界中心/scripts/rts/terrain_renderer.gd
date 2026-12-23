extends RefCounted
const SAMPLE = 8.0
const CHUNK = 512.0
var _map = null
var _revision = -1
var _texture = null
var _size = Vector2.ZERO
var _cols = 0
var _rows = 0
var _heights = PackedFloat32Array()
var _flags = PackedByteArray()
var _chunks = []
var _chunk_cols = 0
var _bridges = []

func draw(view):
	if not _ensure(view): return
	view.draw_texture_rect(_texture,Rect2(Vector2.ZERO,_size),false)
	var visible = Rect2(view.to_world(Vector2.ZERO),view.size/view.zoom).grow(80)
	for chunk in _chunks:
		if not chunk["bounds"].intersects(visible): continue
		for row in [["shore",Color(0.64,0.62,0.42,0.6),2.0],["water",Color(0.68,0.83,0.78,0.16+sin(view.sim.elapsed*0.7)*0.03),1.0],["grass",Color(0.17,0.26,0.11,0.4),1.0],["light",Color(0.62,0.67,0.32,0.3),1.0]]:
			if not chunk[row[0]].is_empty(): view.draw_multiline(chunk[row[0]],row[1],row[2],true)
		for rock in chunk["rocks"]:
			view.draw_colored_polygon(rock["body"],Color(0.35,0.35,0.27))
			view.draw_colored_polygon(rock["top"],Color(0.58,0.56,0.42))
	for bridge in _bridges:
		if bridge.grow(12).intersects(visible): _draw_bridge(view,bridge)

func draw_minimap(view,area):
	if not _ensure(view): return
	view.draw_texture_rect(_texture,area,false)
	for bridge in _bridges:
		view.draw_rect(Rect2(area.position+bridge.position/_size*area.size,bridge.size/_size*area.size),Color(0.72,0.65,0.43))

func _ensure(view):
	var terrain = view.sim.terrain_map
	if terrain.map_id != "highlands": return false
	if _texture != null and _map == terrain and _revision == terrain.revision: return true
	_size = view.sim.world_size()
	_cols = ceili(_size.x/SAMPLE)
	_rows = ceili(_size.y/SAMPLE)
	_heights.resize(_cols*_rows)
	_flags.resize(_cols*_rows)
	_bridges = terrain.bridges.duplicate()
	var broad = FastNoiseLite.new()
	broad.seed = 71839
	broad.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	broad.frequency = 0.009
	broad.fractal_octaves = 3
	var fine = FastNoiseLite.new()
	fine.seed = 29071
	fine.frequency = 0.12
	fine.fractal_octaves = 2
	var bitmap = Image.create(_cols,_rows,false,Image.FORMAT_RGB8)
	for y in range(_rows):
		for x in range(_cols):
			var p = Vector2(x+0.5,y+0.5)*SAMPLE
			var i = y*_cols+x
			_heights[i] = terrain.height_at(p)
			_flags[i] = int(terrain.is_water(p)) | (int(terrain.is_cliff(p)) << 1)
			bitmap.set_pixel(x,y,terrain.paint_color(p))
	for y in range(_rows):
		for x in range(_cols):
			var p = Vector2(x+0.5,y+0.5)*SAMPLE
			var i = y*_cols+x
			var h = _heights[i]
			var c = bitmap.get_pixel(x,y)
			var noise = broad.get_noise_2d(p.x,p.y)
			var grain = fine.get_noise_2d(p.x,p.y)
			var shade = 1.0
			if _water(x,y):
				c = c.lerp(Color(0.12,0.34,0.37),0.2)
				if not _water(x-2,y) or not _water(x+2,y) or not _water(x,y-2) or not _water(x,y+2):
					c = c.lerp(Color(0.31,0.46,0.38),0.3)
				shade = 1+noise*0.055+sin(p.x*0.054+p.y*0.019+noise*3)*0.012
			else:
				var dx = (_height(x-1,y)-_height(x+1,y))/(2*SAMPLE)
				var dy = (_height(x,y-1)-_height(x,y+1))/(2*SAMPLE)
				var normal = Vector3(dx*3.8,dy*3.8,1).normalized()
				shade = clampf(0.63+normal.dot(Vector3(-0.48,-0.62,0.62).normalized())*0.56,0.40,1.28)
				var occlusion = 0.0
				for distance in [2,4,7]:
					occlusion = maxf(occlusion,(_height(x-distance,y-distance)-h)*2.5-distance*SAMPLE*0.72)
				shade *= 1-clampf(occlusion/130,0,0.27)
				if (_flags[i] & 2) != 0:
					var bedding = sin(h*0.105+noise*0.25)
					var stone = Color(0.43,0.42,0.31).lerp(Color(0.58,0.55,0.40),clampf(h/210,0,0.65))
					c = c.lerp(stone,0.83)
					shade *= 0.93+bedding*0.075+grain*0.07
					if bedding < -0.9: shade *= 0.86
				else:
					c = c.lerp(Color(0.5,0.48,0.26),clampf((noise-0.1)*0.21,0,0.11))
					shade *= 1+noise*0.08+grain*0.045
					if _water(x-2,y) or _water(x+2,y) or _water(x,y-2) or _water(x,y+2): c = c.lerp(Color(0.57,0.53,0.32),0.27)
			bitmap.set_pixel(x,y,Color(clampf(c.r*shade,0,1),clampf(c.g*shade,0,1),clampf(c.b*shade,0,1)))
	bitmap.generate_mipmaps()
	_texture = ImageTexture.create_from_image(bitmap)
	_make_chunks()
	_cache_shores()
	_cache_details(terrain)
	_map = terrain
	_revision = terrain.revision
	return true

func _make_chunks():
	_chunks.clear()
	_chunk_cols = ceili(_size.x/CHUNK)
	for y in range(ceili(_size.y/CHUNK)):
		for x in range(_chunk_cols):
			_chunks.append({"bounds":Rect2(Vector2(x,y)*CHUNK,Vector2(CHUNK,CHUNK)).grow(24),"shore":PackedVector2Array(),"water":PackedVector2Array(),"grass":PackedVector2Array(),"light":PackedVector2Array(),"rocks":[]})
func _chunk(p):
	return _chunks[clampi(floori(p.y/CHUNK)*_chunk_cols+clampi(floori(p.x/CHUNK),0,_chunk_cols-1),0,_chunks.size()-1)]
func _line(p,key,a,b):
	var chunk = _chunk(p)
	var lines = chunk[key]
	lines.append(a)
	lines.append(b)
	chunk[key] = lines
func _cache_shores():
	for y in range(_rows-1):
		for x in range(_cols-1):
			var a = _water(x,y)
			var b = _water(x+1,y)
			var c = _water(x+1,y+1)
			var d = _water(x,y+1)
			if a == b and b == c and c == d: continue
			var p = Vector2(x+0.5,y+0.5)*SAMPLE
			var edges = []
			if a != b: edges.append(p+Vector2(SAMPLE/2,0))
			if b != c: edges.append(p+Vector2(SAMPLE,SAMPLE/2))
			if c != d: edges.append(p+Vector2(SAMPLE/2,SAMPLE))
			if d != a: edges.append(p+Vector2(0,SAMPLE/2))
			if edges.size() >= 2: _line(p,"shore",edges[0],edges[1])
			if edges.size() == 4: _line(p,"shore",edges[2],edges[3])
func _cache_details(terrain):
	for y in range(36,int(_size.y),72):
		for x in range(36,int(_size.x),72):
			var seed_pos = Vector2(x,y)
			var r = _hash(seed_pos,1)
			var p = seed_pos+Vector2(r-0.5,_hash(seed_pos,2)-0.5)*42
			if terrain.is_bridge(p): continue
			if terrain.is_water(p):
				var a = p-Vector2(8+r*19,1.3)
				var b = p+Vector2(8+r*19,1.3)
				if r < 0.56 and terrain.is_water(a) and terrain.is_water(b): _line(p,"water",a,b)
			elif terrain.is_cliff(p):
				if r < 0.7:
					var body = PackedVector2Array([p+Vector2(-8,-1),p+Vector2(-4,-6),p+Vector2(3,-5),p+Vector2(8,0),p+Vector2(4,5),p+Vector2(-5,4)])
					_chunk(p)["rocks"].append({"body":body,"top":PackedVector2Array([body[0],body[1],body[2],p+Vector2(2,-0.5)])})
			elif r >= 0.28:
				for blade in range(3):
					var base = p+Vector2((blade-1)*3,r*2)
					var tip = base+Vector2((_hash(p,blade+4)-0.5)*5,-4-r*6)
					_line(p,"grass",base,tip)
					if blade == 1: _line(p,"light",base.lerp(tip,0.55)+Vector2(1,0),tip+Vector2(1,0))
func _draw_bridge(view,area):
	view.draw_rect(Rect2(area.position+Vector2(3,5),area.size),Color(0.08,0.13,0.10,0.45))
	view.draw_rect(area.grow(3),Color(0.30,0.30,0.23))
	view.draw_rect(area,Color(0.46,0.39,0.26))
	for x in range(int(area.position.x),int(area.end.x),13):
		view.draw_line(Vector2(x,area.position.y+3),Vector2(x,area.end.y-3),Color(0.23,0.21,0.14,0.75),1.3,true)
		view.draw_line(Vector2(x+1,area.position.y+3),Vector2(x+1,area.end.y-3),Color(0.70,0.59,0.38,0.35),1,true)
	for x in [area.position.x,area.end.x]:
		view.draw_rect(Rect2(Vector2(x-7,area.position.y-5),Vector2(15,area.size.y+10)),Color(0.47,0.46,0.35))
	for y in [area.position.y+3,area.end.y-3]:
		view.draw_line(Vector2(area.position.x,y),Vector2(area.end.x,y),Color(0.24,0.22,0.14),5,true)
		view.draw_line(Vector2(area.position.x,y-1),Vector2(area.end.x,y-1),Color(0.69,0.6,0.4),1.5,true)
		for x in range(int(area.position.x),int(area.end.x)+1,35):
			view.draw_rect(Rect2(Vector2(x-3,y-4),Vector2(6,8)),Color(0.32,0.28,0.18))
			view.draw_rect(Rect2(Vector2(x-3,y-4),Vector2(6,2)),Color(0.72,0.64,0.44))
func _height(x,y): return _heights[clampi(y,0,_rows-1)*_cols+clampi(x,0,_cols-1)]
func _water(x,y): return (_flags[clampi(y,0,_rows-1)*_cols+clampi(x,0,_cols-1)] & 1) != 0
func _hash(p,salt): return fposmod(sin(p.x*12.9898+p.y*78.233+salt*37.719)*43758.5453,1)
