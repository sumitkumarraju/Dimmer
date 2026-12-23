import {x25519} from '@noble/curves/ed25519.js'
import {chacha20poly1305} from '@noble/ciphers/chacha.js'
import {sha256} from '@noble/hashes/sha2.js'
import {hmac} from '@noble/hashes/hmac.js'
import {hkdf} from '@noble/hashes/hkdf.js'
import {concatBytes,bytesToHex,hexToBytes} from '@noble/hashes/utils.js'
import JMuxer from 'jmuxer'

const $=s=>document.querySelector(s), el=id=>$('#'+id), utf=s=>new TextEncoder().encode(s)
const show=(id,on=true)=>el(id).hidden=!on, text=(id,s)=>el(id).textContent=s
const bind=(id,fn)=>el(id).onclick=fn, esc=s=>String(s).replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;').replaceAll('"','&quot;')
const standalone=matchMedia('(display-mode: standalone)').matches||navigator.standalone
let socket,session,tx,rx,active=false,paired=false,state,panel,page=0,menu,config,remote=false,screen,sequence=0,control=false,toastTimer,retry,seen=0,busy=false,waiting=[],pollStart=0
function toast(s){text('toast',s);show('toast');clearTimeout(toastTimer);toastTimer=setTimeout(()=>show('toast',false),4300)}
function nonce(n,server){const b=new Uint8Array(12);b[0]=+server;new DataView(b.buffer).setBigUint64(4,BigInt(n));return b}
function send(value){
 if(!session||socket.readyState!==1)return
 socket.send(chacha20poly1305(session,nonce(tx++,false)).encrypt(utf(typeof value==='string'?value:JSON.stringify(value))))
}
function lost(s,auto=true){
 const old=socket;socket=null;old?.close();session=null;active=false;busy=false;waiting=[];state=panel=undefined
 if(remote)closeRemote()
 el('status').className='';text('status','Disconnected');text('help',s);text('number','')
 show('setup');show('home',false);show('details',false);show('pair');text('pair','Reconnect')
 clearTimeout(retry)
 if(auto&&localStorage.pinned&&!document.hidden)retry=setTimeout(connect,2200)
}
function connect(){
 lost('Keep Dimmer Mac open on the same trusted Wi-Fi.',false)
 text('status','Connecting…');show('pair',false);seen=Date.now()
 const secure=location.protocol==='https:'
 const url=secure?'wss://'+location.host+'/socket':'ws://'+location.hostname+':57891/'
 const ws=socket=new WebSocket(url);ws.binaryType='arraybuffer'
 let mac
 ws.onclose=()=>{if(ws===socket)lost('Open Dimmer Mac and check your Wi-Fi connection.')}
 ws.onmessage=e=>{
  if(ws!==socket)return
  seen=Date.now()
  try{
   const bytes=new Uint8Array(e.data)
   if(!session){
    if(bytes.length!==64)throw Error()
    const rand=()=>crypto.getRandomValues(new Uint8Array(32))
    const pub=bytes.slice(0,32),salt=rand();mac=bytesToHex(pub)
    if(localStorage.pinned&&mac!==localStorage.pinned){lost('The Mac identity changed. Check the Mac before using Forget this Mac to pair again.',false);return}
    if(!localStorage.browserKey)localStorage.browserKey=bytesToHex(rand())
    const key=hexToBytes(localStorage.browserKey)
    session=hkdf(sha256,x25519.getSharedSecret(key,pub),concatBytes(bytes.slice(32),salt),utf('Dimmer web v1'),32)
    rx=tx=0;ws.send(concatBytes(x25519.getPublicKey(key),salt));return
   }
   const plain=chacha20poly1305(session,nonce(rx++,true)).decrypt(bytes)
   if(plain[0]===68){if(remote)videoFrame(plain);return}
   const data=JSON.parse(new TextDecoder().decode(plain))
   if(data.state==='verify'){send('pair');return}
   if(data.state==='invite'){lost('Choose Add web app in Dimmer Mac, then tap Reconnect.',false);return}
   if(data.state==='match'){
    const code=new DataView(hmac(sha256,session,utf('match')).buffer).getUint32(0)%1000000
    text('number',String(code).padStart(6,'0'));text('help','Check the number on your Mac. If it matches, click Allow this browser.');text('status','Waiting for approval');return
   }
   if(data.state==='ready'){
    localStorage.pinned=mac;active=true;show('setup',false);el('status').className='on';text('status','Connected');request('status');return
   }
   if(data.panels){
    state=data;busy=false
    if(data.menu)menu=data.menu
    if(data.error)toast(data.error)
    if(!remote&&!touching)render()
    if(waiting.length)dispatch(waiting.shift())
   }else if(remote){
    if(data.message){closeRemote();toast(data.message)}
    else access(data.control)
   }
  }catch(err){console.error(err.name);lost('The connection could not be verified. Reopen Dimmer Mac and try again.',false)}
 }
}
function dispatch(msg){busy=true;pollStart=Date.now();send(msg)}
function request(action,values={}){
 if(!active)return
 const msg={action,...values}
 if(!busy)dispatch(msg)
 else if(action!=='status'&&waiting.length<8)waiting.push(msg)
}
let touching=false
document.addEventListener('pointerdown',()=>touching=true)
document.addEventListener('pointerup',()=>touching=false)
document.addEventListener('pointercancel',()=>touching=false)
setInterval(()=>{
 if(!socket)return
 if(Date.now()-seen>12500||busy&&Date.now()-pollStart>18000){lost('Mac connection timed out.');return}
 if(!active){if(session&&el('number').textContent)send('wait');return}
 if(remote){stream();refreshRate()}else if(Date.now()-pollStart>2800)request('status')
},1000)
document.addEventListener('visibilitychange',()=>{
 if(document.hidden){if(remote)closeRemote();lost('Return to reconnect.',false)}
 else if(localStorage.pinned)connect()
})
window.addEventListener('pageshow',e=>{if(e.persisted&&localStorage.pinned)connect()})
bind('pair',connect);bind('options',()=>{$('dialog').showModal();el('restore').disabled=!active})
bind('again',()=>{$('dialog').close();connect()});bind('back',()=>$('dialog').close())
bind('restore',()=>{$('dialog').close();request('restore')})
bind('forget',()=>{if(confirm('Forget this Mac and remove your local pairing key?')){localStorage.removeItem('browserKey');localStorage.removeItem('pinned');location.reload()}})
const icon=k=>`<svg viewBox="0 0 24 24" aria-hidden="true"><path d="${({
 sun:'M12 2v2m0 16v2M2 12h2m16 0h2M5 5l1.5 1.5m11 11L19 19M5 19l1.5-1.5m11-11L19 5M17 12a5 5 0 1 1-10 0 5 5 0 0 1 10 0',
 power:'M12 2v9M6 5a9 9 0 1 0 12 0',
 laptop:'M4 17V5h16v12M2 18h20l-2 2H4Z',
 monitor:'M2 4h20v13H2ZM12 17v4m-4 0h8',
 keys:'M2 6h20v13H2ZM5 10h1m3 0h1m3 0h1m3 0h1M7 15h10',
 remote:'M3 5h18v13h-7M8 20H3V5m8 6 8 3-4 1-2 4Z'
 })[k]}"/></svg>`
