/* 关卡主题、进化、输入工具与战后分析。 */
const CIVILIZATIONS=[
  {name:'霜环联邦',color:'#72e5f2',hp:1,speed:.95,rewardBombs:2,patterns:['spread','wall','ring','laser'],enemy:'warden',desc:'冰蓝封锁阵列 · 编队与弹墙'},
  {name:'赤曜帝国',color:'#ff9676',hp:1.12,speed:1.06,rewardBombs:3,patterns:['aimed','laser','spread','ring'],enemy:'lancer',desc:'赤红突击舰队 · 高速追击'},
  {name:'虚数圣殿',color:'#b8a1ff',hp:1.06,speed:1,rewardBombs:2,patterns:['spiral','ring','laser','wall'],enemy:'oracle',desc:'紫晶轨道武器 · 螺旋弹幕'}
];
const EVOLUTIONS=[
  {id:'crystal',name:'极寒棱晶',need:'冰霜 Lv.3 ＋ 穿甲 Lv.2',ready:p=>p.frost>=3&&p.pierce>=2,desc:'弹丸必定额外贯穿一次，伤害提高 20%'},
  {id:'aegis',name:'星环卫队',need:'僚机 ×2 ＋ 护盾 Lv.2',ready:p=>p.drone>=2&&p.droneGuard>=2,desc:'僚机力场半径增加 25%，僚机极光伤害提高 35%'},
  {id:'nova',name:'新星反应堆',need:'燃烧 Lv.3 ＋ 爆裂 Lv.2',ready:p=>p.burn>=3&&p.explode>=2,desc:'爆炸半径增加 25%，爆炸伤害提高 30%'}
];
function civilization(){return CIVILIZATIONS[(civ-1)%CIVILIZATIONS.length];}
function esc(value){return String(value??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));}
function clearInput(){for(const k of Object.keys(keys))delete keys[k];firing=false;pointer.down=false;aimActive=false;activePointerId=null;if(P){pointer.x=P.x;pointer.y=P.y;}}
function segmentHit(ax,ay,bx,by,x,y,r){const dx=bx-ax,dy=by-ay,d=dx*dx+dy*dy;const t=d?Math.max(0,Math.min(1,((x-ax)*dx+(y-ay)*dy)/d)):0;return (ax+t*dx-x)**2+(ay+t*dy-y)**2<r*r;}
function showToast(message){const el=document.getElementById('toast');if(!el)return;el.textContent=message;el.classList.add('on');clearTimeout(showToast.timer);showToast.timer=setTimeout(()=>el.classList.remove('on'),4200);}
function checkEvolutions(){for(const e of EVOLUTIONS){if(!P.evolutions.includes(e.id)&&e.ready(P)){P.evolutions.push(e.id);P.upgradeT=2;showToast('进化解锁 · '+e.name+'：'+e.desc);SFX.rare();}}}
function cardPreview(c){
  const lv=P.lv[c.id]||0,cd=Math.max(FIRE_CD_MIN,.16*P.rate),pct=n=>Math.round(n*100)+'%';
  if(['multishot','wide','torrent'].includes(c.id)){const next=c.id==='wide'?P.shots+2:P.shots*(c.id==='torrent'?2.5:2);return P.shots+' → '+Math.min(PAR_CAP,Math.round(next))+' 个枪口';}
  if(c.id==='power'||c.id==='judgement'||c.id==='bloodpact'||c.stat==='damage'){const mult=c.id==='power'?1.4:['judgement','bloodpact'].includes(c.id)?2:1+c.value;return '弹伤 '+P.damage.toFixed(0)+' → '+(P.damage*mult).toFixed(0);}
  if(c.id==='rapid'||c.id==='overclock'){const next=Math.max(FIRE_CD_MIN,.16*P.rate/(c.id==='rapid'?1.25:1.6));return (1/cd).toFixed(1)+' → '+(1/next).toFixed(1)+' 次 / 秒';}
  if(c.id==='pierce')return '贯穿 '+pct(Math.min(PIERCE_MAX,P.pierce*PIERCE_STEP))+' → '+pct(Math.min(PIERCE_MAX,(P.pierce+1)*PIERCE_STEP));
  if(c.id==='crit')return '暴击 '+pct(P.crit)+' → '+pct(P.crit+.15)+' · '+RULES.crit_mult+' 倍';
  if(c.id==='heart')return '装甲 '+P.maxhp+' → '+(P.maxhp+1);
  if(c.id==='speed')return '移速 '+Math.round(P.spd)+' → '+Math.round(P.spd*1.15);
  return 'Lv.'+lv+' → Lv.'+(lv+1);
}
function enemyPhase(e,dt){
  const phase=e.hp/e.maxhp<.35?3:e.hp/e.maxhp<.7?2:1;
  e.patT-=dt;
  if(e.stage!==phase||e.patT<=0){const first=e.stage===undefined;e.stage=phase;e.patT=phase===3?4.5:7;
    if(!first)e.pi=(e.pi+1)%e.pat.length;
    e.fireT=Math.max(e.fireT,.85);e.phaseWarn=.85;
    const names={ring:'环状齐射',spread:'扇形封锁',spiral:'螺旋阵列',aimed:'定向追击',wall:'弹墙封锁',laser:'聚能射击'};
    if(document.getElementById('bossname'))$('bossname').textContent=e.name+' · 阶段 '+phase+' / '+names[e.pat[e.pi]];
  }
  e.phaseWarn=Math.max(0,(e.phaseWarn||0)-dt);
}
function updateFlightHUD(){
  if(!P)return;
  const state=P.dead?'失联':P.hurtT>0?'装甲受击':P.hp<=Math.max(1,P.maxhp*.3)?'装甲危急':P.shield>0?'护盾在线':P.upgradeT>0?'系统进化':P.muzzle>0?'武器运行':'巡航就绪';
  const node=$('flightstate');if(node)node.textContent=state;
  const armor=$('armorfill');if(armor)armor.style.width=100*P.hp/P.maxhp+'%';
  if($('shipmark'))$('shipmark').textContent='MK '+String(1+Math.min(3,Math.floor(P.order.length/5))).padStart(2,'0');
  if($('sectorname'))$('sectorname').textContent=civilization().name;
  if($('dpsvalue'))$('dpsvalue').textContent=Math.round(P.damage);
  if($('ratevalue'))$('ratevalue').textContent=(1/Math.max(FIRE_CD_MIN,.16*P.rate)).toFixed(1);
  if($('flightpanel'))$('flightpanel').classList.toggle('critical',!P.dead&&P.hp/P.maxhp<=.3);
}
function renderRunReport(){
  const box=$('runreport');box.replaceChildren();
  const damage=Object.entries(runStats?.damage||{}).sort((a,b)=>b[1]-a[1]);
  const total=damage.reduce((n,e)=>n+e[1],0);
  const title=document.createElement('div');title.className='report-title';title.textContent='武器贡献 / DAMAGE REPORT';box.append(title);
  for(const [name,value] of damage){const row=document.createElement('div');row.className='damage-row';
    const label=document.createElement('span');label.textContent=name;const track=document.createElement('div');const fill=document.createElement('i');fill.style.width=(total?value/total*100:0)+'%';track.append(fill);
    const amount=document.createElement('b');amount.textContent=(total?value/total*100:0).toFixed(1)+'%';row.append(label,track,amount);box.append(row);}
  const hit=document.createElement('p');const hits=Object.entries(runStats?.hits||{}).sort((a,b)=>b[1]-a[1]);hit.textContent=hits.length?'受伤来源：'+hits.map(([k,v])=>k+' ×'+v).join(' · '):'本局没有装甲受伤记录';box.append(hit);
  const evo=document.createElement('p');evo.textContent='已激活进化：'+(P.evolutions.map(id=>EVOLUTIONS.find(e=>e.id===id).name).join(' / ')||'暂无');box.append(evo);
}
