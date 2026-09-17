

// 网络兜底：任何接口异常都不能中断脚本初始化（否则按钮会全部失效）
const net=typeof fetch==='function'?fetch:function(){return Promise.reject(new Error('no fetch'));};
function jget(u){return net(u).then(r=>{if(!r.ok)throw Error('请求失败');return r.json();}).catch(()=>({}));}
async function jpost(u,b){
  const controller=new AbortController(),timer=setTimeout(()=>controller.abort(),8000);
  try{const r=await net(u,{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(b),signal:controller.signal});
    const j=await r.json();if(!r.ok)throw Error(j.error||'请求失败');return j;
  }catch(e){if(e.name==='AbortError')throw Error('连接超时');throw e;}finally{clearTimeout(timer);}
}
// ============================== 常量与工具 ==============================
const RULES=typeof GAME_RULES==='undefined'?{pierce_step:.05,pierce_max:.30,crit_mult:2.5,poison_stacks:5,fire_cd_min:.05,parallel_cap:32}:GAME_RULES;
const H=900;                             // 逻辑高度固定，逻辑宽度随舞台比例自适应（PC 更宽）
let W=540;
let PICK_MODE="pause",runId=null,runReady=Promise.resolve(),runStats=null,accumulator=0,renderDt=0;
try{PICK_MODE=localStorage.getItem("br_pickmode")||"pause";}catch(_){}
if(!["pause","slow","live"].includes(PICK_MODE))PICK_MODE="pause";
const cv=document.getElementById('game'),ctx=cv.getContext('2d');
const $=id=>document.getElementById(id);
const rnd=(a,b)=>a+Math.random()*(b-a);
const clamp=(v,a,b)=>v<a?a:(v>b?b:v);
const TAU=Math.PI*2;
let CARDS=[], CARD_MAP={};
let RARITY={common:34,rare:30,epic:24,legendary:12};  // 爽感优先：紫卡/橙卡显著变多
const RNAME={common:'普通',rare:'稀有',epic:'史诗',legendary:'传说'};

// ============================== 布局：电脑左右 / 手机上下 ==============================
let LAYOUT='auto';   // auto | pc | mobile
try{ LAYOUT=localStorage.getItem('br_layout')||'auto'; }catch(e){}
let IS_PC=false;
function applyLayout(){
  let fine=true;
  try{ if(window.matchMedia) fine=window.matchMedia('(pointer:fine)').matches; }catch(e){}
  const auto=(window.innerWidth>=860 && window.innerHeight>=500 && fine &&
              !/Mobi|Android|iPhone|iPad/.test(navigator.userAgent||''));
  IS_PC = LAYOUT==='pc' ? true : (LAYOUT==='mobile' ? false : auto);
  $('app').classList.toggle('pc',IS_PC);
  $('hintbox').style.display=IS_PC?'block':'none';
}
function cycleLayout(){
  LAYOUT = LAYOUT==='auto'?'pc':(LAYOUT==='pc'?'mobile':'auto');
  try{ localStorage.setItem('br_layout',LAYOUT); }catch(e){}
  applyLayout(); resize();
  const n={auto:'自动',pc:'左右（电脑）',mobile:'上下（手机）'}[LAYOUT];
  $('layoutbtn').textContent='⇄ '+n;
}

