// ============================== 敌人 ==============================
let EID=1;
const ETYPE={
  warden :{name:'霜环守卫',hp:75,r:21,score:50,color:'#72e5f2',spd:44,fire:2.8},
  lancer :{name:'赤曜长矛',hp:52,r:18,score:50,color:'#ff9676',spd:115,fire:1.8},
  oracle :{name:'虚数先知',hp:64,r:20,score:50,color:'#b8a1ff',spd:40,fire:2.4},
  grunt  :{hp:20,r:14,score:10,color:'#e0a24a',spd:70, fire:0},
  zig    :{hp:26,r:14,score:14,color:'#7fd0ff',spd:95, fire:0},
  shooter:{hp:34,r:16,score:20,color:'#ff8f6b',spd:55, fire:1.6},
  spread :{hp:46,r:19,score:28,color:'#c78bff',spd:48, fire:2.2},
  elite  :{hp:240,r:32,score:420,color:'#ffcf6b',spd:40,fire:1.1},
};
// 指数成长：血量与数量都随波次指数上升
const waveGrow = w => Math.pow(1.12, w-1);            // 血量指数（原 1.26，后期太肉）
const capGrow  = (w,base,cap) => Math.min(cap, Math.round(base*Math.pow(1.55,(w-1)/3))); // 数量指数
// 玩家越猛，敌人越硬：按 DPS 估计动态加血，避免"一出来就死"
function powerScale(){ return 1; }

function spawnEnemy(t,x){
  const d=DIFFCFG[DIFF], cfg=ETYPE[t];
  const hp=cfg.hp*waveGrow(wave)*d.hp*civilization().hp;
  const e={id:EID++,t,x:x??rnd(40,W-40),y:-40,r:cfg.r,hp,maxhp:hp,color:cfg.color,spd:cfg.spd*d.spd,
    fireT:rnd(.5,cfg.fire||1),phase:rnd(0,6),eff:{},hitFlash:0,
    elite:t==='elite',boss:false,grazed:false,deathT:0};
  E.push(e); return e;
}
function spawnBoss(){
  const d=DIFFCFG[DIFF];
  const idx=Math.floor((wave-1)/3);
  const TPL=[
    {name:'环月·塞勒涅',hp:520,color:'#8fd0ff',r:46,pat:['ring','spread'],kind:'boss1'},
    {name:'螺旋之眼',hp:900,color:'#c78bff',r:50,pat:['spiral','aimed'],kind:'boss2'},
    {name:'裁决者·零号',hp:1400,color:'#ff8f6b',r:54,pat:['laser','wall','ring'],kind:'boss3'},
  ][idx%3];
  const round=Math.floor(idx/3);
  const hp=TPL.hp*(1+round*0.85)*Math.pow(1.13,wave-1)*d.hp*powerScale();
  boss={id:EID++,t:'boss',name:civilization().name+' · '+TPL.name,x:W/2,y:120,r:TPL.r,hp,maxhp:hp,color:TPL.color,
    spd:70*d.spd,fireT:1.2,phase:0,patT:7,pat:TPL.pat,pi:0,eff:{},hitFlash:0,elite:false,boss:true,
    bossKind:TPL.kind,deathT:0,dir:1};
  E.push(boss);
  $('bossbar').classList.add('on'); $('bossname').textContent='BOSS · '+TPL.name;
  banner('W A R N I N G');
  post('boss',TPL.name);
}

// 文明终结战：每个关卡（CIV_LEN 波）的最终节点
function spawnFinalBoss(){
  const d=DIFFCFG[DIFF];
  const n=civName||(civName=rollCivName());
  const hp=2600*Math.pow(1.32,civ-1)*Math.pow(1.13,wave-1)*d.hp*powerScale();
  finalBoss=boss={id:EID++,t:'boss',name:n+'·文明旗舰',x:W/2,y:150,r:78,hp,maxhp:hp,
    color:'#ffd36b',spd:58*d.spd,fireT:1.0,phase:0,patT:7,pi:0,
    pat:civilization().patterns.slice(),eff:{},hitFlash:0,elite:false,boss:true,
    bossKind:'final',final:true,deathT:0,dir:1};
  E.push(boss);
  $('bossbar').classList.add('on'); $('bossname').textContent='终 结 战 · '+n+'文明旗舰';
  banner('文 明 终 结 战');
  post('final',n);
}

