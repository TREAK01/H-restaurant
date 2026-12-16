import { completedBatches, groupedItems, combinedAmount, stockTags } from "./procurement";
import { mealRecipes, preferences } from "./workflow";
import {
  busyToday,
  type Duty,
  type State,
  type IngredientAmount,
  type Meal,
  people,
  slots as dailySlots,
  dateKey,
  shopping,
  quantities,
  unitInUse,
  emptyMeal,
  nextMeal,
  currentMeal,
  phase,
  attendanceOptions,
} from "./domain";
export const esc = (s: string) =>
  s.replace(
    /[&<>"']/g,
    (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]!,
  );
export function attendanceSummary(meal: Meal) {
  const groups = attendanceOptions.map((option) =>
    people.filter((p) => (meal.attendance[p] ?? (meal.endedAt ? "待确定" : "在家吃")) === option),
  );
  return {
    count: groups[0].length,
    summary: attendanceOptions
      .map((label, i) => (groups[i].length ? label + "：" + groups[i].join("、") : ""))
      .filter(Boolean)
      .join(" · "),
  };
}

export const btn = (a: string, t: string, cls = "") =>
  `<button type="button" data-act="${a}" class="${cls}">${t}</button>`;
export const paths: Record<string, string> = {
  home: "M4 10.5 12 4l8 6.5V19a1.5 1.5 0 0 1-1.5 1.5h-13A1.5 1.5 0 0 1 4 19z M9.5 20.5v-6h5v6",
  dish: "M3.5 12.5h17a8.5 8.5 0 0 1-17 0z M7.5 9c-.9-1.3.9-2 0-3.4 M12 9c-.9-1.3.9-2 0-3.4 M16.5 9c-.9-1.3.9-2 0-3.4 M3 20.5h18",
  chef: "M4.5 11h15v4a5.5 5.5 0 0 1-5.5 5.5h-4A5.5 5.5 0 0 1 4.5 15z M2 11h2.5 M19.5 11H22 M8 8.6c-.8-1.2.8-1.8 0-3 M12 8.2c-.8-1.2.8-1.8 0-3 M16 8.6c-.8-1.2.8-1.8 0-3",
  basket:
    "M3.5 9.5h17l-1.7 8.6a2 2 0 0 1-2 1.6H7.2a2 2 0 0 1-2-1.6z M8.5 9.5 11 4.5 M15.5 9.5 13 4.5 M9.5 13.5v2.5 M14.5 13.5v2.5",
  bag: "M5 8h14l1 13H4z M9 9V6a3 3 0 0 1 6 0v3",
  member:
    "M12 11.5a3.75 3.75 0 1 0 0-7.5 3.75 3.75 0 0 0 0 7.5z M4.5 20.5c.8-3.8 3.8-5.5 7.5-5.5s6.7 1.7 7.5 5.5",
  leaf: "M5 19C4 11 8 5 19 5c0 11-5.5 15-14 14z M5.5 18.5c3-4.2 6.5-7 11-9",
  arrow: "m9 5.5 6.5 6.5L9 18.5",
  bell: "M6 17.5h12l-1.5-2.6V10a4.5 4.5 0 0 0-9 0v4.9z M10 20.5h4",
  cube: "m12 3 8 4.5v9L12 21l-8-4.5v-9z M4 7.5 12 12l8-4.5 M12 12v9",
  back: "M14.5 5.5 8 12l6.5 6.5",
  calendar:
    "M5 6.5h14A1.5 1.5 0 0 1 20.5 8v11a1.5 1.5 0 0 1-1.5 1.5H5A1.5 1.5 0 0 1 3.5 19V8A1.5 1.5 0 0 1 5 6.5z M3.5 11h17 M8 4v4.5 M16 4v4.5",
  search: "M11 18a7 7 0 1 0 0-14 7 7 0 0 0 0 14z M20 20l-4-4",
  check: "m5 12.5 4.3 4.3L19 6.5",
  camera:
    "M4 8.5h3l1.3-2h7.4L17 8.5h3a1 1 0 0 1 1 1V19a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1V9.5a1 1 0 0 1 1-1z M12 17.2a3.3 3.3 0 1 0 0-6.6 3.3 3.3 0 0 0 0 6.6z",
  flame:
    "M12 21c3.6 0 6-2.4 6-5.6 0-4.2-4-5.8-3.2-11.4-2.8 1-5 3.6-5 6.6 0 1-.6 1.5-1.3.8-.6-.6-.9-1.4-1-2.2C6 10.6 5 12.7 5 15.4 5 18.6 8.4 21 12 21z",
  clock: "M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18z M12 7.5V12l3 2",
  people:
    "M9 11a3.25 3.25 0 1 0 0-6.5A3.25 3.25 0 0 0 9 11z M2.5 19.5c.6-3.2 3-4.8 6.5-4.8s5.9 1.6 6.5 4.8 M16 5.2a3.1 3.1 0 0 1 0 5.8 M17.5 15.2c2.2.4 3.7 1.8 4 4.3",
};
export const icon = (n: string) =>
  `<svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><path d="${paths[n] ?? paths.cube}" /></svg>`;
const shadow = `<ellipse cx="32" cy="55" rx="19" ry="3.4" fill="#163e30" opacity=".10"/>`;
const dishBodies: Record<string, string> = {
  tomato: `<ellipse cx="32" cy="36" rx="25" ry="17" fill="#FFFDF6" stroke="#1F3B2E" stroke-width="1.6"/><ellipse cx="32" cy="35" rx="19.5" ry="12.5" fill="#F6EFDC"/><path d="M17 37c4-7 11-10 18-9 6 .8 11 4 12 9-4 6-11 9-18 8.6C23 45 19 42 17 37z" fill="#F6D05C"/><path d="M20 34c2 2 5 3 8 2.6M34 33c2.5 1.6 6 1.4 8.5-.6M26 40c2.5 1.4 6 1.2 8-.4" stroke="#D9A93E" stroke-width="1.6" fill="none" stroke-linecap="round"/><path d="M21 30c3-3 8-5 12-4.4 3 .4 6 1.8 7.6 3.6-4 .8-8 1.6-12 1.2-2.6-.2-5.6-.2-7.6-.4z" fill="#E2603F"/><path d="M38 39c2.6-2 6.4-2.2 8.6-.4-2 2-5.4 2.6-8.6.4z" fill="#D9533A"/><circle cx="27" cy="29" r="1.1" fill="#4B8A4E"/><circle cx="35" cy="42" r="1.1" fill="#4B8A4E"/><circle cx="42" cy="32" r="1" fill="#4B8A4E"/><path d="M27 15c-2-2.4 2-3.4 0-5.6M36 15c-2-2.4 2-3.4 0-5.6" stroke="#C9B896" stroke-width="1.8" fill="none" stroke-linecap="round"/>`,
  greens: `<ellipse cx="32" cy="36" rx="25" ry="17" fill="#FFFDF6" stroke="#1F3B2E" stroke-width="1.6"/><ellipse cx="32" cy="35.4" rx="19.5" ry="12.5" fill="#F6EFDC"/><path d="M20 40c-1-7 3-13 9-14 4 4 5 10 2 15-4 1.5-8 1-11-1z" fill="#6FA35C" stroke="#255034" stroke-width="1.4"/><path d="M24 40c0-5 1.6-8.6 5-11" stroke="#3E6E44" stroke-width="1.4" fill="none" stroke-linecap="round"/><path d="M33 34c-1-6 2.6-10 8-10.6 3.6 3.6 4 8.6 1.4 13-3.4 1-7 .2-9.4-2.4z" fill="#7FB06A" stroke="#255034" stroke-width="1.4"/><path d="M37 34c1.4-4 4-6.6 7-7.4" stroke="#3E6E44" stroke-width="1.4" fill="none" stroke-linecap="round"/><path d="M27 44c2-2.6 5.6-3.4 8-1.4 1.8-1.6 5-.6 5.6 2.2-2 2.2-5.6 2.8-8.6 1.6-2.4.8-4.2-.2-5-2.4z" fill="#9A6A43" stroke="#4D3320" stroke-width="1.3"/><circle cx="31" cy="43.8" r=".9" fill="#F4E7CE"/><circle cx="37.5" cy="42" r=".9" fill="#F4E7CE"/>`,
  pepper: `<ellipse cx="32" cy="36" rx="25" ry="17" fill="#FFFDF6" stroke="#1F3B2E" stroke-width="1.6"/><ellipse cx="32" cy="35.4" rx="19.5" ry="12.5" fill="#F6EFDC"/><path d="M19 37c4-3 8-3.6 12-2.4" stroke="#5E9E4F" stroke-width="5" stroke-linecap="round" fill="none"/><path d="M24 41c4-2.6 9-2.6 14-1" stroke="#4F8F49" stroke-width="4.6" stroke-linecap="round" fill="none"/><path d="M33 33c4-1.6 8-1 11 1.6" stroke="#74AE5E" stroke-width="4.4" stroke-linecap="round" fill="none"/><ellipse cx="27" cy="33.5" rx="5" ry="3" transform="rotate(-18 27 33.5)" fill="#B06D48" stroke="#6B3E24" stroke-width="1.2"/><ellipse cx="40" cy="41" rx="5" ry="3" transform="rotate(12 40 41)" fill="#A66240" stroke="#6B3E24" stroke-width="1.2"/><circle cx="33" cy="42" r="1.6" fill="#D9533A"/><circle cx="31" cy="36.5" r="1.3" fill="#E2603F"/>`,
  soup: `<path d="M12 30c0 12 8 20 20 20s20-8 20-20z" fill="#C97A4D" stroke="#1F3B2E" stroke-width="1.7"/><ellipse cx="32" cy="30" rx="20" ry="6.5" fill="#E9A774" stroke="#1F3B2E" stroke-width="1.7"/><ellipse cx="32" cy="30.5" rx="16" ry="4.4" fill="#F4E2BC"/><ellipse cx="26" cy="30" rx="4" ry="2.4" fill="#C99369" stroke="#8B5A3A" stroke-width="1"/><ellipse cx="37" cy="31.4" rx="4.5" ry="2.2" fill="#FBF3E0" stroke="#CBB78F" stroke-width="1"/><circle cx="31" cy="32.6" r="1.4" fill="#6FA35C"/><circle cx="40" cy="29.4" r="1.1" fill="#6FA35C"/><path d="M21 25.5c-2-2.4 2-3.4 0-5.6M32 22.5c-2-2.4 2-3.4 0-5.6M43 25.5c-2-2.4 2-3.4 0-5.6" stroke="#C9B896" stroke-width="1.8" fill="none" stroke-linecap="round"/><path d="M18 45c8 3 20 3 28 0" stroke="#A45F37" stroke-width="1.6" fill="none" stroke-linecap="round" opacity=".6"/>`,
  porridge: `<path d="M12 31c0 11 8 19 20 19s20-8 20-19z" fill="#FFFDF6" stroke="#1F3B2E" stroke-width="1.7"/><ellipse cx="32" cy="31" rx="20" ry="6.4" fill="#F3C663" stroke="#1F3B2E" stroke-width="1.7"/><path d="M20 31c4-2 8-2 12 0s8 2 12 0" stroke="#DB9F34" stroke-width="1.6" fill="none" stroke-linecap="round"/><rect x="24" y="28.6" width="5" height="4.4" rx="1.4" fill="#E88A2E"/><rect x="36" y="30" width="4.6" height="4" rx="1.3" fill="#EE9C3C"/><circle cx="33" cy="33" r="1" fill="#4B8A4E"/><circle cx="26" cy="34.2" r=".9" fill="#4B8A4E"/><path d="M26 20c-2-2.4 2-3.4 0-5.6M37 20c-2-2.4 2-3.4 0-5.6" stroke="#C9B896" stroke-width="1.8" fill="none" stroke-linecap="round"/>`,
  pancake: `<ellipse cx="32" cy="36" rx="25" ry="17" fill="#FFFDF6" stroke="#1F3B2E" stroke-width="1.6"/><ellipse cx="32" cy="35.4" rx="19.5" ry="12.5" fill="#F6EFDC"/><circle cx="32" cy="35" r="17" fill="#F2C766" stroke="#1F3B2E" stroke-width="1.6"/><circle cx="32" cy="35" r="12.5" fill="#F7D57E"/><path d="M20 35h24M32 21.5v27" stroke="#DBAA46" stroke-width="1.2" opacity=".55"/><circle cx="27" cy="31" r="1.2" fill="#4B8A4E"/><circle cx="36" cy="33" r="1.3" fill="#4B8A4E"/><circle cx="30" cy="39" r="1.1" fill="#4B8A4E"/><circle cx="38" cy="39.5" r="1" fill="#4B8A4E"/><circle cx="24" cy="37" r="1" fill="#4B8A4E"/><path d="M24 15.5c-2-2.4 2-3.4 0-5.6M40 15.5c-2-2.4 2-3.4 0-5.6" stroke="#C9B896" stroke-width="1.8" fill="none" stroke-linecap="round"/>`,
  plate: `<ellipse cx="32" cy="36" rx="25" ry="17" fill="#FFFDF6" stroke="#1F3B2E" stroke-width="1.6"/><ellipse cx="32" cy="35.4" rx="19.5" ry="12.5" fill="#F6EFDC"/><path d="M21 36c2.6-4 7-6 11-4.6 3.4-2.4 8-1 10 2.4-2 4.4-6.4 6.6-11 6.6-4 0-8-1.6-10-4.4z" fill="#8FB377"/><circle cx="27" cy="34" r="2.6" fill="#E2603F"/><circle cx="36" cy="35.6" r="2.2" fill="#F2C766"/><circle cx="32" cy="38.6" r="1.8" fill="#6FA35C"/><path d="M27 15c-2-2.4 2-3.4 0-5.6M38 15c-2-2.4 2-3.4 0-5.6" stroke="#C9B896" stroke-width="1.8" fill="none" stroke-linecap="round"/>`,
};
const artKey: Record<string, string> = {
  "🍅": "tomato",
  "🥬": "greens",
  "🫑": "pepper",
  "🍲": "soup",
  "🎃": "porridge",
  "🥚": "pancake",
  "🍽️": "plate",
};
const catKey: Record<string, string> = {
  家常菜: "tomato",
  素菜: "greens",
  汤羹: "soup",
  主食: "pancake",
  其他: "plate",
};
const dishArt = (emoji: string, category: string) => {
  const kind = artKey[emoji] ?? catKey[category] ?? "plate";
  return `<svg class="dish-svg" viewBox="0 0 64 64" aria-hidden="true">${shadow}${dishBodies[kind]}</svg>`;
};
const modelArt = () => `<svg class="model-svg" viewBox="0 0 96 72" aria-hidden="true">
  <ellipse cx="48" cy="65" rx="36" ry="6" fill="#163e30" opacity=".10"/>
  <path d="M20 34 48 16l28 18v26H20z" fill="#FFFDF6" stroke="#1F3B2E" stroke-width="1.8" stroke-linejoin="round"/>
  <path d="M14 36 48 14l34 22-4 4-30-19.4L18 40z" fill="#C4603A" stroke="#1F3B2E" stroke-width="1.8" stroke-linejoin="round"/>
  <rect x="26" y="42" width="14" height="12" rx="2" fill="#F8C55C" stroke="#1F3B2E" stroke-width="1.6"/>
  <path d="M33 42v12M26 48h14" stroke="#1F3B2E" stroke-width="1.2"/>
  <rect x="50" y="42" width="12" height="18" rx="2" fill="#7FA37A" stroke="#1F3B2E" stroke-width="1.6"/>
  <circle cx="58" cy="51" r="1.2" fill="#FFFDF6"/>
  <path d="M76 63V47" stroke="#2E5E38" stroke-width="2" stroke-linecap="round"/>
  <path d="M76 51c-6-1-8-5-8-9 5 0 8 3 8 9zM76 55c5-.8 7-4.4 7-8-4.4 0-7 3-7 8z" fill="#8FB377" stroke="#2E5E38" stroke-width="1.4"/>
</svg>`;
export interface VM {
  s: State;
  who: string;
  k: string;
  m: Meal;
  page: string;
  scenario: string;
}
export function ingredientRow(units: string[], kind: string, item?: IngredientAmount) {
  return `<div class="amount-row">
    <input aria-label="${kind}名称" required maxlength="40" pattern="[^、,，]+" title="每行填写一种名称" placeholder="${kind}名称" value="${esc(item?.name ?? "")}">
    <input type="number" aria-label="${kind}每人用量" min="0.001" step="0.001" placeholder="适量" value="${item?.amount || ""}">
    <select aria-label="${kind}单位">${units.map((u) => `<option ${item?.unit === u ? "selected" : ""}>${esc(u)}</option>`).join("")}</select>
    <button type="button" class="remove-part" aria-label="移除此行">×</button>
  </div>`;
}
const closeModal='<button id="closeRecipe" type="button" aria-label="关闭浮窗">×</button>';
function ideaCard(m:Meal){
  return m.idea?`<div class="idea-card"><small>随心菜 · ${esc(m.idea.who)}</small><p>${esc(m.idea.text)}</p></div>`:"";
}
export function ideaScreen(m:Meal,key:string){
  return `<div class="box recipe-content"><div class="modal-head"><strong>一句话点餐</strong>${closeModal}</div>
    <form id="ideaForm">
      <label class="field"><span>${esc(key)} · 随心菜</span><textarea name="idea" rows="4" required maxlength="160" placeholder="比如，今晚把冰箱里的剩菜做成一锅烩，配点面条">${esc(m.idea?.text??"")}</textarea></label>
      <small>每餐共用一条，不加入总菜谱，也不自动生成采购项。</small>
      <button class="primary">${m.idea?"保存修改":"提交随心菜"}</button>
      ${m.idea?'<button type="button" id="removeIdea" class="link">移除随心菜</button>':""}
    </form></div>`;
}
export function recipeScreen(s: State, index: number, edit: boolean, who: string, m: Meal, fromHall=false) {
  const snapshot = edit ? undefined : m.book?.[index];
  const image = snapshot ? snapshot.image : s.images?.[index];
  const recipe = snapshot?.recipe ?? s.recipes[index];
  const ingredients = recipe
    ? recipe[1].split("、").map(
        (name) =>
          (snapshot?.parts ?? s.perServing[index])?.find((x) => x.name === name) ?? {
            name,
            amount: 0,
            unit: s.units[0],
          },
      )
    : [];
  const spices = snapshot?.spices ?? s.seasonings[index] ?? [];
  const back=`<div class="modal-head"><strong>${edit?(recipe?"编辑菜谱":"新建家庭菜谱"):"菜谱详情"}</strong>${closeModal}</div>`;
  const notes=m.orders.filter(o=>o.dish===index&&o.note.trim());
  const remarks=fromHall&&notes.length?`<section class="dish-remarks"><h3>点菜备注</h3>${notes.map(o=>`<div><strong>${esc(o.who)}</strong><p>${esc(o.note)}</p></div>`).join("")}</section>`:"";
  const section = (title: string, list: IngredientAmount[]) =>
    `<h3>${title} · 1 人份</h3>${list.map((x) => `<div class="detail-part"><span>${esc(x.name)}</span><b>${x.amount ? x.amount + " " + esc(x.unit) : "适量"}</b></div>`).join("") || "<small>未填写</small>"}`;
  if (recipe && !edit)
    return `<div class="box recipe-content recipe-detail">${back}
    <div class="dish-thumb">${image ? `<img class="dish-image" src="${esc(image)}" alt="">` : dishArt(recipe[2], recipe[3])}</div>
    ${fromHall?"":btn("favorite:" + index, s.favorites?.[who]?.includes(index) ? "★ 已收藏" : "☆ 收藏", "link fav-link")}
    ${snapshot&&!fromHall ? "<small>本餐使用确认时的菜谱，编辑仅修改总菜谱</small>" : ""}
    <h2>${esc(recipe[0])}</h2><small>${esc(recipe[3])} · ${recipe[4] === "shared" ? "共享菜" : "个人份"}</small>
    ${remarks}${section("食材", ingredients)}${section("调味料", spices)}
    <h3>做法与注意事项</h3><p>${esc((snapshot?.note ?? s.notes[index]) || "暂无备注")}</p>
    ${fromHall?"":`<button type="button" data-edit="${index}" class="primary">编辑菜谱</button>`}</div>`;
  const editor = (kind: string, list: IngredientAmount[]) => `<h3>${kind} · 1 人份</h3>
    <div data-parts="${kind}">${list.map((x) => ingredientRow(s.units, kind, x)).join("")}</div>
    <button class="link" type="button" data-add="${kind}">＋ 添加${kind}</button>`;
  return `<div class="box recipe-content">${back}
    <form id="recipeForm" data-index="${index}">
      <label class="field">菜品照片<input type="file" accept="image/*" name="image"></label>
      ${image ? `<label class="line"><input type="checkbox" name="clearImage">移除原照片</label>` : ""}
      <label class="field">菜名<input name="name" required maxlength="40" value="${esc(recipe?.[0] ?? "")}" placeholder="例如：白米饭"></label>
      <div class="field-row"><label class="field">菜品分类<select name="category">${s.categories.map((x) => `<option ${recipe?.[3] === x ? "selected" : ""}>${esc(x)}</option>`).join("")}</select></label>
      <label class="field">备餐方式<select name="mode"><option value="shared">共享菜</option><option value="individual" ${recipe?.[4] === "individual" ? "selected" : ""}>个人份</option></select></label></div>
      ${editor("食材", ingredients)}${editor("调味料", spices)}
      <small>用量留空表示适量。调味料仅用于做法参考。</small>
      <label class="field">备注<textarea name="notes" rows="4" maxlength="5000" placeholder="记录做法、火候和注意事项">${esc(s.notes[index] ?? "")}</textarea></label>
      <button class="primary">${recipe ? "保存修改" : "保存到总菜谱"}</button>
    </form></div>`;
}
export function view(v: VM) {
  const { s, who, k, m, page, scenario } = v;
  const recipes = mealRecipes(s, m);
  const dishes = recipes.map((recipe) => recipe.map(esc));
  const individual = (i: number) => recipes[i][4] === "individual";
  const total = (meal: Meal, i: number) =>
    meal.orders.filter((o) => o.dish === i).reduce((n, o) => n + (o.portions ?? 1), 0);
  const role = s.roles[who];
  const [date, slot] = k.split(" ");
  const mealSlots = s.mealTypes;
  const today = dateKey(new Date());
  const tomorrow = new Date();
  tomorrow.setDate(tomorrow.getDate() + 1);
  const dayLabel = date === today ? "今天" : date === dateKey(tomorrow) ? "明天" : date;
  const period = `<div class="period">
    <details class="date-pick"><summary>${icon("calendar")}<span>${dayLabel}</span></summary>
      <label class="field"><span>预约日期</span><input type="date" id="date" value="${date}"></label>
    </details>
    <select aria-label="用餐类型" id="activeSlot" class="slot-select">${[...new Set([...mealSlots, slot])].map((x) => `<option ${x === slot ? "selected" : ""}>${esc(x)}</option>`).join("")}</select>
  </div>`;
  const pageHead = (h: string, sub = "") =>
    `<header class="page-head"><h2>${h}</h2>${sub ? `<p class="sub">${sub}</p>` : ""}</header>`;
  const time = (t: number) =>
    new Date(t).toLocaleTimeString("zh-CN", { hour: "2-digit", minute: "2-digit", hour12: false });
  const attendance = (key: string, meal: Meal) => {
    const { count, summary } = attendanceSummary(meal);
    const selected = attendanceOptions.indexOf(meal.attendance[who] ?? "在家吃");
    const stack = people
      .filter((p) => p !== who && (meal.attendance[p] ?? "在家吃") === "在家吃")
      .concat(who);
    return `<div data-meal="${esc(key)}" class="rsvp u059 ${selected === 0 ? "is-yes" : ""}" style="--selection:${selected}">
      <header><strong aria-live="polite">就餐登记 · <b>${count}</b> 人在家吃</strong>
      ${meal.endedAt ? "" : `<span class="u059-stack" aria-hidden="true">${stack.map((p) => `<span class="u059-av ${who === p ? "me" : ""}">${esc(p.slice(-1))}</span>`).join("")}</span>`}</header>
      <small>${esc(summary)}</small>
      ${meal.endedAt ? "" : `<div>${attendanceOptions.map((option, i) => `<button type="button" data-act="attend:${i}:${esc(key)}" aria-pressed="${i === selected}" class="${i === selected ? "chosen" : ""}">${option}</button>`).join("")}</div>`}</div>`;
  };
  const history = () =>
    `<details class="box fold past-meals"><summary>历史菜单</summary><div class="fold-body">${
      Object.keys(s.meals)
        .filter((day) => s.meals[day].endedAt)
        .sort((a, b) => s.meals[b].endedAt! - s.meals[a].endedAt!)
        .map((day) => {
          const past = s.meals[day];
          const dishName = (i: number) =>
            esc(past.archivedNames?.[i] ?? past.book?.[i]?.recipe[0] ?? s.recipes[i][0]);
          return `<section class="record"><h3>${esc(day)}</h3>${ideaCard(past)}<small>${past.startedAt ? time(past.startedAt) + " — " + time(past.endedAt!) : ""} · ${esc(past.endReason ?? "已结束")} · ${esc(past.servedBy ?? "")} 开饭</small>
    <p>${past.menu.map((i) => dishName(i) + " · " + past.orders.filter((o) => o.dish === i).length + " 票" + ((past.book?.[i]?.recipe ?? s.recipes[i])[4] === "individual" ? " · " + total(past, i) + " 份" : "")).join("、")}</p>
    ${attendance(day, past)}<small>${past.orders.map((o) => esc(o.who) + " · " + dishName(o.dish) + (o.note ? " " + esc(o.note) : "")).join("；")}</small>
    <p>已购记录 · ${
      esc(
        past.checked
          .map((name) => {
            const entry = past.purchases?.["/" + name];
            return entry?.who ? name + "（" + entry.who + " · " + entry.status + "）" : name;
          })
          .join("、"),
      ) || "暂无勾选"
    }</p><div class="photos">${past.photos.map((photo) => `<img src="${photo}" alt="采购实拍">`).join("")}</div>
    <details class="history-info"><summary>当餐菜谱与做法</summary>${past.menu
      .map((i) => {
        const info = past.book?.[i];
        return `<p><strong>${dishName(i)}</strong> · ${esc(info?.recipe[1] ?? "")}<br>${esc([...(info?.parts ?? []), ...(info?.spices ?? [])].map((x) => x.name + " " + (x.amount ? x.amount + x.unit : "适量")).join("、"))}<br>${esc(info?.note ?? "")}</p>`;
      })
      .join("")}</details>
    ${role.includes("掌勺") && past.endReason?.endsWith("手动结束") ? btn("reopen:" + day, "恢复用餐", "link") : ""}
    ${past.menu.length ? btn("again:" + day, "再次点菜", "link") : ""} ${past.menu.length && role.includes("掌勺") ? btn("repeat:" + day, "复制到 " + nextMeal(s) + " 推荐", "link") : ""}</section>`;
        })
        .join("") || "暂无已结束的餐次"
    }</div></details>`;
  if (page === "home") {
    const current = currentMeal(s);
    const next = nextMeal(s);
    const keys = [
      ...new Set([
        current,
        next,
        ...Object.keys(s.meals)
          .filter((day) => !s.meals[day].endedAt)
          .sort(),
      ]),
    ];
    const report = (key: string) => {
      const meal = s.meals[key] ?? emptyMeal();
      const dishes = mealRecipes(s, meal).map((r) => r.map(esc));
      const individual = (i: number) => (meal.book?.[i]?.recipe ?? s.recipes[i])[4] === "individual";
      const voters = new Set(meal.orders.map((o) => o.who));
      const ids = [...new Set([...meal.menu, ...meal.orders.map((o) => o.dish)])];
      const [day, slot] = key.split(" ");
      const when = day === today ? "今天" : day === dateKey(tomorrow) ? "明天" : day;
      const status = meal.servedBy ? "已开饭" : meal.version ? "菜单已确认" : "开放点餐";
      const rows = ids
        .map((i) => {
          const votes = meal.orders.filter((o) => o.dish === i);
          const source = meal.book?.[i];
          const image = source ? source.image : s.images?.[i];
          const label =
            meal.version && !meal.menu.includes(i)
              ? meal.pending.includes(i)
                ? "待确认追加"
                : "未采纳"
              : "";
          const names = votes
            .map(
              (o) =>
                esc(o.who) +
                (individual(i) ? " " + (o.portions ?? 1) + " 份" : "") +
                (o.note ? "（" + esc(o.note) + "）" : ""),
            )
            .join("、");
          return `<button type="button" class="reportdish" data-detail="${i}" data-day="${esc(key)}" aria-label="查看${dishes[i][0]}菜谱及点菜备注">
          <span class="dish-thumb sm">${image ? `<img class="dish-image" src="${esc(image)}" alt="">` : dishArt(dishes[i][2], dishes[i][3])}</span>
          <div class="rd-main">
            <div class="rd-head"><strong>${dishes[i][0]}</strong>${label ? `<small class="dish-decision">${label}</small>` : ""}
            ${votes.length ? `<b class="vote-n">${votes.length} 票</b>` : ""}</div>
            <small class="rd-who">${individual(i) && votes.length ? `<span>按份 · 共 ${total(meal, i)} 份</span> · ` : ""}${names || "大厨安排"}</small>
          </div>
        </button>`;
        })
        .join("");
      return `<section class="box report${key === current ? " current" : ""}">
        <header class="meal-head">
          <h2>${esc(when)} · ${esc(slot)}</h2>
          <span class="status${meal.servedBy ? " served" : meal.version ? " confirmed" : ""}">${status}</span>
        </header>
        ${attendance(key, meal)}
        ${ideaCard(meal)}<div class="table-menu" ${!ids.length&&meal.idea?"hidden":""}>
          <div class="table-summary"><strong>${meal.version ? "本餐菜单" : "家人已点"}</strong><small>${voters.size} 人点菜 · ${meal.version ? meal.menu.length : ids.length} 道${meal.version && meal.pending.length ? " · " + meal.pending.length + " 道待确认" : ""}</small></div>
          <div class="report-list">${rows || '<small class="none">还没有人点菜</small>'}</div>
        </div>
        ${meal.servedBy ? btn("end:" + key, "结束用餐", "link") : ""}
      </section>`;
    };
    const taskRow = (t: State["tasks"][number]) =>
      btn(
        "task:" + t.id,
        `<span class="tile${t.done ? " on" : ""}">${icon("leaf")}</span><span class="row-txt"><strong>${esc(t.title)}</strong><small>${esc(t.who)} 发布 · ${t.done ? "已完成" : "待办"}</small></span><i class="check${t.done ? " on" : ""}">${t.done ? icon("check") : ""}</i>`,
        "row" + (t.done ? " done" : ""),
      );
    return `<div class="section"><h2>家庭餐桌</h2></div>${report(current)}${keys
      .slice(1)
      .map(
        (day) =>
          `<details class="other-meal" data-day="${esc(day)}"><summary>${esc(day)} · ${s.meals[day] ? phase(s.meals[day]) : "可预订"}</summary>${report(day)}${s.meals[day]?.servedBy ? "" : btn("reserve:" + day, "为这餐点菜", "link")}</details>`,
      )
      .join(
        "",
      )}<div class="section"><h2>任务大厅</h2>${btn("new", "＋ 发布任务", "link")}</div>${s.tasks.map(taskRow).join("")}<div class="model"><span class="model-art">${modelArt()}</span><span class="model-txt"><strong>家庭 3D 模型</strong><small>空间预览 · 待开放</small></span><span class="model-tag">3D</span></div>`;
  }
  const duty: Duty = page === "chef" ? "掌勺" : "采购";
  const worker = role.includes(duty);
  const busy = busyToday(s, who, duty);
  const dutyLabel = duty === "掌勺" ? "大厨" : "采购员";
  const memberCard = (person: string, front: string) => {
    const duties = s.roles[person];
    const status =
      duties.map((d) => d + " · " + (busyToday(s, person, d as Duty) ? "忙碌" : "空闲")).join("　") ||
      "家庭成员";
    const picks = m.orders.filter((o) => o.who === person).map((o) => dishes[o.dish][0]);
    return `<div class="card-depth"><div class="u052-card" role="button" tabindex="0" aria-pressed="false">
      <div class="u052-front u052-f">${front}<span class="flip-hint">↻ 翻面</span></div>
      <div class="u052-back u052-f" aria-hidden="true"><strong>${esc(person)} · 今日分工</strong>
      <span>${esc(status)}</span><small>${esc(k)} · ${esc(m.attendance[person] ?? "在家吃")}</small>
      <small>${picks.length ? `已点 ${picks.length+(m.idea?1:0)} 道 · ${esc(picks.slice(0, 2).join("、"))}${picks.length > 2 ? "…" : ""}` : "暂未点菜"}</small></div>
    </div></div>`;
  };
  const roster = () => {
    const team = people.filter((p) => s.roles[p].includes(duty));
    return (
      pageHead("家庭" + dutyLabel, today + " · 今日工作状态") +
      (team
        .map((person) => {
          const working = busyToday(s, person, duty);
          const avatar = ["🧑🏻", "👩🏻‍🍳", "🧑🏻‍🦱"][people.indexOf(person)];
          return memberCard(
            person,
            `<section class="staff-card ${duty === "采购" ? "buyer-card" : ""}">
          <div class="staff-top">${icon(duty === "掌勺" ? "chef" : "basket")} ${dutyLabel}<span class="duty-pill ${working ? "busy" : ""}">● ${working ? "忙碌" : "空闲"}</span></div>
          <div class="staff-info"><span class="portrait" role="img" aria-label="${esc(person)}头像">${avatar}</span>
          <div><h3>${esc(person)}</h3><small>家庭分工 · ${s.roles[person].join("、")}</small></div></div>
        </section>`,
          );
        })
        .join("") || `<p class="box">还没有成员担任${dutyLabel}</p>`)
    );
  };
  if (page === "chef" && !worker) return roster();
  if (page === "buy" && !worker && m.endedAt) return roster() + btn("buy", "查看当前采购清单", "link");
  if (["chef", "buy", "order"].includes(page) && m.endedAt)
    return pageHead("本餐已结束", k) + period + history();
  if (page === "order") {
    if (m.servedBy)
      return (
        period +
        pageHead("本餐已开饭", "可预订下一餐，掌勺成员可在厨房追加菜品。") +
        btn("order", "预订 " + nextMeal(s), "primary")
      );
    const ids = dishes.map((_, i) => i);
    const recommended = m.available.filter((i) => dishes[i]);
    const others = ids.filter((i) => !recommended.includes(i));
    const card = (i: number) => {
      const votes = m.orders.filter((o) => o.dish === i);
      const mine = votes.find((o) => o.who === who);
      const [name, ingredients, emoji] = dishes[i];
      const image = m.book?.[i] ? m.book[i].image : s.images?.[i];
      const warning = preferences(s, who, i, m);
      return `<div class="vote" data-recipe="${i}">
        <div class="shop-choice">
          <button type="button" class="dish-thumb" data-detail="${i}" aria-label="查看${name}详情">${image ? `<img class="dish-image" src="${esc(image)}" alt="">` : dishArt(emoji, recipes[i][3])}</button>
          <strong>${name}</strong>
          <small>${votes.length} 人想吃</small>
          <input type="checkbox" name="dish" aria-label="${name}" value="${i}" ${mine && !individual(i) ? "checked disabled" : ""}>
        </div>
        <small class="shop-ingredients">${ingredients}</small>${warning.length ? `<small class="alert-text">忌口 · ${esc(warning.join("、"))}</small>` : ""}
        ${individual(i) ? `<label class="qty">份数<input aria-label="${name}份数" name="qty-${i}" type="number" min="0.5" step="0.5" value="${mine?.portions ?? 1}" data-initial="${mine?.portions ?? 1}" required></label>` : ""}
        ${mine ? btn("withdraw:" + i, "已点 · 撤票", "link") : ""}
      </div>`;
    };
    const group = (name: string, list: number[]) =>
      list.length
        ? `<section class="dish-group"><h3>${name}</h3><div class="shop-grid">${list.map(card).join("")}</div></section>`
        : "";
    const family = [...new Set(m.orders.map((o) => o.dish))]
      .map((i) => {
        const votes = m.orders.filter((o) => o.dish === i);
        return `<div class="cart-row"><strong>${dishes[i][0]} · ${votes.length} 票</strong><small>${votes.map((o) => esc(o.who) + (individual(i) ? " " + (o.portions ?? 1) + " 份" : "") + (o.note ? "（" + esc(o.note) + "）" : "")).join("、")}</small></div>`;
      })
      .join("");
    const isChef = role.includes("掌勺");
    const mine = m.orders.filter((o) => o.who === who).map((o) => o.dish);
    const chefList = isChef
      ? `<h3>本餐厨师推荐</h3>${recommended.map((i) => `<div class="cart-row"><strong>${esc(dishes[i][0])}</strong>${btn("unrecommend:" + i, "取消推荐", "link")}</div>`).join("") || "<small>选好菜后，点击下方「厨师推荐」</small>"}
      ${mine
        .filter((i) => !recommended.includes(i))
        .map(
          (i) =>
            `<div class="cart-row"><strong>${esc(dishes[i][0])} · 我已点</strong>${btn("recommend:" + i, "推荐", "link")}</div>`,
        )
        .join("")}`
      : "";
    return `<div class="shop">
      <div class="shop-top"><label class="field search-field"><span class="search-wrap">${icon("search")}<input aria-label="搜索菜谱" id="recipeSearch" type="search" placeholder="搜菜名或食材"></span></label>${period}</div>
      <form id="orderForm" novalidate>
        <div class="shop-body">
          <div class="rail" aria-label="菜品分类">
            <button type="button" data-category="" aria-pressed="true">全部</button>
            ${s.categories.map((c) => `<button type="button" data-category="${esc(c)}" aria-pressed="false">${esc(c)}</button>`).join("")}
            ${[
              ["@fav", "收藏"],
              ["@recent", "最近吃过"],
              ["@hot", "热门"],
            ]
              .map(
                ([id, label]) =>
                  `<button type="button" data-category="${id}" aria-pressed="false">${label}</button>`,
              )
              .join("")}
            <button type="button" id="addRecipe" aria-label="＋ 新建家庭菜谱">＋ 新菜</button>
          </div>
          <div class="catalog">
            ${m.version&&!m.idea?"":`<button type="button" id="mealIdea" ${m.version||(m.idea&&m.idea.who!==who&&!isChef)?"disabled":""}>
              <span>${m.idea?"随心菜":"一句话点餐"}</span><small>${m.idea?esc(m.idea.text):"没有菜谱也能点"}</small>
            </button>`}
            ${group("本餐厨师推荐", recommended)}
            ${group(recommended.length ? "更多菜谱" : "全部菜谱", others)}
            <p id="noRecipes" hidden role="status">没有匹配菜品，试试其他分类或关键词。</p>
          </div>
        </div>
        <div id="sheet" hidden>
          <button type="button" id="cartMask" aria-label="关闭我点的菜"></button>
          <div class="cart-body"><h3>我的待提交</h3><div id="drafts"></div>
            <label class="field"><span>口味备注</span><input name="note" maxlength="500" placeholder="例如：少盐"></label>
            ${chefList}<h3>家人已点</h3>${family || "<small>这顿还没人点菜</small>"}
          </div>
        </div>
        <div class="checkout"><button type="button" id="cartToggle" aria-controls="sheet" aria-expanded="false">${icon("basket")}<span>我点的菜 <b id="cartCount">0</b><small>家人已点 ${new Set(m.orders.map((o) => o.dish)).size} 道</small></span></button>
          <div class="order-actions">${isChef ? `<button id="recommend" type="button" data-act="recommend">厨师推荐</button>` : ""}<button class="primary" type="submit">提交点菜</button></div>
        </div>
      </form>

    </div>`;
  }
  function mealWorkspace(title: string, content: string, actions = "") {
    const current = currentMeal(s);
    const otherKeys = [...new Set([current, nextMeal(s), ...Object.keys(s.meals).sort()])].filter(
      (day) => day !== k && !s.meals[day]?.endedAt,
    );
    return `<div class="meal-work">
      <header class="work-heading">
        <div class="work-period"><h2>${icon(page === "chef" ? "chef" : "basket")}${title}</h2>${period}</div>
        ${
          worker
            ? `<div class="duty-control"><span>${icon("member")}今日状态</span><div role="group" aria-label="今日工作状态">
          ${["空闲", "忙碌"].map((label, i) => `<button type="button" data-act="duty:${i}" aria-pressed="${busy === Boolean(i)}">${label}</button>`).join("")}
        </div></div>`
            : ""
        }
      </header>
      <div class="work-scroll">
        ${
          otherKeys.length
            ? `<details class="box fold meal-switch"><summary>其他餐次 · ${otherKeys.length}</summary>
          <div class="fold-body">${otherKeys.map((day) => btn("switch:" + day, esc(day) + " · " + (day === current ? "当前餐次" : phase(s.meals[day] ?? emptyMeal())), "meal-option")).join("")}
          </div>
        </details>`
            : ""
        }
        ${content}
      </div>
      ${actions ? `<div class="work-actions">${actions}</div>` : ""}
    </div>`;
  }
  if (page === "chef") {
    const picks = [
      ...new Set([...m.menu, ...m.pending, ...(!m.version ? m.orders.map((o) => o.dish) : [])]),
    ];
    const isChef = role.includes("掌勺");
    const union = m.version
      ? [...new Set([...m.menu, ...m.pending])]
      : [...new Set(m.orders.map((o) => o.dish))];
    const locked = m.version > 0 && !m.pending.length && !m.servedBy;
    const confirmButton = `<button type="${locked ? "button" : "submit"}" ${locked ? 'data-act="unconfirm"' : ""} form="chefForm" class="primary">${m.servedBy ? "追加菜品" : locked ? "取消确认" : m.version ? "更新菜单" : "确认菜单"}</button>`;
    let actions = confirmButton;
    if (m.servedBy) {
      actions +=
        btn("end:" + k, "结束用餐", "primary amber") + btn("cancelServe", "取消开饭", "primary reverse");
    } else if (m.version) {
      actions += btn("serve", "开饭 · 通知全家", "primary amber");
    }
    return mealWorkspace(
      "掌勺看板",
      ideaCard(m)+(m.version && m.pending.length
        ? `<p class="box alert-text">有 ${m.pending.length} 道追加菜品待确认，开饭前请核对。</p>`
        : "") +
        `<form class="box chef-form" id="chefForm"><div class="card-head"><h3 class="menu-state">最终菜单 ${m.version ? "· 第 " + m.version + " 版" : ""}</h3><span class="menu-badge">${picks.length+(m.idea?1:0)} 道</span></div><div class="check-list">${dishes.map(([n], i) => `<label class="line"><input type="checkbox" name="dish" value="${i}" ${picks.includes(i) ? "checked" : ""} ${isChef && !(m.servedBy && m.menu.includes(i)) ? "" : "disabled"}><span>${n}</span></label>`).join("")}</div>${isChef || m.version ? "" : `<p class="wait-text">等待掌勺成员确认</p>`}</form>` +
        `<section class="box"><div class="card-head"><h3>备餐统计</h3><span class="menu-badge">${union.length} 道</span></div><div class="stats">${union.map((i) => `<div class="stat-row"><span class="dish-thumb sm">${dishArt(dishes[i][2], s.recipes[i][3])}</span><p>${dishes[i][0]} · ${individual(i) ? total(m, i) + " 份" : m.orders.filter((o) => o.dish === i).length + " 人想吃（共享）"}</p></div>`).join("") || `<p class="none">还没有统计</p>`}</div><h3 class="sub-head">家人的点菜</h3><div class="order-notes">${
          [...new Set(m.orders.map((o) => o.who))]
            .map(
              (person) =>
                `<div class="order-note"><span class="avatar">${esc(person.slice(-1))}</span><div><strong>${esc(person)}</strong>${m.orders
                  .filter((o) => o.who === person)
                  .map(
                    (o) =>
                      `<small>${dishes[o.dish][0]}${m.version && !union.includes(o.dish) ? " · 未采纳" : ""}${individual(o.dish) ? " · " + (o.portions ?? 1) + " 份" : ""}${o.note ? " · " + esc(o.note) : ""}</small>`,
                  )
                  .join("")}</div></div>`,
            )
            .join("") || `<p class="none">这顿还没有人点菜</p>`
        }</div></section>` +
        (m.version ? btn("buySelected", "查看采购清单 →", "link") : "") +
        history(),
      actions,
    );
  }
  if (page === "buy") {
    const items = shopping(m, s.recipes);
    const tags = (
      kind: string,
      id: string,
      name: string,
      status: string,
      person: string,
      detail = "",
    ) => {
      if (status === "已有库存") status = "家里有";
      const caption =
        status === "已买"
          ? person
            ? person + " 已买"
            : "已买 · 未记录购买人"
          : status && status !== "待买"
            ? (person ? person + " 标记" : "") + (!stockTags.some((t) => t === status) ? status : "")
            : "";
      return `<div class="purchase-meta">
        <div class="stock-tags" role="group" aria-label="${esc(name)}采购状态">${stockTags.map((tag) => `<button type="button" class="stock-tag" data-act="stock:${kind}:${tag}:${esc(id)}" aria-pressed="${status === tag}">${tag}</button>`).join("")}</div>
        ${caption || detail ? `<small class="buyer-name">${esc([caption, detail].filter(Boolean).join(" · "))}</small>` : ""}
      </div>`;
    };
    const required = items.filter((item) => item.stage === "已确认");
    const pending = items.filter((item) => item.stage !== "已确认");
    const amount = (item: (typeof items)[number]) => {
      const confirmed = item.sources.filter((i) => m.menu.includes(i));
      const extra = item.sources.filter((i) => !m.menu.includes(i));
      const main = quantities(s, m, item.name, confirmed.length ? confirmed : extra);
      const additional =
        confirmed.length && extra.length ? " · 待确认另需 " + quantities(s, m, item.name, extra) : "";
      return esc(main + additional);
    };
    const rows = (list: typeof items) =>
      list
        .map((item) => {
          const purchase = m.purchases?.["/" + item.name];
          return `<div class="purchase-entry">
      <label class="line stock-line">
        <input type="checkbox" data-item="${esc(item.name)}" ${m.checked.includes(item.name) ? "checked" : ""}>
        <span class="stock-name"><span class="u014-t">${esc(item.name)} <b class="amount-total">${amount(item)}</b></span><small>${item.sources.map((i) => dishes[i][0]).join("、") || "原采购记录"}</small></span>
      </label>
      ${purchase?.review ? `<small class="alert-text">需复核 · 原需求 ${esc(purchase.demand)}，请核对已购数量</small>` : ""}
      ${tags("item", item.name, item.name, purchase?.review ? "" : (purchase?.status ?? ""), purchase?.who ?? "", purchase?.review && purchase.who ? "原记录：" + purchase.who + " · " + purchase.status : purchase?.detail)}
      </div>`;
        })
        .join("");
    const group = (list: typeof items, kind: string, label: string) =>
      list.length
        ? `
      <section class="box shopping-group ${kind}">
        <div class="card-head"><h3>${label}</h3><span class="shop-count">${list.filter((item) => !m.checked.includes(item.name)).length} / ${list.length} 项未买</span></div>
        <div class="check-list buy-list">${rows(list)}</div>
      </section>`
        : "";
    const supplies = `<section class="box supply-card">
      <div class="card-head"><h3>自定义采购</h3><small>跨餐次 · ${s.supplies.filter((o) => !o.archive && !o.buyer && !o.inStockBy).length} 项待买</small></div>
      ${s.supplies
        .filter((o) => !o.archive)
        .map(
          (o) => `<div class="purchase-entry"><label class="line stock-line">
        <input type="checkbox" data-supply="${o.id}" ${o.buyer || o.inStockBy ? "checked" : ""}>
        <span class="stock-name"><span class="u014-t">${esc(o.name)} <b>${o.amount} ${esc(o.unit)}</b></span>
        <small>${esc(o.requester)} 添加${o.note ? " · " + esc(o.note) : ""}</small></span>
      </label>
      ${tags("order", o.id, o.name, o.buyer ? "已买" : o.inStockBy ? "家里有" : o.missingBy ? "缺货" : "", o.buyer ?? o.inStockBy ?? o.missingBy ?? "")}
      <div class="supply-tools">${o.expires ? "截止 " + esc(o.expires) : ""}
      ${!o.buyer && !o.inStockBy && o.requester === who ? btn("editSupply:" + o.id, "编辑", "link") + btn("cancelSupply:" + o.id, "取消订单", "link") : ""}
      ${o.buyer || o.inStockBy ? btn("archiveSupply:" + o.id, "归档", "link") : ""}</div></div>`,
        )
        .join("")}
      ${
        s.supplies.some((o) => o.archive)
          ? `<details class="history-info"><summary>历史订单</summary>${s.supplies
              .filter((o) => o.archive)
              .map(
                (o) =>
                  `<p>${esc(o.name)} · ${o.amount} ${esc(o.unit)} · ${o.archive}${o.buyer ? " · " + esc(o.buyer) + " 已买" : o.inStockBy ? " · " + esc(o.inStockBy) + " 标记家里有" : ""} · ${esc(o.requester)} 添加 ${esc(o.note)} ${o.archive !== "已过期" && (o.requester === who || o.buyer || o.inStockBy) ? btn("restoreSupply:" + o.id, o.buyer || o.inStockBy ? "取消归档" : "恢复订单", "link") : ""}</p>`,
              )
              .join("")}</details>`
          : ""
      }
    </section>`;
    const addOrder = btn("openSupply", "＋ 添加订单", "primary supply-trigger");
    const editor = `<div id="supplyEditor" hidden><div class="box supply-card">
        <div class="card-head"><h3>添加采购订单</h3>${btn("closeSupply", "取消", "link")}</div>
        <form id="supplyForm"><input type="hidden" name="editId">
          <label class="field">截止日期（可选）<input type="date" name="expires" min="${today}"></label>
          <label class="field">物品名称<input name="item" required maxlength="60" placeholder="例如：生抽"></label>
          <div class="supply-amount"><label class="field">数量<input type="number" min="0.001" step="0.001" name="amount" value="1" required></label>
          <label class="field">单位<input name="unit" list="supplyUnits" maxlength="16" required placeholder="瓶、袋、盒…"></label></div>
          <datalist id="supplyUnits">${[...new Set(["瓶", "袋", "盒", "个", ...s.units])].map((u) => `<option value="${esc(u)}"></option>`).join("")}</datalist>
          <label class="field">备注（可选）<input name="note" maxlength="180" placeholder="品牌、规格或其他要求"></label>
          <button class="primary">提交采购订单</button>
        </form>
      </div></div>`;
    const list =
      group(required, "required", "已确认 · 待买") +
      group(pending, "pending", "待确认 · 先别买") +
      (!items.length ? '<p class="box none">本餐暂无采购项</p>' : "");
    const contacts = worker
      ? ""
      : `<details class="box fold purchase-team"><summary>今日采购员</summary><div class="fold-body">${roster()}</div></details>`;
    const combined = Array.from(groupedItems(s)).filter(([, rows]) => rows.length > 1);
    const completed = Array.from(completedBatches(s));
    const batch =
      combined.length || completed.length
        ? `<details class="box fold bulk"><summary>跨餐合并采购 · ${combined.length} 项待买</summary><div class="fold-body"><small>仅汇总已确认且尚未备齐的食材。</small>${combined.map(([name, rows]) => `<p><strong>${esc(name)} · ${esc(combinedAmount(rows))}</strong><br>${rows.map((r) => esc(r.day + " · " + r.amount)).join("<br>")}<br>${btn("bulk:" + esc(name), "这些餐次都已买齐", "link")}</p>`).join("")}${completed.map(([id, b]) => `<p>${esc(b.name)} · ${b.days.length} 餐已买齐<br>${b.days.map(esc).join("、")}<br>${btn("unbatch:" + id, "取消合并勾选", "link")}</p>`).join("")}</div></details>`
        : "";
    return mealWorkspace(
      "采购清单",
      contacts +
        batch +
        supplies +
        list +
        `<section class="box photo-card">
        <div class="card-head"><h3>采购实拍</h3>${m.photos.length ? `<span class="shop-count num">${m.photos.length} 张</span>` : ""}</div>
        <div class="photos">${m.photos.map((p, i) => `<img src="${p}" alt="采购记录 ${i + 1}">`).join("")}</div>
        ${!m.photos.length ? `<p class="photo-empty">${icon("camera")}<span>暂无采购照片</span></p>` : ""}
        ${scenario === "photo" ? '<p class="error">照片读取失败，请重新选择图片。</p>' : ""}
      </section>`,
      addOrder +
        `<label class="primary record-photo">${icon("camera")} 拍照记录<input id="photo" type="file" class="sr-only" accept="image/*"></label>` +
        editor,
    );
  }
  if (page === "member" || page === "settings") {
    const tabs = `<div class="profile-tabs">${btn("member", "成员资料", page === "member" ? "active" : "")}${btn("settings", "设置", page === "settings" ? "active" : "")}</div>`;
    if (page === "member") {
      const roleChips = role.length
        ? role.map((r) => `<span class="role-chip">${esc(r)}</span>`).join("")
        : `<span class="role-chip ghost">家庭成员</span>`;
      return (
        pageHead(who + "的成员资料", "当前分工：" + (role.join("、") || "家庭成员")) +
        tabs +
        memberCard(
          who,
          `<section class="box profile-card"><span class="avatar xl">${esc(who.slice(-1))}</span><div class="profile-txt"><h3>${esc(who)}</h3><div class="role-chips">${roleChips}</div></div></section>`,
        ) +
        history() +
        `<div class="box feature-card"><span class="tile mint">${icon("home")}</span><span class="feature-txt"><strong>家庭空间</strong><small>家庭卫生 · 仓库 · 成员通讯 · 摄像头</small></span><span class="soon-tag">待开放</span></div>`
      );
    }
    const clock = (n?: number) =>
      n === undefined
        ? ""
        : String(Math.floor(n / 60)).padStart(2, "0") + ":" + String(n % 60).padStart(2, "0");
    const windows = s.mealTypes
      .map((name, i) =>
        dailySlots.includes(name)
          ? ""
          : `<p>${esc(name)} · 自动预订时段（留空手选）</p>
      <div class="field-row"><label class="field">起始<input type="time" name="from${i}" value="${clock(s.windows?.[name]?.[0])}"></label>
      <label class="field">结束<input type="time" name="to${i}" value="${clock(s.windows?.[name]?.[1])}"></label></div>`,
      )
      .join("");
    const manage = (id: string, label: string, values: string[]) =>
      `<section class="box manage-card"><h3>${label}</h3><div class="tags">${values.map((v, i) => `<span>${esc(v)} ${(id === "units" ? unitInUse(s, v) : id === "mealTypes" ? dailySlots.includes(v) : s.recipes.some((r) => r[3] === v) || values.length === 1) ? "" : btn("remove:" + id + ":" + i, "移除", "link")}</span>`).join("")}</div><small class="hint">${id === "units" ? "内置单位和菜谱使用中的单位会保留。" : id === "mealTypes" ? "早午晚餐用于默认预订；其他类型可手选。移除后保留历史菜单。" : "已用于菜谱的分类会保留。"}</small><form id="${id}" class="manage-form"><label class="field"><span>新名称</span><input name="label" required maxlength="16" placeholder="${id === "units" ? "例如：个、袋（每次一项）" : id === "mealTypes" ? "例如：下午茶、夜宵（每次一项）" : "例如：凉菜"}"></label><button class="primary">添加${label}</button></form></section>`;
    return (
      pageHead("设置", "个人偏好与全家共用的厨房设置") +
      tabs +
      `<section class="box"><div class="card-head"><h3>我的分工</h3><span class="hint-inline">可多选</span></div><div class="check-list">${["掌勺", "采购"].map((x) => `<label class="line"><input type="checkbox" data-role="${x}" ${role.includes(x) ? "checked" : ""}><span>${x}</span></label>`).join("")}</div></section><section class="box"><h3>个人通知</h3><label class="field"><span>提醒预览</span><select id="pref">${["正常提醒", "安静提醒", "仅应用内查看"].map((x) => `<option ${s.prefs[who] === x ? "selected" : ""}>${x}</option>`).join("")}</select></label></section>` +
      `<form id="diet" class="box"><h3>我的饮食偏好</h3><label class="field">忌口与过敏原<input name="avoid" maxlength="160" placeholder="花生、虾、香菜" value="${esc(s.avoid?.[who]?.join("、") ?? "")}"></label><small>仅按菜名、食材和调味料文字提示，请自行核对。</small><button class="primary">保存忌口</button></form>` +
      manage("categories", "菜品分类", s.categories) +
      manage("units", "食材单位", s.units) +
      manage("mealTypes", "用餐类型", s.mealTypes) +
      `<form class="box" id="dining"><h3>用餐设置</h3><label class="line"><input name="auto" type="checkbox" ${s.dining.auto ? "checked" : ""}>到时自动结束用餐</label><label class="line"><input name="onNext" type="checkbox" ${s.dining.onNext ? "checked" : ""}>下一餐开饭时结束上一餐</label><p class="hint">从实际开饭时间计算，保存后适用于正在用餐的餐次。</p>${s.mealTypes.map((type, i) => `<label class="field">${esc(type)}（分钟）<input type="number" min="1" max="1440" required name="duration${i}" value="${s.dining.minutes[type] ?? 60}"></label>`).join("")}${windows}<button class="primary">保存用餐设置</button></form><form class="box hours-card" id="hours"><h3>家庭默认餐次</h3><p class="hint">到点自动切到下一餐，提前定好每天几点开饭。</p><div class="field-row"><label class="field"><span>切换为晚餐的小时</span><input type="number" min="1" max="22" name="first" value="${s.hours[0]}" required></label><label class="field"><span>切换为明早的小时</span><input type="number" min="2" max="23" name="second" value="${s.hours[1]}" required></label></div><button class="primary">保存时段</button></form>`
    );
  }
  if (page === "new")
    return (
      pageHead("发布家庭任务", "所有家庭成员都能看到并完成这项待办。") +
      `<form class="box task-form" id="taskForm"><label class="field"><span>任务名称</span><input name="title" required maxlength="60" placeholder="例如：给阳台的薄荷浇水"></label><button class="primary">发布任务</button></form>`
    );
  const msgs = s.messages.filter((n) => !n.recipients || n.recipients.includes(who));
  return (
    pageHead("家庭消息", s.prefs[who] || "正常提醒") +
    (msgs.some((n) => !n.readBy?.includes(who)) ? btn("readAll", "全部标为已读", "link") : "") +
    (msgs.length
      ? msgs
          .map((n) =>
            btn(
              "message:" + s.messages.indexOf(n),
              `<span class="tile mint">${icon("bell")}</span><span class="msg-txt"><strong>${n.readBy?.includes(who) ? "" : "● "}${esc(n.text)}</strong><small>${n.supply ? "查看自定义采购" : role.includes("采购") ? "查看菜单和采购项" : "查看本餐详情"}</small></span><span class="msg-go">${icon("arrow")}</span>`,
              "box msg",
            ),
          )
          .join("")
      : `<div class="box empty-card"><span class="empty-art">${icon("bell")}</span><p>确认菜单后，在这里查看本餐消息。</p></div>`)
  );
}
export function controls(who: string, width: number) {
  return `<aside><div class="sidebarhead"><span class="eyebrow">PREVIEW STUDIO</span><h2>演示控制台</h2><p class="hint">换成员、切宽度、预览边界场景。</p></div><label class="field"><span>当前成员</span><select id="who">${people.map((n) => `<option ${who === n ? "selected" : ""}>${esc(n)}</option>`).join("")}</select></label><label class="field"><span>画布宽度</span><select id="width">${[
    [360, "360 px · 小屏"],
    [390, "390 px · 基准"],
    [393, "393 px"],
    [402, "402 px"],
    [430, "430 px · 大屏"],
  ]
    .map(([n, t]) => `<option ${n === width ? "selected" : ""} value="${n}">${t}</option>`)
    .join(
      "",
    )}</select></label><label class="field"><span>场景预览</span><select id="scene"><option value="">选择一个场景</option><option value="chef">掌勺确认</option><option value="long">长备注与多人点菜</option><option value="failure">菜单确认失败与重试</option><option value="photo">采购照片失败</option><option value="empty">空餐次</option></select></label><div class="device-row"><span class="hint">适配设备</span><div class="device-chips"><span>390×844</span><span>393×852</span><span>402×874</span><span>430×932</span></div></div><div class="studioactions">${btn("replay", "↻　重播页面动画")}${btn("reset", "⟲　重置示例数据")}</div></aside>`;
}
