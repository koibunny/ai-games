function loop(t){
  requestAnimationFrame(loop);
  const raw=Math.max(0,(t-lastT)/1000);lastT=t;perfGuard(raw);
  if(document.hidden)return;
  try{
    let scale=SCENE==='play'&&pickVisible()?(PICK_MODE==='pause'?0:PICK_MODE==='slow'?.18:1):1;
    if(SCENE==='pause'||SCENE==='over'||SCENE==='menu')scale=0;
    accumulator+=Math.min(.25,raw)*scale;
    let steps=0;
    while(accumulator>=1/60&&steps++<15){update(1/60);accumulator-=1/60;
      if(SCENE==='over'||SCENE==='pause'||(SCENE==='play'&&pickVisible()&&PICK_MODE==='pause')){accumulator=0;break;}}
    renderDt=Math.min(.1,raw)*scale;
    // 装饰背景使用独立时钟；菜单和选卡仍可航行，主动暂停时冻结。
    render(renderDt,SCENE==='pause'?0:Math.min(.1,raw));
  }catch(e){loopErr++;if(loopErr<=3)console.error('帧异常',e);pauseGame();showToast('游戏已暂停：'+e.message);}
}

let loopErr=0;

// ============================== 流程 ==============================
function startGame(){
  $('menu').classList.add('hidden');$('overlay').scrollTop=0;
  P=newPlayer();clearInput();rings=[];echoCD=0;bloomCD=0;shake=0;tick=0;sfxT={shoot:-1,boom:-1,guard:-1};accumulator=0;closePick();
  runStats={damage:{},hits:{}};runId=null;
  runReady=jpost("/api/run",{difficulty:DIFF}).then(j=>{runId=j.run_id;}).catch(()=>showToast("战绩服务暂不可用，本局仍可游玩"));
  E=[];EB=[];B=[];PT=[];PU=[];lasers=[];drones=[]; resetLaser();
  wave=1;score=0;kills=0;graze=0;elapsed=0;spawnT=1;waveT=15;cardTimer=CARD_CD;
  pending=1;pity=0;boss=null;finalBoss=null;cinema=null;submitted=false;guardKills=0;
  civ=1;civName=civilization().name;pickSrc='开局补给！';   // 上来就抽一张，立刻进入构筑
  $('bossbar').classList.remove('on');
  $('overlay').classList.add('hidden');
  $('pause').classList.add('hidden');$('over').classList.add('hidden');
  $('bombbtn').classList.remove('hidden');
  $('pausebtn').classList.remove('hidden');
  syncHUD();syncDeck();
  SCENE='play'; lastT=performance.now();
  $('submitbtn').disabled=false;$('submitbtn').textContent='记录战绩';$('scorestatus').textContent='';
  musicStart();                      // 点「开始」是用户手势，浏览器允许放音乐
  post('start',DIFF);
}
function pauseGame(){clearInput();accumulator=0;SCENE='pause';$('overlay').classList.remove('hidden');$('pause').classList.remove('hidden');}
function resumeGame(){clearInput();accumulator=0;SCENE='play';$('overlay').classList.add('hidden');$('pause').classList.add('hidden');lastT=performance.now();}
function gameOver(){
  SCENE='over'; SFX.die(); fadeTo(mVol*0.35,.8);
  pending=0;
  $('overlay').classList.remove('hidden');
  $('menu').classList.add('hidden');$('pause').classList.add('hidden');
  closePick();
  $('over').classList.remove('hidden');
  $('r_score').textContent=Math.floor(score);$('r_wave').textContent=wave;$('r_time').textContent=Math.floor(elapsed)+'s';
  $('r_kills').textContent=kills;$('r_graze').textContent=graze;
  const gk=$('r_guard'); if(gk)gk.textContent=guardKills;
  $('r_build').innerHTML=P.order.length?P.order.map(id=>'<span class="mini">'+esc(CARD_MAP[id]?.icon||'◆')+' '+esc(CARD_MAP[id]?.name||id)+' <b>×'+P.lv[id]+'</b></span>').join(''):'<span class="mini">一张卡都没抽到…</span>';
  $('bombbtn').classList.add('hidden');
  $('pausebtn').classList.add('hidden');
  renderRunReport();loadLB();
  post('over',score+' 分 / 波次'+wave);
}
function post(type,text){jpost('/api/event',{type,text}).catch(()=>{});}
async function submitScore(){
  if(submitted||SCENE!=='over')return;
  const btn=$('submitbtn');btn.disabled=true;$('scorestatus').textContent='正在记录…';
  try{await runReady;if(!runId)throw Error('本局未连接战绩服务，请下一局再试');
    const name=($('r_name').value||'飞行员').trim()||'飞行员';
    const j=await jpost('/api/score',{run_id:runId,name,score:Math.floor(score),wave,time:Math.floor(elapsed),graze,kills,cards:P.order.length,difficulty:DIFF});
    submitted=true;btn.textContent='已记录';$('scorestatus').textContent=j.rank?'本难度第 '+j.rank+' 名':'战绩已记录';loadLB(j.list);
  }catch(e){btn.disabled=false;$('scorestatus').textContent=e.message+'，可点击重试';}
}

