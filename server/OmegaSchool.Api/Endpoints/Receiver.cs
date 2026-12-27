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
</style>
<body><p role="status">Connecting…</p><canvas hidden></canvas>
<script>
const canvas=document.querySelector('canvas'), label=document.querySelector('p');
const key=location.hash.slice(1)||sessionStorage.getItem('receiver');
history.replaceState(null,'',location.pathname);
if(key)sessionStorage.setItem('receiver',key);
let tag='';
function clear(message){
 tag='';canvas.style.background='white';canvas.hidden=true;canvas.width=1;label.hidden=false;label.textContent=message;
 document.body.style.background=message?'#071629':'black';
}
function show(d){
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
document.body.onclick=()=>document.documentElement.requestFullscreen?.();
if(key)poll();else clear('Open the display link from Smartboards');
</script></body></html>
""";
}
