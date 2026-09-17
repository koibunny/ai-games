extends Control

var species_id = "sp_002"
var tint = Color("9bcc78")
var phase = 0.0
var facing = 1.0
var alive = true

func _ready():
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _process(delta):
	phase += delta
	queue_redraw()

func _draw():
	var scale_size = minf(size.x/180.0,size.y/170.0)
	var center = Vector2(size.x*0.5,size.y*0.63)
	draw_set_transform(center,0,Vector2(scale_size*facing,scale_size))
	paint_ellipse(Vector2(0,38),Vector2(60,10),Color(0,0,0,0.18))
	var y = sin(phase*2.0)*3.0 if alive else 10.0
	draw_set_transform(center+Vector2(0,y*scale_size),0,Vector2(scale_size*facing,scale_size))
	var dark = tint.darkened(0.5)
	var pale = tint.lightened(0.3)
	match species_id:
		"sp_002":
			draw_line(Vector2(0,26),Vector2(0,-36),dark,8)
			leaf(Vector2(-3,12),Vector2(-49,-12),tint)
			leaf(Vector2(3,18),Vector2(48,-8),pale)
			for i in range(5):
				var v = Vector2.from_angle(float(i)*TAU/5.0-PI*0.5)*28
				draw_circle(v+Vector2(0,-45),24,Color("e5b596"))
			draw_circle(Vector2(0,-43),26,tint)
			eyes(Vector2(0,-43),dark)
			draw_arc(Vector2(0,-35),9,0.15,PI-0.15,12,dark,2)
		"sp_003":
			for x in [-30,25]: draw_line(Vector2(x,2),Vector2(x+3,33),dark,12)
			paint_ellipse(Vector2(-8,-5),Vector2(47,31),tint)
			draw_circle(Vector2(-14,-31),21,Color("c67549"))
			leaf(Vector2(-15,-29),Vector2(-4,-75),Color("f4c77a"))
			draw_line(Vector2(25,-9),Vector2(37,-46),tint,23)
			paint_ellipse(Vector2(40,-45),Vector2(25,18),pale)
			draw_circle(Vector2(48,-50),3,dark)
			draw_line(Vector2(30,-58),Vector2(23,-69),dark,7)
		"sp_004":
			for x in [-36,31]: draw_circle(Vector2(x,23),12,dark)
			draw_circle(Vector2(0,-7),47,dark)
			draw_circle(Vector2(0,-10),41,tint)
			for i in range(6):
				var v = Vector2.from_angle(float(i)*TAU/6)*25+Vector2(0,-10)
				draw_line(Vector2(0,-10),v,pale,3)
			draw_circle(Vector2(35,8),20,pale)
			eyes(Vector2(39,7),dark,0.7)
		"sp_006":
			paint_ellipse(Vector2(0,8),Vector2(24,33),Color("e7dcc1"))
			paint_ellipse(Vector2(0,-27),Vector2(57,36),tint)
			draw_line(Vector2(-51,-11),Vector2(51,-11),pale,8)
			for p in [Vector2(-29,-35),Vector2(8,-46),Vector2(31,-28)]: draw_circle(p,8,Color("e4eac9"))
			eyes(Vector2(0,10),dark)
		"sp_008":
			for side in [-1,1]:
				draw_line(Vector2(side*24,0),Vector2(side*51,-17),dark,7)
				draw_circle(Vector2(side*57,-27),19,tint)
				draw_line(Vector2(side*57,-41),Vector2(side*57,-21),dark,4)
				for j in range(3): draw_line(Vector2(side*22,j*9),Vector2(side*(40+j*2),j*9+9),dark,5)
			paint_ellipse(Vector2(0,-2),Vector2(35,29),tint)
			paint_ellipse(Vector2(0,-6),Vector2(25,17),pale)
			eyes(Vector2(0,-9),dark)
		"sp_011":
			paint_ellipse(Vector2(0,0),Vector2(40,35),tint)
			for x in [-27,27]: draw_circle(Vector2(x,-26),14,dark)
			paint_ellipse(Vector2(5,-4),Vector2(28,24),pale)
			eyes(Vector2(8,-10),dark)
			draw_circle(Vector2(10,3),6,Color("8c624e"))
			for x in [-32,30]:
				draw_circle(Vector2(x,23),14,dark)
				for i in range(3): draw_line(Vector2(x-6+i*6,28),Vector2(x-5+i*6,37),pale,3)
		"sp_015":
			var points = PackedVector2Array()
			for i in range(16): points.append(Vector2(i*7-52,sin(float(i)*0.4+phase)*15))
			draw_polyline(points,dark,29,true)
			draw_polyline(points,tint,22,true)
			for i in range(2,14,3): draw_circle(points[i],4,Color("eddf97"))
			draw_circle(points[15],18,pale)
			draw_circle(points[15]+Vector2(4,-5),3,dark)
			leaf(Vector2(-51,0),Vector2(-77,-20),tint)
		_:
			for side in [-1,1]:
				for i in range(3): draw_line(Vector2(side*20,i*12-13),Vector2(side*(43+i*3),i*13-7),dark,5)
			paint_ellipse(Vector2(0,0),Vector2(33,39),tint)
			draw_line(Vector2(0,-31),Vector2(0,30),dark,3)
			for y_pos in [-15,1,17]: draw_arc(Vector2(0,y_pos),25,0.1,PI-0.1,20,pale,3)
			draw_circle(Vector2(0,-33),18,pale)
			eyes(Vector2(0,-35),dark,0.8)
	if not alive: draw_line(Vector2(-16,-6),Vector2(16,6),dark,4)
	draw_set_transform(Vector2.ZERO)

func eyes(p: Vector2, color: Color, factor: float = 1.0):
	for x in [-9,9]:
		draw_circle(p+Vector2(x*factor,0),3.0*factor,color)
		draw_circle(p+Vector2(x*factor+1,-1),0.9*factor,Color("f9f4dc"))

func leaf(base: Vector2, tip: Vector2, color: Color):
	var direction = tip-base
	var normal = Vector2(-direction.y,direction.x).normalized()*13
	draw_colored_polygon(PackedVector2Array([base,base+direction*0.4+normal,tip,base+direction*0.5-normal]),color)

func paint_ellipse(center: Vector2, radius: Vector2, color: Color):
	var points = PackedVector2Array()
	for i in range(40): points.append(center+Vector2(cos(i*TAU/40)*radius.x,sin(i*TAU/40)*radius.y))
	draw_colored_polygon(points,color)
