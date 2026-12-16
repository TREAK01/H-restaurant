/* <!-- Lucian UX/UI Prompt #006 · MIT License (c) 2026 Seokwoooo · https://lucianlabs.dev/uxui-prompt/#006 --> */
/* <!-- Lucian UX/UI Prompt #039 · MIT License (c) 2026 Seokwoooo · https://lucianlabs.dev/uxui-prompt/#039 --> */
/* <!-- Lucian UX/UI Prompt #305 · MIT License (c) 2026 Seokwoooo · https://lucianlabs.dev/uxui-prompt/#305 --> */
/* <!-- Lucian UX/UI Prompt #433 · MIT License (c) 2026 Seokwoooo · https://lucianlabs.dev/uxui-prompt/#433 --> */
/* <!-- Lucian UX/UI Prompt #441 · MIT License (c) 2026 Seokwoooo · https://lucianlabs.dev/uxui-prompt/#441 --> */
import "./motion.css";
import {bindFamily,flyDish} from "./family-motion";

const reduced = matchMedia("(prefers-reduced-motion: reduce)");

function replay(el: Element | null, name: string) {
  if (!el || reduced.matches) return;
  if (el.classList.contains(name)) {
    el.classList.remove(name);
    el.getBoundingClientRect();
  }
  el.classList.add(name);
}

export function cartCount(count: number) {
  const badge = document.getElementById("cartCount")!;
  if (badge.textContent === String(count)) return;
  badge.textContent = String(count);
  replay(badge, "roll");
}

function decorate(input: HTMLInputElement) {
  const wrap = document.createElement("span");
  wrap.className = "motion-control";
  const face = document.createElement("span");
  face.setAttribute("aria-hidden", "true");
  if (input.closest("#dining") || input.hasAttribute("data-role")) {
    face.className = "switch-track";
    input.setAttribute("role", "switch");
  } else if(input.closest(".stock-line")) {
    input.classList.add("u014-in");
    face.className="u014-box";
    face.innerHTML='<svg viewBox="0 0 26 26"><path d="M7.5 13.5l3.8 3.8 7.4-8"/></svg>';
  } else {
    face.className = "tick";
    face.innerHTML = '<svg viewBox="0 0 24 24"><path d="m5.5 12.5 4 4 9-9.5"/></svg>';
  }
  input.before(wrap);
  wrap.append(input, face);
}

// Attach once. The demo replaces the screen on save, including the focused control.
export function installMotion(app: HTMLElement) {
  const pages=["home","order","chef","buy","member","settings","new","messages"];
  let screen = "", previousMessages = 0, lastPage="";
  app.addEventListener("pointerdown", event => {
    const button = (event.target as Element).closest<HTMLElement>("button:is(.primary,#recommend,#cartToggle)");
    if (!button || reduced.matches || event.button !== 0) return;
    const rect = button.getBoundingClientRect();
    button.style.setProperty("--press-x", event.clientX - rect.left + "px");
    button.style.setProperty("--press-y", event.clientY - rect.top + "px");
    button.style.setProperty("--spread", String(Math.hypot(rect.width,rect.height) / 10));
    replay(button, "press-ink");
  });
  app.addEventListener("click", event=>{
    replay((event.target as Element).closest("[data-add],#addRecipe"),"plus-pop");
  });
  app.addEventListener("animationend", e => {
    if (e.animationName === "ink") (e.target as Element).classList.remove("press-ink");
  });
  app.addEventListener("input", e => {
    const input = e.target as HTMLInputElement;
    if (!input.checked) return;
    if (input.matches(".shop-choice input")) {
      replay(input, "plus-pop");
      flyDish(input);
    }
    if (input.nextElementSibling?.matches(".tick")) replay(input.nextElementSibling, "pulse");
  });

  return (next: string, messages: number, page:string) => {
    const same = next === screen;
    const article=app.querySelector("article")!;
    if(lastPage===page) article.classList.add("same-page");
    else if(lastPage){
      article.style.setProperty("--slide-from",pages.indexOf(page)>pages.indexOf(lastPage)?"24%":"-24%");
      article.classList.add("page-slide");
    }
    lastPage=page;
    if (same && messages > previousMessages) replay(app.querySelector(".round"), "ring");
    screen = next;
    previousMessages = messages;
    for (const input of app.querySelectorAll<HTMLInputElement>(".line input[type=checkbox]")) {
      decorate(input);
    }
    bindFamily(app);
    categoryResults(0);
    bindRail(app.querySelector(".rail"));
  };
}

// #039. Keep the real dish inputs mounted so filters never lose draft quantities.
const railResize=new ResizeObserver(()=>positionCategory(false));
export function positionCategory(animate:boolean){
  const selected=document.querySelector<HTMLElement>(".rail [aria-pressed=true]");
  const pill=document.querySelector<HTMLElement>(".category-pill");
  if(!selected||!pill)return;
  if(!animate)pill.style.transition="none";
  pill.style.setProperty("--pill-y",selected.offsetTop+3+"px");
  pill.style.setProperty("--pill-height",selected.offsetHeight-6+"px");
  if(!animate){void pill.offsetHeight;pill.style.transition=""}
}

function bindRail(rail:HTMLElement|null){
  railResize.disconnect();
  if(!rail)return;
  rail.insertAdjacentHTML("afterbegin",'<span class="category-pill" aria-hidden="true"></span>');
  const tabs=Array.from(rail.querySelectorAll<HTMLButtonElement>("[data-category]"));
  positionCategory(false);
  for(const tab of tabs)railResize.observe(tab);
  rail.onkeydown=e=>{
    const current=tabs.indexOf(e.target as HTMLButtonElement);
    const dir=e.key==="ArrowDown"?1:e.key==="ArrowUp"?-1:0;
    if(current<0||!dir)return;
    e.preventDefault();
    const next=tabs[(current+dir+tabs.length)%tabs.length];
    next.focus();
    next.click();
  };
}

// #039: only the white pill moves in the rail. Results enter in staggered rows.
let entrance:Animation[]=[];
export function categoryResults(direction:number){
  entrance.forEach(a=>a.cancel());
  entrance=[];
  if(!direction||reduced.matches)return;
  const catalog=document.querySelector<HTMLElement>(".catalog")!;
  const edge=catalog.getBoundingClientRect().bottom;
  let row=-1,previous=-1;
  for(const dish of catalog.querySelectorAll<HTMLElement>(".dish-group:not([hidden]) .vote:not([hidden]),#noRecipes:not([hidden])")){
    const top=dish.getBoundingClientRect().top;
    if(top>=edge)break;
    if(previous!==top){row++;previous=top}
    const delay=row*45;
    entrance.push(
      dish.animate({translate:[`0 ${direction*70}%`,"0 0"]},{delay,duration:550,easing:"cubic-bezier(.34,1.45,.64,1)",fill:"backwards"}),
      dish.animate({opacity:[0,1]},{delay,duration:350,easing:"cubic-bezier(.2,.8,.2,1)",fill:"backwards"})
    );
  }
}