// 击败文明旗舰 → 播放字幕（慢镜头），然后进入下一个文明
function civEnd(){
  closePick();
  EB.length=0;                                   // 清屏，让这一刻干净
  boss=null; finalBoss=null;
  $('bossbar').classList.remove('on');
  shake=30; SFX.bossdie(); if(FX>0)rings.push({x:W/2,y:H/2,r:20,max:Math.max(W,H),life:.7,t:0,c:'255,211,107'});
  score+=5000*civ;
  cinema={t:0,dur:7.5,name:civName,civ,
    wave,kills,time:elapsed,score:Math.floor(score)};
  SCENE='cinema';
  post('civ_end',`第${civ}个文明 ${civName} 已灭亡`);
}
function civNext(){
  civ++; civName=civilization().name; finalBoss=null; boss=null;E=[];B=[];EB=[];PU=[];wave=civ*CIV_LEN-CIV_LEN+1;waveT=15;
  $('bossbar').classList.remove('on');
  P.hp=P.maxhp; P.bomb+=civilization().rewardBombs; P.shield=P.shieldMax;     // 通关补给
  pending+=5; pickSrc=`【${civ-1}号文明已灭亡】奖励 5 张`;
  cinema=null; SCENE='play'; lastT=performance.now();
  banner('新 的 文 明');
  syncHUD();
}

function banner(txt){ $('banner').textContent=txt; $('banner').classList.add('on'); bannerT=1.8; }

// 敌方开火
function shootAt(e,ang,spd,r,color,dmg,style){
  e.muzzleAt=tick;
  const visual=style||(e.boss?{ring:'orb',spread:'shard',spiral:'helix',aimed:'bolt',laser:'lance'}[e.pat[e.pi]]:{warden:'cell',lancer:'lance',oracle:'orb',shooter:'bolt',spread:'shard',elite:'helix'}[e.t])||'bolt';
  EB.push({x:e.x,y:e.y,vx:Math.cos(ang)*spd*civilization().speed,vy:Math.sin(ang)*spd*civilization().speed,r:r||6,color:color||civilization().color,dmg:dmg||1,grazed:false,style:visual,source:e.boss?e.name:(ETYPE[e.t]?.name||'敌方战机')});
}
function enemyFire(e,dt){
  e.fireT-=dt;
  if(e.fireT>0)return;
  const d=DIFFCFG[DIFF];
  if(e.boss){
    // 招式切换由 enemyPhase 按秒驱动。
    const p=e.pat[e.pi], ang=Math.atan2(P.y-e.y,P.x-e.x), k=1+(wave-1)*.03;
    if(p==='ring'){const n=16+Math.min(14,Math.floor(wave/2));for(let i=0;i<n;i++)shootAt(e,i/n*TAU+e.phase,150*k*d.spd,7,'#8fd0ff');e.fireT=1.5;e.phase+=.3;}
    else if(p==='spread'){for(let i=-3;i<=3;i++)shootAt(e,ang+i*.16,240*k*d.spd,6,'#c78bff');e.fireT=.9;}
    else if(p==='spiral'){for(let i=0;i<3;i++)shootAt(e,e.phase+i*TAU/3,190*k*d.spd,6,'#ff9f6b');e.phase+=.42;e.fireT=.14;}
    else if(p==='aimed'){shootAt(e,ang+rnd(-.1,.1),260*k*d.spd,5,'#ffd36b');e.fireT=.55;}
    else if(p==='laser'){e.laserWarn=0.9;e.fireT=2.6;e.laserAng=ang;}
    else if(p==='wall'){const cols=Math.max(6,Math.floor(W/70));const g=Math.floor(rnd(0,cols));
      for(let i=0;i<cols;i++){if(i===g)continue;EB.push({x:i*(W/cols)+W/cols/2,y:e.y+30,vx:0,vy:170*k*d.spd,r:8,color:'#7fd0ff',dmg:1,grazed:false,style:'cell',source:e.name});}e.muzzleAt=tick;e.fireT=1.7;}
    return;
  }
  const ang=Math.atan2(P.y-e.y,P.x-e.x), k=1+(wave-1)*.02;
  if(e.t==='warden'){for(let i=-3;i<=3;i++)if(i!==0)shootAt(e,Math.PI/2+i*.17,135*k,6,e.color);e.fireT=2.8;return;}
  if(e.t==='lancer'){for(let i=-1;i<=1;i++)shootAt(e,ang+i*.09,235*k,5,e.color);e.fireT=1.8;return;}
  if(e.t==='oracle'){e.phase+=.35;for(let i=0;i<8;i++)shootAt(e,e.phase+i*TAU/8,120*k,5,e.color);e.fireT=2.4;return;}
  if(e.t==='shooter'){shootAt(e,ang,200*k*d.spd,6,'#ff8f6b');e.fireT=1.7;}
  else if(e.t==='spread'){for(let i=-2;i<=2;i++)shootAt(e,ang+i*.22,180*k*d.spd,6,'#c78bff');e.fireT=2.3;}
  else if(e.t==='elite'){
    e.phase+=1;
    if(e.phase%3===0){const n=12;for(let i=0;i<n;i++)shootAt(e,i/n*TAU,140*k*d.spd,7,'#ffcf6b');}
    else{for(let i=-1;i<=1;i++)shootAt(e,ang+i*.2,230*k*d.spd,6,'#ffcf6b');}
    e.fireT=1.2;
  }
}

