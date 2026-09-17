// ============================== 卡牌 ==============================
function applyCard(id){
  const c=CARD_MAP[id]; if(!c||cardMaxed(c))return;
  const lv=(P.lv[id]||0)+1; P.lv[id]=lv;
  if(!P.order.includes(id))P.order.push(id);
  switch(id){
    // —— 弹幕（核心爽点）——
    case 'multishot': P.shots=Math.min(PAR_CAP,Math.round(P.shots*2)); break;    // 2→4→8→16→32（封顶）
    case 'torrent':   P.shots=Math.min(PAR_CAP,Math.round(P.shots*2.5)); break;
    case 'wide':      P.shots=Math.min(PAR_CAP,P.shots+2); break;
    case 'fan':       P.fan+=1; break;                        // 扇形层 +1（可一直堆）
    case 'side':      P.side+=2; break;                                // 左右各一路
    case 'backshot':  P.back+=1; break;
    case 'pierce':    P.pierce+=1; break;
    case 'bounce':    P.bounce+=(lv===1?3:1); break;                   // 首级 3 次，之后 +1
    case 'explode':   P.explode+=1; break;
    case 'homing':    P.homing+=1; break;
    case 'echo':      P.echo+=1; break;
    case 'bigshot':   P.big+=1; break;
    case 'guard':     P.guard+=1; break;              // 防御子弹：可拦弹幕数 +1
    // —— 元素 ——
    case 'poison':    P.poison+=1; break;
    case 'shock':     P.shock+=1; break;
    case 'burn':      P.burn+=1; break;
    case 'frost':     P.frost+=1; break;
    // —— 强化 ——
    case 'power':     P.damage*=1.40; break;
    case 'rapid':     P.rapid+=1; P.rate*=1/1.25; break;
    case 'crit':      P.crit+=0.15; break;
    case 'overclock': P.rate/=1.6; break;                             // 射速 ×1.6（最多 2 层）
    case 'judgement': P.damage*=2; break;                              // 伤害 ×2
    case 'bloom':     P.bloom+=1; break;
    case 'laser':     P.laser+=1; break;
    case 'drone':     P.drone+=1; syncDrones(); break;
    case 'droneguard':P.droneGuard+=1; syncDrones(); break;   // 僚机拦截力场
    case 'dronelaser':P.droneLaser+=1; syncDrones(); break;   // 僚机贯穿极光
    // —— 生存 ——
    case 'speed':     P.spd*=1.15; break;
    case 'heart':     P.maxhp+=1; P.hp=Math.min(P.maxhp,P.hp+1); break;
    case 'shield':    P.shieldMax+=1; P.shield=P.shieldMax;P.shieldT=8; break;
    case 'lifesteal': P.lifesteal+=1; break;
    case 'bomb':      P.bomb+=1; break;
    case 'supply':    P.supply+=1; break;
    // —— 诅咒 ——
    case 'bloodpact': P.damage*=2; P.maxhp=Math.max(1,P.maxhp-1); P.hp=Math.min(P.hp,P.maxhp); break;
    default:
      if(c.stat){ // 通用数值通道：自定义卡无需改 JS
        const v=c.value||0;
        if(c.stat==='damage')P.damage*=(1+v);
        else if(c.stat==='rate')P.rate*=(1-Math.min(.6,v));
        else if(c.stat==='speed')P.spd*=(1+v);
        else if(c.stat==='pierce')P.pierce+=1;
        else if(c.stat==='shots')P.shots=Math.min(PAR_CAP,Math.round(P.shots+v));
        else if(c.stat==='fan')P.fan+=1;
      }
  }
  P.upgradeT=1.2;checkEvolutions();syncHUD(); syncDeck();
}
function syncDrones(){
  drones=[];
  for(let i=0;i<P.drone;i++)drones.push({a:i/Math.max(1,P.drone)*TAU,x:P.x,y:P.y,t:0,
    ft:0, gcd:0, flash:0, lsr:0});
  if(!P)return;
  // 护盾/极光等级不能超过僚机数量，避免"有卡没机"的空转
  // 已获得的强化永久保留，只在绘制与攻击时限制实际生效的僚机数。
  
}
// 僚机拦截半径：随等级增大
function droneGuardR(){return (20+P.droneGuard*5)*(P.evolutions.includes('aegis')?1.25:1);}
// 僚机总更新：环绕 → 拦截敌弹 → 补射 → 极光
function updateDrones(dt){
  const R=droneGuardR();
  for(let i=0;i<drones.length;i++){
    const dr=drones[i];
    dr.a+=dt*2.2; dr.x=P.x+Math.cos(dr.a)*46; dr.y=P.y+Math.sin(dr.a)*46;
    dr.flash=Math.max(0,dr.flash-dt*4);
    // ① 拦截力场：碰到的敌弹直接湮灭（前 N 架僚机带力场，N = 护盾等级）
    if(i<P.droneGuard){
      if(dr.gcd>0)dr.gcd-=dt;
      for(const eb of EB){
        if(eb.dead)continue;
        const dx=eb.x-dr.x, dy=eb.y-dr.y;
        if(dx*dx+dy*dy<R*R){
          eb.dead=true; guardKills++; score+=2; dr.flash=1;
          for(let k=0;k<4;k++)PT.push({x:eb.x,y:eb.y,vx:rnd(-120,120),vy:rnd(-120,120),
            life:rnd(.14,.3),t:0,c:'#9fe8ff',r:rnd(1.5,2.6)});
          if(dr.gcd<=0){dr.gcd=.12;SFX.guard();}
        }
      }
    }
    // ② 补射
    dr.ft-=dt;
    if(dr.ft<=0){dr.ft=Math.max(.2,.5-P.rapid/30);
      B.push(mkBullet(dr.x,dr.y-6,0,-640,4,P.damage*0.6,{source:'僚机',bounce:0,homing:0}));
    }
    // ③ 僚机极光：垂下一道贯穿光柱，随僚机绕着你转（伤害一跳一跳结算）
    if(i<P.droneLaser){
      dr.lsr-=dt;
      if(dr.lsr<=0){
        dr.lsr=0.34; dr.flash=1;
        const w=14+P.droneLaser*2;
        for(const e of E){
          if(e.dead)continue;
          if(Math.abs(e.x-dr.x)<w/2+e.r && e.y<dr.y) damageEnemy(e,P.damage*1.1*(P.evolutions.includes('aegis')?1.35:1),'#9fe8ff',0,'僚机极光');
        }
      }
    }
  }
}
function cardMaxed(c){
  if((P.lv[c.id]||0)>=c.max)return true;
  if(['multishot','wide','torrent'].includes(c.id)||c.stat==='shots')return P.shots>=PAR_CAP;
  if(['rapid','overclock'].includes(c.id)||c.stat==='rate')return .16*P.rate<=FIRE_CD_MIN+1e-8;
  if(c.id==='pierce'||c.stat==='pierce')return P.pierce*PIERCE_STEP>=PIERCE_MAX;
  if(c.id==='fan'||c.stat==='fan')return P.fan>=12;
  if(c.id==='bloodpact')return P.maxhp<=1;
  if(['droneguard','dronelaser'].includes(c.id))return P.drone===0;
  return false;
}

