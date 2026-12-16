import {
  type Snapshot,
  type Purchase,
  freezeRecipes,
  mealRecipes,
  removeVotes,
  notify,
  team,
  diners,
  extraSlot,
} from "./workflow";
export const people = ["小林", "阿禾", "阿远"];
export const slots = ["早餐", "午餐", "晚餐"];
export const baseCategories = ["家常菜", "素菜", "汤羹", "主食", "其他"];
export type Recipe = [
  name: string,
  ingredients: string,
  icon: string,
  category: string,
  mode: "shared" | "individual",
];
const starterRecipes: Recipe[] = [
  ["番茄炒蛋", "番茄、鸡蛋", "🍅", "家常菜", "shared"],
  ["香菇青菜", "香菇、青菜", "🥬", "素菜", "shared"],
  ["青椒炒肉", "青椒、猪肉", "🫑", "家常菜", "shared"],
  ["山药排骨汤", "山药、排骨", "🍲", "汤羹", "shared"],
  ["南瓜小米粥", "南瓜、小米", "🎃", "主食", "individual"],
  ["葱花鸡蛋饼", "小葱、鸡蛋、面粉", "🥚", "主食", "individual"],
];
export interface Order {
  id: string;
  who: string;
  dish: number;
  note: string;
  portions?: number;
}
export interface Meal {
  idea?:{text:string;who:string};
  serving?: { previous: string[]; skipped: number[] };

  book?: Record<number, Snapshot>;
  purchases?: Record<string, Purchase>;
  servedBy?: string;
  startedAt?: number;
  endedAt?: number;
  endReason?: string;
  archivedNames?: Record<number, string>;
  attendance: Record<string, string>;
  available: number[];
  pending: number[];
  orders: Order[];
  menu: number[];
  version: number;
  reviewed: number;
  checked: string[];
  photos: string[];
}
export const baseUnits = ["g", "kg", "ml", "l"];
export interface IngredientAmount {
  name: string;
  amount: number;
  unit: string;
}
export type Duty = "掌勺" | "采购";
export interface SupplyOrder {
  id: string;
  name: string;
  amount: number;
  unit: string;
  note: string;
  requester: string;
  buyer?: string;
  inStockBy?: string;
  missingBy?: string;
  expires?: string;
  archive?: string;
}
export interface State {
  revision?: number;
  windows?: Record<string, [number, number]>;
  favorites?: Record<string, number[]>;
  avoid?: Record<string, string[]>;
  images?: Record<number, string>;
  dutyStatus: Record<string, { date: string; busy: boolean }>;
  supplies: SupplyOrder[];
  units: string[];
  seasonings: Record<number, IngredientAmount[]>;
  notes: Record<number, string>;
  perServing: Record<number, IngredientAmount[]>;
  dining: { auto: boolean; onNext: boolean; minutes: Record<string, number> };
  categories: string[];
  mealTypes: string[];
  recipes: Recipe[];
  meals: Record<string, Meal>;
  tasks: { id: string; title: string; who: string; done: boolean }[];
  roles: Record<string, string[]>;
  prefs: Record<string, string>;
  hours: number[];
  messages: {
    topic?: string;
    readBy?: string[];
    supply?: boolean;
    key: string;
    text: string;
    recipients?: string[];
  }[];
}
export const dateKey = (d: Date) =>
  [
    d.getFullYear(),
    String(d.getMonth() + 1).padStart(2, "0"),
    String(d.getDate()).padStart(2, "0"),
  ].join("-");
