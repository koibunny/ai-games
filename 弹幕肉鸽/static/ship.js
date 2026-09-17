/* 同一套程序化船体用于机库展示和实战，不依赖外部图片。 */
let showcaseState='cruise';
function renderPlayerShip(g,x,y,t,p,scale=1){
  const critical=p.hp/p.maxhp<=.3,shield=p.shield>0,hit=p.hurtT>0;
  const tier=Math.min(3,Math.floor((p.order?.length||0)/5));
  const upgraded=(p.evolutions?.length||0)>0,shoot=p.muzzle>0;
  const energy=critical?'#ff805e':upgraded?'#cab1ff':'#7df6ed';
  g.save();g.translate(x,y);g.scale(scale,scale);g.rotate((p.bank||0)*.16);
  g.lineJoin='round';g.lineCap='round';
  const poly=(pts,fill,stroke='#304a61',width=1)=>{g.beginPath();g.moveTo(pts[0],pts[1]);for(let i=2;i<pts.length;i+=2)g.lineTo(pts[i],pts[i+1]);g.closePath();if(fill){g.fillStyle=fill;g.fill();}if(stroke){g.strokeStyle=stroke;g.lineWidth=width;g.stroke();}};
  const line=(pts,col,w=1)=>{g.beginPath();g.moveTo(pts[0],pts[1]);for(let i=2;i<pts.length;i+=2)g.lineTo(pts[i],pts[i+1]);g.strokeStyle=col;g.lineWidth=w;g.stroke();};
  // 两条独立喷流随推力伸长；危急时一侧会不稳定。
  for(const side of [-1,1]){const len=13+(p.thrust||0)*14+(shoot?7:0)+Math.sin(t*32+side)*2;
    const flame=g.createLinearGradient(0,16,0,16+len);flame.addColorStop(0,'#d9fffa');flame.addColorStop(.2,energy);flame.addColorStop(1,'rgba(50,198,222,0)');
    const fx=side*8;poly([fx-3,15,fx+3,15,fx+2,25,fx,16+len,fx-2,25],flame,null);
    if(critical){for(let i=0;i<4;i++){const q=(t*.9+i*.23)%1;g.fillStyle='rgba(109,121,140,'+(.24*(1-q))+')';g.beginPath();g.arc(fx+Math.sin(q*9+i)*4,24+q*28,2+q*4,0,Math.PI*2);g.fill();}}
  }
  // 护盾在机体后绘制，受击时出现六边形网格与定向冲击。
  if(shield||p.shieldHit>0){const r=33+Math.sin(t*2)*.5;
    const halo=g.createRadialGradient(0,0,23,0,0,r);halo.addColorStop(0,'rgba(74,230,240,0)');halo.addColorStop(1,'rgba(74,230,240,'+(p.shieldHit>0?.3:.08)+')');
    g.fillStyle=halo;g.beginPath();g.arc(0,0,r,0,Math.PI*2);g.fill();g.strokeStyle=p.shieldHit>0?'#edffff':'rgba(106,246,237,.65)';g.lineWidth=p.shieldHit>0?1.6:.8;g.stroke();
    for(let i=0;i<6;i++){const a=t*.25+i*Math.PI/3;g.beginPath();g.arc(0,0,r+2,a,a+.35);g.stroke();}
    if(p.shieldHit>0)poly([0,-34,29,-17,29,17,0,34,-29,17,-29,-17],null,'rgba(174,255,249,.7)',.8);
  }
  // 强化后机翼展开：外侧挂架、双层翼片及独立能源导轨。
  const spread=shoot?2:0;
  for(const side of [-1,1]){g.save();g.scale(side,1);
    if(tier>=1)poly([11,-4,25+tier*2,-8-spread,30+tier*2,11,21,16,13,9], '#25384e','#55758d');
    if(tier>=2){poly([23,-1,33,-13,35,14,27,18], '#7c95a9','#bdd6e0');line([31,-8,32,10],energy,1.4);}
    poly([5,-10,13,-6,25+spread,10,23+spread,17,11,12,5,6], '#b5cbd8','#304b65');
    poly([9,-5,13,-4,22+spread,11,14,8], '#e7f3f4',null);
    poly([7,7,15,11,12,20,7,17], '#60798f');
    poly([16,-9,20,-9,21,10,16,12], '#344c64','#97b7c8');
    g.fillStyle='#0c1d32';g.fillRect(16.6,-11,2.9,4);g.fillStyle=energy;g.fillRect(17.2,-10,1.6,2);
    line([12,2,20,11], '#588197',.7);line([21,10,23,13],energy,1.4);
    if(shoot){const muzzle=g.createRadialGradient(18,-13,0,18,-13,7);muzzle.addColorStop(0,'#fff9d6');muzzle.addColorStop(.35,'#b0ffef');muzzle.addColorStop(1,'rgba(82,247,232,0)');g.fillStyle=muzzle;g.fillRect(11,-20,14,14);}
    g.restore();
  }
  const body=g.createLinearGradient(-7,0,7,0);body.addColorStop(0,'#849eaf');body.addColorStop(.43,'#f2fbfa');body.addColorStop(.52,'#dbecef');body.addColorStop(1,'#637e95');
  poly([0,-29,5,-17,7,-2,6,14,3,18,-3,18,-6,14,-7,-2,-5,-17],hit?'#ffd0bc':body,'#263e55',1.15);
  poly([0,-28,2,-18,0,-15,-2,-18], '#42617a','#b1d1db',.6);
  const glass=g.createLinearGradient(0,-15,0,2);glass.addColorStop(0,'#d5fff6');glass.addColorStop(.28,energy);glass.addColorStop(1,'#12374e');
  poly([0,-17,3.6,-9,3,0,0,3,-3,0,-3.6,-9],glass,'#2c546b',.8);
  line([-1.2,-12,-1.7,-5,-.8,-1], '#effffb',.7);
  poly([-2,5,2,5,2,13,-2,13],'#183647',null);g.fillStyle=energy;g.fillRect(-.8,6,1.6,5);
  for(const side of [-1,1]){poly([side*5,9,side*11,9,side*12,18,side*5,18],'#3c526a','#7e9fae',.6);g.fillStyle=energy;g.fillRect(side<0?-10:6,16,4,1.5);}
  // 肉眼可读的状态层：装甲裂纹、翼灯、核心脉冲。
  if(critical){line([-5,1,-1,4,-4,7,-1,10],'#321e23',1.1);line([6,-4,2,-1,5,3],'#805448',.7);}
  for(const side of [-1,1]){g.fillStyle=critical?(Math.sin(t*10)>0?'#ff685b':'#673c3f'):energy;g.beginPath();g.arc(side*(23+spread),12,1.2,0,Math.PI*2);g.fill();}
  if(upgraded||p.upgradeT>0){g.strokeStyle='rgba(189,164,255,'+(.25+.18*Math.sin(t*3))+')';g.lineWidth=.8;g.setLineDash([3,5]);g.beginPath();g.arc(0,0,41,t*.35,t*.35+Math.PI*2);g.stroke();g.setLineDash([]);
    for(let i=0;i<3;i++){const a=t+i*Math.PI*2/3;poly([Math.cos(a)*40,Math.sin(a)*40-2,Math.cos(a)*40+2,Math.sin(a)*40,Math.cos(a)*40,Math.sin(a)*40+2,Math.cos(a)*40-2,Math.sin(a)*40], '#d1bbff',null);}}
  // 受弹判定点始终可见，外观变化不改变判定半径。
  g.fillStyle='#ecffff';g.beginPath();g.arc(0,0,1.3,0,Math.PI*2);g.fill();
  if(typeof keys!=='undefined'&&keys.shift){g.strokeStyle='#b2ffec';g.lineWidth=.75;g.beginPath();g.arc(0,0,p.r,0,Math.PI*2);g.stroke();}
  g.restore();
}
function drawHangar(){
  const cv=document.getElementById('hangar');if(!cv)return;const rect=cv.getBoundingClientRect();if(!rect.width||!rect.height)return;
  const dpr=Math.min(devicePixelRatio||1,2);if(cv.width!==Math.round(rect.width*dpr)||cv.height!==Math.round(rect.height*dpr)){cv.width=Math.round(rect.width*dpr);cv.height=Math.round(rect.height*dpr);}
  const g=cv.getContext('2d'),w=rect.width,h=rect.height,t=performance.now()/1000;g.setTransform(dpr,0,0,dpr,0,0);g.clearRect(0,0,w,h);
  const cx=w*.5,cy=h*.48,r=Math.min(w*.35,h*.4);
  const halo=g.createRadialGradient(cx,cy,8,cx,cy,r*1.5);halo.addColorStop(0,'rgba(42,184,191,.12)');halo.addColorStop(1,'rgba(6,16,29,0)');g.fillStyle=halo;g.fillRect(0,0,w,h);
  g.strokeStyle='rgba(143,208,222,.13)';g.lineWidth=1;for(const m of [.72,1,1.23]){g.beginPath();g.arc(cx,cy,r*m,0,Math.PI*2);g.stroke();}
  for(let i=0;i<60;i++){const a=i*Math.PI/30;const l=i%5===0?8:3;g.beginPath();g.moveTo(cx+Math.cos(a)*r,cy+Math.sin(a)*r);g.lineTo(cx+Math.cos(a)*(r+l),cy+Math.sin(a)*(r+l));g.stroke();}
  g.setLineDash([2,7]);g.beginPath();g.moveTo(cx,cy-r*1.35);g.lineTo(cx,cy+r*1.35);g.moveTo(cx-r*1.35,cy);g.lineTo(cx+r*1.35,cy);g.stroke();g.setLineDash([]);
  const p={hp:4,maxhp:4,shield:0,hurtT:0,shieldHit:0,upgradeT:0,muzzle:0,thrust:.2,bank:Math.sin(t*.8)*.3,order:[],evolutions:[],r:6};
  if(showcaseState==='fire'){p.muzzle=.1;p.thrust=.8;p.order=Array(7).fill('');}
  if(showcaseState==='shield'){p.shield=3;p.shieldHit=Math.sin(t*2)>.85?.3:0;}
  if(showcaseState==='hit'){p.hurtT=Math.sin(t*8)>0?.5:0;}
  if(showcaseState==='critical')p.hp=1;
  if(showcaseState==='evolved'){p.order=Array(16).fill('');p.evolutions=['crystal'];p.upgradeT=1;p.muzzle=.1;}
  renderPlayerShip(g,cx,cy+Math.sin(t*1.4)*3,t,p,Math.min(w/160,h/120));
  g.font='10px ui-monospace, monospace';g.fillStyle='#7695a7';g.fillText('AIRFRAME  /  A-01',18,28);g.fillText('REACTOR ONLINE',18,h-24);
  g.textAlign='right';g.fillStyle='#8de9dc';g.fillText('● LIVE PREVIEW',w-18,28);g.fillStyle='#7695a7';g.fillText('HITBOX  Ø 12',w-18,h-24);g.textAlign='left';
}
