"""Original code-native isometric medieval architecture; no external bitmap assets."""
from pathlib import Path
from html import escape
OUT=Path(__file__).resolve().parents[1]/'assets/rts/buildings'
OUT.mkdir(parents=True,exist_ok=True)
class Scene:
 def __init__(self,tier):
  self.t=tier;self.parts=[]
  self.wall=['#b39063','#c0b397','#d4cbb2'][tier-1];self.side=['#80613f','#968a73','#a69d87'][tier-1]
  self.roof_color=['#a68a49','#a26443','#48616a'][tier-1];self.roof_dark=['#756133','#70452f','#2e454e'][tier-1]
  self.parts.append('<ellipse cx="90" cy="137" rx="66" ry="16" fill="#13211a" opacity=".22"/>')
 def p(self,x,y,z=0):return (90+(x-y)*.95,108+(x+y)*.46-z)
 def poly(self,pts,fill,stroke='#443e30',width=.75,opacity=1):
  self.parts.append('<polygon points="'+' '.join(f'{x:.2f},{y:.2f}' for x,y in pts)+f'" fill="{fill}" stroke="{stroke}" stroke-width="{width}" opacity="{opacity}" stroke-linejoin="round"/>')
 def line(self,a,b,color='#514a3c',width=.7,opacity=1):
  self.parts.append(f'<path d="M{a[0]:.2f},{a[1]:.2f} L{b[0]:.2f},{b[1]:.2f}" fill="none" stroke="{color}" stroke-width="{width}" opacity="{opacity}"/>')
 def face(self,pts,fill,**kw):self.poly([self.p(*p) for p in pts],fill,**kw)
 def cube(self,x,y,w,d,h,z=0,light=None,dark=None):
  self.face([(x,y+d,z),(x+w,y+d,z),(x+w,y+d,z+h),(x,y+d,z+h)],light or self.wall)
  self.face([(x+w,y,z),(x+w,y+d,z),(x+w,y+d,z+h),(x+w,y,z+h)],dark or self.side)
  self.face([(x,y,z+h),(x+w,y,z+h),(x+w,y+d,z+h),(x,y+d,z+h)],'#c7b99a')
 def base(self,x,y,w,d):
  self.cube(x-2,y-2,w+4,d+4,4,0,'#aaa086','#817864')
  # Paving seams.
  for a in range(int(x),int(x+w),9):self.line(self.p(a,y+d+2,4),self.p(a+5,y+d+2,4),'#e0d1ac',.6)
 def wall_details(self,x,y,w,d,h,z=4):
  if self.t==1:
   for a in [x+2,x+w/2,x+w-2]:self.line(self.p(a,y+d,z),self.p(a,y+d,z+h),'#58462f',2)
   self.line(self.p(x,y+d,z+5),self.p(x+w,y+d,z+h-3),'#58462f',1.7)
   self.line(self.p(x+w,y+d,z+4),self.p(x+w,y,z+h-3),'#554530',1.5)
   for zz in range(8,int(h),6):
    self.line(self.p(x,y+d,z+zz),self.p(x+w,y+d,z+zz),'#e0b879',.6,.7)
    self.line(self.p(x+w,y,z+zz),self.p(x+w,y+d,z+zz),'#b79866',.6,.6)
  else:
   for row,zz in enumerate(range(4,int(h),7)):
    self.line(self.p(x,y+d,z+zz),self.p(x+w,y+d,z+zz),'#746c5a',.6,.7)
    self.line(self.p(x+w,y,z+zz),self.p(x+w,y+d,z+zz),'#635e52',.6,.6)
    for a in range(int(x)+4+(row%2)*5,int(x+w),10):self.line(self.p(a,y+d,z+zz),self.p(a,y+d,z+min(zz+7,h)),'#7f7765',.5,.7)
    for b in range(int(y)+4+(row%2)*5,int(y+d),10):self.line(self.p(x+w,b,z+zz),self.p(x+w,b,z+min(zz+7,h)),'#77705f',.5,.6)
   if self.t==3:
    for a in [x+1,x+w-3]:self.cube(a,y+d+.3,2.5,1.7,h+1,z,'#dfd7c0','#a89e87')
 def roof(self,x,y,w,d,z,r):
  # Gabled roof, with individually delineated thatch/tile courses.
  yy=y+d/2
  self.face([(x+w,y,z),(x+w,y+d,z),(x+w,yy,z+r)],self.side)
  self.face([(x-3,y-3,z),(x+w+3,y-3,z),(x+w+3,yy,z+r),(x-3,yy,z+r)],self.roof_dark)
  self.face([(x-3,yy,z+r),(x+w+3,yy,z+r),(x+w+3,y+d+3,z),(x-3,y+d+3,z)],self.roof_color)
  for j in range(1,6):
   u=j/6;cy=yy+(d/2+3)*u;cz=z+r*(1-u)
   self.line(self.p(x-3,cy,cz),self.p(x+w+3,cy,cz),'#e2c890' if self.t==1 else '#daa986' if self.t==2 else '#97a8a5',.7,.55)
  for a in range(int(x)-2,int(x+w+3),7):self.line(self.p(a,yy,z+r),self.p(a,y+d+3,z),self.roof_dark,.6,.4)
  self.line(self.p(x-4,yy,z+r),self.p(x+w+4,yy,z+r),'#d3b777' if self.t==3 else '#594a35',2)
 def opening(self,x,y,z=4,w=9,h=15,door=False):
  # Arch set in front wall with a sunlit stone reveal.
  a=self.p(x,y,z);b=self.p(x+w,y,z);c=self.p(x+w,y,z+h*.7);e=self.p(x,y,z+h*.7);mid=self.p(x+w/2,y,z+h+3)
  self.parts.append(f'<path d="M{a[0]:.2f},{a[1]:.2f} L{b[0]:.2f},{b[1]:.2f} L{c[0]:.2f},{c[1]:.2f} Q{mid[0]:.2f},{mid[1]:.2f} {e[0]:.2f},{e[1]:.2f} Z" fill="'+('#57432c' if door else '#233238')+'" stroke="#dfcdaa" stroke-width="1.1"/>')
  if door:
   for q in [w*.3,w*.65]:self.line(self.p(x+q,y,z+1),self.p(x+q,y,z+h*.75),'#94794e',.7)
   self.line(self.p(x+1,y,z+5),self.p(x+w-1,y,z+5),'#2e3029',1)
  else:
   self.line(self.p(x+w/2,y,z+2),self.p(x+w/2,y,z+h-2),'#c5b788',.75)
 def hall(self,x,y,w,d,h=26,r=15):
  self.base(x,y,w,d);self.cube(x,y,w,d,h,4);self.wall_details(x,y,w,d,h)
  self.opening(x+w*.43,y+d+.2,4,w=9,h=min(17,h-4),door=True)
  if w>30:
   self.opening(x+5,y+d+.3,h-8,w=6,h=9)
   self.opening(x+w-11,y+d+.3,h-8,w=6,h=9)
  self.roof(x,y,w,d,h+4,r)
 def flag(self,x,y,z):
  self.line(self.p(x,y,z),self.p(x,y,z+20),'#4c4535',1.4)
  self.face([(x,y,z+20),(x+13,y,z+17),(x+10,y,z+10),(x,y,z+12)],'#617f88',stroke='#d1bc83',width=.5)
  self.line(self.p(x+2,y,z+17),self.p(x+9,y,z+15),'#eddb9f',1.4)
 def crenels(self,x,y,w,d,z):
  self.cube(x-1,y-1,w+2,d+2,4,z,'#d3c6a7','#948b76')
  for a in range(int(x),int(x+w),8):self.cube(a,y+d-2,4,3,6,z+4,'#d8cdb4','#a09680')
  for b in range(int(y),int(y+d)-3,8):self.cube(x+w-2,b,3,4,6,z+4,'#c1b79f','#8d846f')
 def turret(self,x,y,w=16,d=17,h=45,roof=False):
  self.base(x,y,w,d);self.cube(x,y,w,d,h,4);self.wall_details(x,y,w,d,h)
  self.opening(x+w/2-2,y+d+.2,h-14,4,11)
  if roof:self.roof(x,y,w,d,h+4,15)
  else:self.crenels(x,y,w,d,h+4)
 def crate(self,x,y,z=4):
  self.cube(x,y,9,8,8,z,'#977b46','#685535')
  self.line(self.p(x,y+8,z),self.p(x+9,y+8,z+8),'#c6ad71',1)
  self.line(self.p(x+9,y+8,z),self.p(x,y+8,z+8),'#c6ad71',1)
 def barrel(self,x,y):
  self.cube(x,y,7,7,10,2,'#96794d','#6b5436')
  for z in [4,10]:
   self.line(self.p(x,y+7,z),self.p(x+7,y+7,z),'#474d46',1.4)
   self.line(self.p(x+7,y,z),self.p(x+7,y+7,z),'#474d46',1.4)
 def stall(self,x,y,w=23,d=14):
  self.cube(x,y,w,d,7,3,'#94703f','#6e5030')
  for a,b in [(x,y),(x+w,y),(x,y+d),(x+w,y+d)]:self.line(self.p(a,b,1),self.p(a,b,26),'#67503a',1.6)
  for i in range(5):
   a=x+w*i/5;b=x+w*(i+1)/5
   self.face([(a,y-2,28),(b,y-2,28),(b,y+d+2,23),(a,y+d+2,23)],'#b8a06a' if i%2 else '#747e55',stroke='#574e38',width=.5)
  for i in range(4):self.cube(x+3+i*4,y+d-3,3,3,3,10,'#b89f4d','#877031')
 def stairs(self,x,y,w=13):
  for i in range(3):self.cube(x,y+i*3,w,3,4-i,0,'#c1b291','#8d8169')
 def save(self,name):
  (OUT/name).write_text('<svg xmlns="http://www.w3.org/2000/svg" width="180" height="168" viewBox="0 0 180 168">\n'+''.join(self.parts)+'\n</svg>\n',encoding='utf-8')
