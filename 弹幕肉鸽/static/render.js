// 敌舰与主飞船分别使用独立的共享绘制模块。
function drawShip(e,flash){
  const quality=PERF.cut>=2?0:PERF.cut?Math.min(FX,1):FX;
  renderEnemyShip(ctx,e,tick,quality,flash);
}
function drawPlayerShip(x,y,tk){renderPlayerShip(ctx,x,y,tk,P);}

// ============================== 绘制 ==============================
function render(dt=0,bgDt=dt){
  if(SCENE==='menu')drawHangar();
  ctx.setTransform(1,0,0,1,0,0);ctx.fillStyle='#080f1a';ctx.fillRect(0,0,cv.width,cv.height);
  ctx.setTransform(VIEW.s,0,0,VIEW.s,VIEW.ox,VIEW.oy);
  ctx.save();ctx.beginPath();ctx.rect(0,0,W,H);ctx.clip();
  if(shake>0){const s=shake*(FX>=2?1:(FX?0.5:0));ctx.translate(rnd(-s,s),rnd(-s,s));shake*=Math.pow(.86,dt*60);if(shake<.4)shake=0;}
  drawBG(bgDt);
  ctx.globalCompositeOperation='lighter';
  // 贯穿激光（渐变波纹光束，颜色 = 当前弹色；3 级起常亮）
  if(P&&P.laser&&LASER.on)drawLaser();
  // 僚机极光的可见范围与伤害范围一致，脉冲不影响碰撞结算。
  if(P&&P.droneLaser){for(let i=0;i<Math.min(P.droneLaser,drones.length);i++){
    const dr=drones[i],width=14+P.droneLaser*2,alpha=.06+.16*clamp(dr.lsr/.34,0,1);
    ctx.fillStyle='rgba(111,232,239,'+alpha+')';ctx.fillRect(dr.x-width/2,0,width,dr.y);
    ctx.fillStyle='rgba(207,255,250,'+(alpha+.08)+')';ctx.fillRect(dr.x-1,0,2,dr.y);
  }}
  // 爆炸冲击环
  for(const r of rings){
    const a=Math.max(0,1-r.t/r.life);
    const rr=r.r+(r.max-r.r)*Math.min(1,r.t/r.life*1.5);
    ctx.strokeStyle='rgba('+r.c+','+(a*.55)+')'; ctx.lineWidth=Math.max(1,7*a);
    ctx.beginPath(); ctx.arc(r.x,r.y,rr,0,TAU); ctx.stroke();
  }

  // 拾取：绿色急救包（深绿底 + 亮绿描边 + 荧光绿十字）
  ctx.globalCompositeOperation='source-over';
  for(const p of PU){
    const r=10, x=Math.round(p.x), y=Math.round(p.y), bob=Math.sin(p.t*6)*1.5;
    drawGlow(x,y+bob,13,'#2bd96b');
    ctx.fillStyle='#0e2a18'; ctx.strokeStyle='#3ddc73'; ctx.lineWidth=2;
    ctx.beginPath();
    if(ctx.roundRect)ctx.roundRect(x-r,y-r+bob,r*2,r*2,4); else ctx.rect(x-r,y-r+bob,r*2,r*2);
    ctx.fill(); ctx.stroke();
    ctx.fillStyle='#7dff9b';
    ctx.fillRect(x-1.6,y-6+bob,3.2,12); ctx.fillRect(x-6,y-1.6+bob,12,3.2);
  }
  ctx.globalCompositeOperation='lighter';
  // 敌舰：实体装甲使用正常混合，磁轨与核心辉光由绘制模块控制。
  for(const e of E){
    ctx.globalCompositeOperation='source-over';
    ctx.globalAlpha=e.dead?Math.max(0,e.deathT/.18):1;
    drawShip(e,e.hitFlash>0);
    if(!e.dead)renderEnemyCharge(ctx,e,tick);
    if(e.boss&&e.phaseWarn>0){ctx.strokeStyle=civilization().color;ctx.lineWidth=2;ctx.beginPath();ctx.arc(e.x,e.y,e.r+10+e.phaseWarn*20,0,TAU);ctx.stroke();}
    // 状态光环
    if(e.eff.poison){ctx.strokeStyle='rgba(120,220,90,.7)';ctx.lineWidth=2;ctx.beginPath();ctx.arc(e.x,e.y,e.r+5,0,TAU);ctx.stroke();}
    if(e.eff.burn){ctx.strokeStyle='rgba(255,140,60,.8)';ctx.lineWidth=2;ctx.beginPath();ctx.arc(e.x,e.y,e.r+8,0,TAU);ctx.stroke();}
    if(e.eff.shock){ctx.strokeStyle='rgba(130,220,255,.95)';ctx.lineWidth=3;ctx.beginPath();ctx.arc(e.x,e.y,e.r+11,0,TAU);ctx.stroke();}
    if(e.eff.slow){ctx.strokeStyle='rgba(120,190,255,.7)';ctx.lineWidth=2;ctx.beginPath();ctx.arc(e.x,e.y,e.r+2,0,TAU);ctx.stroke();}
    // 血条
    if(e.boss||e.elite){
      const w=e.r*2.2;
      ctx.fillStyle='rgba(0,0,0,.55)';ctx.fillRect(e.x-w/2,e.y-e.r-13,w,4);
      ctx.fillStyle=e.boss?'#ff5b4a':'#ffcf6b';ctx.fillRect(e.x-w/2,e.y-e.r-13,w*clamp(e.hp/e.maxhp,0,1),4);
    }
    ctx.globalAlpha=1;
  }
  drawProjectiles();
  // 敌弹保持独立的深色轮廓，极简档也保留弹种特征。
  const enemyQuality=PERF.cut>=2?0:PERF.cut?Math.min(FX,1):FX;
  for(const b of EB){if(!b.dead)renderEnemyProjectile(ctx,b,enemyQuality);}
  // 粒子
  for(const p of PT){
    ctx.globalAlpha=1-p.t/p.life; ctx.fillStyle=p.c;
    ctx.fillRect(p.x-p.r/2,p.y-p.r/2,p.r,p.r);
  }
  ctx.globalAlpha=1;
  // 僚机：小型三角机身 + 环绕能量环 + 拦截力场（有护盾卡时）
  ctx.globalCompositeOperation='source-over';
  const dgr=(P.droneGuard>0)?droneGuardR():0;
  for(let i=0;i<drones.length;i++){
    const dr=drones[i];
    // 拦截力场：青色半透明护罩（碰到敌弹会闪一下）
    if(i<P.droneGuard&&dgr>0){
      const a=.10+.16*dr.flash+.06*Math.sin(tick*3+i);
      ctx.strokeStyle='rgba(159,232,255,'+a+')'; ctx.lineWidth=1.6;
      ctx.beginPath(); ctx.arc(dr.x,dr.y,dgr,0,TAU); ctx.stroke();
      ctx.fillStyle='rgba(120,200,255,'+(a*.35)+')';
      ctx.beginPath(); ctx.arc(dr.x,dr.y,dgr,0,TAU); ctx.fill();
    }
    // 极光底座光点
    if(i<P.droneLaser){
      const s=glow('#9fe8ff',7); ctx.drawImage(s,dr.x-21,dr.y-21,42,42);
    }
    ctx.save(); ctx.translate(dr.x,dr.y); ctx.rotate(Math.sin(tick*3+i)*.08);
    ctx.lineJoin='round'; ctx.lineWidth=1.4; ctx.strokeStyle='rgba(10,20,30,.85)';
    // 主体：前尖后宽的三角机身
    ctx.fillStyle='#dfe9f5';
    ctx.beginPath(); ctx.moveTo(0,-10); ctx.lineTo(7,7); ctx.lineTo(0,4); ctx.lineTo(-7,7); ctx.closePath();
    ctx.fill(); ctx.stroke();
    // 两侧短翼
    ctx.fillStyle='#9fe8ff';
    ctx.beginPath(); ctx.moveTo(-7,1); ctx.lineTo(-11,8); ctx.lineTo(-5,7); ctx.closePath(); ctx.fill(); ctx.stroke();
    ctx.beginPath(); ctx.moveTo(7,1); ctx.lineTo(11,8); ctx.lineTo(5,7); ctx.closePath(); ctx.fill(); ctx.stroke();
    // 座舱 + 尾焰
    ctx.fillStyle='#2b6fa8'; ctx.beginPath(); ctx.arc(0,-2,2.4,0,TAU); ctx.fill();
    ctx.fillStyle='#ffcf6b'; ctx.fillRect(-1.6,4,3.2,3.4);
    ctx.restore();
  }
  // 玩家：重新设计的科幻战机（不再是一个光秃秃的三角形）
  if(!P.dead&&SCENE!=='menu'){
    ctx.globalCompositeOperation='source-over';
    const blink=P.inv>0&&Math.floor(P.inv*12)%2===0;
    ctx.globalAlpha=blink?.65:1;
    drawPlayerShip(P.x,P.y,tick);
    ctx.globalAlpha=1;
  }
  ctx.globalCompositeOperation='source-over';
  // 背景不闪了 —— 爆炸的"闪"全部落到敌人身上（见 explodeAt / useBomb）
  flash=0;
  if(SCENE==='cinema'&&cinema)drawCinema();
  ctx.restore();
}

