// ============================== 背景（像素点阵 / 深空星域 / 自定义图片 / 纯黑） ==============================
// 四种模式：控制台「背景」面板选默认，页面点 🌌 随时循环切换；
// 自定义图片由控制台导入到 bg/ 目录，垂直滚动循环，找上下左右都接得上的图就是完全无缝。
const TILE=640;                       // 平铺贴图尺寸（逻辑像素）
let BGMODE='star';                   // pixel | star | image | off（默认深空星域）
let bgOff=0, bgOffFar=0, bgOffY=0;
let pixTile=null, pixTileFar=null;
let BGLIST=[], BGIDX=0, BGIMG=null, BGNAME='';
let BGSPEED=45, BGALPHA=.88, BGFIT='tile';
let bgScaled=null, bgScaledW=0, bgScaledH=0;
const meteors=[];
const BAYER=[[0,8,2,10],[12,4,14,6],[3,11,1,9],[15,7,13,5]];
function seeded(s){ let sd=s*9301+49297; return ()=>{sd=(sd*9301+49297)%233280;return sd/233280;}; }
// 环面距离：贴图对边是"接在一起"的，算距离要绕回去 —— 旧版漏了这一步，才出现一条条拼缝
function wrapD(ax,ay,bx,by){
  let dx=Math.abs(ax-bx), dy=Math.abs(ay-by);
  if(dx>TILE/2)dx=TILE-dx; if(dy>TILE/2)dy=TILE-dy;
  return Math.sqrt(dx*dx+dy*dy);
}
// 跨界元素补画：任何贴到边缘的星星/光晕，都往对边再画一份，平铺后自然接上
function wrapPlot(x,y,pad,fn){
  fn(x,y);
  const l=x<pad, r=x>TILE-pad, t=y<pad, b=y>TILE-pad;
  if(l)fn(x+TILE,y); if(r)fn(x-TILE,y); if(t)fn(x,y+TILE); if(b)fn(x,y-TILE);
  if(l&&t)fn(x+TILE,y+TILE); if(l&&b)fn(x+TILE,y-TILE);
  if(r&&t)fn(x-TILE,y+TILE); if(r&&b)fn(x-TILE,y-TILE);
}

