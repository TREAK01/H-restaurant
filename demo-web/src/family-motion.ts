/* <!-- Lucian UX/UI Prompt #014 · MIT License (c) 2026 Seokwoooo · https://lucianlabs.dev/uxui-prompt/#014 --> */
/* <!-- Lucian UX/UI Prompt #051 · MIT License (c) 2026 Seokwoooo · https://lucianlabs.dev/uxui-prompt/#051 --> */
/* <!-- Lucian UX/UI Prompt #052 · MIT License (c) 2026 Seokwoooo · https://lucianlabs.dev/uxui-prompt/#052 --> */
/* <!-- Lucian UX/UI Prompt #061 · MIT License (c) 2026 Seokwoooo · https://lucianlabs.dev/uxui-prompt/#061 --> */
/* <!-- Lucian UX/UI Prompt #059 · MIT License (c) 2026 Seokwoooo · https://lucianlabs.dev/uxui-prompt/#059 --> */
import "./family-motion.css";

const reduced=matchMedia("(prefers-reduced-motion: reduce)");
const spring="cubic-bezier(.34,1.45,.64,1)";

export function updateProgress(group:HTMLElement) {
  const total=group.querySelectorAll(".stock-line input").length;
  if(!total)return;
  const done=group.querySelectorAll(".stock-line input:checked").length;
  const head=group.querySelector<HTMLElement>(".card-head")!;
  const label=head.querySelector<HTMLElement>("small,.shop-count")!;
  if(!head.querySelector(".u014-ring")){
    group.classList.add("u014");
    label.setAttribute("aria-live","polite");
    head.insertAdjacentHTML("beforeend",`<div class="u014-ring" aria-hidden="true">
      <svg viewBox="0 0 48 48"><circle class="bg" cx="24" cy="24" r="20"/><circle class="fg" cx="24" cy="24" r="20"/></svg>
      <span class="u014-num"></span><span class="u014-done"><svg viewBox="0 0 16 16"><path d="M3.5 8.4l3 3 6-6.4"/></svg></span></div>`);
  }
  group.style.setProperty("--p",String(done/total));
  group.classList.toggle("is-all",done===total);
  head.querySelector(".u014-num")!.textContent=done+"/"+total;
  const custom=group.classList.contains("supply-card");
  label.textContent=(custom?"跨餐次 · ":"")+(done===total?"已全部备齐":(total-done)+(custom?" 项待买":" 项未买"));
}

export function flyDish(input:HTMLInputElement) {
  if(reduced.matches)return;
  const art=input.closest(".vote")?.querySelector(".dish-svg,.dish-image");
  const cart=document.querySelector("#cartToggle .ico");
  const badge=document.getElementById("cartCount");
  if(!art||!cart||!badge)return;
  const a=art.getBoundingClientRect(), b=cart.getBoundingClientRect();
  const fly=art.cloneNode(true) as SVGElement;
  fly.setAttribute("class","u051-fly");
  document.body.append(fly);
  const frames=Array.from({length:13},(_,i)=>{
    const t=i/12;
    const x=(a.left+a.width/2)*(1-t)+(b.left+b.width/2)*t-17;
    const y=(a.top+a.height/2)*(1-t)+(b.top+b.height/2)*t-17-Math.sin(t*Math.PI)*36;
    return {transform:`translate(${x}px,${y}px) rotate(${t*40}deg) scale(${1.2-t*.85})`,opacity:t>.92?0:1};
  });
  const flight=fly.animate(frames,{duration:720,easing:"cubic-bezier(.5,0,.3,1)"});
  const cancel=()=>flight.cancel();
  input.addEventListener("input",cancel,{once:true});
  flight.oncancel=flight.onfinish=()=>{
    fly.remove();
    input.removeEventListener("input",cancel);
    if(!cart.isConnected||!input.checked||reduced.matches||flight.playState!=="finished")return;
    cart.animate({transform:["none","rotate(-12deg) scale(1.12)","rotate(8deg)","none"]},{duration:500,easing:"ease-out"});
    badge.animate({transform:["scale(1)","scale(1.45)","scale(1)"]},{duration:400,easing:"cubic-bezier(.34,1.5,.64,1)"});
  };
}