// ============================== 自适应画布 ==============================
let VIEW={s:1,ox:0,oy:0};
function resize(){
  applyLayout();
  const st=$('stage'), r=st.getBoundingClientRect();
  if(!r.width||!r.height)return;
  const dpr=Math.min(window.devicePixelRatio||1,2);
  cv.width=Math.round(r.width*dpr); cv.height=Math.round(r.height*dpr);
  W=540;   // 宽度自适应：手机上≈540，宽屏可到 1500
  const s=Math.min(r.width/W, r.height/H);
  VIEW.s=s*dpr;
  VIEW.ox=(r.width*dpr-W*VIEW.s)/2; VIEW.oy=(r.height*dpr-H*VIEW.s)/2;
  VIEW.dpr=dpr;
  document.documentElement.style.setProperty('--field-left',VIEW.ox/dpr+'px');
  document.documentElement.style.setProperty('--field-right',(r.width-W*s-VIEW.ox/dpr)+'px');
  initStars();
  $('pickzone').classList.toggle('narrow', W<820);
  if(P){ P.x=clamp(P.x,P.r+6,W-P.r-6); P.y=clamp(P.y,P.r+6,H-P.r-6); }
}
window.addEventListener('resize',resize);
window.addEventListener('orientationchange',()=>setTimeout(resize,200));

// ============================== 状态 ==============================
let SCENE='menu';                 // menu | play | pick | pause | over
let DIFF='normal';
const DIFFCFG={easy:{hp:.75,spd:.9,rate:1.25},normal:{hp:1,spd:1,rate:1},hell:{hp:1.3,spd:1.12,rate:.85}};
let P=null, E=[], EB=[], B=[], PT=[], PU=[], lasers=[], drones=[];
let wave=1, score=0, kills=0, graze=0, elapsed=0, spawnT=0, waveT=0, cardTimer=0, pending=0, pickSrc='';
let boss=null, bannerT=0, shake=0, flash=0, slowT=0;
let stars=[], tick=0, lastT=0, submitted=false;
let rings=[];            // 爆炸冲击环（画在原地，不铺满整屏）
let BGSTARS=true;        // 星空背景（控制台可关）
let lastTimer='', lastScore=-1, lastNext='', lastShots=-1;
let pity=0;                       // 保底计数：连续没出紫/橙就强制塞一张
let boomFrame=0;                  // 仅用于减少爆炸装饰粒子
let echoCD=0, bloomCD=0;          // 回响弹 / 死亡绽放的触发冷却（防连杀雪崩）
const CARD_CD=25;                 // 每 25 秒必给一次抽卡
const MAX_ENEMY=76;               // 同屏敌人上限（数量指数涨但仍要保帧率）
// ============================== 性能监测：只降低装饰渲染 ==============================
const FIRE_CD_MIN=RULES.fire_cd_min;           // 射速下限（最快 20 次/秒）
const PERF={fps:60, acc:0, frames:0, cut:0};


// 帧率下降时减少粒子与辉光，不改变弹量、射速或伤害。
function perfGuard(dt){
  if(dt<=0||dt>.5||document.hidden)return;
  PERF.acc+=dt;PERF.frames++;
  if(PERF.acc>=1){PERF.fps=PERF.frames/PERF.acc;PERF.acc=0;PERF.frames=0;
    if(PERF.fps<45)PERF.cut=Math.min(3,PERF.cut+1);
    else if(PERF.fps>57)PERF.cut=Math.max(0,PERF.cut-1);
  }
}

const keys={};
let pointer={down:false,rel:false,x:270,y:H-140,ox:0,oy:0,sx:0,sy:0};
let firing=false; let aimActive=false,activePointerId=null;            // 按住左键（或手指）才开火
// 特效等级：0=极简(无辉光/无闪光) 1=柔和(默认，护眼) 2=华丽(全开)
let FX=1;
try{ FX=Math.min(2,Math.max(0,+(localStorage.getItem('br_fx')??1))); }catch(e){ FX=1; }
const FX_NAME=['极简','柔和','华丽'];
const fxGlow=()=>FX>0&&PERF.cut<2;                       // 是否画辉光
const fxShake=()=>FX>0;                      // 是否震屏

