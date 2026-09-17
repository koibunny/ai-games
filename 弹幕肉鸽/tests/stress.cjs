const {chromium}=require('playwright'),assert=require('assert/strict'),fs=require('fs'),path=require('path');
(async()=>{
const browser=await chromium.launch({headless:true,executablePath:'C:/Program Files/Google/Chrome/Application/chrome.exe'});
const p=await browser.newPage({viewport:{width:1440,height:960}});const errors=[];p.on('pageerror',e=>errors.push(e.message));await p.goto('http://127.0.0.1:8321/',{waitUntil:'networkidle'});await p.locator('#startbtn').click();
await p.evaluate(()=>{
 SFX_OFF=true;PICK_MODE='live';P=newPlayer();E=[];B=[];EB=[];PT=[];PU=[];pending=0;closePick();
 for(const id of ['drone','power','rapid','wide','fan','pierce','bounce','explode','homing','guard','poison','shock','burn','frost','crit','echo','bloom','laser','droneguard','dronelaser']){
   for(let n=0;n<CARD_MAP[id].max;n++)applyCard(id);
 }
 P.inv=1e6;P.hp=P.maxhp;wave=40;waveT=1e6;spawnT=1e6;cardTimer=1e6;pending=0;closePick();
 for(let n=0;n<60;n++){const e=spawnEnemy(n%2?'spread':'shooter',25+(n%10)*52);e.y=60+Math.floor(n/10)*70;e.hp=e.maxhp=1e9;}
 for(let n=0;n<600;n++){EB.push({x:20+(n%30)*17,y:20+Math.floor(n/30)*20,vx:0,vy:120,r:5,color:'#ff9676',grazed:false});}
});
await p.waitForTimeout(4500);
const perf=await p.evaluate(()=>({bullets:B.length,enemies:E.length,particles:PT.length,fps:PERF.fps,scene:SCENE,errors:loopErr,damage:Object.values(runStats.damage).reduce((a,b)=>a+b,0),shots:P.shots,rate:P.rate}));console.log('Full build / 60 enemies / 600 incoming bullets',perf);assert.equal(perf.errors,0);assert.equal(perf.scene,'play');assert.ok(perf.damage>0);assert.equal(perf.shots,12); // wide alone: 2 + 5*2
await p.screenshot({path:path.resolve(__dirname,'../screenshots/09-full-build.png')});
const flow=await p.evaluate(()=>{
 P=newPlayer();P.inv=1e6;E=[];B=[];EB=[];PT=[];PU=[];boss=null;wave=12;civ=1;civName=civilization().name;waveT=15;pending=0;closePick();SCENE='play';spawnFinalBoss();const before=boss;
 damageEnemy(before,before.hp+1,'#fff');const ended=SCENE==='cinema'&&!pickVisible();
 for(let i=0;i<452;i++)update(1/60);
 const next=SCENE==='play'&&civ===2&&wave===13&&P.hp===P.maxhp&&pending>=5;
 P.evolutions=[];P.burn=3;P.explode=2;checkEvolutions();const nova=P.evolutions.includes('nova');
 P.drone=2;P.droneGuard=2;checkEvolutions();const aegis=P.evolutions.includes('aegis');
 SCENE='play';pending=0;closePick();P=newPlayer();E=[];B=[];EB=[];PT=[];PU=[];boss=null;wave=1;waveT=15;spawnT=1;cardTimer=25;elapsed=0;
 const a=P.x;pointer.x=P.x+200;pointer.y=P.y;aimActive=true;AUTOFIRE=false;update(1/60);const mouse=Math.abs(P.x-a-P.spd/60)<.001;
 clearInput();keys.d=true;const b=P.x;update(1/60);const keyboard=Math.abs(P.x-b-P.spd/60)<.001;clearInput();
 return {ended,next,nova,aegis,mouse,keyboard};
});console.log('Progression and controls',flow);assert.ok(Object.values(flow).every(Boolean));
assert.deepEqual(errors,[]);await browser.close();console.log('STRESS AND PROGRESSION PASSED');
})().catch(e=>{console.error(e);process.exit(1);});