// 文明字幕：黑边 + 逐行淡入的中央字幕
function drawCinema(){
  const t=cinema.t, dur=cinema.dur;
  const barH=Math.min(120,H*0.13)*(1-Math.min(1,t/0.7));   // 黑边收起
  ctx.fillStyle='rgba(8,6,4,.82)';
  ctx.fillRect(0,0,W,barH); ctx.fillRect(0,H-barH,W,barH);
  // 背景压暗
  ctx.fillStyle='rgba(8,6,4,'+(0.45*Math.min(1,t/0.5))+')';
  ctx.fillRect(0,barH,W,H-barH*2);
  const cy=H/2, cx=W/2;
  const L=(t0,dur2,fn)=>{                                   // 行：淡入→停留→淡出
    const a=clamp((t-t0)/0.7,0,1)*clamp((t0+dur2-t)/0.7,0,1);
    if(a<=0.01)return;
    ctx.save(); ctx.globalAlpha=a; fn(); ctx.restore();
  };
  ctx.textAlign='center'; ctx.textBaseline='middle';
  // 主标题：字距展开
  L(0.5,3.4,()=>{
    const sp=14+Math.min(1,(t-0.5)/1.2)*10;
    ctx.font='bold '+Math.round(Math.min(60,W*0.075))+'px "PingFang SC","Microsoft YaHei",sans-serif';
    let txt='文 明 终 结';
    let wsum=0; for(const ch of txt)wsum+=ctx.measureText(ch).width+sp;
    let x=cx-wsum/2;
    ctx.fillStyle='#ffd36b';
    ctx.shadowColor='rgba(255,159,46,.9)'; ctx.shadowBlur=26;
    for(const ch of txt){ ctx.fillText(ch,x,cy-90); x+=ctx.measureText(ch).width+sp; }
    ctx.shadowBlur=0;
  });
  // 第二行：你消灭了 XX 文明
  L(1.5,3.6,()=>{
    ctx.font='bold '+Math.round(Math.min(34,W*0.045))+'px "PingFang SC","Microsoft YaHei",sans-serif';
    ctx.fillStyle='#fff2d0';
    ctx.shadowColor='rgba(255,211,107,.7)'; ctx.shadowBlur=16;
    ctx.fillText('你 消 灭 了  '+cinema.name+'  文 明',cx,cy-16);
    ctx.shadowBlur=0;
  });
  // 第三行：战果
  L(2.6,3.2,()=>{
    ctx.font=Math.round(Math.min(20,W*0.028))+'px "PingFang SC","Microsoft YaHei",sans-serif';
    ctx.fillStyle='#c9bda6';
    ctx.fillText(`第 ${cinema.civ} 个文明 · 波次 ${cinema.wave} · 击坠 ${cinema.kills} · 存活 ${Math.floor(cinema.time)}s · ${cinema.score} 分`,cx,cy+34);
  });
  // 分隔线
  L(2.9,3.0,()=>{
    const w2=Math.min(W*0.5,420)*clamp((t-2.9)/0.8,0,1);
    ctx.strokeStyle='rgba(255,211,107,.55)'; ctx.lineWidth=1;
    ctx.beginPath(); ctx.moveTo(cx-w2/2,cy+62); ctx.lineTo(cx+w2/2,cy+62); ctx.stroke();
  });
  // 结尾提示
  L(4.6,2.6,()=>{
    ctx.font=Math.round(Math.min(19,W*0.027))+'px "PingFang SC","Microsoft YaHei",sans-serif';
    ctx.fillStyle='#8fd0ff';
    ctx.fillText('下一个文明正在苏醒 · 补给已送达 · 奖励 5 张卡牌',cx,cy+96);
  });
  ctx.textBaseline='alphabetic';
}