function bindCard(card:HTMLElement) {
  let angle=0, start=0, last=0, speed=0, moved=false;
  const front=card.querySelector(".u052-front")!,back=card.querySelector(".u052-back")!;
  function rotate(a:number){
    card.style.setProperty("--ry",a+"deg");
    card.style.setProperty("--sh",(50+Math.sin(a*Math.PI/180)*60)+"%");
  }
  function settle(a:number){
    angle=Math.round(a/180)*180;
    rotate(angle);
    const flipped=Math.abs(angle/180)%2===1;
    card.setAttribute("aria-pressed",String(flipped));
    front.setAttribute("aria-hidden",String(flipped));
    back.setAttribute("aria-hidden",String(!flipped));
  }
  card.onpointerdown=e=>{
    if(e.button!==0||!e.isPrimary)return;
    start=last=e.clientX;speed=0;moved=false;
    card.setPointerCapture(e.pointerId);
  };
  card.onpointermove=e=>{
    if(!card.hasPointerCapture(e.pointerId))return;
    const dx=e.clientX-start;
    if(!moved&&Math.abs(dx)<=6)return;
    moved=true;card.classList.add("drag");
    speed=e.clientX-last;last=e.clientX;
    if(!reduced.matches)rotate(angle+dx*.9);
  };
  card.onpointerup=e=>{
    if(!card.hasPointerCapture(e.pointerId))return;
    card.classList.remove("drag");
    if(moved)settle(angle+(e.clientX-start)*.9+speed*8);
  };
  card.onpointercancel=()=>{card.classList.remove("drag");settle(angle)};
  card.onclick=e=>{if(!moved||!e.detail)settle(angle+180)};
  card.onkeydown=e=>{
    if(e.key==="Enter"||e.key===" "){
      e.preventDefault();
      if(!e.repeat)settle(angle+180);
    }
  };
}

export function bindFamily(root:HTMLElement){
  document.querySelectorAll(".u051-fly").forEach(el=>el.getAnimations().forEach(a=>a.cancel()));
  root.querySelectorAll<HTMLElement>(".u052-card").forEach(bindCard);
  root.querySelectorAll<HTMLElement>(".shopping-group,.supply-card").forEach(updateProgress);
}


export function registerAttendance(root:HTMLElement,index:number,count:number,summary:string){
  const previous=Number(root.style.getPropertyValue("--selection"));
  const number=root.querySelector("strong b")!;
  const old=Number(number.textContent);
  number.textContent=String(count);
  root.querySelector("small")!.textContent=summary;
  root.style.setProperty("--selection",String(index));
  root.classList.toggle("is-yes",index===0);
  const options=root.querySelectorAll<HTMLButtonElement>("[data-act^='attend:']");
  options.forEach((button,i)=>{
    button.classList.toggle("chosen",index===i);
    button.setAttribute("aria-pressed",String(index===i));
  });
  if(reduced.matches||previous===index)return;
  if(old!==count)number.animate([{transform:`translateY(${old<count?20:-20}px)`,opacity:0},{transform:"none",opacity:1}],{duration:600,easing:spring});
  if(index!==0)return;
  const cx=options[0].offsetLeft+options[0].offsetWidth/2;
  const cy=options[0].parentElement!.offsetTop+10;
  const colors=["#efad36","#df7561","#719558","#ad86bf","#679bc8"];
  for(let i=0;i<16;i++){
    const bit=document.createElement("i");
    bit.className="u059-cf";
    bit.style.background=colors[i%colors.length];
    root.append(bit);
    const angle=-Math.PI/2+(Math.random()-.5)*2.2,v=70+Math.random()*70;
    const dx=Math.cos(angle)*v,dy=Math.sin(angle)*v;
    bit.animate([
      {transform:`translate(${cx}px,${cy}px) rotate(0)`,opacity:1},
      {transform:`translate(${cx+dx}px,${cy+dy}px) rotate(${Math.random()*360}deg)`,opacity:1,offset:.6},
      {transform:`translate(${cx+dx*1.2}px,${cy+dy+60}px) rotate(${Math.random()*720}deg)`,opacity:0}
    ],{duration:900+Math.random()*300,easing:"cubic-bezier(.2,.7,.4,1)"}).onfinish=()=>bit.remove();
  }
}