def build(kind,t):
 s=Scene(t)
 if kind=='headquarters':
  if t>=2:s.hall(-35,-21,22,38,30 if t==2 else 37,18)
  s.hall(-15 if t>=2 else -27,-15,46 if t>=2 else 54,39,28+t*5,18+t*2)
  s.stairs(2,25,18)
  if t==3:
   s.turret(-34,21,15,16,47,True);s.turret(31,3,15,17,52,True)
  s.flag(11,-3,54+t*7)
  s.crate(-36,31)
 elif kind=='barracks':
  s.hall(-31,-23,58,34,25+t*3,17)
  if t>=2:s.hall(-35,10,22,25,21+t*3,14)
  if t==3:s.turret(29,-14,15,18,41,False)
  # Practice dummies and a rack of spears identify military production.
  for x in [1,14,27]:
   s.line(s.p(x,31,0),s.p(x,31,22),'#6c5034',2)
   s.line(s.p(x-5,31,15),s.p(x+5,31,15),'#866544',3)
   c=s.p(x,31,15);s.parts.append(f'<ellipse cx="{c[0]}" cy="{c[1]}" rx="3.8" ry="5" fill="#897852" stroke="#d3ba82"/>')
  s.flag(19,-12,50+t*4)
 elif kind=='market':
  if t==1:
   s.stall(-31,-15,28,22);s.stall(5,-19,27,21)
  else:
   s.hall(-30,-23,56,27,25+t*4,16)
   if t==3:s.turret(24,-24,15,18,53,True)
  s.stall(-20,18,35,19);s.barrel(23,16);s.crate(31,22);s.crate(31,33)
 elif kind=='tower':
  if t==1:
   for x,y in [(-15,-15),(15,-15),(-15,15),(15,15)]:s.line(s.p(x,y,0),s.p(x,y,57),'#6e5332',4)
   for z in [8,25]:
    s.line(s.p(-15,15,z),s.p(15,15,z+17),'#967948',2.5)
    s.line(s.p(15,-15,z),s.p(15,15,z+17),'#775e36',2.5)
   s.cube(-18,-18,36,36,14,48);s.wall_details(-18,-18,36,36,14,48);s.roof(-18,-18,36,36,62,22)
   for z in range(2,47,6):s.line(s.p(-4,19,z),s.p(4,19,z),'#bd9c64',1.5)
  else:
   if t==3:s.cube(-23,-23,46,46,11,0,'#bfb69e','#88836f')
   s.turret(-16,-16,32,32,70 if t==2 else 79,False)
   if t==3:
    s.cube(-21,13,5,10,28,3,'#cfc6ac','#958b74');s.cube(13,13,10,10,29,3,'#beb39a','#857f6c')
  s.flag(5,-5,87 if t==3 else 80)
 elif kind=='warehouse':
  s.hall(-33,-22,64,42,25+t*5,18)
  if t>=2:
   s.line(s.p(23,24,0),s.p(23,24,50),'#725c3c',2.8)
   s.line(s.p(23,24,49),s.p(35,32,49),'#725c3c',2.8)
   s.line(s.p(35,32,49),s.p(35,32,15),'#b6a980',1)
  if t==3:s.turret(-36,-26,18,19,48,True)
  s.crate(-27,29);s.crate(-16,29);s.crate(-26,29,12);s.barrel(4,31);s.barrel(13,31)
 elif kind=='estate':
  s.hall(-32,-24,30,28,20+t*3,16)
  s.hall(6,-8,30,27,24+t*4,17)
  if t>=2:s.hall(-31,14,26,25,19+t*3,16)
  if t==3:
   s.turret(6,-29,17,17,44,True)
   s.cube(8,31,12,10,8,0,'#beb092','#93826a')
   s.line(s.p(7,32,7),s.p(7,32,24),'#6d5539',1.5);s.line(s.p(21,32,7),s.p(21,32,24),'#6d5539',1.5)
   s.line(s.p(7,32,24),s.p(21,32,24),'#6d5539',2)
  s.barrel(-39,8)
 s.save(f'{kind}_{t}.svg')
for k in ['headquarters','barracks','market','tower','warehouse','estate']:
 for t in range(1,4):build(k,t)
print('Generated 18 original medieval building SVGs.')