function loadLB(list){
  const f=(arr,limit=Infinity)=>{
    const rows=(arr||[]).filter(r=>r.difficulty===({easy:'轻松',normal:'普通',hell:'炼狱'})[DIFF]).slice(0,limit);
    if(!rows.length)return '<div style="color:#7995a5;font-size:12px;padding:6px">本难度暂无战绩</div>';
    return rows.map((r,i)=>'<div class="lbrow"><span>'+(i+1)+'</span><span>'+esc(r.name)+'</span><span>'+Number(r.score)+' · '+Number(r.wave)+'波 · '+esc(r.difficulty)+'</span></div>').join('');
  };
  const show=rows=>{$('lbwrap').innerHTML=f(rows);$('lb_menu').innerHTML=f(rows,8);};
  if(list){show(list);return;}
  jget('/api/leaderboard').then(j=>{if(j&&j.ok)show(j.list);});
}

// ============================== 启动 ==============================
jget('/api/cards').then(j=>{
  if(SCENE==='menu'&&j&&j.cards&&j.cards.length){ CARDS=j.cards; CARD_MAP={}; CARDS.forEach(c=>CARD_MAP[c.id]=c); }
});
jget('/api/config').then(j=>{if(j&&j.ok){
  if(SCENE==='menu')setDiff(j.difficulty||'normal');
  // 控制台的「发光特效 / 星空背景」作为默认值；玩家自己在页面调过就以玩家为准
  let mine=null; try{ mine=localStorage.getItem('br_fx'); }catch(e){}
  FX=(mine!==null)?Math.min(2,Math.max(0,+mine)):Math.min(2,Math.max(0,+(j.fx_level??1)));
  applyFX();
  BGSTARS=!!(j.bg_stars!==false);
  // 背景：控制台定默认值，玩家在页面点过就以玩家为准
  BGSPEED=Number.isFinite(+j.bg_speed)?Math.max(0,+j.bg_speed):45;
  BGALPHA=(j.bg_alpha===undefined||j.bg_alpha==='')?.88:clamp(+j.bg_alpha,0,1);
  BGFIT=(j.bg_fit==='cover')?'cover':'tile';
  let bmine=null; try{ bmine=localStorage.getItem('br_bgmode'); }catch(e){}
  BGMODE=(bmine&&BGMODE_NAME[bmine])?bmine:(BGMODE_NAME[j.bg_mode]?j.bg_mode:'star');
  loadBGList(); applyBG();
}});
function setDiff(d){
  if(SCENE!=='menu'||!DIFFCFG[d])return;
  DIFF=d; $('diffinfo').textContent=({easy:'轻松',normal:'普通',hell:'炼狱'})[d]||d;
  [...$('diffs').children].forEach(b=>b.classList.toggle('on',b.dataset.d===d));loadLB();
}
// 绑定：逐条容错，某条失败不影响其它按钮
const BIND=[
  ['机库预览',()=>{const text={cruise:'银白复合装甲 · 双矢量推进器 · 核心判定点保持不变',fire:'翼架展开 · 双炮口脉冲 · 推进器同步增压',shield:'环形能量护盾 · 定向受击反馈 · 自动充能',hit:'装甲冲击闪烁 · 短暂无敌保护 · 飞船轮廓保持可见',critical:'破损装甲 · 间歇警示灯 · 引擎损伤烟迹',evolved:'四阶外翼展开 · 紫晶能源导轨 · 进化轨道环'};document.querySelectorAll('[data-preview]').forEach(btn=>btn.onclick=()=>{showcaseState=btn.dataset.preview;document.querySelectorAll('[data-preview]').forEach(b=>b.classList.toggle('on',b===btn));$('previewdesc').textContent=text[showcaseState];});}],
  ['选卡模式',()=>{$('pickmode').value=PICK_MODE;$('pickmode').onchange=e=>{PICK_MODE=e.target.value;try{localStorage.setItem('br_pickmode',PICK_MODE);}catch(_){};};}],
  ['难度',   ()=>{[...$('diffs').children].forEach(b=>b.onclick=()=>setDiff(b.dataset.d));}],
  ['开始',   ()=>{$('startbtn').onclick=startGame;}],
  ['再来',   ()=>{$('againbtn').onclick=startGame;}],
  ['继续',   ()=>{$('resumebtn').onclick=resumeGame;}],
  ['放弃',   ()=>{$('quitbtn').onclick=()=>{SCENE='menu';closePick();$('overlay').classList.remove('hidden');$('over').classList.add('hidden');$('pause').classList.add('hidden');$('menu').classList.remove('hidden');$('bombbtn').classList.add('hidden');$('pausebtn').classList.add('hidden');};}],
  ['跳过',   ()=>{$('skipbtn').onclick=skipPick;}],
  ['折叠',   ()=>{$('pickfold').onclick=togglePickFold;}],
  ['提交',   ()=>{$('submitbtn').onclick=submitScore;}],
  ['布局',   ()=>{$('layoutbtn').onclick=cycleLayout;}],
  ['炸弹',   ()=>{$('bombbtn').onclick=useBomb;}],
  ['特效',   ()=>{$('fxbtn').onclick=cycleFX;}],
  ['背景',   ()=>{$('bgbtn').onclick=cycleBG;}],
  ['音乐盒', ()=>{const t=$('mustitle');
    let open=false; try{open=localStorage.getItem('br_musopen')==='1';}catch(e){}
    const set=o=>{open=o;
      $('musbox').classList.toggle('fold',!open);
      $('musfold').textContent=open?'▾':'▸';
      try{localStorage.setItem('br_musopen',open?'1':'0');}catch(e){}};
    t.onclick=()=>set(!open);
    // 手机上默认收起（第一次进），电脑端默认展开
    set(open||IS_PC);}],
  ['换背景图',()=>{$('bgnext').onclick=()=>setBGImage(BGIDX+1);}],
  ['暂停键', ()=>{$('pausebtn').onclick=()=>{if(SCENE==='play')pauseGame();else if(SCENE==='pause')resumeGame();};}],
  ['开火',   ()=>{$('autofire').onclick=()=>setAutoFire(!AUTOFIRE);}],
  ['静音',   ()=>{$('mutebtn').onclick=()=>{SFX_OFF=!SFX_OFF;$('mutebtn').textContent=SFX_OFF?'🔇':'🔊';};}],
  ['音乐',   ()=>{$('musicbtn').onclick=toggleMusic;}],
  ['下一首', ()=>{$('musicnext').onclick=()=>nextTrack(false);}],
  ['音量',   ()=>{$('musicvol').oninput=e=>{const v=+e.target.value/100; musicVol(v); try{localStorage.setItem('br_mvol',String(v));}catch(_){}}}],
  ['键盘',   ()=>bindKeys()],
  ['指针',   ()=>bindPointer()],
];
for(const [name,fn] of BIND){ try{ fn(); }catch(e){ try{console.warn('绑定失败['+name+']:',e);}catch(_){} } }
// 启动链：每一步独立容错。任何一步出问题都不会导致后面的按钮/事件失效
const BOOT=[
  ['布局',    ()=>applyLayout()],
  ['特效',    ()=>applyFX()],
  ['开火',    ()=>setAutoFire(AUTOFIRE)],
  ['星空',    ()=>initStars()],
  ['背景',    ()=>{applyBG();loadBGList();}],
  ['画布',    ()=>resize()],
  ['玩家',    ()=>{P=newPlayer();updateFlightHUD();}],
  ['HUD',     ()=>syncHUD()],
  ['战绩榜',  ()=>loadLB()],
  ['音乐',    ()=>loadMusic()],
];
for(const [name,fn] of BOOT){
  try{ fn(); }catch(e){ try{console.warn('初始化失败['+name+']:',e);}catch(_){} }
}
try{ requestAnimationFrame(t=>{lastT=t;loop(t);}); }
catch(e){ try{console.warn('启动循环失败:',e);}catch(_){} }