let AUTOFIRE=true;           // 默认自动开火（可切手动：按住左键/手指）
try{ const v=localStorage.getItem('br_autofire'); if(v!==null)AUTOFIRE=(v==='1'); }catch(e){}
// ---- 文明（关卡）系统：每 CIV_LEN 波终结一个文明 ----
const CIV_LEN=12;            // 每 12 波为一次「文明终结战」
let civ=1, civName='', cinema=null, finalBoss=null;
const CIV_A=['苍穹','幽蓝','赤铁','辉光','深黯','晶簇','熔火','霜寂','雷鸣','虚数','砂海','星屑','玄铁','流明'];
const CIV_B=['联邦','王朝','议会','教团','母星','同盟','帝国','集群','遗迹','圣殿','公约','氏族'];
function rollCivName(){ return CIV_A[Math.floor(Math.random()*CIV_A.length)]+CIV_B[Math.floor(Math.random()*CIV_B.length)]; }

function newPlayer(){
  return {x:W/2,y:H-150,r:6,bank:0,thrust:0,muzzle:0,hurtT:0,shieldHit:0,upgradeT:0,trailT:0,hp:4,maxhp:4,spd:320,inv:0,fireT:0,dead:false,
    shots:2,damage:10,rate:1,pierce:0,bounce:0,explode:0,poison:0,shock:0,burn:0,frost:0,
    homing:0,rapid:0,crit:0,big:0,echo:0,bomb:2,shieldMax:0,shield:0,shieldT:0,guard:0,
    lifesteal:0,drone:0,laser:0,supply:0,bloom:0,side:0,back:0,
    fan:0,homingT:0,droneGuard:0,droneLaser:0,
    lv:{},order:[],evolutions:[]};
}

// ============================== 弹色：卡组越强，子弹颜色越高级 ==============================
// 7 档：暖黄 → 青 → 翠绿 → 紫 → 品红 → 橙焰 → 琥珀金（按「卡组评分」自动升级，卡组栏小圆点实时显示）
// 全部避开接近纯白的高明度色：叠加上千发叠加 light 混合时也不会糊成一片白
const BULLET_COL=['#ffe08a','#7fe3ff','#5cff9d','#c07bff','#ff6ad5','#ff9a3c','#ffc133'];
const BULLET_NAME=['暖黄','青','翠绿','紫','品红','橙焰','琥珀金'];
function hex2rgb(h){ const n=parseInt(h.slice(1),16); return [(n>>16)&255,(n>>8)&255,n&255]; }
function rgba(h,a){ const c=hex2rgb(h); return 'rgba('+c[0]+','+c[1]+','+c[2]+','+a+')'; }
// 往白色混一点点（t 越大越白）：暴击/高能时提亮，但保留大半本色，不至于糊成白团
function mixWhite(h,t){ const c=hex2rgb(h);
  return 'rgb('+Math.round(c[0]+(255-c[0])*t)+','+Math.round(c[1]+(255-c[1])*t)+','+Math.round(c[2]+(255-c[2])*t)+')'; }
function bulletTier(){
  if(!P)return 0;
  let s=0;
  for(const id in P.lv){
    const c=CARD_MAP[id];
    const w=c?(c.rarity==='legendary'?3:(c.rarity==='epic'?2:1)):1;
    s+=(P.lv[id]||0)*w;
  }
  return clamp(Math.floor(s/6),0,6);
}
function bulletColor(){ return BULLET_COL[bulletTier()]; }

// ============================== 精灵缓存（性能） ==============================
const spriteCache={};
// core：光斑最中心的颜色。子弹传"本色混一点白"，避免满屏高亮时糊成纯白
function glow(color,r,core){
  const k=color+'|'+r+'|'+(core||'');
  if(spriteCache[k])return spriteCache[k];
  const c=document.createElement('canvas'),R=Math.ceil(r*3);
  c.width=c.height=R*2; const g=c.getContext('2d');
  const gr=g.createRadialGradient(R,R,0,R,R,R);
  gr.addColorStop(0,core||'#fff'); gr.addColorStop(.35,color); gr.addColorStop(1,'rgba(0,0,0,0)');
  g.fillStyle=gr; g.beginPath(); g.arc(R,R,R,0,TAU); g.fill();
  spriteCache[k]=c; return c;
}
function drawGlow(x,y,r,color){
  if(!fxGlow())return;                       // 极简档：不画辉光
  const s=glow(color,r); ctx.drawImage(s,x-r*3,y-r*3,r*6,r*6);
}