const button=(label,op,klass='',arg='')=>`<button class="${klass}" data-op="${op}" data-arg="${arg}">${label}</button>`
const meter=(label,v,op,id,min=0,max=100)=>v==null?'':`<div class="meter">${icon('sun')}<input type="range" aria-label="${esc(label)}" min="${min}" max="${max}" value="${v}" data-set="${op}" data-id="${id}"><output>${v}${max===100?'%':''}</output></div>`
const name=p=>p.builtIn?'MacBook display':esc(p.name)
let keyboardLevel=40
function render(){
 if(!state)return
 text('status','Connected · '+state.computer)
 const p=state.panels.find(q=>q.id===panel&&q.active)
 show('home',!p);show('details',!!p)
 if(p){details(p);return}
 panel=undefined
 const screens=state.panels.filter(q=>q.active)
 if(state.keyboard)keyboardLevel=state.keyboard
 el('home').innerHTML=(screens.length?`<button id="start" class="wide" data-op="remote">${icon('remote')} Screen remote<span style="margin-left:auto">›</span></button>`:'')+
 state.panels.map(q=>`<section><div class="row">${icon(q.builtIn?'laptop':'monitor')}<div><h3>${name(q)}</h3><small>${q.active?'Connected'+(q.hz?' · '+q.hz+' Hz':''):'Disconnected'}</small></div>
 <button aria-label="${q.active?'Screen power':'Reconnect'}" class="round" data-op="power" data-arg="${q.id}">${q.active?icon('power'):'Reconnect'}</button></div>
 ${q.active?meter(q.name,q.brightness,'brightness',q.id):''}
 ${q.active&&(q.retina||/EW270Q/i.test(q.name))?button((q.builtIn?'Display settings':'Monitor menu')+'<span>›</span>','details','link',q.id):''}</section>`).join('')+
 `<section><div class="row">${icon('keys')}<div><h3>Keyboard</h3><small>${state.keyboard==null?'Backlight unavailable':'Backlight'}</small></div>${state.keyboard!=null?button(icon('power'),'keyboard','round'):''}</div>${meter('Keyboard',state.keyboard,'keyboard',0)}</section>
 <nav>${button('Sleep displays','sleep')}${button('Wake','wake')}</nav>${button('Lights out','lightsOut','primary')}<p>Lights out sleeps the displays and turns off the keyboard backlight.</p>`
}
const options=(list,v)=>Object.entries(list).map(([k,s])=>`<option value="${k}" ${k==v?'selected':''}>${esc(s)}</option>`).join('')
function details(p){
 let html=`<div class="row sub">${button('‹ Back','home')}<h2>${name(p)}</h2></div>`
 const r=p.retina
 if(r){
  html+='<section><h3>Screen</h3>'+meter('Brightness',p.brightness,'brightness',p.id)+button(p.brightness?'Black out MacBook':'Restore brightness','blackout','wide',p.brightness?1:0)+'</section><section>'
  for(const [n,k,title] of [[1,'automatic','Automatic brightness'],[2,'trueTone','True Tone'],[3,'night','Night Shift']]){
   if(r[k]!=null)html+=`<label>${title}<input type="checkbox" data-set="retina" data-id="${n}" ${r[k]?'checked':''}></label>`
  }
  if(r.warmth!=null)html+='<p>Night Shift warmth</p>'+meter('Night Shift warmth',r.warmth,'retina',4)
  html+='</section>'
  if(r.modes.length)html+=`<section><h3>Retina display</h3>${r.preview?button('Keep','keep','primary')+button('Revert','revert','wide'):`<select class="wide" data-set="retina" data-id="6">${options(Object.fromEntries(r.modes.map(m=>[m.id,m.width+' × '+m.height+' · '+(m.rate===120?'ProMotion':m.rate+' Hz')])),r.current)}</select>`}<p>Changes revert in 20 seconds unless you tap Keep.</p></section>`
 }else if(config){
  html+='<nav class="sub">'+config.map(g=>button(g.title,'page',page===g.id?'selected':'',g.id)).join('')+'</nav>'
  if(menu?.group===page&&menu.display===panel){
   html+='<section>'+config[page].items.map(item=>{
    const id=item.id,v=menu.values[id],list=item.options
    if(v==null)return `<p>${item.name} · Unavailable</p>`
    if(item.min!=null)return '<p>'+item.name+'</p>'+meter(item.name,v,'adjust',id,item.min,item.max)
    const pick=Object.keys(list).length?`<select data-set="adjust" data-id="${id}">${options({...list,[v]:list[v]||'Current '+v},v)}</select>`:String(v)
    return `<label>${item.name}${pick}</label>${item.hint?'<small>'+esc(item.hint)+'</small>':''}`
   }).join('')+'</section>'+button('Refresh','page','wide',page)
   if(page===4)html+=button('Record first position','record','wide')+button('Compare','compare','wide')
  }else html+='<p>Reading monitor controls…</p>'
 }
 el('details').innerHTML=html
}
let first
function readMenu(i){menu=null;page=i;render();request('menu',{id:panel,group:page})}
$('main').addEventListener('click',async e=>{
 const target=e.target.closest('[data-op]');if(!target)return
 const op=target.dataset.op,id=Number(target.dataset.arg)
 if(op==='home'){panel=undefined;render()}
 else if(op==='details'){
  panel=id;const p=state.panels.find(q=>q.id===id)
  if(p?.retina)render()
  else{config=await (await fetch('/menu.json')).json();readMenu(0)}
 }else if(op==='page')readMenu(id)
 else if(op==='power'){
  if(!state.panels.find(q=>q.id===id)?.active)request('connect',{id})
  else if(state.panels.filter(q=>q.active).length===1)request('sleep')
  else if(confirm('Disconnect this display and move its windows?'))request('disconnect',{id})
 }else if(op==='keyboard')request('keyboard',{level:state.keyboard?0:keyboardLevel})
 else if(op==='blackout'||op==='keep'||op==='revert')request('retina',{id:panel,code:op==='blackout'?5:7,level:op==='blackout'?id:+(op==='keep')})
 else if(op==='remote')openRemote()
 else if(op==='record'){first={...menu.values};toast('Change one setting on your monitor and tap Refresh, then Compare.')}
 else if(op==='compare'){toast(first?Object.keys(first).filter(k=>first[k]!==menu.values[k]).map(k=>Number(k).toString(16)+': '+first[k]+' → '+menu.values[k]).join(', ')||'No change detected':'Record the first position first.')}
 else request(op)
})
$('main').oninput=e=>{if(e.target.type==='range')e.target.nextElementSibling.textContent=e.target.value+(e.target.max==='100'?'%':'')}
$('main').onchange=e=>{
 const t=e.target,op=t.dataset.set;if(!op)return
 const level=t.type==='checkbox'?+t.checked:Number(t.value),n=Number(t.dataset.id)
 if(op==='adjust'&&n===96&&!confirm('Changing input can disconnect this Mac. Continue?')){render();return}
 request(op,op==='adjust'?{id:panel,code:n,group:page,level}:op==='retina'?{id:panel,code:n,level}:{level,id:n})
}

