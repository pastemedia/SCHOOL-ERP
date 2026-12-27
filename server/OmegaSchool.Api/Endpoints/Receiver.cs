namespace OmegaSchool.Api.Endpoints;

internal static class Receiver
{
    internal const string Html = """
<!DOCTYPE html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width">
<title>Omega Classroom Display</title>
<style>
body{background:#071629;color:#e1f2ff;font:3vw system-ui;display:grid;place-items:center;height:100dvh;margin:0}
canvas{max-width:100vw;max-height:100dvh;background:white}p{text-align:center}
body:has(canvas:not([hidden])){background:black;cursor:none}
nav{position:fixed;bottom:8px;right:8px;cursor:auto;z-index:2}
button{padding:13px;border:1px solid #9ab;color:white;background:#152a43;font:16px system-ui;border-radius:10px}
video{position:fixed;inset:0;background:black;width:100%;height:100%;cursor:auto}
</style>
<body><p role="status">Connecting…</p><canvas hidden></canvas>
<video controls hidden playsinline></video>
<nav hidden><input id="pick" type="file" accept="audio/*,video/*" hidden><button id="play">Media / board</button> <button hidden id="route">Cast media</button> <button id="record">Record tab</button></nav>
<script>
const canvas=document.querySelector('canvas'), label=document.querySelector('p');
const key=location.hash.slice(1)||sessionStorage.getItem('receiver');
history.replaceState(null,'',location.pathname);
if(key)sessionStorage.setItem('receiver',key);
let tag='';
const toolbar=document.querySelector('nav'), rec=document.querySelector('#record'), movie=document.querySelector('video'), picker=document.querySelector('#pick');
const route=document.querySelector('#route');
route.onclick=async()=>{
 if(!clip||toolbar.hidden)return;
 try {
  if(movie.webkitShowPlaybackTargetPicker)movie.webkitShowPlaybackTargetPicker();
  else await movie.remote.prompt();
 } catch(e){
  if(e.name!=='NotAllowedError')alert('This browser or display cannot route this file. Use system screen mirroring.');
 }
};
let recording,clip,epoch=0;
function stopMedia(){
 if(recording?.state==='recording')recording.stop();
 route.hidden=true;movie.pause();movie.hidden=true;movie.removeAttribute('src');movie.load();
 if(clip)URL.revokeObjectURL(clip);clip=null;
 toolbar.hidden=true;epoch++;
}
document.querySelector('#play').onclick=()=>{if(clip){route.hidden=true;movie.pause();movie.hidden=true;URL.revokeObjectURL(clip);clip=null;}else picker.click();};
picker.onchange=()=>{
 if(!picker.files[0]||toolbar.hidden)return;
 clip=URL.createObjectURL(picker.files[0]);picker.value='';
 route.hidden=!(movie.remote?.prompt||movie.webkitShowPlaybackTargetPicker);movie.src=clip;movie.hidden=false;movie.play().catch(()=>alert('Select a video or audio file supported by this browser.'));
};
movie.onended=()=>document.querySelector('#play').click();
rec.hidden=!(navigator.mediaDevices?.getDisplayMedia&&window.MediaRecorder);
rec.onclick=async()=>{
 if(recording?.state==='recording'){recording.stop();return;}
 if(recording||!confirm('Record only this classroom tab. Obtain consent first. The recording downloads to this device.'))return;
 const before=epoch;
 let stream;
 try{
  rec.disabled=true;
  stream=await navigator.mediaDevices.getDisplayMedia({video:{displaySurface:'browser'},audio:true,preferCurrentTab:true});
  if(before!==epoch||toolbar.hidden){stream.getTracks().forEach(t=>t.stop());return;}
  const chunks=[];let total=0;
  const r=new MediaRecorder(stream);recording=r;
  r.ondataavailable=e=>{chunks.push(e.data);total+=e.data.size;if(total>125000000&&r.state==='recording')r.stop();};
  r.onstop=()=>{
   stream.getTracks().forEach(t=>t.stop());
   const url=URL.createObjectURL(new Blob(chunks,{type:r.mimeType}));
   const a=document.createElement('a');a.href=url;
   a.download='Classroom-'+Date.now()+(r.mimeType.includes('mp4')?'.mp4':'.webm');
   a.click();setTimeout(()=>URL.revokeObjectURL(url),60000);
   recording=null;rec.textContent='Record tab';
  };
  stream.getVideoTracks()[0].onended=()=>{if(r.state==='recording')r.stop();};
  r.start(1000);rec.textContent='Stop recording';
 }catch(e){stream?.getTracks().forEach(t=>t.stop());recording=null;if(e.name!=='NotAllowedError')alert('Recording is unavailable in this browser.');}
 finally{rec.disabled=false;}
};

function clear(message){
 if(!toolbar.hidden)stopMedia();
 tag='';canvas.style.background='white';canvas.hidden=true;canvas.width=1;label.hidden=false;label.textContent=message;
 document.body.style.background=message?'#071629':'black';
}
function show(d){
 toolbar.hidden=false;
 canvas.width=d.portrait?900:1440;canvas.height=d.portrait?1280:900;
 const c=canvas.getContext('2d');
 canvas.style.background=d.grid?'linear-gradient(#c2d9e9 1px,transparent 1px),linear-gradient(90deg,#c2d9e9 1px,transparent 1px),white':'white';
 canvas.style.backgroundSize=(4000/canvas.width)+'% '+(4000/canvas.height)+'%';
 const picture=d.images?.[0];
 if(picture&&/^iVBORw0KGgo[A-Za-z0-9+/=]+$/.test(picture)){
  canvas.style.background='white url("data:image/png;base64,'+picture+'") center / contain no-repeat';
 }
 c.lineCap=c.lineJoin='round';
 for(const line of d.pages[0]){
  const p=line.points;c.globalCompositeOperation=line.color?'source-over':'destination-out';
  c.lineWidth=line.color?line.width:42;c.globalAlpha=line.color?(line.color>>>24)/255:1;c.strokeStyle=c.fillStyle='#'+(line.color&0xffffff).toString(16).padStart(6,'0');
  if(line.text){c.font='36px sans-serif';c.textBaseline='top';c.fillText(line.text,p[0],p[1]);continue;}
  c.beginPath();
  if(p.length===2){c.arc(p[0],p[1],c.lineWidth/2,0,2*Math.PI);c.fill();}
  else{c.moveTo(p[0],p[1]);for(let i=2;i<p.length;i+=2)c.lineTo(p[i],p[i+1]);c.stroke();}
 }
 document.body.style.background='black';label.hidden=true;canvas.hidden=false;
}
async function poll(){
 const controller=new AbortController(), timer=setTimeout(()=>controller.abort(),4000);
 try{
  const headers={'X-Board-Key':key};if(tag)headers['If-None-Match']=tag;
  const res=await fetch('/board/frame',{headers,signal:controller.signal,cache:'no-store'});
  if(res.status===401){sessionStorage.removeItem('receiver');clear('Open a valid display link');return;}
  if(res.status!==304){
   if(!res.ok)throw Error();
   const data=await res.json();
   if(data.state==='live'){show(data.drawing);tag=res.headers.get('etag');}
   else clear(data.state==='ready'?data.room+' · Ready to cast':'');
  }
 }catch{clear('Reconnecting…');}
 finally{clearTimeout(timer);}
 setTimeout(poll,400);
}
canvas.onclick=()=>document.documentElement.requestFullscreen?.();
if(key)poll();else clear('Open the display link from Smartboards');
</script></body></html>
""";
}