// ============================== 音效（WebAudio 极简合成） ==============================
let AC=null, SFX_OFF=false, sfxT={shoot:-1,boom:-1,guard:-1};
function actx(){
  if(SFX_OFF)return null;
  if(!AC){ try{ AC=new (window.AudioContext||window.webkitAudioContext)(); }catch(e){ SFX_OFF=true; } }
  return AC;
}
function tone(f,dur,type,vol,slide){
  const ac=actx(); if(!ac)return;
  try{
    const o=ac.createOscillator(),g=ac.createGain(),t=ac.currentTime;
    o.type=type||'square'; o.frequency.setValueAtTime(f,t);
    if(slide)o.frequency.exponentialRampToValueAtTime(Math.max(40,slide),t+dur);
    g.gain.setValueAtTime(vol||.03,t); g.gain.exponentialRampToValueAtTime(.0001,t+dur);
    o.connect(g); g.connect(ac.destination); o.start(t); o.stop(t+dur+.02);
  }catch(e){}
}
// 电子噪声：方波爆炸的"碎裂感"来源（白噪声 + 带通/低通）
let noiseBuf=null;
function noise(dur,vol,f0,f1,type){
  const ac=actx(); if(!ac)return;
  try{
    if(!noiseBuf){
      noiseBuf=ac.createBuffer(1,ac.sampleRate*1.0,ac.sampleRate);
      const d=noiseBuf.getChannelData(0);
      for(let i=0;i<d.length;i++)d[i]=Math.random()*2-1;
    }
    const src=ac.createBufferSource(); src.buffer=noiseBuf; src.loop=true;
    const flt=ac.createBiquadFilter(); flt.type=type||'lowpass';
    const t=ac.currentTime;
    flt.frequency.setValueAtTime(f0||3000,t);
    if(f1)flt.frequency.exponentialRampToValueAtTime(Math.max(80,f1),t+dur);
    flt.Q.value=1.2;
    const g=ac.createGain();
    g.gain.setValueAtTime(vol||.05,t); g.gain.exponentialRampToValueAtTime(.0001,t+dur);
    src.connect(flt); flt.connect(g); g.connect(ac.destination);
    src.start(t); src.stop(t+dur+.02);
  }catch(e){}
}
// 电子琶音（抽卡/升级用）
function arp(base,steps,step,vol,type){
  const ac=actx(); if(!ac)return;
  try{ steps.forEach((n,i)=>setTimeout(()=>tone(base*Math.pow(2,n/12),step,type||'square',vol||.035),i*55)); }catch(e){}
}
// 电子音效（chiptune 风）：方波 + 噪声 burst + 频率骤降
const SFX={
  // 射击：极短的高频电子"嗒"
  shoot(){ if(tick-sfxT.shoot<0.075)return; sfxT.shoot=tick;
    tone(1180,.035,'square',.010,760); noise(.02,.012,6000,2600,'highpass'); },
  // 击杀/爆炸：电子爆裂 —— 噪声碎裂 + 方波骤降 + 高频 chip
  boom(){ if(tick-sfxT.boom<0.06)return; sfxT.boom=tick;
    noise(.16,.075,5200,420);                       // 碎裂噪声
    tone(300,.17,'square',.055,48);                 // 方波骤降（爆炸主体）
    tone(1500,.035,'square',.022,900);              // 高频 chip
  },
  // 大爆炸（爆裂弹头/BOSS）：更长更沉
  bigboom(){if(tick-sfxT.boom<.08)return;sfxT.boom=tick; noise(.34,.10,4200,220); tone(220,.34,'sawtooth',.07,32);
    setTimeout(()=>noise(.22,.05,2600,180),70); },
  hurt(){ tone(420,.28,'square',.055,70); noise(.14,.04,1400,300); },
  pick(){ arp(523,[0,4,7,12],.09,.032,'square'); },        // 上升琶音
  bomb(){ noise(.5,.10,5000,150); tone(180,.5,'sawtooth',.075,26);
    setTimeout(()=>tone(90,.4,'square',.05,24),90); },
  die(){ tone(500,.16,'square',.06,300); setTimeout(()=>tone(340,.3,'square',.055,150),150);
    setTimeout(()=>tone(180,.6,'sawtooth',.05,45),330); noise(.5,.05,1800,120); },
  bossdie(){ noise(.9,.11,4600,110); tone(240,.9,'sawtooth',.075,30);
    [0,160,340,560].forEach((d,i)=>setTimeout(()=>{noise(.3,.055,3000,140);tone(160-i*26,.3,'square',.05,28);},d)); },
  wave(){ arp(659,[0,7],.1,.028,'square'); },
  // 拦截：清脆电子 ping
  guard(){ if(tick-sfxT.guard<0.05)return; sfxT.guard=tick;
    tone(1760,.045,'square',.018,2400); noise(.025,.014,7000,4000,'highpass'); },
  // 抽卡升级/获得稀有卡
  rare(){ arp(659,[0,4,7,12,16,19],.1,.034,'square'); },
  // 激光脉冲：一跳一声，短促上滑
  laser(){ tone(720,.07,'sawtooth',.018,1500); noise(.04,.012,5200,3000,'highpass'); }
};