export function busyToday(s: State, person: string, duty: Duty) {
  const status = s.dutyStatus[person + ":" + duty];
  return status?.date === dateKey(new Date()) && status.busy;
}
export function addSupply(s: State, person: string, form: FormData) {
  const name = String(form.get("item")).trim();
  const amount = Number(form.get("amount"));
  const unit = String(form.get("unit")).trim();
  const note = String(form.get("note")).trim();
  if (!name || !unit || !Number.isFinite(amount) || amount <= 0) return "请填写物品、正数数量和单位";
  const expires = String(form.get("expires") || "");
  if (expires && expires < dateKey(new Date())) return "截止日期不能早于今天";
  const id = String(form.get("editId") || "");
  const prior = s.supplies.find((o) => o.id === id);
  if (id && (!prior || prior.archive || prior.buyer || prior.inStockBy || prior.requester !== person))
    return "该订单无法修改";
  if (
    s.supplies.some(
      (o) =>
        !o.archive &&
        o.id !== id &&
        !o.buyer &&
        !o.inStockBy &&
        o.name.toLowerCase() === name.toLowerCase(),
    )
  )
    return "已有同名待购物品，请核对清单";
  if (prior) Object.assign(prior, { name, amount, unit, note, expires });
  else
    s.supplies.unshift({
      id: crypto.randomUUID(),
      name,
      amount,
      unit,
      note,
      expires,
      requester: person,
    });
  const recipients = people.filter((p) => p !== person && s.roles[p].includes("采购"));
  if (recipients.length) {
    const topic = "supply/" + (prior ?? s.supplies[0]).id;
    s.messages = s.messages.filter((n) => n.topic !== topic);
    s.messages.unshift({
      key: "",
      topic,
      supply: true,
      recipients,
      text:
        person + (prior ? " 修改采购订单 · " : " 新增采购订单 · ") + name + " " + amount + " " + unit,
    });
  }
}
export function defaultMeal(hours: number[], now = new Date()) {
  const d = new Date(now);
  const h = d.getHours();
  const slot = h < hours[0] ? 1 : h < hours[1] ? 2 : 0;
  if (!slot) d.setDate(d.getDate() + 1);
  return dateKey(d) + " " + slots[slot];
}
export const emptyMeal = (): Meal => ({
  attendance: {},
  available: [],
  pending: [],
  orders: [],
  menu: [],
  version: 0,
  reviewed: 0,
  checked: [],
  photos: [],
});
export function seed(): State {
  const k = defaultMeal([12, 18]);
  const m = emptyMeal();
  m.available = [0, 1];
  m.orders = [{ id: "seed", who: "小林", dish: 0, note: "少盐，番茄可以多一点" }];
  return {
    dining: diningDefaults(),
    categories: [...baseCategories],
    mealTypes: [...slots],
    supplies: [],
    dutyStatus: {},
    seasonings: {},
    notes: {},
    units: [...baseUnits],
    perServing: {},
    recipes: structuredClone(starterRecipes),
    meals: { [k]: m },
    tasks: [{ id: "plant", title: "给阳台的薄荷浇水", who: "阿禾", done: false }],
    roles: { 小林: [], 阿禾: ["掌勺"], 阿远: ["掌勺", "采购"] },
    prefs: {},
    hours: [12, 18],
    messages: [],
  };
}
export const attendanceOptions = ["在家吃", "不在家吃", "待确定"];
const diningDefaults = () => ({ auto: true, onNext: true, minutes: { 早餐: 60, 午餐: 90, 晚餐: 120 } });
export function phase(m: Meal) {
  if (m.endedAt) return "已结束";
  if (m.servedBy) return "用餐中";

  return m.version ? "菜单已确认" : "开放点餐";
}
export function nextMeal(s: State, now = new Date()) {
  const additional = extraSlot(s, now);
  const custom = dateKey(now) + " " + additional;
  if (additional && !s.meals[custom]?.servedBy && !s.meals[custom]?.endedAt) return custom;
  let key = defaultMeal(s.hours, now);
  while (s.meals[key]?.servedBy || s.meals[key]?.endedAt) {
    const [day, slot] = key.split(" ");
    const index = slots.indexOf(slot);
    const d = new Date(day + "T12:00:00");
    if (index === 2) d.setDate(d.getDate() + 1);
    key = dateKey(d) + " " + slots[(index + 1) % 3];
  }
  return key;
}
export function currentMeal(s: State, now = new Date()) {
  const today = dateKey(now);
  const position = (key: string) =>
    (({ 早餐: 0, 午餐: 1, 晚餐: 2 }) as Record<string, number>)[key.split(" ")[1]] ?? 1.5;
  const next = nextMeal(s, now);
  const ready = Object.keys(s.meals)
    .filter(
      (k) =>
        k.startsWith(today + " ") &&
        s.meals[k].version &&
        !s.meals[k].servedBy &&
        !s.meals[k].endedAt &&
        (next.slice(0, 10) > today || position(k) <= position(next)),
    )
    .sort((a, b) => position(a) - position(b))[0];
  return (
    Object.keys(s.meals)
      .filter((k) => s.meals[k].servedBy && !s.meals[k].endedAt)
      .sort((a, b) => (s.meals[b].startedAt ?? 0) - (s.meals[a].startedAt ?? 0))[0] ??
    ready ??
    next
  );
}
export function deadline(s: State, key: string) {
  const m = s.meals[key];
  if (!m?.startedAt || m.endedAt || !s.dining.auto) return Infinity;
  return m.startedAt + (s.dining.minutes[key.split(" ")[1]] ?? 60) * 60000;
}
export function endMeal(m: Meal, reason: string, at = Date.now()) {
  if (!m.servedBy || m.endedAt) return;
  for (const person of people) m.attendance[person] ??= "在家吃";
  m.endedAt = at;
  m.endReason = reason;
}
export function expireMeals(s: State, now = Date.now()) {
  const expired = Object.keys(s.meals).filter((k) => deadline(s, k) <= now);
  for (const k of expired) endMeal(s.meals[k], "到时自动结束", deadline(s, k));
  return expired;
}
export function describeMeal(s:State,m:Meal,menu=m.menu){
  const recipes=mealRecipes(s,m);
  return [m.idea?.text,...menu.map(i=>recipes[i][0])].filter(Boolean).join("、");
}

