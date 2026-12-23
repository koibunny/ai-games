/* 无限航行背景：Canvas 实时绘制云带和固定粒子池，无整幅背景贴图。
   时间驱动深度循环，并叠加初版透明星空；独立随机源不影响战斗。 */
const SPACE_THEMES=[
  {name:'霜环 · 冰蓝星流',fog:[44,112,156],rim:'#79bbdb',seed:17},
  {name:'赤曜 · 炽红星流',fog:[143,65,68],rim:'#d89b83',seed:43},
  {name:'虚数 · 紫晶星流',fog:[102,71,166],rim:'#af9ad8',seed:89}
];
const spaceCache=new Map();
let spaceTime=0,spaceTheme=-1,spacePrevious=-1,spaceBlend=1;
let spaceTint=SPACE_THEMES[0].fog.slice(),spaceFromTint=spaceTint.slice();
function spaceRandom(seed){let n=seed>>>0;return()=>{n=(Math.imul(n,1664525)+1013904223)>>>0;return n/4294967296;};}
function spaceWrap(n,range){return ((n%range)+range)%range;}
function spaceHash(n){n=Math.imul(n^(n>>>16),0x45d9f3b);n=Math.imul(n^(n>>>16),0x45d9f3b);return ((n^(n>>>16))>>>0)/4294967296;}
function makeSpaceScene(w,h,index){
  if(spaceCache.has(index))return spaceCache.get(index);
  const R=spaceRandom(211+index*53),stars=[],dust=[];
  for(let i=0;i<300;i++)stars.push({id:i+1,z:R()*3,size:.45+R()*.7,layer:i%3});
  for(let i=0;i<18;i++)dust.push({id:i+401,z:R()*3,side:i%2?1:-1,size:1.5+R()*2.2});
  const scene={stars,dust};if(spaceCache.size>=3)spaceCache.delete(spaceCache.keys().next().value);spaceCache.set(index,scene);return scene;
}
function spaceProjection(star,t,w,h){
  // 横坐标固定，远近层仅速度和大小不同；离开底部后从顶部补入。
  const x=10+spaceHash(star.id+53)*(w-20),z=2.8-star.layer*.95;
  const speed=26+star.layer*30+spaceHash(star.id+101)*15;
  const y=spaceWrap(star.z/3*(h+40)+t*speed,h+40)-20;
  const alpha=Math.max(0,Math.min(1,(y+10)/24,(h+10-y)/24));
  return {x,y,z,alpha,tx:x,ty:y-(2+speed*.055)};
}
function paintSpaceClouds(g,w,h,t,color,quality){
  const rgb=color.join(','),count=quality===0?3:quality===1?5:7;
  // 时间直接参与形状函数：云带形状随时间整体向下流动。
  for(const side of [-1,1])for(let layer=0;layer<count;layer++){
    const points=[],flow=t*(.035+layer*.004),phase=layer*1.73+side;
    for(let j=0;j<=24;j++){
      const v=j/24,y=v*h,u=v-flow,wave=Math.sin(u*6+phase)*.095+Math.sin(u*13+phase)*.025;
      const width=w*(.045+layer*.012)*(.55+.45*Math.sin(u*5+phase)**2);
      const x=w*(.5+side*(.52-layer*.033+wave));points.push({x,y,width});
    }
    const light=g.createLinearGradient(0,0,0,h);
    light.addColorStop(0,'rgba('+rgb+',0)');light.addColorStop(.3,'rgba('+rgb+','+(.025+layer*.009)+')');light.addColorStop(.72,'rgba('+rgb+','+(.05+layer*.006)+')');light.addColorStop(1,'rgba('+rgb+',0)');
    g.fillStyle=light;g.beginPath();g.moveTo(points[0].x-points[0].width,0);
    for(const p of points)g.lineTo(p.x-p.width,p.y);
    for(let j=points.length-1;j>=0;j--){const p=points[j];g.lineTo(p.x+p.width,p.y);}g.closePath();g.fill();
  }
}
function paintSpaceScene(g,w,h,index,quality=1,tint=null){
  const scene=makeSpaceScene(w,h,index),t=spaceTime,color=tint||SPACE_THEMES[index].fog;
  g.save();g.globalCompositeOperation='source-over';g.fillStyle='#040a14';g.fillRect(0,0,w,h);
  const glow=g.createRadialGradient(w*.5,h*.16,0,w*.5,h*.18,h*.86);
  glow.addColorStop(0,'rgba('+color.join(',')+',.19)');glow.addColorStop(.45,'rgba('+color.join(',')+',.035)');glow.addColorStop(1,'rgba(4,10,20,0)');g.fillStyle=glow;g.fillRect(0,0,w,h);
  OriginalStarfield.draw(g,w,h,t,quality);
  paintSpaceClouds(g,w,h,t,color,quality);
  // 远星缓行，近星加速掠过，尾迹使用低对比度，亮度低于敌弹。
  const limit=quality===0?150:quality===1?240:300;g.lineCap='round';
  for(let i=0;i<limit;i++){
    const star=scene.stars[i],p=spaceProjection(star,t,w,h);
    if(p.alpha<=0)continue;
    const radius=Math.min(1.45,star.size/(p.z*.65+.6)),alpha=p.alpha*(.17+.35*(1-p.z/3.32));
    g.strokeStyle='rgba(163,193,218,'+alpha+')';g.fillStyle=g.strokeStyle;
    if(p.z<1.45){g.lineWidth=radius;g.beginPath();g.moveTo(p.tx,p.ty);g.lineTo(p.x,p.y);g.stroke();}
    else g.fillRect(p.x,p.y,radius,radius);
  }
  // 轨道尘埃同样沿两侧垂直下落，底部离屏后从顶部补入。
  if(quality>0)for(const d of scene.dust){
    const x=w*(d.side<0?.06:.82)+spaceHash(d.id)*w*.12;
    const y=spaceWrap(d.z/3*(h+40)+t*(16+d.size*7),h+40)-20;
    if(x< -20||x>w+20||y>h+20)continue;
    const alpha=Math.max(0,Math.min(1,(y+10)/24,(h+10-y)/24))*.12,size=d.size;
    g.save();g.translate(x,y);g.rotate(t*.13+d.id);g.strokeStyle='rgba(117,153,177,'+alpha+')';g.lineWidth=.8;
    g.beginPath();g.moveTo(-size,-size*.5);g.lineTo(size*.6,-size);g.lineTo(size,size*.5);g.lineTo(-size*.4,size);g.closePath();g.stroke();g.restore();
  }
  if(quality>0)OriginalStarfield.meteor(g,w,h,t);
  const floor=g.createLinearGradient(0,h*.55,0,h);floor.addColorStop(0,'rgba(3,8,16,0)');floor.addColorStop(1,'rgba(3,8,16,.48)');g.fillStyle=floor;g.fillRect(0,h*.55,w,h*.45);
  g.restore();
}
function drawDeepSpace(g,w,h,dt,index,quality=1,speed=1){
  index=((index%3)+3)%3;const delta=Math.max(0,Math.min(.1,dt));spaceTime+=delta*Math.max(0,speed);
  if(spaceTheme!==index){spacePrevious=spaceTheme;spaceFromTint=spaceTint.slice();spaceTheme=index;spaceBlend=spacePrevious<0?1:0;}
  spaceBlend=Math.min(1,spaceBlend+delta/2.4);const blend=spaceBlend*spaceBlend*(3-2*spaceBlend);
  spaceTint=SPACE_THEMES[index].fog.map((n,i)=>Math.round(spaceFromTint[i]+(n-spaceFromTint[i])*blend));
  // 同一粒子流跨文明变色，换场时不重排星点。
  paintSpaceScene(g,w,h,0,quality,spaceTint);
}

