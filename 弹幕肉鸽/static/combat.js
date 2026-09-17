// ============================== 贯穿激光 ==============================
// 等级越高：脉冲越快、光束越粗；3 级起常亮不熄（视觉常驻，但伤害仍是一跳一跳结算，不是持续扣血）
// 颜色跟随「当前弹色」，沿光束跑正弦波纹
const LASER={on:false,win:0,cd:1.2,pulse:0,flash:0,x:0};
function laserCfg(lv){
  if(lv>=4)return {dur:1e9,cd:0,tick:.26,w:28,dmg:200};   // 常亮 · 最快
  if(lv===3)return {dur:1e9,cd:0,tick:.38,w:23,dmg:150};  // 常亮
  if(lv===2)return {dur:1.7,cd:3.2,tick:.45,w:19,dmg:105};// 间歇 · 更快
  return {dur:1.2,cd:4.6,tick:.55,w:15,dmg:60};           // 间歇
}
function resetLaser(){ LASER.on=false; LASER.win=0; LASER.cd=1.2; LASER.pulse=0; LASER.flash=0; }
function updateLaser(dt){
  if(!P||!P.laser){ LASER.on=false; return; }
  const c=laserCfg(P.laser);
  LASER.x=P.x;
  LASER.flash=Math.max(0,LASER.flash-dt*5);
  if(!LASER.on){
    LASER.cd-=dt;
    if(LASER.cd<=0){ LASER.on=true; LASER.win=c.dur; LASER.pulse=c.tick; }
    return;
  }
  LASER.win-=dt; LASER.pulse-=dt;
  if(LASER.pulse<=0){                       // 一跳：这一跳打中所有在光束里的敌人
    LASER.pulse=c.tick; LASER.flash=1; SFX.laser();
    const hw=c.w/2, col=bulletColor();
    for(const e of E){
      if(e.dead)continue;
      if(Math.abs(e.x-LASER.x)<hw+e.r && e.y<P.y) damageEnemy(e,c.dmg*(1+P.damage/100),col,0,'激光');
    }
    for(let i=0;i<6;i++)PT.push({x:LASER.x+rnd(-hw,hw),y:P.y-rnd(10,80),vx:rnd(-40,40),vy:rnd(-260,-90),
      life:rnd(.15,.3),t:0,c:col,r:2});
  }
  if(LASER.win<=0){ LASER.on=false; LASER.cd=c.cd; }
}
// 渐变波纹光束：整根一次横向渐变 + 沿长度方向的跑动波纹 + 中心亮芯（亮芯保留本色，不糊成白）
function drawLaser(){
  const c=laserCfg(P.laser), x=LASER.x, w=c.w, bot=P.y, col=bulletColor();
  const g=ctx.createLinearGradient(x-w/2,0,x+w/2,0);
  g.addColorStop(0,rgba(col,0)); g.addColorStop(.2,rgba(col,.32));
  g.addColorStop(.5,rgba(col,1)); g.addColorStop(.8,rgba(col,.32)); g.addColorStop(1,rgba(col,0));
  const step=14;
  for(let y=bot;y>0;y-=step){
    const k=1-y/bot;                                   // 0=枪口 1=顶端
    const wave=.60+.40*Math.sin(y*0.055-tick*11);      // 沿光柱跑动的波纹
    ctx.globalAlpha=clamp((1-k*0.45)*wave*(.55+.45*LASER.flash),0,1);
    ctx.fillStyle=g; ctx.fillRect(x-w/2,y-step,w,step+.6);
  }
  ctx.globalAlpha=.55+.4*LASER.flash;
  ctx.fillStyle=mixWhite(col,.5); ctx.fillRect(x-w*0.11,0,w*0.22,bot);
  ctx.globalAlpha=1;
  const r=w*(0.42+0.5*LASER.flash);
  const s=glow(col,r,mixWhite(col,.5)); ctx.drawImage(s,x-r*3,bot-r*3,r*6,r*6);
}