export function saveIdea(s:State,key:string,who:string,text:string){
  const m=s.meals[key]??emptyMeal();
  if(m.endedAt||m.servedBy||m.version)return "请先在厨房取消菜单确认";
  if(m.idea&&m.idea.who!==who&&!s.roles[who].includes("掌勺"))return "请由提交人或掌勺修改";
  const value=text.trim().replace(/\s+/g," ");
  if(!value&&!m.idea)return "请写下这餐想吃什么";
  if(value.length>160)return "请控制在 160 字以内";
  if(value)m.idea={text:value,who};else delete m.idea;
  s.meals[key]=m;
  notify(s,key,"idea",key+" · "+who+(value?" 提议："+value:" 已移除本餐随心菜"),
    people.filter(p=>p!==who&&s.roles[p].includes("掌勺")));
}
export function serveMeal(s: State, key: string, who: string, override = false) {
  const m = s.meals[key];
  if (
    !m?.version ||
    m.endedAt ||
    (!override && (m.pending.length || key.slice(0, 10) !== dateKey(new Date()))) ||
    m.servedBy ||
    !s.roles[who].includes("掌勺")
  )
    return false;
  const now = Date.now();
  const previous = s.dining.onNext
    ? Object.keys(s.meals).filter((k) => s.meals[k].servedBy && !s.meals[k].endedAt)
    : [];
  m.serving = { previous, skipped: [...m.pending] };
  for (const k of previous) endMeal(s.meals[k], "下一餐开饭", now);
  s.messages = s.messages.filter((n) => n.key !== key || n.topic !== "cancel-serve");
  if (m.pending.length) {
    notify(
      s,
      key,
      "skipped",
      key + " 开饭时仍未确认，未加入菜单：" + m.pending.map((i) => s.recipes[i][0]).join("、"),
    );
    m.pending = [];
  }
  m.startedAt = now;
  m.servedBy = who;
  s.messages.unshift({
    topic: "serve",
    key,
    text:
      key + " 开饭啦！" + who + "喊大家来吃饭：" + describeMeal(s,m),
  });
  return true;
}
// Reverse only effects belonging to this serving. Never roll the household back.
export function cancelServing(s: State, key: string, who: string) {
  const m = s.meals[key];
  if (!m?.servedBy || m.endedAt || !s.roles[who].includes("掌勺")) return false;
  const started = m.startedAt;
  const serving = m.serving;
  delete m.startedAt;
  delete m.servedBy;
  delete m.serving;
  m.pending = [...new Set([...m.pending, ...(serving?.skipped ?? [])])].filter(
    (i) => !m.menu.includes(i) && m.orders.some((o) => o.dish === i),
  );
  for (const day of serving?.previous ?? []) {
    const other = s.meals[day];
    if (!other || other.endedAt !== started || other.endReason !== "下一餐开饭") continue;
    delete other.endedAt;
    delete other.endReason;
    if (deadline(s, day) <= Date.now()) endMeal(other, "到时自动结束", deadline(s, day));
  }
  s.messages = s.messages.filter(
    (n) =>
      n.key !== key ||
      !(n.topic === "serve" || n.topic === "skipped" || n.text.startsWith(key + " 开饭啦！")),
  );
  notify(s, key, "cancel-serve", key + " 已取消开饭，请等候新的开饭提醒");
  return true;
}