// 从 bullet_rogue.py.bak 提取的初版星空，封装为透明远近景，避免遮住动态星流。
const OriginalStarfield=(()=>{
const TILE=640,TAU=Math.PI*2;
function wrapPlot(x,y,pad,fn){
  fn(x,y);
  const l=x<pad, r=x>TILE-pad, t=y<pad, b=y>TILE-pad;
  if(l)fn(x+TILE,y); if(r)fn(x-TILE,y); if(t)fn(x,y+TILE); if(b)fn(x,y-TILE);
  if(l&&t)fn(x+TILE,y+TILE); if(l&&b)fn(x+TILE,y-TILE);
  if(r&&t)fn(x-TILE,y+TILE); if(r&&b)fn(x-TILE,y-TILE);
}

function makeStarTile(opt){
  const c=document.createElement('canvas'); c.width=c.height=TILE;
  const g=c.getContext('2d');
  const far=!!opt.far, seed=opt.seed||1;
  let sd=seed*9301+49297;
  const R=()=>{sd=(sd*9301+49297)%233280;return sd/233280;};   // 固定种子，保证可重现

  // 一团星云：往 3×3 邻域各画一次（只填包围盒，很快），平铺后对边严丝合缝
  const blob=(cx,cy,rr,col0,col1)=>{
    for(let dx=-1;dx<=1;dx++)for(let dy=-1;dy<=1;dy++){
      const x=cx+dx*TILE, y=cy+dy*TILE;
      const rg=g.createRadialGradient(x,y,0,x,y,rr);
      rg.addColorStop(0,col0); rg.addColorStop(.55,col1); rg.addColorStop(1,'rgba(0,0,0,0)');
      g.fillStyle=rg; g.fillRect(x-rr,y-rr,rr*2,rr*2);
    }
  };
  if(!far){
    // 深空底色（很暗的蓝紫 → 近黑）
    const bg=g.createLinearGradient(0,0,TILE,TILE);
    bg.addColorStop(0,'#080a14'); bg.addColorStop(.5,'#0a0910'); bg.addColorStop(1,'#0d0912');
    // 叠加层不填充不透明底色。
    // 星云：边缘用环面补画，平铺时看不出接缝
    const clouds=[[.22,.28,'rgba(70,90,190,.16)'],[.74,.18,'rgba(150,60,170,.13)'],
                  [.55,.72,'rgba(40,130,160,.12)'],[.10,.80,'rgba(190,90,60,.09)'],
                  [.88,.60,'rgba(60,70,200,.11)']];
    for(const [fx,fy,col] of clouds){
      const R2=TILE*(0.30+R()*0.22);
      blob(fx*TILE,fy*TILE,R2,col,col.replace(/[\d.]+\)$/,'0.05)'));
    }
  }else{
    // 远景保持透明。
    blob(TILE*.4,TILE*.35,TILE*.6,'rgba(45,55,120,.10)','rgba(45,55,120,.03)');
  }

  // 星点：近景大而密，远景小而暗
  const n=far?420:260;
  for(let i=0;i<n;i++){
    const x=R()*TILE, y=R()*TILE, z=R();
    const r=far?(0.35+z*0.8):(0.5+z*1.5);
    const a=far?(0.22+z*0.42):(0.30+z*0.62);
    // 微微的冷/暖色差，比纯白耐看
    const hue=far?(210+R()*40):(30+R()*60);
    const sat=far?18:22;
    const li=far?72:86;
    const hr=r*(far?3.2:5.5);
    wrapPlot(x,y,hr+2,(px,py)=>{
      g.fillStyle='hsla('+hue+','+sat+'%,'+li+'%,'+a+')';
      g.beginPath(); g.arc(px,py,r,0,TAU); g.fill();
      // 少量亮星带柔和光晕 + 十字星芒
      if(z>0.93){
        const hg=g.createRadialGradient(px,py,0,px,py,hr);
        hg.addColorStop(0,'rgba(255,255,255,'+(far?.16:.30)+')');
        hg.addColorStop(.4,'rgba(200,220,255,'+(far?.05:.10)+')');
        hg.addColorStop(1,'rgba(0,0,0,0)');
        g.fillStyle=hg; g.beginPath(); g.arc(px,py,hr,0,TAU); g.fill();
        if(!far){
          g.strokeStyle='rgba(255,255,255,.20)'; g.lineWidth=.7;
          g.beginPath(); g.moveTo(px-r*3.4,py); g.lineTo(px+r*3.4,py);
          g.moveTo(px,py-r*3.4); g.lineTo(px,py+r*3.4); g.stroke();
        }
      }
    });
  }
  // 远景再加几片疏散星团
  if(far){
    for(let k=0;k<5;k++){
      const cx=R()*TILE, cy=R()*TILE, rr=18+R()*40;
      for(let i=0;i<26;i++){
        const a2=R()*TAU, d2=Math.pow(R(),.6)*rr;
        const px=cx+Math.cos(a2)*d2, py=cy+Math.sin(a2)*d2;
        wrapPlot(px,py,4,(qx,qy)=>{
          g.fillStyle='rgba(190,205,235,'+(0.10+R()*0.18)+')';
          g.beginPath(); g.arc(qx,qy,0.4+R()*0.7,0,TAU); g.fill();
        });
      }
    }
  }
  return c;
}

let near=null,far=null,layers=null;
function compose(tile,w,h){
  const c=document.createElement('canvas');c.width=Math.ceil(w)+TILE;c.height=Math.ceil(h)+TILE;
  const g=c.getContext('2d');for(let x=0;x<c.width;x+=TILE)for(let y=0;y<c.height;y+=TILE)g.drawImage(tile,x,y);
  return c;
}
function draw(g,w,h,t,quality){
  if(!near){near=makeStarTile({far:false,seed:7});far=makeStarTile({far:true,seed:23});}
  if(!layers||layers.w!==w||layers.h!==h)layers={w,h,near:compose(near,w,h),far:compose(far,w,h)};
  g.save();g.globalCompositeOperation='source-over';g.imageSmoothingEnabled=true;
  // 初版星空叠加层也保持横坐标不变，近远层分别向下循环。
  if(quality>0){g.globalAlpha*=.40;g.drawImage(layers.far,0,spaceWrap(t*7,TILE)-TILE);g.globalAlpha/=.40;}
  g.globalAlpha*=quality===0?.48:.78;
  g.drawImage(layers.near,0,spaceWrap(t*22,TILE)-TILE);
  g.restore();
}
function meteor(g,w,h,t){
  const cycle=Math.floor(t/6.3),age=spaceWrap(t,6.3),R=spaceRandom(cycle+937);
  const ox=R()*w*.7,oy=-40+R()*(h*.4+40),vx=0,vy=240+R()*180,life=.6+R()*.5;
  if(age>=life)return;
  const x=ox+vx*age,y=oy+vy*age;
  // 保留原版冷白渐变，拖尾方向统一为垂直向下，起始增加短淡入，避免突然亮起。
  const alpha=Math.min(1,age/.12)*Math.max(0,1-age/life);
  g.save();const gradient=g.createLinearGradient(x,y,x-vx*.12,y-vy*.12);
  gradient.addColorStop(0,'rgba(255,255,255,'+(alpha*.65)+')');gradient.addColorStop(1,'rgba(255,255,255,0)');
  g.strokeStyle=gradient;g.lineWidth=1.7;g.lineCap='round';g.beginPath();g.moveTo(x,y);g.lineTo(x-vx*.12,y-vy*.12);g.stroke();g.restore();
}
return {draw,meteor};
})();