// ============================== 我方子弹（并联枪口：一发就是一堵墙） ==============================
// 穿甲弹：概率触发（5%×等级，封顶 30%）。中了就贯穿到底（含 BOSS），没中就是普通弹
const PIERCE_MAX=RULES.pierce_max, PIERCE_STEP=RULES.pierce_step;
const BOOM_MAX=0.20,  BOOM_STEP=0.04;
function rollPierce(){ return (P.pierce>0&&Math.random()<Math.min(PIERCE_MAX,PIERCE_STEP*P.pierce))?999:0; }
// 爆裂弹：每次命中掷一次骰（4%×等级，封顶 20%）
function rollBoom(lv){ return Math.random()<Math.min(BOOM_MAX,BOOM_STEP*lv); }
function mkBullet(x,y,vx,vy,r,dmg,extra){
  const o=Object.assign({x,y,vx,vy,r,dmg,pierce:rollPierce(),bounce:P.bounce,hits:new Set(),
    source:'主炮',explode:P.explode,homing:0,poison:P.poison,shock:P.shock,burn:P.burn,frost:P.frost,
    life:2.0,echo:0,crit:Math.random()<P.crit,
    guard:P.guard},extra||{});
  // 调用方没显式指定 pierce 时才用概率值（回响弹碎片固定穿透 1 次）
  if(P.evolutions.includes("crystal")){o.pierce=Math.max(1,o.pierce);o.dmg*=1.2;}
  return o;
}
// 机身挂点（相对战机中心）：所有子弹都从这些位置出膛，不会凭空出现在屏幕别处
// 顺序：机首主炮 → 左右翼根 → 外侧挂架 → 腹部副炮
const GUN_PORTS=[[0,-17],[-9,-7],[9,-7],[-14,2],[14,2],[0,-3]];
// 并联硬上限：并联只负责"一发一堵墙"，宽度交给扇形去堆
const PAR_CAP=RULES.parallel_cap;
// 并联枪口排布：每层 6 个挂点，层与层沿机身纵轴错开，队形永远规整
function fire(){
  P.muzzle=.10;
  const sp=820;
  const dmg=P.damage*(1+0.20*P.big);
  const r=3.2+P.big*1.15;
  const room=true;
  const half=false;
  // ---------- ① 并联主炮：整齐的一排，宽度受 PAR_CAP 限制 ----------
  let n=Math.min(P.shots,PAR_CAP);
  if(half)n=Math.max(4,n>>1);
  if(n>0&&room){
    for(let i=0;i<n;i++){
      // 一排 n 发：严格等间距、关于机身中心完美对称，全部垂直向上（不再有乱七八糟的张角）
      // 出膛点只由"第几发"决定，不再掺入射击挂点偏移 —— 那正是不对称、看着乱的根源
      const t=n===1?0:((i+0.5)/n-0.5)*2;                    // -1..1，严格对称
      const halfW=Math.min(30,2.2*n);                        // 齐射宽度随弹数增长并封顶
      B.push(mkBullet(P.x+t*halfW, P.y-14, 0, -sp, r, dmg));
    }
  }
  // ---------- ② 扇形弹幕：规整对称，层数可一直堆 ----------
  if(P.fan>0&&room){
    const layers=Math.min(P.fan,12);
    const damp=half?Math.max(1,layers>>1):layers;
    for(let L=0;L<damp;L++){
      // 每层 7 发、严格等角对称；层越靠外张角越宽，整体呈漂亮的羽状铺开
      const m=7;
      const spread=0.30+0.055*L;                             // 每层张角
      const spd=sp*(0.94-0.018*L);                           // 外层略慢，形成层次
      for(let k=0;k<m;k++){
        const u=m===1?0:((k+0.5)/m-0.5)*2;                   // -1..1 对称
        const ang=-Math.PI/2+u*spread;                       // 以正上方为中心严格对称
        B.push(mkBullet(P.x, P.y-14, Math.cos(ang)*spd, Math.sin(ang)*spd, r*0.92, dmg*0.8));
      }
    }
  }
  // 侧向齐射：左右成对，角度对称
  if(room)for(let s=1;s<=P.side;s++){
    const side=(s%2?1:-1);
    const a=-Math.PI/2 + side*(0.38+0.12*Math.floor((s-1)/2));
    const spd=sp*0.86;
    B.push(mkBullet(P.x+side*13, P.y+1, Math.cos(a)*spd, Math.sin(a)*spd, r, dmg));
  }
  // 尾部炮塔：从尾部喷口出膛
  if(room)for(let s=0;s<P.back;s++)
    B.push(mkBullet(P.x+(s%2?7:-7), P.y+11, 0, sp*0.8, r, dmg*0.9));
  SFX.shoot();
}
// ---------- ③ 追踪弹：独立发射器，独立冷却，与普通弹彻底分离 ----------
function fireHoming(dt){
  if(!P.homing)return;
  P.homingT-=dt;
  if(P.homingT>0)return;
  P.homingT=Math.max(0.10,0.34-P.homing*0.03);      // 等级越高发射越勤

  const n=Math.min(P.homing,8);
  for(let i=0;i<n;i++){
    const t=n===1?0:((i+0.5)/n-0.5)*2;
    const ang=-Math.PI/2+t*0.30;                    // 小角度散开，之后自己拐弯找目标
    B.push(mkBullet(P.x, P.y-14, Math.cos(ang)*700, Math.sin(ang)*700, 4.2,
                    P.damage*0.75, {kind:'homing',source:'追踪弹',homing:Math.max(2,P.homing),bounce:0,life:2.4}));
  }
}

