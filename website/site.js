{
// Each state is a real screenshot from the app and the size of its island, in points.
const S={closed:["1-playing",242,32],song:["2-new-song",242,58],home:["5-home",460,148],lyrics:["C-lyrics",460,148],tray:["6-tray",460,148],clip:["7-clipboard",460,148],
  timer:["8-timer",460,148],drop:["A-drop-actions",460,148],snap:["B-window-snap",460,148],soon:["4-meeting",282,32],pods:["D-headphones",259,58],down:["E-download",242,32],mute:["F-mic-muted",242,32],vol:["3-volume",318,32]};
const notch=document.getElementById("notch"),isl=notch.firstElementChild,still=matchMedia("(prefers-reduced-motion:reduce)");
const imgs={};for(const k in S){const i=new Image();i.src="img/"+S[k][0]+".png";i.alt="";isl.prepend(i);imgs[k]=i}
let now="",hover=false,pick="home",started=false;
const show=k=>{if(k===now)return;imgs[now]?.classList.remove("on");now=k;imgs[k].classList.add("on");
  isl.style.setProperty("--w",S[k][1]);isl.style.setProperty("--h",S[k][2]);isl.dataset.s=k;isl.classList.toggle("open",S[k][2]>100)};

const ramp=(p,a,b)=>Math.min(1,Math.max(0,(p-a)/(b-a))),clock=document.getElementById("clock"),tick=document.getElementById("tick"),hello=[...document.querySelectorAll(".hello li")],lines=[...document.querySelectorAll(".words p")];
const scenes={
  hero:()=>started?pick:"closed",
  music:(p,el)=>{const n=p*lines.length;lines.forEach((l,i)=>l.style.setProperty("--f",ramp(n,i,i+.9)*100+"%"));return p<.12?"song":"lyrics"},
  files:(p,el)=>{el.style.setProperty("--in",ramp(p,0,.42));el.style.setProperty("--gone",ramp(p,.4,.48));el.style.setProperty("--out",ramp(p,.48,.72));return p<.2?"closed":p<.56?"drop":"tray"},
  windows:(p,el)=>{el.style.setProperty("--in",ramp(p,0,.45));el.dataset.at=p<.38?"":p<.6?"aim":"land";return p<.22||p>.66?"closed":"snap"},
  meet:p=>{const s=Math.round(600*(1-ramp(p,.05,.95)));clock.textContent=s?Math.floor(s/60)+":"+String(s%60).padStart(2,"0"):"Now";tick.textContent=clock.textContent;return p>.8?"home":"soon"},
  hello:p=>{const i=Math.min(3,Math.floor(ramp(p,.02,1)*4));hello.forEach((l,j)=>l.classList.toggle("on",j===i));return["pods","down","mute","vol"][i]},
  end:()=>"closed"};
const parts=[...document.querySelectorAll("[data-scene]")];let y=scrollY,ticking=false;
const frame=()=>{
  // Trails the wheel a little, so scenes glide instead of stepping.
  const gap=scrollY-y;y=still.matches||Math.abs(gap)<.5?scrollY:y+gap*.18;
  const mid=innerHeight*.5;let want="closed";
  for(const el of parts){const r=el.getBoundingClientRect(),off=scrollY-y,top=r.top+off;
    if(r.bottom<-200||r.top>innerHeight+200)continue;
    const p=still.matches&&el.classList.contains("ch")?.5:ramp(-top,0,Math.max(1,r.height-innerHeight)),s=scenes[el.dataset.scene](p,el);
    if(r.top<=mid&&r.bottom>mid)want=s}
  show(hover&&want==="closed"?"home":want);
  if(Math.abs(scrollY-y)>.5)requestAnimationFrame(frame);else ticking=false};
const go=()=>{if(!ticking){ticking=true;requestAnimationFrame(frame)}};
addEventListener("scroll",go,{passive:true});addEventListener("resize",go);still.addEventListener("change",go);
notch.addEventListener("pointerenter",e=>{if(e.pointerType==="mouse"&&matchMedia("(hover:hover)").matches){hover=true;go()}});notch.addEventListener("pointerleave",()=>{hover=false;go()});

const tabs=document.getElementById("tabs");
for(const [k,n] of [["home","Home"],["tray","Files"],["clip","Clipboard"],["timer","Timer"]]){const b=document.createElement("button");b.textContent=n;b.setAttribute("aria-pressed",k===pick);
  b.onclick=()=>{pick=k;[...tabs.children].forEach(c=>c.setAttribute("aria-pressed",c===b));go()};tabs.append(b)}
document.querySelector(".wave").innerHTML=Array.from({length:36},(_,i)=>`<i style="--d:${-((i*37)%23)/10}s;--t:${.7+((i*13)%7)/10}s;--k:${.35+((i*29)%13)/20}"></i>`).join("");
// Waves only move while they can be seen.
new IntersectionObserver(e=>e.forEach(x=>x.target.classList.toggle("play",x.isIntersecting))).observe(document.querySelector(".wave"));
go();setTimeout(()=>{started=true;go()},still.matches?0:900);
}