export function unconfirmMeal(s: State, key: string, who: string) {
  const m = s.meals[key];
  if (!m?.version || m.servedBy || m.endedAt || !s.roles[who].includes("掌勺")) return false;
  m.pending = [...new Set([...m.menu, ...m.orders.map((o) => o.dish)])];
  m.menu = [];
  m.version = 0;
  m.reviewed = 0;
  delete m.book;
  s.messages = s.messages.filter(
    (n) => n.key !== key || !(n.topic === "menu" || n.topic?.startsWith("skip/")),
  );
  notify(s, key, "menu", key + " 菜单已取消确认，采购前请等候更新");
  return true;
}
export function confirmMeal(s: State, k: string, menu: number[], who: string) {
  const m = s.meals[k];
  if (!m || m.endedAt || !s.roles[who].includes("掌勺") || (!menu.length&&!m.idea)) return false;
  const next = [...new Set(menu)].sort();
  if (m.version && !m.pending.length && String(m.menu) === String(next)) return false;
  freezeRecipes(s, m, next);
  m.menu = next;
  m.pending = [];
  m.version++;
  m.reviewed = m.orders.length;
  const recipes = mealRecipes(s, m);
  notify(
    s,
    k,
    "menu",
    k + " 菜单已确认 · 第 " + m.version + " 版：" + describeMeal(s,m,next),
  );
  for (const person of people) {
    const skipped = m.orders.filter((o) => o.who === person && !next.includes(o.dish));
    if (skipped.length)
      notify(
        s,
        k,
        "skip/" + person,
        k + " 本次未采纳：" + skipped.map((o) => recipes[o.dish][0]).join("、"),
        [person],
      );
    else s.messages = s.messages.filter((n) => n.key !== k || n.topic !== "skip/" + person);
  }
  return true;
}
export function addVotes(
  s: State,
  k: string,
  who: string,
  selected: number[],
  note: string,
  amounts: Record<number, number> = {},
) {
  const m = (s.meals[k] ??= emptyMeal());
  if (m.servedBy || m.endedAt) return;
  if ((m.attendance[who] ?? "在家吃") !== "在家吃") return;
  const additions: number[] = [];
  const changed: number[] = [];
  for (const dish of selected) {
    const personal = (m.book?.[dish]?.recipe ?? s.recipes[dish])[4] === "individual";
    const portions = personal ? (amounts[dish] ?? 1) : undefined;
    if (portions !== undefined && (!Number.isSafeInteger(portions * 2) || portions <= 0))
      throw new Error("无效份数");
    const existing = m.orders.find((o) => o.who === who && o.dish === dish);
    if (existing) {
      if (personal && existing.portions !== portions) {
        existing.portions = portions;
        changed.push(dish);
      }
      if (note) existing.note = note;
      continue;
    }
    if (personal && m.menu.includes(dish)) changed.push(dish);
    const first = !m.orders.some((o) => o.dish === dish);
    m.orders.push({ id: crypto.randomUUID(), who, dish, note, portions });
    if (!m.menu.includes(dish) && !m.pending.includes(dish)) {
      m.pending.push(dish);
      if (first && !m.available.includes(dish)) additions.push(dish);
    }
  }
  if (changed.length)
    notify(
      s,
      k,
      "portions",
      k +
        " 份数已调整：" +
        changed
          .map(
            (i) =>
              mealRecipes(s, m)[i][0] +
              " " +
              m.orders.filter((o) => o.dish === i).reduce((n, o) => n + (o.portions ?? 1), 0) +
              " 份",
          )
          .join("、"),
      team(s),
    );
  if (additions.length) {
    const recipients = people.filter((p) => s.roles[p].some((r) => r === "采购" || r === "掌勺"));
    s.messages.unshift({
      key: k,
      recipients,
      text:
        k +
        " 新增点菜：" +
        additions.map((i) => s.recipes[i][0]).join("、") +
        "；参考食材：" +
        [...new Set(additions.flatMap((i) => s.recipes[i][1].split("、")))].join("、"),
    });
  }
}
export function withdraw(m: Meal, who: string, dish: number) {
  removeVotes(m, who, dish);
}
export function unitInUse(state: State, unit: string) {
  return (
    baseUnits.includes(unit) ||
    [...Object.values(state.perServing), ...Object.values(state.seasonings)].some((list) =>
      list.some((x) => x.unit === unit),
    )
  );
}
export function quantities(s: State, m: Meal, name: string, sources: number[]) {
  const count = diners(m, people);
  const sums = new Map<string, number>();
  let unknown = false;
  for (const i of sources) {
    const amount = (m.book?.[i]?.parts ?? s.perServing[i])?.find((x) => x.name === name);
    const portions =
      (m.book?.[i]?.recipe ?? s.recipes[i])[4] === "shared"
        ? count
        : m.orders
            .filter((o) => o.dish === i && (m.attendance[o.who] ?? "在家吃") === "在家吃")
            .reduce((n, o) => n + (o.portions ?? 1), 0);
    if (!portions) {
      if (count > 0 && !m.orders.some((o) => o.dish === i)) unknown = true;
      continue;
    }
    if (!amount) {
      unknown = true;
      continue;
    }
    const unit = amount.unit === "kg" ? "g" : amount.unit === "l" ? "ml" : amount.unit;
    const value = amount.amount * portions * (unit === amount.unit ? 1 : 1000);
    sums.set(unit, (sums.get(unit) ?? 0) + value);
  }
  const totals = Array.from(sums, ([unit, n]) => {
    const large = n >= 1000 && (unit === "g" || unit === "ml");
    const display = large ? (unit === "g" ? "kg" : "l") : unit;
    return Number((large ? n / 1000 : n).toFixed(6)) + " " + display;
  });
  if (unknown) totals.push("适量");
  return totals.join(" + ") || "无需备料";
}
export function shopping(m: Meal, recipes: Recipe[]) {
  if (m.book) recipes = recipes.map((r, i) => m.book?.[i]?.recipe ?? r);
  const ids = [...new Set([...m.menu, ...m.pending.filter((i) => !m.available.includes(i))])];
  return [...new Set([...ids.flatMap((i) => recipes[i][1].split("、")), ...m.checked])].map((name) => {
    const sources = ids.filter((i) => recipes[i][1].split("、").includes(name));
    return {
      name,
      sources,
      stage: sources.some((i) => m.menu.includes(i))
        ? "已确认"
        : sources.length
          ? "待确认追加"
          : "原采购记录",
    };
  });
}
export function requirement(s: State, m: Meal, name: string) {
  const sources = shopping(m, s.recipes).find((x) => x.name === name)?.sources ?? [];
  const confirmed = sources.filter((i) => m.menu.includes(i));
  const ids = confirmed.length ? confirmed : sources;
  if (!ids.length) return "已取消";
  const amount = quantities(s, m, name, ids);
  if (!amount.includes("适量")) return amount;
  return (
    amount +
    "（" +
    ids
      .map((i) =>
        (m.book?.[i]?.recipe ?? s.recipes[i])[4] === "shared"
          ? diners(m, people) + "人"
          : m.orders.filter((o) => o.dish === i).reduce((n, o) => n + (o.portions ?? 1), 0) + "份",
      )
      .join("、") +
    "）"
  );
}
export function reviewPurchases(s: State) {
  for (const [day, m] of Object.entries(s.meals)) {
    if (m.endedAt) continue;
    for (const name of [...m.checked]) {
      const purchase = m.purchases?.["/" + name];
      if (!purchase) continue;
      const now = requirement(s, m, name);
      if (now === purchase.demand || now === "已取消") continue;
      purchase.review = true;
      m.checked = m.checked.filter((x) => x !== name);
      notify(
        s,
        day,
        "review/" + name,
        day + " " + name + " 需求变化，原 " + purchase.demand + "，现 " + now + "，请复核已有采购",
        team(s),
      );
    }
  }
}
function upgrade(s: State) {
  s.seasonings ??= {};
  s.notes ??= {};
  s.supplies ??= [];
  s.dutyStatus ??= {};
  s.units ??= [...baseUnits];
  s.perServing ??= {};
  s.dining ??= diningDefaults();
  s.mealTypes ??= [...slots];
  s.recipes ??= structuredClone(starterRecipes);
  s.categories ??= [...new Set([...baseCategories, ...s.recipes.map((r) => r[3])])];
  for (const m of Object.values(s.meals)) {
    m.attendance ??= {};
    // Older previews only recorded the chef, so no reliable start time exists.
    if (m.servedBy && !m.startedAt && !m.endedAt) {
      m.endedAt = Date.now();
      m.endReason = "旧版记录，时间未知";
    }
    m.available ??= [];
    m.pending ??= [...new Set(m.orders.slice(m.version ? m.reviewed : 0).map((o) => o.dish))];
    const seen = new Set<string>();
    m.orders = m.orders.filter((o) => {
      const id = o.who + ":" + o.dish;
      if (seen.has(id)) return false;
      seen.add(id);
      return true;
    });
  }
  for (const m of Object.values(s.meals)) {
    freezeRecipes(s, m, m.menu);
    for (const name of m.checked)
      (m.purchases ??= {})["/" + name] ??= {
        status: "已买",
        detail: "",
        who: "",
        demand: requirement(s, m, name),
      };
  }
  return s;
}
const database = new Promise<IDBDatabase>((resolve, reject) => {
  const r = indexedDB.open("hejiali-demo", 1);
  r.onupgradeneeded = () => r.result.createObjectStore("home");
  r.onsuccess = () => resolve(r.result);
  r.onerror = () => reject(r.error);
});
export class StateConflict extends Error {}
export async function read(): Promise<State> {
  const db = await database;
  return new Promise((ok, no) => {
    const t = db.transaction("home", "readwrite"),
      store = t.objectStore("home");
    const request = store.get("state");
    let value: State;
    request.onsuccess = () => {
      if (request.result && !request.result.revision) {
        const prior = store.get("before-logic-20261216");
        prior.onsuccess = () => {
          if (!prior.result) store.put(request.result, "before-logic-20261216");
        };
      }
      value = upgrade(request.result ? structuredClone(request.result) : seed());
    };
    t.oncomplete = () => ok(value);
    t.onabort = () => no(t.error);
  });
}
// Compare and write inside one transaction, including across browser tabs.
export async function save(s: State) {
  reviewPurchases(s);
  const db = await database;
  return new Promise<void>((ok, no) => {
    const t = db.transaction("home", "readwrite"),
      store = t.objectStore("home");
    const r = store.get("state");
    const current = s.revision ?? 0;
    let stale = false;
    r.onsuccess = () => {
      if ((r.result?.revision ?? 0) !== current) {
        stale = true;
        t.abort();
        return;
      }
      store.put({ ...s, revision: current + 1 }, "state");
    };
    t.oncomplete = () => {
      s.revision = current + 1;
      ok();
    };
    t.onabort = () => no(stale ? new StateConflict() : t.error);
  });
}