const viewport=el('viewport'),video=$('video')
let mux,samples=0,measure,mode='pointer',scale=1,sx=0,sy=0,drag,held,tap,pinch,playTimer
function stream(inputs){
 if(!remote||!active)return
 send({action:'desktop',video:true,id:screen,sequence,inputs})
}
function action(kind,x=0,y=0,dy=0,value=''){
 if(control&&remote&&sequence>0)stream([{kind,x,y,dy,value}])
}
function access(value){control=!!value;show('tools',control&&$('form').hidden);if(!control)hideKeys()}
function openRemote(){
 const list=state.panels.filter(p=>p.active);const p=list.find(p=>p.builtIn)||list[0]
 screen=p.id;el('display').innerHTML=options(Object.fromEntries(list.map(p=>[p.id,p.name])),screen)
 remote=true;$('main').hidden=true;show('remote');startVideo()
}
function startVideo(){
 resetVideo();show('hint');text('hint','Connecting…');text('rate','');access(false);measure=performance.now()
 try{
  video.muted=true;video.disableRemotePlayback=true
  mux=new JMuxer({node:video,mode:'video',fps:60,flushingTime:0,maxDelay:140,live:true,
   onError:()=>{if(remote)text('hint','Video unavailable. Close and reopen Screen remote.')}})
  video.play().catch(()=>{})
  stream()
  playTimer=setInterval(()=>{
   if(video.buffered.length){
    const end=video.buffered.end(video.buffered.length-1)
    if(end-video.currentTime>0.15)video.currentTime=Math.max(0,end-0.045)
    if(video.paused)video.play().catch(()=>{})
   }
  },90)
 }catch{closeRemote();toast('Live screen needs a browser with Media Source support.')}
}
function resetVideo(){
 clearInterval(playTimer);clearTimeout(held);clearTimeout(tap);drag=pinch=null;sequence=samples=0
 try{mux?.destroy()}catch{}mux=null;video.pause();video.removeAttribute('src');video.replaceChildren();video.load()
 points.clear();scale=1;sx=sy=0;transform()
}
function closeRemote(){
 if(active&&remote)send('end')
 remote=false;resetVideo();hideKeys();show('remote',false);$('main').hidden=false
 if(active){render();request('status')}
}
function videoFrame(bytes){
 const d=new DataView(bytes.buffer,bytes.byteOffset,bytes.byteLength)
 if(d.getUint32(6)!==screen||!mux)return
 sequence=d.getUint32(2);if(sequence%2===0)stream([])
 if(control!==!!bytes[1])access(bytes[1])
 let i=10
 while(i+4<=bytes.length){
  const n=d.getUint32(i)
  if(n<1||i+4+n>bytes.length)throw Error('Invalid video')
  d.setUint32(i,1);i+=4+n
 }
 mux.feed({video:bytes.subarray(10),duration:sequence%3===0?16:17,isLastVideoFrameComplete:true})
 samples++
}
function refreshRate(){
 const now=performance.now(),fps=Math.round(samples*1000/(now-measure));samples=0;measure=now
 text('rate',control?(fps?fps+' fps':'Live'):'View only')
 if(video.readyState>1)show('hint',false)
 else if(sequence){text('hint','Tap to play');show('hint')}
}
el('hint').onclick=()=>video.play().catch(()=>{})
video.onplaying=()=>show('hint',false)
bind('done',closeRemote)
el('display').onchange=e=>{screen=+e.target.value;startVideo()}
document.querySelectorAll('[data-mode]').forEach(b=>b.onclick=()=>{
 $('[data-mode].selected').classList.remove('selected');mode=b.dataset.mode;b.classList.add('selected')
})
function transform(){video.style.transform='translate('+sx+'px,'+sy+'px) scale('+scale+')'}
function pos(e){
 const r=video.getBoundingClientRect(),w=video.videoWidth,h=video.videoHeight,f=Math.min(r.width/w,r.height/h)
 return [(e.clientX-r.left-r.width/2)/(w*f)+.5,(e.clientY-r.top-r.height/2)/(h*f)+.5]
}
const within=v=>Math.min(1,Math.max(0,v))
const points=new Map()
function pairPoints(){
 const [a,b]=points.values()
 return {d:Math.max(1,Math.hypot(a.x-b.x,a.y-b.y)),x:(a.x+b.x)/2,y:(a.y+b.y)/2}
}
viewport.oncontextmenu=e=>e.preventDefault()
viewport.onpointerdown=e=>{
 if(!video.videoWidth)return
 viewport.setPointerCapture(e.pointerId);points.set(e.pointerId,{x:e.clientX,y:e.clientY})
 if(points.size>1){
  clearTimeout(held);clearTimeout(tap)
  if(drag?.down)action('up',...drag.p)
  drag=null;pinch={...pairPoints(),scale,sx,sy};return
 }
 const p=pos(e)
 if(!p.every(v=>v>=0&&v<=1))return
 drag={p,x:e.clientX,y:e.clientY,last:e.clientY}
 held=setTimeout(()=>{if(drag&&!drag.moved){action('right',...p);drag=null}},520)
}
viewport.onpointermove=e=>{
 if(!points.has(e.pointerId))return
 points.set(e.pointerId,{x:e.clientX,y:e.clientY})
 if(points.size>=2&&pinch){
  const p=pairPoints();scale=Math.min(5,Math.max(1,pinch.scale*p.d/pinch.d))
  const x=viewport.clientWidth*(scale-1)/2,y=viewport.clientHeight*(scale-1)/2
  sx=Math.min(x,Math.max(-x,pinch.sx+p.x-pinch.x));sy=Math.min(y,Math.max(-y,pinch.sy+p.y-pinch.y));transform();return
 }
 if(!drag||!drag.moved&&Math.hypot(e.clientX-drag.x,e.clientY-drag.y)<4)return
 drag.moved=true;clearTimeout(held)
 const p=pos(e).map(within)
 if(mode==='drag'){if(!drag.down){action('down',...drag.p);drag.down=true}action('drag',...p)}
 else if(mode==='scroll'){action('scroll',...drag.p,Math.max(-1200,Math.min(1200,Math.round((e.clientY-drag.last)*3))));drag.last=e.clientY}
 else action('move',...p)
}
let lastTap=0,lastPoint
viewport.onpointerup=viewport.onpointercancel=e=>{
 points.delete(e.pointerId);clearTimeout(held)
 if(!points.size)pinch=null
 if(!drag)return
 const p=drag.p
 if(drag.down)action('up',...pos(e).map(within))
 if(!drag.moved&&e.type==='pointerup'){
  const now=performance.now()
  if(now-lastTap<255&&lastPoint&&Math.hypot(lastPoint[0]-p[0],lastPoint[1]-p[1])<0.04){clearTimeout(tap);action('twice',...p);lastTap=0}
  else{lastTap=now;lastPoint=p;tap=setTimeout(()=>action('click',...p),260)}
 }
 drag=null
}
function hideKeys(){$('form').hidden=true;el('type').value='';el('type').blur();show('tools',control)}
bind('keyboard',()=>{show('tools',false);$('form').hidden=false;el('type').focus()})
bind('hide',hideKeys)
for(const k of ['Esc','Tab','←','↑','↓','→','Delete','Return']){
 const b=document.createElement('button');b.type='button';b.textContent=k;b.onclick=()=>action('key',0,0,0,k);el('keys').append(b)
}
$('form').onsubmit=e=>{e.preventDefault();const t=el('type');if(t.value)action('text',0,0,0,t.value);t.value='';t.focus()}
if(standalone){text('steps','Keep Dimmer Mac open while you use the remote.');$('#setup h2').textContent='Pair your Mac'}
if('serviceWorker' in navigator&&window.isSecureContext)navigator.serviceWorker.register('/sw.js').catch(()=>{})
show('setup');text('status','Ready to pair')
if(localStorage.pinned)connect()