const origins=new WeakMap<HTMLElement,HTMLElement>();
export function recipeMotion(panel:HTMLElement,origin?:HTMLElement|null){
  const closing=origin===undefined;
  if(!closing){
    if(origin)origins.set(panel,origin);
    else if(panel.hidden&&document.activeElement instanceof HTMLElement)origins.set(panel,document.activeElement);
    panel.hidden=false;
  }
  for(const child of panel.parentElement!.children)
    if(child instanceof HTMLElement&&child!==panel&&child.id!=="toast")child.inert=!closing;
  const thumb=origins.get(panel);
  if(closing){
    panel.hidden=true;
    panel.replaceChildren();
    origins.delete(panel);
    thumb?.focus({preventScroll:true});
  }else{
    panel.querySelector<HTMLElement>("#closeRecipe")?.focus({preventScroll:true});
  }
}

/** Use only this meal's dishes, or the current search and category results. */
export function recipeGallery(panel:HTMLElement,render:(id:number)=>string){
  const origin=origins.get(panel);
  const report=origin?.closest(".report");
  const thumbs=Array.from((report??document).querySelectorAll<HTMLElement>(
    report?".reportdish":".dish-group:not([hidden]) .vote:not([hidden]) [data-detail]"));
  let current=panel.querySelector(".recipe-detail")&&origin?thumbs.indexOf(origin):-1;
  const enabled=current>=0&&thumbs.length>1;
  panel.classList.toggle("gallery",enabled);
  panel.onpointerdown=panel.onpointermove=panel.onpointerup=panel.onpointercancel=null;
  panel.onkeydown=null;
  if(!enabled)return;

  function controls(){
    const close=panel.querySelector("#closeRecipe")!;
    close.insertAdjacentHTML("beforebegin",`<span class="gallery-nav"><button type="button" aria-label="上一道">‹</button>
      <small aria-live="polite">${current+1} / ${thumbs.length}</small><button type="button" aria-label="下一道">›</button></span>`);
    panel.querySelectorAll<HTMLButtonElement>(".gallery-nav button").forEach((button,i)=>{
      button.onclick=()=>go(i?1:-1);
    });
  }
  function go(direction:number){

    current=(current+direction+thumbs.length)%thumbs.length;
    const thumb=thumbs[current];
    origins.set(panel,thumb);
    if(!report)thumb.scrollIntoView({block:"nearest",inline:"nearest"});
    const focus=Array.from(panel.querySelectorAll(".gallery-nav button")).indexOf(document.activeElement!);
    panel.innerHTML=render(Number(thumb.dataset.detail));
    panel.scrollTop=0;
    controls();
    (panel.querySelectorAll<HTMLButtonElement>(".gallery-nav button")[focus]??panel.querySelector<HTMLElement>("#closeRecipe"))?.focus({preventScroll:true});
    if(!reduced.matches)panel.firstElementChild!.animate([
      {transform:`translateX(${direction*40}px)`,opacity:.2},{transform:"none",opacity:1}
    ],{duration:420,easing:"cubic-bezier(.2,.8,.2,1)"});
  }
  controls();
  panel.onkeydown=e=>{
    if(e.key==="ArrowLeft"||e.key==="ArrowRight"){
      e.preventDefault();
      go(e.key==="ArrowLeft"?-1:1);
    }
  };
  let x=0,y=0;
  panel.onpointerdown=e=>{
    if(!e.isPrimary||e.button!==0||e.target===panel||(e.target as Element).closest("button"))return;
    x=e.clientX;y=e.clientY;
    panel.firstElementChild!.setPointerCapture(e.pointerId);
  };
  panel.onpointermove=e=>{
    if(!panel.firstElementChild?.hasPointerCapture(e.pointerId)||reduced.matches)return;
    const dx=e.clientX-x;
    if(Math.abs(dx)>Math.max(6,Math.abs(e.clientY-y)))
      (panel.firstElementChild as HTMLElement).style.transform=`translateX(${dx*.5}px)`;
  };
  panel.onpointercancel=panel.onpointerup=e=>{
    if(e.type!=="pointercancel"&&!panel.firstElementChild?.hasPointerCapture(e.pointerId))return;
    (panel.firstElementChild as HTMLElement).style.transform="";
    const dx=e.clientX-x;
    if(e.type==="pointerup"&&Math.abs(dx)>Math.max(70,Math.abs(e.clientY-y)))go(dx<0?1:-1);
  };
}