// 抽卡：按稀有度加权；连续 2 次没出史诗/传说，第 3 次必出（保底神装，节奏不冷场）
function rollCards(){
  let pool=CARDS.filter(c=>!cardMaxed(c));
  if(!pool.length)return [];
  // 所有选项饱和时提供补给，绝不重新抽出无效升级。          // 极端情况：卡池配置异常也不至于没卡可抽
  const out=[];
  const forced=pity>=2;
  for(let k=0;k<3&&pool.length;k++){
    let sub=pool;
    if(forced&&k===0){
      const hi=pool.filter(c=>c.rarity==='legendary'||c.rarity==='epic');
      if(hi.length)sub=hi;
    }
    const total=sub.reduce((s,c)=>s+(RARITY[c.rarity]||10),0);
    let r=Math.random()*total,pickC=sub[0];
    for(const c of sub){r-=(RARITY[c.rarity]||10);if(r<=0){pickC=c;break;}}
    out.push(pickC);
    pool=pool.filter(c=>c.id!==pickC.id);
    if(!pool.length)pool=CARDS.filter(c=>!cardMaxed(c)&&!out.find(o=>o.id===c.id));
  }
  const got=out.some(c=>c.rarity==='legendary'||c.rarity==='epic');
  pity = got?0:pity+1;
  return out;
}
// 选卡支持暂停、慢动作与实时模式，数字键或点击选择。
function openPick(src){
  if(SCENE!=='play')return;      // 菜单/暂停/结算时不弹
  pickSrc=src||pickSrc;
  SFX.pick();
  const zone=$('pickzone');
  zone.classList.remove('hidden');
  zone.classList.toggle('narrow', W<820);
  zone.classList.toggle('folded', pickFolded);      // 玩家收起过就保持收起
  $('pickfold').textContent=pickFolded?'▸':'▾';
  $('picksrc').textContent=pickSrc;
  document.querySelector('.pz-tip').textContent=({pause:'战斗已暂停',slow:'战斗慢动作',live:'战斗继续'})[PICK_MODE]+' · 1 / 2 / 3 选择 · 0 换补给';
  $('picknum').textContent=pending>1?('还剩 '+(pending-1)+' 次'):'';
  const box=$('pickcards'); box.innerHTML='';
  const choices=rollCards();
  if(!choices.length){P.bomb++;pending--;closePick();syncHUD();return;}
  choices.forEach((c,i)=>{
    const lv=(P.lv[c.id]||0);
    const d=document.createElement('div');
    d.className='card '+c.rarity; d.dataset.cid=c.id;
    d.tabIndex=0;d.setAttribute('role','button');d.setAttribute('aria-label',c.name+'：'+c.desc);
    d.onkeydown=e=>{if(e.key==='Enter'||e.key===' '){e.preventDefault();e.stopPropagation();choose(i);}};
    d.innerHTML='<div class="key">'+(i+1)+'</div><div class="ic">'+esc(c.icon)+'</div>'+ 
      '<div class="nm">'+esc(c.name)+'</div><div class="rr">'+RNAME[c.rarity]+'</div>'+
      '<div class="ds">'+esc(c.desc)+'</div><div class="preview">'+esc(cardPreview(c))+'</div><div class="lv">'+(lv?'Lv.'+lv+' → Lv.'+(lv+1):'新获得')+'</div>';
    d.onclick=()=>choose(i);
    box.appendChild(d);
  });
  post('pick',pickSrc);
}
function pickVisible(){ return !$('pickzone').classList.contains('hidden'); }
let pickFolded=false;
function togglePickFold(){
  pickFolded=!pickFolded;
  $('pickzone').classList.toggle('folded',pickFolded);
  $('pickfold').textContent=pickFolded?'▸':'▾';
}
function closePick(){
  $('pickzone').classList.add('hidden');
}
function choose(i){
  if(SCENE!=='play'||!pickVisible()||pending<=0)return;
  const cards=$('pickcards').children;
  const c=cards[i];
  if(!c)return;
  const id=c.dataset.cid; if(!id)return;
  const meta=CARD_MAP[id];
  if(meta&&(meta.rarity==='legendary'||meta.rarity==='epic'))SFX.rare();
  applyCard(id);
  pending--;
  if(pending>0)openPick(pickSrc);            // 还有就立刻换下一组，不打断
  else closePick();
}
function skipPick(){
  if(!pickVisible()||SCENE!=='play'||pending<=0)return;
  P.bomb++; pending--; syncHUD();
  if(pending>0)openPick(pickSrc);
  else closePick();
}