// ============================== 空间网格 ==============================
// 敌人网格：命中判定 / 爆炸范围 / 追踪索敌都走它，弹幕上千颗也不做 O(B×E) 暴力遍历
const EGC=128;
let EGRID=null, HT=[];
function buildEGrid(){
  if(!EGRID)EGRID=new Map(); else EGRID.clear();
  for(const e of E){ if(e.dead)continue;
    const k=(Math.floor(e.x/EGC)+512)*4096+(Math.floor(e.y/EGC)+512);
    let a=EGRID.get(k); if(!a){a=[];EGRID.set(k,a);} a.push(e);
  }
}
// 收集半径内的敌人（+90 冗余，覆盖最大 BOSS 半径）
// 4 个缓冲轮换复用：爆炸会嵌套调用（绽放连锁），轮换可避免拿到同一份数组，同时省掉每发子弹的新建开销
const _ceBufs=[[],[],[],[]]; let _ceIdx=0;
function collectE(x,y,rad){
  if(!EGRID)return E;
  const out=_ceBufs[_ceIdx=(_ceIdx+1)&3]; out.length=0;
  const R=rad+90, R2=R*R;
  const c0=Math.floor((x-R)/EGC), c1=Math.floor((x+R)/EGC);
  const r0=Math.floor((y-R)/EGC), r1=Math.floor((y+R)/EGC);
  for(let cx=c0;cx<=c1;cx++)for(let cy=r0;cy<=r1;cy++){
    const a=EGRID.get((cx+512)*4096+(cy+512)); if(!a)continue;
    for(const e of a){ if(e.dead)continue; const dx=e.x-x, dy=e.y-y; if(dx*dx+dy*dy<=R2)out.push(e); }
  }
  return out;
}

// 敌弹空间网格（防御子弹拦截用）
const EBG=new Map(); const EBC=72;
let guardKills=0;
function buildEBGrid(){
  EBG.clear();
  for(const b of EB){ if(b.dead)continue;
    const k=(Math.floor(b.x/EBC)+512)*4096+(Math.floor(b.y/EBC)+512);
    let a=EBG.get(k); if(!a){a=[];EBG.set(k,a);} a.push(b);
  }
}
// 收集范围内最多 limit 颗敌弹（防御子弹等级越高，一次泯灭越多）
function collectEB(x,y,maxd,limit){
  const cx=Math.floor(x/EBC), cy=Math.floor(y/EBC);
  const out=[]; const r2=maxd*maxd;
  for(let dx=-1;dx<=1;dx++)for(let dy=-1;dy<=1;dy++){
    const a=EBG.get((cx+dx+512)*4096+(cy+dy+512)); if(!a)continue;
    for(const b of a){ if(b.dead)continue;
      const d=(b.x-x)*(b.x-x)+(b.y-y)*(b.y-y);
      if(d<r2)out.push({b,d}); }
  }
  if(out.length>1)out.sort((p,q)=>p.d-q.d);
  return out.slice(0,limit).map(o=>o.b);
}
function nearestEB(x,y,maxd){
  const cx=Math.floor(x/EBC), cy=Math.floor(y/EBC);
  let best=null,bd=maxd*maxd;
  const span=1;                              // 只查 3×3 邻域，弹幕再多也不掉帧
  for(let dx=-span;dx<=span;dx++)for(let dy=-span;dy<=span;dy++){
    const a=EBG.get((cx+dx+512)*4096+(cy+dy+512)); if(!a)continue;
    for(const b of a){ if(b.dead)continue;
      const d=(b.x-x)*(b.x-x)+(b.y-y)*(b.y-y);
      if(d<bd){bd=d;best=b;} }
  }
  return best;
}
