/* 敌舰船体仅缓存静态装甲；喷流、磁轨、核心与开火反馈实时叠加。
   坐标以判定半径 40 为基准，所有视觉装饰均不参与碰撞。图鉴与实战共用。 */
const ENEMY_VISUALS={
  grunt:{name:'锥锋突击机',role:'突击 / ARROWHEAD',color:'#e0a24a',drive:12,core:5},
  zig:{name:'裂翼游弋机',role:'游弋 / SWITCHBLADE',color:'#7fd0ff',drive:22,core:3},
  shooter:{name:'赤焰炮艇',role:'点射 / RAILGUN',color:'#ff8f6b',drive:16,core:7},
  spread:{name:'紫棘散射舰',role:'散射 / TRIDENT',color:'#c78bff',drive:26,core:5},
  warden:{name:'霜环守卫',role:'霜环 / BULWARK',color:'#72e5f2',drive:24,core:5},
  lancer:{name:'赤曜长矛',role:'赤曜 / LANCER',color:'#ff9676',drive:13,core:0},
  oracle:{name:'虚数先知',role:'虚数 / ORACLE',color:'#b8a1ff',drive:18,core:0},
  elite:{name:'鎏金督军',role:'精英 / OVERSEER',color:'#ffcf6b',drive:30,core:6},
  boss1:{name:'环月 · 塞勒涅',role:'BOSS / SELENE',color:'#8fd0ff',drive:16,core:0},
  boss2:{name:'螺旋之眼',role:'BOSS / HELIX',color:'#c78bff',drive:18,core:0},
  boss3:{name:'裁决者 · 零号',role:'BOSS / JUDICATOR',color:'#ff8f6b',drive:37,core:0},
  final:{name:'文明旗舰',role:'旗舰 / SOVEREIGN',color:'#ffd36b',drive:42,core:0}
};
const enemyHullCache=new Map();
function enemyVisualKind(e){return e.boss?(e.bossKind||'boss1'):(e.elite?'elite':e.t);}
function enemyHullSprite(kind,color,flash){
  const key=kind+color+(flash?'hit':'');
  if(enemyHullCache.has(key))return enemyHullCache.get(key);
  const c=document.createElement('canvas');c.width=c.height=320;
  const g=c.getContext('2d');g.translate(160,160);g.scale(2,2);
  g.lineJoin='round';g.lineCap='round';
  const metal=g.createLinearGradient(-42,-36,35,40);
  metal.addColorStop(0,'#73889d');metal.addColorStop(.32,'#34485e');metal.addColorStop(.65,'#172536');metal.addColorStop(1,'#48627a');
  const pale=g.createLinearGradient(-30,-40,30,40);
  pale.addColorStop(0,'#b9cddc');pale.addColorStop(.4,'#6c849b');pale.addColorStop(1,'#293e54');
  const armor='#142334',edge='#71869a',ink='#080f1c';
  const poly=(p,fill=metal,stroke=edge,w=.8)=>{g.beginPath();g.moveTo(p[0],p[1]);for(let i=2;i<p.length;i+=2)g.lineTo(p[i],p[i+1]);g.closePath();if(fill){g.fillStyle=fill;g.fill();}if(stroke){g.strokeStyle=stroke;g.lineWidth=w;g.stroke();}};
  const line=(p,col=color,w=1)=>{g.beginPath();g.moveTo(p[0],p[1]);for(let i=2;i<p.length;i+=2)g.lineTo(p[i],p[i+1]);g.strokeStyle=col;g.lineWidth=w;g.stroke();};
  const ring=(x,y,r,col,w=1)=>{g.beginPath();g.arc(x,y,r,0,Math.PI*2);g.strokeStyle=col;g.lineWidth=w;g.stroke();};
  const mirror=fn=>{for(const sign of [-1,1]){g.save();g.scale(sign,1);fn();g.restore();}};
  const cannon=(x,y,len=18)=>{
    poly([x-4,y,x+4,y,x+3,y+len,x-3,y+len],armor,edge);
    line([x,y+2,x,y+len-3],color,1.5);
    g.fillStyle='#e9faff';g.fillRect(x-2,y+len-1,4,1.5);
  };
  const vents=(x,y,n=3)=>{for(let i=0;i<n;i++)line([x,y+i*3,x+6,y+i*3],'#a6b7c8',.7);};
  const reactor=(x,y,r=8)=>{
    poly([x,y-r-4,x+r+4,y,x,y+r+4,x-r-4,y],ink,'#5a748d');
    ring(x,y,r,color,1.8);ring(x,y,r+2,'#2e465d',.7);
    const glass=g.createLinearGradient(x-r,y-r,x+r,y+r);glass.addColorStop(0,'#e9fcff');glass.addColorStop(.35,color);glass.addColorStop(1,'#213550');
    poly([x,y-r+2,x+r-2,y,x,y+r-2,x-r+2,y],glass,null);
    line([x-2,y-r+3,x-2,y-1],'#f0ffff',1);
  };
  if(kind==='grunt'){
    mirror(()=>{poly([7,-21,33,-32,28,-9,37,10,16,6,8,24]);poly([14,-12,30,-25,24,-5,29,3,17,0],pale);line([30,-27,26,-11,31,6]);vents(18,-5,2);});
    poly([0,-30,10,-17,9,14,0,39,-9,14,-10,-17],metal,'#91a5b9');
    poly([0,-24,4,-14,3,6,0,15,-3,6,-4,-14],ink,color);
    line([0,17,0,32],color,2);line([-3,-13,-3,-4],'#d7efff');
  }else if(kind==='zig'){
    mirror(()=>{poly([10,-12,38,-35,30,6,14,27,6,14]);poly([17,-9,33,-27,26,4,16,15],pale);line([34,-27,28,7,15,22],color,1.5);poly([23,-31,29,-36,26,-15,21,-9],armor);});
    poly([0,-34,7,-17,8,9,0,36,-8,9,-7,-17]);
    poly([0,-19,3,-11,2,9,0,16,-2,9,-3,-11],color,null);line([0,21,0,29],'#e1faff');
  }else if(kind==='shooter'){
    mirror(()=>{poly([8,-21,26,-26,36,-10,31,19,18,25,8,14]);poly([17,-20,25,-21,29,-9,18,1],pale);cannon(26,6,27);vents(18,-8);line([31,-10,29,0]);});
    poly([-9,-29,9,-29,15,-15,12,18,0,28,-12,18,-15,-15]);
    poly([-6,-24,6,-24,8,-11,-8,-11],pale);reactor(0,4,7);line([-5,20,5,20],color,2);
  }else if(kind==='spread'){
    mirror(()=>{poly([6,-19,35,-29,42,-16,33,13,18,27,8,6]);poly([19,-18,34,-23,35,-13,24,6],pale);line([37,-16,29,11,21,19],color,1.7);cannon(29,14,13);vents(16,-6,2);});
    poly([0,-34,11,-14,9,19,0,34,-9,19,-11,-14]);reactor(0,3,8);cannon(0,23,13);
  }else if(kind==='warden'){
    mirror(()=>{poly([5,-17,25,-31,40,-19,43,6,33,31,21,37,25,9,16,1]);poly([24,-25,35,-17,36,6,29,21,31,-6],pale);line([38,-12,39,8,31,29],color,1.8);vents(24,-11);cannon(23,21,12);});
    poly([-11,-25,11,-25,17,-4,12,18,0,28,-12,18,-17,-4]);reactor(0,4,9);
    line([-8,-17,8,-17],color,2);line([-5,23,5,23],color);
  }else if(kind==='lancer'){
    mirror(()=>{poly([5,-16,27,-38,22,-3,12,13,5,6]);poly([13,-15,23,-29,19,-5,11,6],pale);line([24,-30,21,-3,12,10],color,1.5);poly([14,-25,19,-31,18,-16,12,-11],armor);});
    poly([0,-37,7,-20,7,4,3,26,0,43,-3,26,-7,4,-7,-20],metal,'#9eaebe');
    poly([0,-24,3,-16,2,1,0,8,-2,1,-3,-16],ink,color);line([0,12,0,35],color,2.4);line([0,14,0,29],'#fff0df',.8);
  }else if(kind==='oracle'){
    for(let i=0;i<3;i++){g.save();g.rotate(i*Math.PI*2/3);poly([-6,-14,-15,-32,-6,-42,6,-42,15,-32,6,-14]);poly([-5,-22,-9,-32,0,-38,9,-32,5,-22],pale);line([-9,-31,0,-36,9,-31],color,1.8);g.restore();}
    poly([0,-24,23,13,0,23,-23,13],armor,edge);poly([0,-18,17,10,-17,10],metal);reactor(0,0,10);
  }else if(kind==='elite'){
    mirror(()=>{poly([9,-21,36,-35,47,-17,43,15,27,32,13,22]);poly([20,-18,35,-27,39,-15,32,11,21,17],pale);poly([34,-5,43,-10,40,12,31,22],armor);line([40,-20,42,-13,35,12],color,1.7);vents(24,-12,4);cannon(32,17,18);});
    poly([-12,-35,12,-35,20,-17,15,25,0,40,-15,25,-20,-17],metal,'#b0a682');
    poly([-7,-30,7,-30,10,-16,-10,-16],pale);line([-6,-25,6,-25],color,2);reactor(0,5,10);cannon(0,26,14);
  }else if(kind==='boss1'){
    mirror(()=>{poly([17,-40,36,-36,52,-16,54,7,44,30,29,43,32,23,39,5,37,-13,22,-26]);poly([30,-31,44,-16,47,5,39,22,42,0,36,-17],pale);line([38,-28,49,-12,50,6,42,22],color,1.3);cannon(34,26,12);});
    poly([0,-42,13,-24,12,18,0,42,-12,18,-13,-24]);poly([0,-33,5,-23,5,-13,-5,-13,-5,-23],pale);reactor(0,0,12);line([0,18,0,33],color,2);
  }else if(kind==='boss2'){
    for(let i=0;i<3;i++){g.save();g.rotate(i*Math.PI*2/3);poly([-8,-18,-27,-33,-16,-51,7,-53,20,-40,9,-33,3,-21]);poly([-15,-30,-17,-39,-9,-47,6,-48,13,-40,1,-36],pale);line([-17,-34,-11,-45,5,-46],color,1.5);vents(-9,-32,2);g.restore();}
    poly([0,-26,23,-12,25,13,0,28,-25,13,-23,-12],metal);ring(0,0,19,edge,2);ring(0,0,16,color,1.3);reactor(0,0,12);
    poly([-2,-9,3,-5,2,8,-3,4],ink,null);line([-7,-6,-5,-9],'#fff');
  }else if(kind==='boss3'||kind==='final'){
    const final=kind==='final';
    mirror(()=>{
      poly([13,-25,33,-42,48,-30,57,-2,48,30,29,41,18,19]);
      poly([26,-29,34,-34,43,-26,47,-4,34,16,25,10],pale);
      poly([39,-18,53,-8,47,21,33,33,32,15],armor);line([48,-12,48,6,40,23],color,1.8);
      cannon(36,17,26);cannon(47,7,18);vents(29,-19,5);
      if(final){poly([46,-27,57,-38,65,-22,65,22,54,40,51,10],metal);line([60,-22,61,18,56,28],color,1.5);cannon(58,27,16);vents(54,-16,5);}
    });
    poly([-10,-46,10,-46,24,-25,20,21,9,43,0,48,-9,43,-20,21,-24,-25],metal,'#9aa8b7');
    poly([-7,-39,7,-39,14,-24,9,-15,-9,-15,-14,-24],pale);line([-5,-34,5,-34],color,2);
    reactor(0,0,final?15:12);cannon(-6,23,21);cannon(6,23,21);
    if(final){poly([-5,-43,0,-59,5,-43],pale);line([0,-51,0,-43],color,1.5);ring(0,0,20,'#b79b65',1);}
  }
  // 引擎喷口、镀层接缝与冷光铆点保留于所有型号。
  const drive=(ENEMY_VISUALS[kind]||ENEMY_VISUALS.grunt).drive;
  mirror(()=>{poly([drive-4,-25,drive+4,-25,drive+3,-18,drive-3,-18],ink,edge,.65);line([drive-2,-25,drive+2,-25],color,2);});
  if(flash){g.save();g.setTransform(1,0,0,1,0,0);g.globalCompositeOperation='source-atop';g.fillStyle='rgba(232,249,255,.72)';g.fillRect(0,0,320,320);g.restore();}
  if(enemyHullCache.size>=64)enemyHullCache.delete(enemyHullCache.keys().next().value);
  enemyHullCache.set(key,c);return c;
}
function renderEnemyShip(g,e,t,quality=1,flash=false){
  const kind=enemyVisualKind(e),v=ENEMY_VISUALS[kind]||ENEMY_VISUALS.grunt;
  const color=e.color||v.color,s=e.r/40;
  const pulse=.5+.5*Math.sin(t*3+(e.id||0));
  const firing=e.muzzleAt!==undefined?Math.max(0,1-(t-e.muzzleAt)/.18):0;
  g.save();g.translate(e.x,e.y);g.scale(s,s);g.lineCap='round';
  // 旋转的分段磁轨位于装甲之后，静态外轮廓不因旋转改变。
  if(quality>0&&['warden','oracle','elite','boss1','boss2','final'].includes(kind)){
    const rad=kind==='final'?70:kind.startsWith('boss')?57:46;
    const count=kind==='oracle'||kind==='boss2'?3:6;
    g.save();g.rotate(t*(kind==='boss2'?-.45:.18));
    for(let i=0;i<count;i++){
      const a=i*Math.PI*2/count;g.beginPath();g.arc(0,0,rad,a,a+Math.PI*2/count*.56);
      g.strokeStyle='#42566d';g.lineWidth=2;g.stroke();
      g.beginPath();g.arc(0,0,rad+2,a,a+.12);g.strokeStyle=color;g.lineWidth=1.5;g.stroke();
    }g.restore();
  }
  for(const sign of [-1,1]){
    const x=sign*v.drive,len=quality?12+Math.sin(t*27+sign+(e.id||0))*3:8;
    g.globalAlpha*=.7;g.fillStyle=color;g.beginPath();g.moveTo(x-3,-24);g.lineTo(x,-25-len);g.lineTo(x+3,-24);g.fill();g.globalAlpha/=.7;
    g.fillStyle='#e7faff';g.fillRect(x-1,-29,2,5);
  }
  g.drawImage(enemyHullSprite(kind,color,flash),-80,-80,160,160);
  if(quality>0){
    g.save();g.globalAlpha*=.18+pulse*.22;g.fillStyle=color;
    g.beginPath();g.arc(0,v.core,kind==='final'?12:e.boss?9:4,0,Math.PI*2);g.fill();g.restore();
  }
  // 开火时反应堆与中央武器口短促发亮，时间与真实弹幕一致。
  if(firing>0){
    g.save();g.globalAlpha*=firing;g.strokeStyle=color;g.lineWidth=1.5;
    g.beginPath();g.arc(0,v.core,7+(1-firing)*13,0,Math.PI*2);g.stroke();
    g.fillStyle='#fff2db';g.beginPath();g.moveTo(0,27);g.lineTo(3,34);g.lineTo(0,42+firing*6);g.lineTo(-3,34);g.fill();g.restore();
  }
  g.restore();
}