function cycleFX(){
  FX=(FX+1)%3;
  try{ localStorage.setItem('br_fx',String(FX)); }catch(e){}
  $('fxbtn').textContent='✨'+FX_NAME[FX];
  $('fxbtn').style.color=FX===2?'#ffd36b':(FX?'#c9bda6':'#6b6355');
}
function applyFX(){ $('fxbtn').textContent='✨'+FX_NAME[FX];
  $('fxbtn').style.color=FX===2?'#ffd36b':(FX?'#c9bda6':'#6b6355'); }

// 卡牌池兜底：服务端把内置卡池注入到 FALLBACK_CARDS（见 /api 首页），
// 若注入失败（本地直接打开 HTML），CARDS 保持由 /api/cards 填充。
if(typeof FALLBACK_CARDS!=='undefined'&&FALLBACK_CARDS&&FALLBACK_CARDS.length){
  CARDS=FALLBACK_CARDS.slice(); CARD_MAP={}; CARDS.forEach(c=>CARD_MAP[c.id]=c);
}

// ============================== 背景音乐（控制台导入，全服共享） ==============================
const AUD=new Audio(); AUD.loop=false; AUD.preload='auto';
let MUSIC=[], mIdx=0, mReady=false, mFade=null, mOn=true, mVol=0.45, mShuffle=true;
let musicWanted=false, musicLoading=null, musicStopTimer=null, musicAttempt=0, musicConfigured=false;
AUD.addEventListener('ended',()=>{if(mOn&&musicWanted)nextTrack(true);});
AUD.addEventListener('error',()=>{if(mOn)setMusicUI('音频读取失败 · 点击音乐键重试');});
function setMusicUI(t){ const el=$('musicname'); if(el)el.textContent=t||''; }
function loadMusic(){
  if(musicLoading)return musicLoading;
  setMusicUI('正在读取音乐…');
  musicLoading=jget('/api/music').then(j=>{
    if(!j.ok||!Array.isArray(j.files))throw Error('音乐列表读取失败 · 点击重试');
    MUSIC=j.files.filter(t=>typeof t.name==='string'&&typeof t.url==='string');mReady=true;
    if(!musicConfigured){
      mOn=j.enabled!==false;mVol=typeof j.volume==='number'&&Number.isFinite(j.volume)?clamp(j.volume,0,1):.45;
      try{const saved=localStorage.getItem('br_mvol');if(saved!==null&&Number.isFinite(+saved))mVol=clamp(+saved,0,1);}catch(_){}
      musicConfigured=true;
    }
    mShuffle=j.shuffle!==false;$('musicvol').value=Math.round(mVol*100);
    $('musicbtn').textContent=mOn?'🎵':'🔇';
    if(!MUSIC.length){setMusicUI('尚未导入音乐 · 控制台可导入');return;}
    if(!mOn){setMusicUI('音乐已关闭');return;}
    if(musicWanted&&AUD.paused)return playTrack(mShuffle?Math.floor(Math.random()*MUSIC.length):0);
    setMusicUI((AUD.paused?'':'♪ ')+MUSIC[mIdx%MUSIC.length].name.replace(/\.[^.]+$/,''));
  }).catch(e=>{mReady=false;setMusicUI(e.message);}).finally(()=>{musicLoading=null;});
  return musicLoading;
}
async function playTrack(i){
  if(!mOn||!MUSIC.length)return;
  clearTimeout(musicStopTimer);musicStopTimer=null;
  const attempt=++musicAttempt;
  mIdx=((i%MUSIC.length)+MUSIC.length)%MUSIC.length;
  const t=MUSIC[mIdx];
  AUD.src=t.url; AUD.volume=0;
  try{
    await AUD.play();
    if(attempt!==musicAttempt)return;
    if(!mOn||!musicWanted){AUD.pause();return;}
    $('musicbtn').textContent='🎵';setMusicUI('♪ '+t.name.replace(/\.[^.]+$/,''));fadeTo(mVol,1.0);
  }catch(e){
    if(attempt!==musicAttempt)return;
    setMusicUI(e.name==='NotAllowedError'?'点击音乐键开始播放':'音频读取失败 · 点击音乐键重试');
  }
}
function fadeTo(v,sec){
  if(mFade)clearInterval(mFade);
  const from=AUD.volume, to=clamp(v,0,1), steps=Math.max(1,Math.round(sec*20)), dv=(to-from)/steps;
  let n=0; mFade=setInterval(()=>{
    n++; AUD.volume=clamp(from+dv*n,0,1);
    if(n>=steps){AUD.volume=to;clearInterval(mFade);mFade=null;}
  },50);
}
function nextTrack(auto){
  if(auto&&(!mOn||!musicWanted))return;
  if(!auto){mOn=true;musicWanted=true;}
  if(!MUSIC.length){loadMusic();return;}
  if(mShuffle&&MUSIC.length>1){ let k=mIdx; while(k===mIdx)k=Math.floor(Math.random()*MUSIC.length); playTrack(k); }
  else playTrack(mIdx+1);
}
function musicStart(){
  musicWanted=true;clearTimeout(musicStopTimer);musicStopTimer=null;
  if(!mReady||!MUSIC.length){loadMusic();return;}
  if(!mOn)return;
  if(!AUD.paused){fadeTo(mVol,.3);return;}
  return playTrack(mShuffle?Math.floor(Math.random()*MUSIC.length):0);
}
function musicStop(){
  musicWanted=false;++musicAttempt;clearTimeout(musicStopTimer);fadeTo(0,.3);
  musicStopTimer=setTimeout(()=>{if(!musicWanted)AUD.pause();musicStopTimer=null;},350);
}
function toggleMusic(){
  if(!mOn||AUD.paused||AUD.error){mOn=true;musicConfigured=true;$('musicbtn').textContent='🎵';musicStart();}
  else{mOn=false;$('musicbtn').textContent='🔇';musicStop();setMusicUI('音乐已关闭');}
}
function musicVol(v){ mVol=clamp(v,0,1); if(mOn)fadeTo(mVol,.15); }