// ============================== HUD / 卡组 ==============================
function syncHUD(){
  let h='';
  for(let i=0;i<P.maxhp;i++)h+='<span class="heart'+(i<P.hp?'':' off')+'">♥</span>';
  for(let i=0;i<P.shield;i++)h+='<span class="shield">◈</span>';
  $('hearts').innerHTML=h;
  $('score').textContent=Math.floor(score); $('wave').textContent=wave;
  $('civ').textContent=civ; $('wave').textContent=((wave-1)%CIV_LEN)+1;
  if($('evolutions'))$('evolutions').textContent=P.evolutions.map(id=>EVOLUTIONS.find(e=>e.id===id).name).join(' · ')||'未激活进化';
  const wv=((wave-1)%CIV_LEN)+1;
  $('civfill').style.width=(wv/CIV_LEN*100)+'%';
  $('bombinfo').textContent='炸弹 '+P.bomb;
  const sk=Math.min(P.shots,PAR_CAP)+'×'+(P.fan||0)+'扇';
  if(sk!==lastShots){lastShots=sk;$('shotinfo').textContent=sk;}
  const sc=$('shotcol');
  if(sc){const c=bulletColor();sc.style.color=c;sc.style.textShadow='0 0 8px '+c;
    sc.title='弹色：'+BULLET_NAME[bulletTier()]+'（卡组越强越高级）';}
}
function syncDeck(){
  const box=$('chips');
  if(!P.order.length){box.innerHTML='<span class="empty">尚未获得卡牌</span>';$('deckcount').textContent='0';return;}
  $('deckcount').textContent=P.order.length;
  box.innerHTML=P.order.map(id=>{
    const c=CARD_MAP[id]||{name:id,icon:'◆',rarity:'common',desc:''},lv=P.lv[id];
    return '<span class="chip '+c.rarity+'" title="'+esc(c.name+'：'+c.desc)+'"><span class="ic">'+esc(c.icon)+'</span>'+
      esc(c.name)+'<span class="lv">×'+lv+'</span></span>';
  }).join('');
}
function mktime(s){const m=Math.floor(s/60),q=Math.floor(s%60);return (m<10?'0':'')+m+':'+(q<10?'0':'')+q;}

