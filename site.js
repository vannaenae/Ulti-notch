{
// Each state is a real screenshot from the app and the size of its island, in points.
// "closed" and "live" are the working notch below, not pictures.
const S={closed:[0,242,32],live:[0,460,148],song:["2-new-song",242,58],home:["5-home",460,148],lyrics:["C-lyrics",460,148],tray:["6-tray",460,148],clip:["7-clipboard",460,148],
  timer:["8-timer",460,148],drop:["A-drop-actions",460,148],snap:["B-window-snap",460,148],soon:["4-meeting",282,32],pods:["D-headphones",259,58],down:["E-download",242,32],mute:["F-mic-muted",242,32],vol:["3-volume",318,32]};
const notch=document.getElementById("notch"),isl=notch.firstElementChild,still=matchMedia("(prefers-reduced-motion:reduce)");
const imgs={};for(const k in S)if(S[k][0]){const i=new Image();i.src="img/"+S[k][0]+".png";i.alt="";isl.prepend(i);imgs[k]=i}
let now="",open=false,scene="closed";
const show=k=>{if(k===now)return;imgs[now]?.classList.remove("on");now=k;imgs[k]?.classList.add("on");
  isl.style.setProperty("--w",S[k][1]);isl.style.setProperty("--h",S[k][2]);isl.dataset.s=k;isl.classList.toggle("open",S[k][2]>100)};

const ramp=(p,a,b)=>Math.min(1,Math.max(0,(p-a)/(b-a))),clock=document.getElementById("clock"),tick=document.getElementById("tick"),hello=[...document.querySelectorAll(".hello li")],lines=[...document.querySelectorAll(".words p")];
const scenes={
  hero:()=>"closed",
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
  scene=want;show(open?"live":want);
  if(Math.abs(scrollY-y)>.5)requestAnimationFrame(frame);else ticking=false};
const go=()=>{if(!ticking){ticking=true;requestAnimationFrame(frame)}};
addEventListener("scroll",go,{passive:true});addEventListener("resize",go);still.addEventListener("change",go);

// ---- The working notch ----
const live=document.getElementById("live"),shut=document.getElementById("open"),left=document.getElementById("left"),hint=document.getElementById("hint"),root=document.getElementById("notch");
const svg=(d,line)=>`<svg viewBox="0 0 24 24" aria-hidden="true"${line?' class="line"':""}><path d="${d}"/></svg>`;
const I={home:svg("M12 3 2.5 11.2l1.3 1.5L5 11.7V20a1 1 0 0 0 1 1h4v-6h4v6h4a1 1 0 0 0 1-1v-8.300l1.200 1 1.300-1.500z"),tray:svg("M3 13l3-8h12l3 8v5a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2zM3 13h5l1.500 3h5l1.500-3h5",1),clip:svg("M8 4h10a1 1 0 0 1 1 1v12M5 8h9a1 1 0 0 1 1 1v11a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1V9a1 1 0 0 1 1-1z",1),timer:svg("M12 4a8.500 8.500 0 1 1-7 3.600M12 4v4M12 13 8 9",1),
  close:svg("M6 15l6-6 6 6",1),back:svg("M12 6v12L3 12zM21 6v12l-9-6z"),next:svg("M12 6v12l9-6zM3 6v12l9-6z"),play:svg("M7 4.500v15L20 12z"),pause:svg("M6 5h4v14H6zM14 5h4v14h-4z"),mix:svg("M3 7h3.500c5 0 6 10 11 10H21M3 17h3.500c1.700 0 3-1.200 4-2.700M13.500 9.700c1-1.500 2.300-2.700 4-2.700H21M18 4l3 3-3 3M18 14l3 3-3 3",1),words:svg("M4 5h16v11h-8l-4 4v-4H4zM8 9h8M8 12.500h5",1)};
const songs=[["Midnight Drive","The Night Owls",213,"#a558e0","#ff3257","#ff9500",["Headlights on the water","Midnight drive, no destination","Every street a new conversation","Stay a while"]],
  ["Paper Boats","Lena & the Tide",187,"#5ee7df","#2f9bff","#1b3a8f",["Fold the morning into paper","Send it down the quiet stream","If it finds you, write me later","Tell me what the rivers mean"]],
  ["Golden Hour Bus","Sunday Service Stop",241,"#ffe66d","#ff8a3d","#c2410c",["Window seat and one good song","Half the city turning gold","Took the slow way all along","Got no hurry left to hold"]]];
let page="home",song=0,at=83,playing=true,words=false,mix=false,day=0,end=0,rest=0,q="",joined=false;
let files=["photo.jpg","Contract.pdf","Launch video.mp4"];
const clips=[["Remember to send the invoice before Friday"],["#FF6A88",1],["https://github.com/vannaenae/Ulti-notch"],["#30D158",1],["See you at 7, I’ll book the table"]];
const mmss=s=>Math.floor(s/60)+":"+String(Math.floor(s%60)).padStart(2,"0"),secs=()=>end?Math.max(0,Math.ceil((end-Date.now())/1000)):rest;
const el=(tag,cls,text)=>{const e=document.createElement(tag);if(cls)e.className=cls;if(text!=null)e.textContent=text;return e};
const today=new Date(),plans=[[["Design review","10:30 AM","#ff8c33",1],["Dinner with Sam","7:00 PM","#66b2ff"]],[["Coffee with Priya","9:00 AM","#30d158"]],[["Team lunch","12:30 PM","#ff8c33"],["Gym","6:00 PM","#bf5af2"]],[],[["Train to the coast","8:15 AM","#66b2ff"]],[["Plan the week","9:30 AM","#ff8c33",1]],[]];

const pages={
  home:()=>{const s=songs[song];return `<div class="pg home"><i class="art"></i><div class="now"><div><b>${s[0].replace("&","&amp;")}</b><p>${s[1].replace("&","&amp;")}</p></div>
    <input id="seek" type="range" min="0" max="${s[2]}" step="1" aria-label="Position in song"><div class="time"><span></span><span></span></div>
    <div class="keys"><button class="wide" data-do="mix" aria-label="Shuffle" aria-pressed="${mix}">${I.mix}</button><button data-do="prev" aria-label="Previous song">${I.back}</button><button data-do="play" aria-label="${playing?"Pause":"Play"}">${playing?I.pause:I.play}</button><button data-do="next" aria-label="Next song">${I.next}</button><button class="wide" data-do="words" aria-label="Lyrics" aria-pressed="${words}">${I.words}</button></div></div>
    <div class="side">${words?`<div class="lyr">${s[6].map((l,i)=>`<p data-line="${i}">${l}</p>`).join("")}</div>`:
      `<div class="week">${plans.map((_,i)=>{const d=new Date(today.getFullYear(),today.getMonth(),today.getDate()+i);return `<button data-day="${i}" aria-pressed="${i===day}" aria-label="${d.toLocaleDateString("en",{weekday:"long",day:"numeric",month:"long"})}"><small>${"SMTWTFS"[d.getDay()]}</small><span>${d.getDate()}</span></button>`}).join("")}</div>`+
      (plans[day].map(e=>`<div class="ev" style="--k:${e[2]}"><div>${e[0]}<span>${e[1]}</span></div>${e[3]?`<button class="join" data-do="join">${joined?"Joined":"Join"}</button>`:""}</div>`).join("")||`<p class="dim">Nothing planned</p>`)}</div></div>`},
  tray:()=>`<div class="pg tray"><div class="row"></div><div class="foot"><span></span><button class="pill" data-do="add">Add a file</button><button class="pill" data-do="clear">Clear</button></div></div>`,
  clip:()=>`<div class="pg clip"><input id="find" type="search" placeholder="Search" aria-label="Search copies"><div class="row"></div></div>`,
  timer:()=>secs()?`<div class="pg run"><b></b><button class="pill" data-do="hold">${end?"Pause":"Resume"}</button><button class="pill" data-do="stop">Stop</button></div>`:
    `<div class="pg timer">${[[5,"Quick"],[15,"Break"],[25,"Focus"],[50,"Deep"]].map(t=>`<button data-min="${t[0]}"><b>${t[0]}</b><span>${t[1]}</span></button>`).join("")}</div>`};
const fillClips=()=>{const row=live.querySelector(".row");row.replaceChildren();for(const [t,c] of clips.filter(c=>c[0].toLowerCase().includes(q.toLowerCase()))){const b=el("button","bit"+(c?" col":""),t);if(c)b.style.setProperty("--k",t);
  b.setAttribute("aria-label","Copy "+t);b.onclick=()=>{navigator.clipboard?.writeText(t).then(()=>{b.classList.add("ok");setTimeout(()=>b.classList.remove("ok"),900)},()=>{})};row.append(b)}if(!row.children.length)row.append(el("p","none","No matches"))};
const draw=()=>{
  const focus=live.contains(document.activeElement)&&document.activeElement.dataset.do;
  live.innerHTML=`<div class="top">${[["home","Home"],["tray","Files"],["clip","Clipboard"],["timer","Timer"]].map(t=>`<button data-page="${t[0]}" aria-label="${t[1]}" aria-pressed="${t[0]===page}">${I[t[0]]}</button>`).join("")}<button data-do="close" aria-label="Close the notch">${I.close}</button></div>`+pages[page]();
  if(focus)live.querySelector(`[data-do="${focus}"]`)?.focus();
  if(page==="tray"){const row=live.querySelector(".row");files.forEach((f,i)=>{const b=el("button","file");b.append(el("i","",f.includes(".")?f.split(".").pop().slice(0,4).toUpperCase():""),el("span","",f));b.title=f+" (click to remove)";b.setAttribute("aria-label","Remove "+f);b.onclick=()=>{files.splice(i,1);draw()};row.append(b)});
    if(!files.length)row.append(el("p","none","Drop a file on the notch"));live.querySelector(".foot span").textContent=files.length+(files.length===1?" file":" files")}
  if(page==="clip"){const f=live.querySelector("#find");f.value=q;f.oninput=()=>{q=f.value;fillClips()};fillClips()}
  if(page==="home"){const r=live.querySelector("#seek");r.oninput=()=>{at=+r.value;tock()}}
  const s=songs[song];["--a","--b","--c"].forEach((v,i)=>isl.style.setProperty(v,s[3+i]));isl.classList.toggle("paused",!playing);tock()};
const tock=()=>{const s=songs[song],t=secs();isl.classList.toggle("timing",t>0);left.textContent=t?mmss(t):"";
  if(!open)return;
  if(page==="home"){const r=live.querySelector("#seek"),[a,b]=live.querySelectorAll(".time span");r.value=at;r.style.setProperty("--p",at/s[2]*100+"%");a.textContent=mmss(at);b.textContent="-"+mmss(s[2]-at);
    live.querySelectorAll(".lyr p").forEach((p,i)=>{const n=Math.floor(at/6)%4;p.classList.toggle("on",i===n);p.classList.toggle("past",i<n)})}
  if(page==="timer"&&t)live.querySelector(".run b")&&(live.querySelector(".run b").textContent=mmss(t))};
const skip=n=>{if(mix&&n>0)n=1+Math.floor(Math.random()*(songs.length-1));song=(song+n+songs.length)%songs.length;at=0;draw()};
setInterval(()=>{if(playing&&++at>=songs[song][2])skip(1);if(end&&!secs()){end=rest=0;page="timer";draw();set(true);wait(3500)}else tock()},1000);

const doing={play(){playing=!playing;draw()},next(){skip(1)},prev(){at>4?(at=0,tock()):skip(-1)},mix(){mix=!mix;draw()},words(){words=!words;draw()},join(){joined=!joined;draw()},close(){set(false);shut.focus({preventScroll:true})},
  clear(){files=[];draw()},add(){picker.click()},hold(){if(end){rest=secs();end=0}else{end=Date.now()+rest*1000;rest=0}draw()},stop(){end=rest=0;draw()}};
live.addEventListener("click",e=>{const b=e.target.closest("[data-do],[data-page],[data-day],[data-min],[data-line]");if(!b)return;const d=b.dataset;
  if(d.do)doing[d.do]();else if(d.page){page=d.page;draw();live.querySelector(`[data-page="${page}"]`).focus({preventScroll:true});mark()}else if(d.day){day=+d.day;draw()}else if(d.min){end=Date.now()+d.min*60000;draw()}else{at=+d.line*6;tock()}});
const picker=el("input");picker.type="file";picker.multiple=true;picker.onchange=()=>{take(picker.files);picker.value=""};
// Only the names are used, and only on this page. Nothing is uploaded.
const take=list=>{files=[...[...list].map(f=>f.name),...files].slice(0,12);page="tray";draw();set(true)};

let timer=0,from=0,inside=false;
const set=on=>{clearTimeout(timer);if(on)hint.classList.add("off");if(open===on)return;open=on;from=scrollY;live.inert=!on;shut.inert=on;shut.setAttribute("aria-expanded",on);if(on)draw();show(on?"live":scene);mark()};
const wait=ms=>{clearTimeout(timer);timer=setTimeout(()=>{if(!inside&&!live.contains(document.activeElement))set(false)},ms)};
const mouse=matchMedia("(hover:hover)");
root.addEventListener("pointerenter",e=>{if(e.pointerType==="mouse"&&mouse.matches){inside=true;clearTimeout(timer);timer=setTimeout(()=>set(true),90)}});
root.addEventListener("pointerleave",e=>{if(e.pointerType!=="mouse")return;inside=false;clearTimeout(timer);const a=document.activeElement;timer=setTimeout(()=>{if(a?.id==="find"&&q)return;if(live.contains(a))a.blur();set(false)},350)});
shut.onclick=()=>{const byKey=shut.matches(":focus-visible");set(true);if(byKey)live.querySelector("button").focus({preventScroll:true})};
document.addEventListener("pointerdown",e=>{if(open&&!root.contains(e.target)&&!tabs.contains(e.target))set(false)});
document.addEventListener("keydown",e=>{if(e.key==="Escape"&&open)doing.close()});
addEventListener("scroll",()=>{if(open&&Math.abs(scrollY-from)>innerHeight*.4&&!inside)set(false)},{passive:true});
// A file dragged over the page: the notch opens for it, as the app does.
const has=e=>e.dataTransfer?.types.includes("Files");let over=0;
addEventListener("dragover",e=>{if(!has(e))return;e.preventDefault();if(page!=="tray"||!open){page="tray";set(true);draw()}root.classList.add("drop");clearTimeout(over);over=setTimeout(()=>root.classList.remove("drop"),250)});
addEventListener("drop",e=>{if(!has(e))return;e.preventDefault();if(root.contains(e.target))take(e.dataTransfer.files);wait(4000)});

const tabs=document.getElementById("tabs"),mark=()=>[...tabs.children].forEach(c=>c.setAttribute("aria-pressed",open&&c.dataset.k===page));
for(const [k,n] of [["home","Music"],["tray","Files"],["clip","Clipboard"],["timer","Timer"]]){const b=el("button","",n);b.dataset.k=k;
  b.onclick=()=>{if(open&&page===k)return set(false);page=k;open?draw():set(true);mark()};tabs.append(b)}
draw();mark();
document.querySelector(".wave").innerHTML=Array.from({length:36},(_,i)=>`<i style="--d:${-((i*37)%23)/10}s;--t:${.7+((i*13)%7)/10}s;--k:${.35+((i*29)%13)/20}"></i>`).join("");
// Waves only move while they can be seen.
new IntersectionObserver(e=>e.forEach(x=>x.target.classList.toggle("play",x.isIntersecting))).observe(document.querySelector(".wave"));
// Opens once by itself so people see that it can, then tucks away.
go();if(!still.matches&&scrollY<innerHeight*.4)setTimeout(()=>{if(!open&&now==="closed"){set(true);hint.classList.remove("off");wait(2600)}},900);
// The logo: pupils follow the mouse, and it blinks now and then.
const marks=[...document.querySelectorAll(".mark")];
if(!still.matches){
  addEventListener("pointermove",e=>{if(e.pointerType!=="mouse")return;for(const m of marks){const b=m.getBoundingClientRect(),x=e.clientX-b.x-b.width/2,y=e.clientY-b.y-b.height*.36,d=Math.hypot(x,y)||1,k=Math.min(1,d/60);
    m.querySelectorAll(".pupil").forEach(p=>p.style.transform=`translate(${x/d*k*32-16}px,${y/d*k*28-4}px)`)}},{passive:true});
  const blink=()=>{marks.forEach(m=>m.classList.add("blink"));setTimeout(()=>marks.forEach(m=>m.classList.remove("blink")),130);setTimeout(blink,2600+Math.random()*3400)};setTimeout(blink,2000);
}
}
