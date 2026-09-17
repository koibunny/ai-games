// 使用仅驻留内存的音频测试播放器；不会把测试音当作游戏背景音乐。
const {chromium}=require('playwright');const assert=require('assert/strict');
const rate=8000,count=rate*4,wav=Buffer.alloc(44+count*2);
wav.write('RIFF');wav.writeUInt32LE(wav.length-8,4);wav.write('WAVEfmt ',8);wav.writeUInt32LE(16,16);wav.writeUInt16LE(1,20);wav.writeUInt16LE(1,22);wav.writeUInt32LE(rate,24);wav.writeUInt32LE(rate*2,28);wav.writeUInt16LE(2,32);wav.writeUInt16LE(16,34);wav.write('data',36);wav.writeUInt32LE(count*2,40);
for(let i=0;i<count;i++)wav.writeInt16LE(Math.round(Math.sin(i*2*Math.PI*220/rate)*800),44+i*2);
(async()=>{
const browser=await chromium.launch({headless:true,executablePath:'C:/Program Files/Google/Chrome/Application/chrome.exe'});
try{
 const page=await browser.newPage();const errors=[];page.on('pageerror',e=>errors.push(e.message));
 let files=[{name:'测试曲一.wav',url:'/test-bgm-1.wav'},{name:'测试曲二.wav',url:'/test-bgm-2.wav'}];
 await page.route('**/test-bgm-*.wav',r=>r.fulfill({contentType:'audio/wav',body:wav}));
 await page.route('**/api/music',async r=>{await new Promise(resolve=>setTimeout(resolve,1200));await r.fulfill({json:{ok:true,files,enabled:true,volume:.45,shuffle:false}});});
 await page.goto('http://127.0.0.1:8321/',{waitUntil:'domcontentloaded'});
 await page.locator('#startbtn').click();
 assert.equal(await page.evaluate(()=>mReady),false);
 await page.waitForFunction(()=>!AUD.paused&&AUD.currentTime>.15&&AUD.volume>.1);
 console.log('PASS: 开局早于歌单时，加载完成后自动补播');
 await page.evaluate(()=>toggleMusic());await page.waitForTimeout(70);await page.evaluate(()=>toggleMusic());await page.waitForTimeout(450);
 assert.equal(await page.evaluate(()=>AUD.paused),false);console.log('PASS: 快速关闭再打开不会被旧定时器暂停');
 await page.evaluate(()=>{musicVol(0);});await page.waitForTimeout(250);assert.equal(await page.evaluate(()=>AUD.volume),0);console.log('PASS: 音量零值正常保留');
 await page.evaluate(()=>musicVol(.4));await page.waitForFunction(()=>mIdx===1,{},{timeout:6000});console.log('PASS: 播放结束后顺序切换下一首');
 await page.evaluate(()=>toggleMusic());await page.waitForTimeout(450);assert.equal(await page.evaluate(()=>AUD.paused),true);console.log('PASS: 关闭音乐确实停止播放');
 files=[];await page.evaluate(async()=>{mReady=false;await loadMusic();});assert.match(await page.locator('#musicname').innerText(),/尚未导入音乐/);
 files=[{name:'重新导入.wav',url:'/test-bgm-1.wav'}];await page.evaluate(()=>toggleMusic());await page.waitForFunction(()=>MUSIC.length===1&&!AUD.paused&&AUD.currentTime>.1);console.log('PASS: 空歌单后来加入歌曲后可重新读取并播放');
 assert.deepEqual(errors,[]);console.log('MUSIC CHECKS PASSED');
}finally{await browser.close();}
})().catch(e=>{console.error(e);process.exit(1);});