/* 六类敌弹：轮廓带深色描边，核心落在原判定半径内。透明尾迹仅提示方向。
   缓存包含角度与特效档位，密集弹幕中不逐弹创建渐变或路径。 */
const enemyProjectileCache=new Map();
const ENEMY_SHOT_STYLES=['orb','shard','bolt','helix','cell','lance'];
function enemyProjectileSprite(b,quality){
  const kind=ENEMY_SHOT_STYLES.includes(b.style)?b.style:'orb',r=b.r||6,color=b.color||'#ff9676';
  const turn=(Math.round((Math.atan2(b.vy,b.vx)+Math.PI/2)*16/Math.PI)%32+32)%32;
  const key=[kind,r,color,kind==='orb'?0:turn,quality].join(':');
  if(enemyProjectileCache.has(key))return enemyProjectileCache.get(key);
  const pad=Math.ceil(r*3.4+5),c=document.createElement('canvas');c.width=c.height=pad*4;
  const g=c.getContext('2d');g.scale(2,2);g.translate(pad,pad);g.rotate(turn*Math.PI/16);
  if(quality>0){
    const halo=g.createRadialGradient(0,0,r*.5,0,0,r*2);
    halo.addColorStop(0,color+'55');halo.addColorStop(1,color+'00');g.fillStyle=halo;g.fillRect(-r*2,-r*2,r*4,r*4);
    if(kind!=='orb'&&kind!=='cell'){
      const trail=g.createLinearGradient(0,r*.4,0,r*2.8);trail.addColorStop(0,color+'80');trail.addColorStop(1,color+'00');g.fillStyle=trail;
      g.beginPath();g.moveTo(-r*.45,r*.4);g.lineTo(r*.45,r*.4);g.lineTo(0,r*2.8);g.fill();
    }
  }
  g.lineJoin='round';g.lineWidth=1.5;g.strokeStyle='#07101c';g.fillStyle=color;
  g.beginPath();
  if(kind==='orb'){g.arc(0,0,r*.93,0,Math.PI*2);}
  else if(kind==='cell'){for(let i=0;i<6;i++){const a=i*Math.PI/3;const x=Math.cos(a)*r,y=Math.sin(a)*r;i?g.lineTo(x,y):g.moveTo(x,y);}g.closePath();}
  else if(kind==='helix'){g.moveTo(0,-r);g.quadraticCurveTo(r*1.25,-r*.6,r*.65,r*.4);g.lineTo(0,r);g.quadraticCurveTo(-r*1.25,r*.6,-r*.65,-r*.4);g.closePath();}
  else{const w=kind==='shard'?.85:kind==='lance'?.42:.6;g.moveTo(0,-r);g.lineTo(r*w,0);g.lineTo(r*.32,r*.85);g.lineTo(0,r*.55);g.lineTo(-r*.32,r*.85);g.lineTo(-r*w,0);g.closePath();}
  g.fill();g.stroke();
  if(kind==='orb'||kind==='cell'){
    g.beginPath();g.arc(0,0,r*.5,0,Math.PI*2);g.fillStyle='#30213c';g.fill();g.strokeStyle='#fff0d6';g.lineWidth=1;g.stroke();
    g.fillStyle='#fff8e9';g.fillRect(-.8,-.8,1.6,1.6);
  }else{
    g.strokeStyle='#fff5df';g.lineWidth=1.2;g.beginPath();g.moveTo(0,-r*.6);g.lineTo(0,r*.3);g.stroke();
  }
  if(kind==='lance'&&quality>0){g.strokeStyle=color+'99';g.lineWidth=.8;for(const x of [-r*.8,r*.8]){g.beginPath();g.moveTo(x,r*.3);g.lineTo(x,r*1.5);g.stroke();}}
  const sprite={canvas:c,pad,size:pad*2};
  if(enemyProjectileCache.size>=768)enemyProjectileCache.delete(enemyProjectileCache.keys().next().value);
  enemyProjectileCache.set(key,sprite);return sprite;
}
function renderEnemyProjectile(g,b,quality=1){
  const s=enemyProjectileSprite(b,quality);g.drawImage(s.canvas,b.x-s.pad,b.y-s.pad,s.size,s.size);
}
function renderEnemyCharge(g,e,t,length=1300){
  if(!(e.laserWarn>0))return;
  const charge=1-Math.max(0,Math.min(1,e.laserWarn/.9));
  g.save();g.translate(e.x,e.y);g.rotate(e.laserAng);g.strokeStyle='#ff789a';
  g.globalAlpha*=.3+charge*.45;g.lineWidth=1;g.setLineDash([9,12]);g.lineDashOffset=-t*25;
  // 五条瞄准轨迹和实际发射角度一一对应。
  for(let i=-2;i<=2;i++){g.beginPath();g.moveTo(0,0);g.lineTo(Math.cos(i*.045)*length,Math.sin(i*.045)*length);g.stroke();}
  g.setLineDash([]);g.lineWidth=2;g.globalAlpha=1;
  g.beginPath();g.arc(0,0,e.r*.38,-Math.PI/2,-Math.PI/2+Math.PI*2*charge);g.stroke();
  g.fillStyle='#ffe7ec';g.beginPath();g.arc(0,0,2+charge*4,0,Math.PI*2);g.fill();g.restore();
}
