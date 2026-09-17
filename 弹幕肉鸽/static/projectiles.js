/* 缓存弹体的朝向与光晕，绘制成本不再随路径复杂度增长。 */
const projectileSprites=new Map();
function projectileSprite(color,r,angle,kind,quality){
  const turn=Math.round((angle+Math.PI/2)*32/Math.PI);
  const key=[color,r.toFixed(1),turn,kind,quality].join(':');
  if(projectileSprites.has(key))return projectileSprites.get(key);
  const pad=Math.ceil(r*3.6+5),size=pad*2,c=document.createElement('canvas');c.width=c.height=size;
  const g=c.getContext('2d');g.translate(pad,pad);g.rotate(turn*Math.PI/32);
  if(quality){g.shadowColor=color;g.shadowBlur=quality===2?6:3;}
  g.fillStyle=color;g.strokeStyle='#081421';g.lineWidth=1;
  g.beginPath();
  if(kind==='homing'){g.moveTo(0,-r*2.3);g.lineTo(r*1.2,0);g.lineTo(0,r*1.5);g.lineTo(-r*1.2,0);}
  else {g.moveTo(0,-r*2.5);g.quadraticCurveTo(r*1.05,-r*.7,r*.85,r*1.3);g.quadraticCurveTo(0,r*2.2,-r*.85,r*1.3);g.quadraticCurveTo(-r*1.05,-r*.7,0,-r*2.5);}
  g.closePath();g.fill();g.shadowBlur=0;g.stroke();
  g.fillStyle='rgba(226,255,250,.65)';g.fillRect(-.55,-r*1.3,1.1,r*1.5);
  if(projectileSprites.size>=1024)projectileSprites.delete(projectileSprites.keys().next().value);
  const sprite={canvas:c,pad,size};projectileSprites.set(key,sprite);return sprite;
}
function drawProjectiles(){
  const bc=bulletColor(),crit=mixWhite(bc,.3),quality=PERF.cut>=2?0:PERF.cut?Math.min(FX,1):FX;
  ctx.globalCompositeOperation='source-over';ctx.globalAlpha=1;
  for(const b of B){
    const sprite=projectileSprite(b.kind==='homing'?'#72e9ef':b.crit?crit:bc,b.r,Math.atan2(b.vy,b.vx),b.kind||'normal',quality);
    ctx.drawImage(sprite.canvas,b.x-sprite.pad,b.y-sprite.pad);
  }
}