// 爆炸只限制递归深度；范围内的伤害完整结算，视觉效果独立限量。
function explodeAt(x,y,radius,dmg,depth){
  depth=depth||0;
  if(P.evolutions.includes('nova')){radius*=1.25;dmg*=1.3;}
  if(depth>1)return;
  boomFrame++;
  if(radius>90)SFX.bigboom(); else SFX.boom();
  shake=Math.max(shake,4*(FX?1:0));
  // 爆炸的冲击光环画在原地，不铺满整屏（背景保持干净）
  if(FX>0&&rings.length<18)rings.push({x,y,r:6,max:radius*1.5,life:.34,t:0,c:'255,190,90'});
  for(let i=0;i<(boomFrame>3?5:12);i++)
    PT.push({x,y,vx:rnd(-160,160),vy:rnd(-160,160),life:rnd(.2,.45),t:0,c:'#ffb04a',r:rnd(2,4)});
  const near=(E.length>28)?collectE(x,y,radius+60).slice():E;
  for(const e of near){
    if(e.dead)continue;
    const dd=Math.hypot(e.x-x,e.y-y);
    if(dd<radius+e.r){
      e.hitFlash=Math.max(e.hitFlash||0,.14);          // 只有敌人闪，背景不闪
      damageEnemy(e,dmg*(1-(dd/(radius+e.r))*0.5),'#ffb04a',depth+1,'爆炸');
    }
  }
}

function applyEffects(e,b){
  if(e.dead)return;
  if(b.poison){const p=e.eff.poison||(e.eff.poison={stacks:[]});
    if(p.stacks.length>=RULES.poison_stacks)p.stacks.shift();
    p.stacks.push({t:4,dps:(9+P.damage*.08)*b.poison});}
  if(b.burn)e.eff.burn={t:3,dps:(13+P.damage*.1)*b.burn,stack:Math.min(5,(e.eff.burn?.stack||0)+1)};
  if(b.frost)e.eff.slow={t:2,m:Math.max(.22,1-.16*b.frost)};
  if(b.shock&&Math.random()<Math.min(.9,.3*b.shock)){
    e.eff.shock={t:(e.boss?.3:.6)+.12*b.shock};let n=2+b.shock;
    for(const o of collectE(e.x,e.y,130)){if(o===e||o.dead||n<=0)continue;
      if(Math.hypot(o.x-e.x,o.y-e.y)<130){o.eff.shock={t:.3+.1*b.shock};damageEnemy(o,P.damage*.5,'#7fd0ff',0,'电击');n--;}}
  }
}


function damageEnemy(e,dmg,color,depth=0,source='主炮'){
  if(e.dead||SCENE!=='play'||P.dead||!Number.isFinite(dmg)||dmg<=0)return;
  if(e.eff.shock)dmg*=1.2;
  const dealt=Math.min(Math.max(0,e.hp),dmg);
  if(runStats)runStats.damage[source]=(runStats.damage[source]||0)+dealt;
  e.hp-=dmg;e.hitFlash=.08;
  if(e.hp<=0)killEnemy(e,depth);
}