// ---- 像素点阵星空：全部画在 8px 网格上，硬边方块、无柔光、无抽帧动画 ----
function makePixelTile(opt){
  const c=document.createElement('canvas'); c.width=c.height=TILE;
  const g=c.getContext('2d'); g.imageSmoothingEnabled=false;
  const far=!!opt.far, R=seeded(opt.seed||1), G=8;
  g.fillStyle=far?'#05060c':'#080a12'; g.fillRect(0,0,TILE,TILE);
  // 星云：有序抖动网点（Bayer 4×4），边缘自然碎成点阵，平铺后完全看不出接缝
  const blobs=far?2:4, hues=far?[220,250]:[225,268,190,32];
  for(let k=0;k<blobs;k++){
    const cx=R()*TILE, cy=R()*TILE, rr=TILE*(0.17+R()*0.18), hue=hues[k%hues.length];
    for(let y=0;y<TILE;y+=G)for(let x=0;x<TILE;x+=G){
      const d=wrapD(x+G/2,y+G/2,cx,cy)/rr; if(d>=1)continue;
      const v=(1-d)*(1-d)*(far?.55:.95);
      const th=(BAYER[((y/G)|0)%4][((x/G)|0)%4]+.5)/16;
      if(v<th*.9)continue;
      g.fillStyle='hsla('+hue+','+(far?34:42)+'%,'+(far?30:38)+'%,'+(.05+v*.11)+')';
      g.fillRect(x,y,G,G);
    }
  }
  // 星点：落在 16px 网格上，尺寸 2/4/8 px，纯方块（老式点阵屏的味道）
  const step=16, cells=TILE/step, n=Math.round(cells*cells*(far?.14:.10));
  for(let i=0;i<n;i++){
    const gx=((R()*cells)|0)*step, gy=((R()*cells)|0)*step, z=R();
    const sz=z>.965?8:(z>.82?4:2);
    const a=far?(.20+z*.42):(.30+z*.62);
    wrapPlot(gx,gy,8,(x,y)=>{
      g.fillStyle = z>.9 ? 'rgba(205,225,255,'+a+')'
                  : z>.7 ? 'rgba(255,255,255,'+a+')'
                         : 'rgba(150,175,215,'+a+')';
      g.fillRect(x,y,sz,sz);
      if(z>.985){                                   // 极少数亮星：点阵十字星芒
        g.fillStyle='rgba(255,255,255,'+(a*.5)+')';
        g.fillRect(x-8,y+(sz>>1)-1,8,2); g.fillRect(x+sz,y+(sz>>1)-1,8,2);
        g.fillRect(x+(sz>>1)-1,y-8,2,8); g.fillRect(x+(sz>>1)-1,y+sz,2,8);
      }
    });
  }
  return c;
}
function initStars(){
  stars=[];
  for(let i=0;i<110;i++)stars.push({x:rnd(0,W),y:rnd(0,H),z:rnd(.25,1),r:rnd(.6,1.7)});
  meteors.length=0;
  if(BGMODE==='pixel')buildBGLayers();
}
// ---- 离屏预合成：把平铺好的整屏背景烘到一张大图，之后每帧只 drawImage 1 次 ----
// （旧版每帧要平铺 12~24 次 640×640 大图；手机上这开销很可观，改成 1 次后滚动非常顺）
let bgLayerNear=null, bgLayerFar=null, bgLayerKey='';
function composeTile(img){
  const w=W+TILE, h=H+TILE;
  const c=document.createElement('canvas'); c.width=w; c.height=h;
  const g=c.getContext('2d');
  for(let x=0;x<w;x+=TILE)for(let y=0;y<h;y+=TILE)g.drawImage(img,x,y,TILE,TILE);
  return c;
}
function buildBGLayers(){
  const key='pix|'+Math.round(W)+'x'+Math.round(H);
  if(bgLayerKey===key&&bgLayerNear&&bgLayerFar)return;
  if(!pixTile)pixTile=makePixelTile({far:false,seed:7});
  if(!pixTileFar)pixTileFar=makePixelTile({far:true,seed:23});
  bgLayerNear=composeTile(pixTile);bgLayerFar=composeTile(pixTileFar);
  bgLayerKey=key;
}
// 流星：像素模式用方块拖尾，柔和模式用渐变线
function spawnMeteors(dt,sp){
  if(SCENE==='play'&&dt>0&&Math.random()<1-Math.exp(-.17*dt*sp)&&meteors.length<3)
    meteors.push({x:rnd(0,W*0.7),y:rnd(-40,H*0.4),vx:0,vy:rnd(240,420),t:0,life:rnd(.6,1.1)});
  for(const m of meteors){
    m.t+=dt; m.x+=m.vx*dt; m.y+=m.vy*dt;
    const a=Math.max(0,1-m.t/m.life);
    if(BGMODE==='pixel'){
      for(let i=0;i<5;i++){                       // 5 个递减方块 = 像素拖尾
        ctx.fillStyle='rgba(210,230,255,'+(a*(1-i/5)*.85)+')';
        const px=Math.round(m.x-m.vx*.035*i), py=Math.round(m.y-m.vy*.035*i);
        ctx.fillRect(px,py,4-(i>2?2:0),4-(i>2?2:0));
      }
    }else{
      const gx=ctx.createLinearGradient(m.x,m.y,m.x-m.vx*.12,m.y-m.vy*.12);
      gx.addColorStop(0,'rgba(255,255,255,'+(a*.85)+')'); gx.addColorStop(1,'rgba(255,255,255,0)');
      ctx.strokeStyle=gx; ctx.lineWidth=1.7; ctx.lineCap='round';
      ctx.beginPath(); ctx.moveTo(m.x,m.y); ctx.lineTo(m.x-m.vx*.12,m.y-m.vy*.12); ctx.stroke();
    }
  }
  while(meteors.length&&meteors[0].t>meteors[0].life)meteors.shift();
}
// ---- 自定义图片：预缩放一次，之后只做垂直平铺滚动 ----
function prepBGImage(){
  if(!BGIMG||!BGIMG.naturalWidth)return false;
  const iw=BGIMG.naturalWidth, ih=BGIMG.naturalHeight;
  let sc=W/iw;                                     // tile：宽度铺满，上下滚动
  if(BGFIT==='cover')sc=Math.max(W/iw,H/ih);       // cover：整屏铺满，上下滚动
  if(ih*sc<H*0.55)sc=H*0.55/ih;                    // 图太扁时按高度兜底，避免拉成一长条
  const dw=Math.max(1,Math.round(iw*sc)), dh=Math.max(1,Math.round(ih*sc));
  if(bgScaled&&bgScaledW===dw&&bgScaledH===dh)return true;
  bgScaled=document.createElement('canvas'); bgScaled.width=dw; bgScaled.height=dh;
  bgScaled.getContext('2d').drawImage(BGIMG,0,0,dw,dh);
  bgScaledW=dw; bgScaledH=dh; return true;
}
function drawBGImage(dt,sp){
  if(!prepBGImage())return false;
  bgOffY=(bgOffY+BGSPEED*dt*sp)%bgScaledH;
  const ox=Math.round((W-bgScaledW)/2);
  ctx.imageSmoothingEnabled=true;
  for(let y=-bgScaledH+bgOffY;y<H;y+=bgScaledH)ctx.drawImage(bgScaled,ox,Math.round(y));
  return true;
}
function drawBG(dt){
  const sp=(SCENE==='play'||SCENE==='cinema')?1:.35;
  ctx.save();ctx.globalCompositeOperation='source-over';ctx.globalAlpha=1;
  ctx.fillStyle='#050a13';ctx.fillRect(0,0,W,H);
  if(BGMODE==='off'){
    ctx.fillStyle='#03060b';ctx.fillRect(0,0,W,H);
  }else if(BGMODE==='pixel'){
    buildBGLayers();ctx.imageSmoothingEnabled=false;
    bgOffFar=(bgOffFar+7*dt*sp)%TILE;bgOff=(bgOff+22*dt*sp)%TILE;
    ctx.globalAlpha=.55;ctx.drawImage(bgLayerFar,0,bgOffFar-TILE);
    ctx.globalAlpha=.85;ctx.drawImage(bgLayerNear,0,bgOff-TILE);
    ctx.globalAlpha=1;if(FX>0&&PERF.cut<2)spawnMeteors(dt,sp);
  }else{
    ctx.imageSmoothingEnabled=true;
    // 自定义图尚在加载时暂用深空，不改变用户选择，图片就绪后自然显示。
    if(BGMODE==='image'&&drawBGImage(dt,sp)){
      ctx.fillStyle='rgba(4,9,18,'+(1-BGALPHA)+')';ctx.fillRect(0,0,W,H);
    }else{
      const quality=PERF.cut>=2?0:FX;
      drawDeepSpace(ctx,W,H,dt,(civ-1)%3,quality,sp);
    }
  }
  ctx.restore();
}
// ---- 背景图片列表（控制台导入） ----
const BGMODE_NAME={pixel:'像素点阵',star:'深空星域',image:'自定义图',off:'纯黑'};
function loadBGList(){
  jget('/api/bg').then(j=>{
    BGLIST=(j&&j.files)||[];
    if(!BGLIST.length){ if(BGMODE==='image')BGMODE='star'; applyBG(); return; }
    const cur=(j&&j.current)||'';
    let i=BGLIST.findIndex(f=>f.name===cur); if(i<0)i=0;
    setBGImage(i);
  }).catch(()=>{});
}
function setBGImage(i){
  if(!BGLIST.length)return;
  BGIDX=((i%BGLIST.length)+BGLIST.length)%BGLIST.length;
  const f=BGLIST[BGIDX];
  BGNAME=f.name; bgScaled=null;
  const im=new Image(); im.onload=()=>{BGIMG=im;bgScaled=null;}; im.src=f.url;
}
function setBGMode(m){
  if(m==='image'&&!BGLIST.length)m='star';
  BGMODE=m; applyBG();
  try{ localStorage.setItem('br_bgmode',BGMODE); }catch(e){}
}
function cycleBG(){
  const order=['pixel','star','image','off'];
  let i=order.indexOf(BGMODE);
  for(let k=1;k<=4;k++){ const m=order[(i+k)%4]; if(m==='image'&&!BGLIST.length)continue; setBGMode(m); return; }
}
function applyBG(){
  const el=$('bgbtn'); if(el){
    el.textContent='🌌'+BGMODE_NAME[BGMODE];
    el.style.color=BGMODE==='off'?'#6b6355':'#c9bda6';
  }
  const ib=$('bgnext'); if(ib)ib.style.display=(BGMODE==='image'&&BGLIST.length>1)?'inline':'none';
}
