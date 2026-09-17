// ============================== 输入 ==============================
function bindKeys(){
addEventListener('keydown',e=>{
  if(e.target?.closest?.('input,textarea,select,[contenteditable="true"]'))return;
  const k=e.key.toLowerCase();
  if(e.repeat&&!['w','a','s','d','arrowup','arrowdown','arrowleft','arrowright','shift','j'].includes(k))return;
  keys[k]=true;
  if(['arrowup','arrowdown','arrowleft','arrowright',' '].includes(k))e.preventDefault();
  if(k===' '&&SCENE==='play')useBomb();
  if(k===' '&&SCENE==='menu')startGame();
  if((k==='p'||k==='escape')&&(SCENE==='play')){pauseGame();}
  else if((k==='p'||k==='escape')&&SCENE==='pause'){resumeGame();}
  // 抽卡浮层：按 1/2/3 直接选，回车/0 跳过 —— 全程不暂停
  if(pickVisible&&pickVisible()&&SCENE==='play'){
    if(k==='tab'){ togglePickFold(); e.preventDefault&&e.preventDefault(); }
    else if(!pickFolded){
      if(['1','2','3'].includes(k)){ choose(+k-1); e.preventDefault&&e.preventDefault(); }
      else if(k==='enter'||k==='0'||k==='`'){ skipPick(); }
    }
  }
  if(k==='enter'&&SCENE==='over'&&!pickVisible())startGame();
  if(k==='f')setAutoFire(!AUTOFIRE);
  if(k==='j')firing=true;                       // 键盘手动开火兜底
});
addEventListener('keyup',e=>{const k=e.key.toLowerCase();keys[k]=false;if(k==='j')firing=false;});
}
function toLogic(cx,cy){
  const r=cv.getBoundingClientRect();
  return {x:((cx-r.left)*(cv.width/r.width)-VIEW.ox)/VIEW.s, y:((cy-r.top)*(cv.height/r.height)-VIEW.oy)/VIEW.s};
}
// 鼠标：指哪飞哪（绝对跟手，无速度限制）；触摸：相对拖动（手指不挡飞机）
function bindPointer(){
cv.addEventListener('pointerdown',e=>{
  if(SCENE!=='play'||activePointerId!==null)return;
  activePointerId=e.pointerId;
  const p=toLogic(e.clientX,e.clientY);
  pointer.down=true; pointer.rel=(e.pointerType==='touch');
  pointer.sx=P.x-p.x; pointer.sy=P.y-p.y;                    // 触摸用的相对偏移
  pointer.x=p.x; pointer.y=p.y;
  if(e.button===0||e.pointerType!=='mouse')firing=true;   // 左键/手指按住 = 开火
  if(!pointer.rel)aimActive=true;
  cv.setPointerCapture&&cv.setPointerCapture(e.pointerId);
});
cv.addEventListener('pointermove',e=>{
  const p=toLogic(e.clientX,e.clientY);
  if(SCENE!=='play')return;
  if(e.pointerType==='touch'){
    if(!pointer.down||activePointerId!==e.pointerId)return;
    pointer.x=clamp(p.x+pointer.sx,P.r+6,W-P.r-6);
    pointer.y=clamp(p.y+pointer.sy,P.r+6,H-P.r-6);aimActive=true;
  }else{                                   // 鼠标：悬停即跟手，不必按下
    if(SCENE!=='play')return;
    pointer.x=clamp(p.x,P.r+6,W-P.r-6);
    pointer.y=clamp(p.y,P.r+6,H-P.r-6);aimActive=true;
  }
});
addEventListener('pointerup',e=>{if(e.pointerId!==activePointerId)return;activePointerId=null;if(pointer.rel)aimActive=false;pointer.down=false;firing=false;});
addEventListener('pointercancel',()=>{activePointerId=null;pointer.down=false;aimActive=false;firing=false;});
addEventListener('blur',()=>{clearInput();if(SCENE==='play')pauseGame();});
  document.addEventListener('visibilitychange',()=>{if(document.hidden){clearInput();if(SCENE==='play')pauseGame();}lastT=performance.now();accumulator=0;});
addEventListener('resize',()=>{try{resize();}catch(e){}});
addEventListener('orientationchange',()=>{setTimeout(()=>{try{resize();}catch(e){}},260);});
}