// depth：0=玩家直接打死（可触发绽放/回响），>0=被爆炸连带（不再二次开花）
function killEnemy(e,depth){
  if(e.dead)return; e.dead=true; e.deathT=.18; depth=depth||0;
  kills++; score+=e.boss?3000:(e.elite?600:(ETYPE[e.t]?.score||10));
  for(let i=0;i<(e.boss?60:e.elite?28:10);i++)
    PT.push({x:e.x,y:e.y,vx:rnd(-220,220),vy:rnd(-220,220),life:rnd(.25,.6),t:0,c:e.color,r:rnd(1.5,e.boss?5:3)});
  if(e.final){ shake=30; SFX.bigboom(); if(FX>0)rings.push({x:e.x,y:e.y,r:20,max:Math.max(W,H)*1.2,life:.8,t:0,c:'255,211,107'}); civEnd(); return; }   // 文明旗舰 → 进字幕
  if(e.boss){ shake=22; if(FX>0)rings.push({x:e.x,y:e.y,r:16,max:420,life:.6,t:0,c:'255,180,90'}); banner('BOSS 击 破'); SFX.bossdie(); }
  else if(e.elite){ shake=8; }
  // 死亡绽放：只炸一层，且带冷却 —— 一帧连杀 20 个也只爆有限几次
  if(P.bloom&&depth===0&&bloomCD<=0){
    bloomCD=0.10;
    explodeAt(e.x,e.y,70+40*P.bloom,P.damage*(0.8+0.5*P.bloom),1);
  }
  // 回响弹：碎片不再带爆裂、不再追踪；带冷却 + 弹量闸，避免"杀得越快弹越多"的死循环
  if(P.echo&&depth===0&&echoCD<=0){
    echoCD=0.12;
    const n=Math.min(8,P.echo*2);
    for(let i=0;i<n;i++){
      const a=rnd(0,TAU);
      B.push(mkBullet(e.x,e.y,Math.cos(a)*420,Math.sin(a)*420,3.5,P.damage*.6,
                      {source:'回响',pierce:1,bounce:0,life:1.2,explode:0,homing:0}));
    }
  }
  if(P.lifesteal&&Math.random()<.12*P.lifesteal&&P.hp<P.maxhp){P.hp++;syncHUD();}
  if(Math.random()<0.04+P.supply*0.10) PU.push({x:e.x,y:e.y,vy:150,r:9,t:0,type:'hp'});
  if(e.elite){pending+=2;pickSrc='击败精英！抽 2 张';}
  if(e.boss){pending+=3;pickSrc='击败 BOSS！抽 3 张';boss=null;$('bossbar').classList.remove('on');}
  if(e.boss||e.elite)post('kill',e.boss?'boss':'elite');
}

// ============================== 玩家 ==============================
function hurtPlayer(source="敌方弹幕"){
  if(P.inv>0||P.dead||SCENE!=='play')return;
  SFX.hurt();
  if(P.shield>0){P.shield--;P.shieldHit=.5;P.inv=.8;shake=8;if(FX>0)rings.push({x:P.x,y:P.y,r:14,max:150,life:.3,t:0,c:'140,210,255'});syncHUD();return;}
  P.hp--; P.hurtT=.65; if(runStats)runStats.hits[source]=(runStats.hits[source]||0)+1; P.inv=1.6; shake=14; if(FX>0)rings.push({x:P.x,y:P.y,r:14,max:190,life:.38,t:0,c:'255,110,90'}); syncHUD();
  for(let i=0;i<16;i++)PT.push({x:P.x,y:P.y,vx:rnd(-200,200),vy:rnd(-200,200),life:rnd(.3,.6),t:0,c:'#e74c3c',r:rnd(2,4)});
  if(P.hp<=0){P.dead=true;gameOver();}
}
function useBomb(){
  if(P.bomb<=0||SCENE!=='play'||(pickVisible()&&PICK_MODE==='pause'))return;
  P.bomb--; shake=18; SFX.bomb();
  if(FX>0)rings.push({x:P.x,y:P.y,r:20,max:Math.max(W,H)*1.15,life:.62,t:0,c:'180,220,255'});
  for(const e of E)if(!e.dead)e.hitFlash=Math.max(e.hitFlash||0,.3);   // 全场敌人闪一下
  EB.length=0;
  for(const e of E.slice()) damageEnemy(e,150+P.damage*12,'#ffd36b',0,'炸弹');
  for(let i=0;i<70;i++)PT.push({x:rnd(0,W),y:rnd(0,H),vx:rnd(-120,120),vy:rnd(-120,120),life:.5,t:0,c:'#ffd36b',r:3});
  syncHUD(); post('bomb','');
}