function setAutoFire(v){
  AUTOFIRE=!!v;
  $('autofire').textContent=AUTOFIRE?'🔫 自动':'🔫 手动';
  $('autofire').classList.toggle('on',AUTOFIRE);
  try{ localStorage.setItem('br_autofire',AUTOFIRE?'1':'0'); }catch(e){}
}

// ============================== 主循环 ==============================
function update(dt){
  // 文明字幕：0.18 倍慢镜头，让爆炸与残骸慢慢飘
  if(SCENE==='cinema'&&cinema){
    const slow=dt*0.18;
    cinema.t+=dt;
    tick+=slow;
    for(const r of rings)r.t+=slow;
    rings=rings.filter(r=>r.t<r.life);
    for(const p of PT){p.t+=slow;p.x+=p.vx*slow;p.y+=p.vy*slow;p.vx*=Math.pow(.985,dt*60);p.vy*=Math.pow(.985,dt*60);if(p.t>=p.life)p.dead=true;}
    PT=PT.filter(p=>!p.dead);
    for(const e of E){ if(e.dead){e.deathT-=slow; if(e.deathT<=0)e.deathT=0.001;} }
    for(const b of B){b.x+=b.vx*slow;b.y+=b.vy*slow;}
    if(shake>0)shake*=.9;
    if(cinema.t>=cinema.dur)civNext();
    return;
  }
  if(SCENE!=='play'||P.dead)return;
  tick+=dt; elapsed+=dt;
  const oldPX=P.x,oldPY=P.y;
  P.muzzle=Math.max(0,P.muzzle-dt);P.hurtT=Math.max(0,P.hurtT-dt);P.shieldHit=Math.max(0,P.shieldHit-dt);P.upgradeT=Math.max(0,P.upgradeT-dt);
  // 每帧视觉粒子预算独立于爆炸伤害。
  boomFrame=0;
  if(echoCD>0)echoCD-=dt;
  if(bloomCD>0)bloomCD-=dt;
  // 敌人空间网格 + 追踪目标表：命中/追踪都不再逐发暴力遍历全场
  if(E.length>28)buildEGrid(); else EGRID=null;
  HT.length=0;
  for(const e of E){ if(!e.dead&&HT.length<24)HT.push(e); }
  if(bannerT>0){bannerT-=dt;if(bannerT<=0)$('banner').classList.remove('on');}
  // 波次：15 秒一波，抽卡 25 秒保底
  waveT-=dt; cardTimer-=dt;
  if(waveT<=0&&!boss){ wave++; onWave(); waveT=15; }
  if(cardTimer<=0){cardTimer+=CARD_CD;pending++;pickSrc='存活奖励！';}
  // 生成：数量与频率双指数爆发（同屏上限保护帧率）
  if(!boss){
    spawnT-=dt;
    if(E.length<5)spawnT=Math.min(spawnT,.12);      // 快被打空时立刻补场，不让屏幕闲着
    if(spawnT<=0){
      const d=DIFFCFG[DIFF];
      const room=Math.max(0,MAX_ENEMY-E.length);
      const n=Math.min(room,capGrow(wave,2,30));
      const bag=['grunt','grunt','zig'];
      if(wave>=4)bag.push(civilization().enemy);
      if(wave>=2)bag.push('shooter');
      if(wave>=3)bag.push('spread','shooter');
      if(wave>=5)bag.push('spread','zig');
      if(wave>=8)bag.push('spread','shooter','zig');
      for(let i=0;i<n;i++){
        const e=spawnEnemy(bag[Math.floor(Math.random()*bag.length)]);
        e.y=-40-(i%4)*38;                            // 编队：错开进场（仅 4 排，避免屏外堆积占位）
        e.spd*=Math.min(2.2,1+(wave-1)*.045);        // 波次越高入场越快
      }
      spawnT=Math.max(.18,1.6*Math.pow(.93,wave-1))*d.rate;
    }
  }
  // 玩家
  let vx=0,vy=0;
  if(keys['a']||keys['arrowleft'])vx-=1;
  if(keys['d']||keys['arrowright'])vx+=1;
  if(keys['w']||keys['arrowup'])vy-=1;
  if(keys['s']||keys['arrowdown'])vy+=1;
  const slow=(keys['shift']?0.45:1);
  // 键盘和指针目标共享推进器速度限制。
  const len=Math.hypot(vx,vy)||1;
  if(vx||vy){aimActive=false;
    P.x=clamp(P.x+vx/len*P.spd*slow*dt,P.r+6,W-P.r-6);
    P.y=clamp(P.y+vy/len*P.spd*slow*dt,P.r+6,H-P.r-6);
  }
  if(aimActive){const dx=pointer.x-P.x,dy=pointer.y-P.y,dist=Math.hypot(dx,dy),step=P.spd*slow*dt;
    if(dist>0){P.x+=dx/dist*Math.min(dist,step);P.y+=dy/dist*Math.min(dist,step);}}
  P.bank+=(clamp((P.x-oldPX)/dt/320,-1,1)-P.bank)*Math.min(1,dt*9);
  P.thrust+=(clamp(Math.hypot(P.x-oldPX,P.y-oldPY)/dt/320,0,1)-P.thrust)*Math.min(1,dt*7);
  P.inv-=dt;
  // 开火：按住鼠标左键 / 手指按住屏幕（或开启自动开火）
  P.fireT-=dt;
  // 固定步长下保留计时余量，确保不同刷新率下火力一致。
  const cd=Math.max(FIRE_CD_MIN,0.16*P.rate);
  if(firing||AUTOFIRE){while(P.fireT<=0){fire();P.fireT+=cd;}}else P.fireT=Math.max(0,P.fireT);
  if(P.shieldMax){P.shieldT-=dt;if(P.shieldT<=0){P.shieldT=8;if(P.shield<P.shieldMax){P.shield++;syncHUD();}}}
  updateLaser(dt);                       // 贯穿激光：等级越高越快，3 级起常亮
  if(SCENE!=='play')return;
  // 僚机：环绕 + 拦截力场 + 补射 + 贯穿极光
  updateDrones(dt);
  if(SCENE!=='play')return;
  fireHoming(dt);                        // 追踪弹独立发射器
  // 子弹
  if(P.guard>0&&EB.length)buildEBGrid();          // 防御子弹：给敌弹建空间网格，避免逐发暴力比对
  for(const b of B){
    if(b.dead)continue;
    const oldBX=b.x,oldBY=b.y;
    b.life-=dt;
    if(b.homing){
      // 目标缓存：锁定后一直追，目标没了才重搜（且每 6 帧最多重搜一次）
      // 旧版是每颗子弹每帧遍历全场 —— 上千发时就是几十万次距离计算，卡顿大头之一
      if(b.tgt&&b.tgt.dead)b.tgt=null;
      b.rt=(b.rt||0)-1;
      if(!b.tgt||b.rt<=0){
        b.rt=6;
        let best=null,bd=1e9;
        // 有防御子弹时优先迎击敌弹，把弹幕在半路打掉
        if(P.guard>0&&b.guard>0){
          const t=nearestEB(b.x,b.y,340);
          if(t){best=t;bd=Math.hypot(t.x-b.x,t.y-b.y);}
        }
        if(!best){
          for(const e of HT){const d=Math.hypot(e.x-b.x,e.y-b.y);if(d<bd&&d<420){bd=d;best=e;}}
        }
        b.tgt=(best&&bd<520)?best:null;
      }
      if(b.tgt){
        const ta=Math.atan2(b.tgt.y-b.y,b.tgt.x-b.x), ca=Math.atan2(b.vy,b.vx);
        let da=((ta-ca+Math.PI*3)%TAU)-Math.PI;
        const turn=(2+b.homing*1.6)*(b.tgt.dead===undefined?1.7:1)*dt;   // 追弹幕时转向更猛
        const na=ca+clamp(da,-turn,turn), sp=Math.hypot(b.vx,b.vy);
        b.vx=Math.cos(na)*sp; b.vy=Math.sin(na)*sp;
      }
    }
    b.x+=b.vx*dt; b.y+=b.vy*dt;
    if(b.x<b.r){b.x=b.r;if(b.bounce>0){b.bounce--;b.vx=-b.vx;b.hits.clear();}else b.dead=true;}
    if(b.x>W-b.r){b.x=W-b.r;if(b.bounce>0){b.bounce--;b.vx=-b.vx;b.hits.clear();}else b.dead=true;}
    if(b.y<b.r){b.y=b.r;if(b.bounce>0){b.bounce--;b.vy=-b.vy;b.hits.clear();}else b.dead=true;}
    if(b.y>H+b.r*2)b.dead=true;
    if(b.life<=0)b.dead=true;
    // 防御子弹：命中敌弹后立即移除双方的后续碰撞资格。
    if(P.guard>0&&b.guard>0&&!b.dead&&EB.length){
      const R=b.r+9+P.guard*3;                       // 等级越高，拦截判定范围越大
      const list=collectEB(b.x,b.y,R,Math.min(b.guard,P.guard));
      if(list.length){
        for(const eb of list){
          eb.dead=true; b.guard--; guardKills++; score+=2;
          for(let i=0;i<4;i++)PT.push({x:eb.x,y:eb.y,vx:rnd(-120,120),vy:rnd(-120,120),
            life:rnd(.14,.3),t:0,c:'#9fe8ff',r:rnd(1.5,2.6)});
        }
        SFX.guard();
        if(b.pierce>0)b.pierce--;            // 穿甲弹：拦下一批后继续飞
        else b.dead=true;
      }
    }
    const near=(E.length>28)?collectE(b.x,b.y,b.r+70).slice():E;
    for(const e of near){
      if(b.dead)break;                       // 已被拦截/命中，不再结算后续敌人
      if(e.dead||b.hits.has(e.id))continue;
      if(segmentHit(oldBX,oldBY,b.x,b.y,e.x,e.y,e.r+b.r)){
        b.hits.add(e.id);
        const dmg=b.dmg*(b.crit?RULES.crit_mult:1);
        damageEnemy(e,dmg,'#ffe08a',0,b.source||'主炮');
        applyEffects(e,b);
        for(let i=0;i<3;i++)PT.push({x:b.x,y:b.y,vx:rnd(-90,90),vy:rnd(-90,90),life:.18,t:0,c:'#ffe08a',r:2});
        // 爆裂弹头：每次命中掷骰，中了才炸（没中就当普通弹继续飞/穿透）
        if(b.explode&&rollBoom(b.explode)){
          b.boomed=true;
          explodeAt(b.x,b.y,34+10*b.explode,P.damage*(.5+.25*b.explode));
          b.dead=true; break;
        }
        if(b.pierce>0){b.pierce--;}        // 触发贯穿 = 999 次，一路穿到 BOSS
        else{b.dead=true;break;}
      }
    }
  }
  if(SCENE!=='play')return;
  B=B.filter(b=>!b.dead&&b.y>-40);

  // 敌人
  for(const e of E){
    if(e.dead){e.deathT-=dt;continue;}
    // DOT
    let mul=1;
    if(e.eff.slow){e.eff.slow.t-=dt;mul=e.eff.slow.m;if(e.eff.slow.t<=0)delete e.eff.slow;}
    if(e.eff.shock){e.eff.shock.t-=dt;mul=0;if(e.eff.shock.t<=0)delete e.eff.shock;}
    if(e.eff.poison){const p=e.eff.poison;let dmg=0;for(const stack of p.stacks){dmg+=stack.dps*Math.min(dt,stack.t);stack.t-=dt;}p.stacks=p.stacks.filter(v=>v.t>0);damageEnemy(e,dmg,'#89dc8a',0,'毒液');if(!p.stacks.length)delete e.eff.poison;}
    if(e.eff.burn){const p=e.eff.burn;damageEnemy(e,p.dps*p.stack*Math.min(dt,p.t),'#ff9f6b',0,'燃烧');p.t-=dt;if(p.t<=0)delete e.eff.burn;}
    if(e.hp<=0){killEnemy(e);continue;}
    const sp=e.spd*mul;
    if(e.boss){
      enemyPhase(e,dt);
      e.x+=e.dir*sp*dt;
      if(e.x<Math.min(90,W*.15))e.dir=1; if(e.x>W-Math.min(90,W*.15))e.dir=-1;
      e.y=110+Math.sin(tick*1.1)*18;
      if(e.laserWarn>0){
        e.laserWarn-=dt;
        if(e.laserWarn<=0){
          for(let i=-2;i<=2;i++)shootAt(e,e.laserAng+i*.045,390,7,'#ff718d',1,'lance');
        }
      }
    } else if(e.t==='zig'){ e.y+=sp*dt; e.x+=Math.sin(tick*2.4+e.phase)*sp*0.9*dt; }
    else if(['spread','shooter','warden','oracle'].includes(e.t)){ e.y+=sp*(e.y<160?1:0.25)*dt; e.x+=Math.sin(tick+e.phase)*30*dt; }
    else if(e.t==='elite'){ e.y+=sp*(e.y<170?1:0)*dt; e.x+=Math.sin(tick*0.9+e.phase)*60*dt; }
    else { e.y+=sp*dt; }
    e.x=clamp(e.x,e.r,W-e.r);
    e.hitFlash-=dt;
    if(e.y>H+60){e.dead=true;e.deathT=0;}
    if(!e.eff.shock)enemyFire(e,dt);
  }
  if(SCENE!=='play')return;
  E=E.filter(e=>!(e.dead&&e.deathT<=0));
  if(boss&&boss.dead)boss=null;
  // 敌弹
  for(const b of EB){
    if(b.dead)continue;
    const oldBX=b.x,oldBY=b.y;
    b.x+=b.vx*dt; b.y+=b.vy*dt;
    if(b.x<-30||b.x>W+30||b.y>H+30||b.y<-60)b.dead=true;
    if(!b.grazed){const d=Math.hypot(b.x-P.x,b.y-P.y);if(d<P.r+b.r+16){b.grazed=true;graze++;score+=3;}}
    if(segmentHit(oldBX-oldPX,oldBY-oldPY,b.x-P.x,b.y-P.y,0,0,P.r+b.r*.7)){hurtPlayer(b.source||'敌方弹幕');b.dead=true;}
  }
  if(P.dead)return;
  EB=EB.filter(b=>!b.dead);

  for(const r of rings)r.t+=dt;
  rings=rings.filter(r=>r.t<r.life);
  // 拾取
  for(const p of PU){
    p.y+=p.vy*dt; p.t+=dt;
    if(Math.hypot(p.x-P.x,p.y-P.y)<P.r+p.r+12){p.dead=true;if(P.hp<P.maxhp){P.hp++;syncHUD();}else score+=50;}
    if(p.y>H+20)p.dead=true;
  }
  PU=PU.filter(p=>!p.dead);
  // 粒子
  for(const p of PT){p.t+=dt;p.x+=p.vx*dt;p.y+=p.vy*dt;p.vx*=Math.pow(.96,dt*60);p.vy*=Math.pow(.96,dt*60);if(p.t>=p.life)p.dead=true;}
  PT=PT.filter(p=>!p.dead);
  const particleLimit=[1000,650,400,180][PERF.cut];if(PT.length>particleLimit)PT.splice(0,PT.length-particleLimit);
  // 抽卡
  if(pending>0&&SCENE==='play'&&!pickVisible())openPick(pickSrc);
  $('timer').textContent=mktime(elapsed);
  $('nextcard').textContent='补给 '+Math.ceil(Math.max(0,cardTimer))+'s';
  updateFlightHUD();
  $('score').textContent=Math.floor(score);
  if(boss)$('bossfill').style.width=clamp(boss.hp/boss.maxhp*100,0,100)+'%';
}

function onWave(){
  score+=wave*20; SFX.wave();
  if(wave%CIV_LEN===0&&!boss){                 // 关卡最终节点：文明终结战
    civName=civName||rollCivName(); spawnFinalBoss(); syncHUD(); return;
  }
  if(wave%3===0&&!boss)spawnBoss();
  else if(wave%2===0){
    const en=Math.min(12,capGrow(wave,1,9));            // 精英也指数增加
    for(let i=0;i<en;i++)spawnEnemy('elite');
    banner(en>=4?'E L I T E  舰 队':'E L I T E');
  }
  syncHUD();
}
