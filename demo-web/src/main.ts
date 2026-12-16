import {
  markSupply,
  completedBatches,
  groupedItems,
  recordPurchase,
  expireSupplies,
} from "./procurement";
import { readDraft, draftKey, captureDraft, restoreDraft, clearDraft, resetDrafts } from "./drafts";
import { library, notify, team, removeVotes, preferences } from "./workflow";
import { StateConflict, reviewPurchases } from "./domain";
import "./style.css";
import { updateProgress, registerAttendance, recipeMotion, recipeGallery } from "./family-motion";
import { categoryResults, cartCount, installMotion, positionCategory } from "./motion";
import {
  addSupply,
  dateKey,
  addVotes,
  unitInUse,
  type IngredientAmount,
  withdraw,
  read,
  save,
  seed,
  emptyMeal,
  defaultMeal,
  nextMeal,
  currentMeal,
  endMeal,
  expireMeals,
  attendanceOptions,
  slots,
  confirmMeal,
  saveIdea, serveMeal,
  cancelServing,
  unconfirmMeal,
  type State,
  type Meal,
} from "./domain";
import { ideaScreen, attendanceSummary, ingredientRow, recipeScreen, view, controls, icon, btn, esc } from "./views";
const app = document.querySelector<HTMLElement>("#app")!;
const applyMotion = installMotion(app);
const submitted = new WeakSet<HTMLFormElement>();
let state: State,
  who = "小林",
  page = "home",
  width = 390,
  key = "",
  scenario = "",
  original: State | undefined,
  queue = Promise.resolve(),
  timer = 0;
const meal = (): Meal => state.meals[key] ?? emptyMeal();
function toast(t: string) {
  const e = document.getElementById("toast")!;
  e.textContent = t;
  e.classList.add("show");
  clearTimeout(timer);
  timer = window.setTimeout(() => e.classList.remove("show"), 2300);
}
function statusTime() {
  return new Intl.DateTimeFormat("zh-CN", { hour: "2-digit", minute: "2-digit", hour12: false }).format(
    new Date(),
  );
}
function statusBar() {
  return `<div class="statusbar" aria-hidden="true"><span class="sb-time">${statusTime()}</span><span class="sb-icons"><svg width="18" height="12" viewBox="0 0 18 12"><rect x="0" y="8" width="3" height="4" rx="1"/><rect x="5" y="5.5" width="3" height="6.5" rx="1"/><rect x="10" y="3" width="3" height="9" rx="1"/><rect x="15" y="0" width="3" height="12" rx="1"/></svg><svg width="16" height="12" viewBox="0 0 16 12"><path d="M8 2.2c2.5 0 4.8 1 6.5 2.6l1.2-1.3A11 11 0 0 0 8 .4 11 11 0 0 0 .3 3.5l1.2 1.3A9.3 9.3 0 0 1 8 2.2z"/><path d="M8 5.8c1.5 0 2.9.6 3.9 1.5l1.2-1.3A7.4 7.4 0 0 0 8 4a7.4 7.4 0 0 0-5.1 2l1.2 1.3c1-.9 2.4-1.5 3.9-1.5z"/><path d="M8 9.3c.6 0 1.2.2 1.6.6L8 11.6 6.4 9.9c.4-.4 1-.6 1.6-.6z"/></svg><svg width="27" height="13" viewBox="0 0 27 13"><rect x=".5" y=".5" width="23" height="12" rx="3.5" fill="none" stroke="currentColor" opacity=".45"/><rect x="2" y="2" width="18" height="9" rx="2"/><path d="M25 4.5v4c.8-.3 1.5-1.1 1.5-2s-.7-1.7-1.5-2z" opacity=".5"/></svg></span></div>`;
}
function render() {
  const notice = document.getElementById("toast")!;
  const messages = state.messages.filter(
    (n) => (!n.recipients || n.recipients.includes(who)) && !n.readBy?.includes(who),
  ).length;
  const dateText = new Intl.DateTimeFormat("zh-CN", {
    month: "long",
    day: "numeric",
    weekday: "long",
  }).format(new Date());
  const tabs: [string, string, string][] = [
    ["home", "home", "大厅"],
    ["order", "dish", "点餐"],
    ["chef", "chef", "厨房"],
    ["buy", "basket", "采购"],
    ["member", "member", "我的"],
  ];
  const titles: Record<string, string> = { settings: "设置", new: "发布任务", messages: "消息" };
  const title =
    page === "home" ? `你好，${who}` : (tabs.find(([id]) => id === page)?.[2] ?? titles[page]);
  const appbar = `<div class="appbar">
    <h2>${esc(title)}</h2>
    <div class="appbar-right">
      <span class="date-chip">${dateText}</span>
      <button type="button" data-act="messages" class="round" aria-label="家庭消息，${messages} 条">
        ${icon("bell")}<span class="msgcount" aria-hidden="true">${messages > 99 ? "99+" : messages || ""}</span>
      </button>
    </div>
  </div>`;
  app.innerHTML = `<header class="topbar"><div class="brand"><i>合</i>合家里</div><span class="tagline">家庭协作空间</span><b class="online">本地预览</b></header><div class="studio"><div class="intro"><span class="eyebrow">FAMILY WORKSPACE</span><h1>家庭餐桌<span>，</span>从一顿饭开始。</h1><p>合家里 · 家庭协作 App 高保真视觉稿</p><div class="day">${dateText}</div><ul class="intro-points"><li><b>大厅</b>信息直达，票数、进度一眼看完</li><li><b>点餐 · 厨房 · 采购</b>功能卡片分组收纳</li><li><b>5 栏导航</b>拇指区直达日常高频操作</li></ul></div><main style="--width:${width}px"><div class="phone-top">${statusBar()}${appbar}</div><article>${view({ s: state, who, k: key, m: meal(), page, scenario })}</article><nav class="tabbar" aria-label="主导航">${tabs.map(([p, i, t]) => btn(p, icon(i) + `<span>${t}</span>`, page === p || (page === "settings" && p === "member") ? "active" : "")).join("")}</nav><div id="recipePanel" role="dialog" aria-modal="true" aria-label="本餐详情" hidden></div></main><div class="panel">${controls(who, width)}${scenario ? btn("exit", "退出场景预览", "exit") : ""}</div></div>`;
  app.querySelector("main")!.append(notice);
  const order = app.querySelector<HTMLFormElement>("#orderForm");
  if (order) {
    restoreDraft(order, draftKey(who, key), scenario);
    updateCart();
  }
  applyMotion(JSON.stringify([page, who, key, scenario]), messages, page);
}
function leave() {
  if (original) {
    state = original;
    original = undefined;
  }
  scenario = "";
}
async function resizedPhoto(file: File) {
  const bitmap = await createImageBitmap(file);
  const scale = Math.min(1, 1280 / Math.max(bitmap.width, bitmap.height));
  const c = document.createElement("canvas");
  c.width = Math.max(1, Math.round(bitmap.width * scale));
  c.height = Math.max(1, Math.round(bitmap.height * scale));
  c.getContext("2d")!.drawImage(bitmap, 0, 0, c.width, c.height);
  bitmap.close();
  return c.toDataURL("image/jpeg", 0.83);
}
async function refreshShopping(text: string, input?: HTMLInputElement) {
  const top = app.querySelector(".work-scroll")?.scrollTop ?? 0;
  if (input) updateProgress(input.closest<HTMLElement>(".shopping-group,.supply-card")!);
  await commit(text);
  const list = app.querySelector(".work-scroll");
  if (list) list.scrollTop = top;
  if (input)
    for (const el of app.querySelectorAll<HTMLInputElement>(".stock-line input")) {
      if (el.dataset.item === input.dataset.item && el.dataset.supply === input.dataset.supply) {
        el.focus({ preventScroll: true });
        if (el.checked) el.closest(".stock-line")?.classList.add("fresh-check");
      }
    }
}
async function commit(text: string) {
  if (!scenario) await save(state);
  else reviewPurchases(state);
  render();
  if (text) toast(text);
}
async function commitCatalogChange(message: string, removed?: number) {
  const form = document.querySelector<HTMLFormElement>("#orderForm")!;
  const draft = new FormData(form);
  const scroll = app.querySelector(".catalog")!.scrollTop;
  const search = app.querySelector<HTMLInputElement>("#recipeSearch")!.value;
  const category = app.querySelector<HTMLElement>("[data-category][aria-pressed=true]")!.dataset
    .category;
  const sheet = app.querySelector<HTMLElement>("#sheet")!;
  const sheetScroll = sheet.querySelector(".cart-body")!.scrollTop;
  await commit(message);
  const next = document.querySelector<HTMLFormElement>("#orderForm")!;
  for (const input of next.querySelectorAll("input")) {
    if (input.name === "dish") {
      if (!input.disabled)
        input.checked = Number(input.value) !== removed && draft.getAll("dish").includes(input.value);
    } else if (input.name !== "qty-" + removed && draft.has(input.name)) {
      input.value = String(draft.get(input.name));
    }
  }
  app.querySelector<HTMLInputElement>("#recipeSearch")!.value = search;
  for (const tab of app.querySelectorAll<HTMLElement>("[data-category]"))
    tab.setAttribute("aria-pressed", String(tab.dataset.category === category));
  captureDraft(next, scenario);
  positionCategory(false);
  filterRecipes();
  updateCart();
  if (!sheet.hidden) {
    app.querySelector<HTMLElement>("#sheet")!.hidden = false;
    app.querySelector("#cartToggle")!.setAttribute("aria-expanded", "true");
    app.querySelector(".cart-body")!.scrollTop = sheetScroll;
  }
  app.querySelector(".catalog")!.scrollTop = scroll;
}
async function act(a: string) {
  if (a === "readAll" || a.startsWith("message:")) {
    const msg = a === "readAll" ? undefined : state.messages[Number(a.slice(8))];
    for (const n of msg ? [msg] : state.messages)
      if (!n.recipients || n.recipients.includes(who)) {
        const read = (n.readBy ??= []);
        if (!read.includes(who)) read.push(who);
      }
    if (msg) {
      key = msg.supply ? currentMeal(state) : msg.key;
      page = meal().endedAt
        ? "member"
        : msg.supply || state.roles[who].includes("采购")
          ? "buy"
          : state.roles[who].includes("掌勺")
            ? "chef"
            : "home";
    }
    await commit(msg ? "" : "已全部标为已读");
    if (msg && page === "member") {
      const history = app.querySelector<HTMLDetailsElement>(".past-meals");
      if (history) history.open = true;
      Array.from(app.querySelectorAll(".record"))
        .find((r) => r.querySelector("h3")?.textContent === key)
        ?.scrollIntoView({ block: "nearest" });
    }
    if (msg && page === "home") {
      const fold = app.querySelector<HTMLDetailsElement>(`details[data-day="${key}"]`);
      if (fold) {
        fold.open = true;
        fold.scrollIntoView({ block: "nearest" });
      }
    }
    return;
  }
  if (a.startsWith("favorite:")) {
    const id = Number(a.slice(9));
    const list = ((state.favorites ??= {})[who] ??= []);
    const found = list.indexOf(id);
    if (found >= 0) list.splice(found, 1);
    else list.push(id);
    if (!scenario) await save(state);
    const button = app.querySelector<HTMLElement>(`[data-act="${a}"]`);
    if (button) button.textContent = found >= 0 ? "☆ 收藏" : "★ 已收藏";
    filterRecipes();
    return;
  }
  if (a === "recommend" || a.startsWith("recommend:") || a.startsWith("unrecommend:")) {
    if (page !== "order" || !state.roles[who].includes("掌勺") || meal().servedBy || meal().endedAt)
      return;
    const remove = a.startsWith("unrecommend:");
    const ids =
      a === "recommend"
        ? Array.from(
            app.querySelectorAll<HTMLInputElement>("#orderForm [name=dish]:checked:enabled"),
            (input) => Number(input.value),
          )
        : [Number(a.split(":")[1])];
    if (!ids.length) {
      toast("先点 ＋ 选择要推荐的菜");
      return;
    }
    const target = (state.meals[key] ??= emptyMeal());
    const next = remove
      ? target.available.filter((i) => !ids.includes(i))
      : [...new Set([...target.available, ...ids])];
    const added = next.length - target.available.length;
    if (!added) {
      toast("所选菜品已在本餐推荐中");
      return;
    }
    target.available = next;
    await commitCatalogChange(remove ? "已取消推荐" : `已推荐 ${added} 道菜 · 未提交点菜`);
    return;
  }
  if (a.startsWith("stock:") && page === "buy") {
    const [, kind, tag, ...parts] = a.split(":");
    const name = parts.join(":");
    if (tag !== "家里有" && tag !== "缺货") return;
    let active = false;
    if (kind === "order") {
      const order = state.supplies.find((o) => o.id === name);
      if (!order || order.archive) return;
      active = !!(tag === "家里有" ? order.inStockBy : order.missingBy);
      markSupply(order, who, active ? "待买" : tag);
    } else {
      const prior = meal().purchases?.["/" + name];
      active =
        !prior?.review && (prior?.status === tag || (tag === "家里有" && prior?.status === "已有库存"));
      recordPurchase(state, meal(), name, who, active ? "待买" : tag);
    }
    await refreshShopping(active ? "已恢复待买" : who + " 标记为" + tag);
    Array.from(app.querySelectorAll<HTMLButtonElement>(".stock-tag"))
      .find((b) => b.dataset.act === a)
      ?.focus({ preventScroll: true });
    return;
  }
  if (a.startsWith("bulk:")) {
    const name = a.slice(5),
      rows = groupedItems(state).get(name);
    if (
      !rows ||
      !confirm(
        "确认以下餐次的" + name + "均已备齐？\n" + rows.map((x) => x.day + " · " + x.amount).join("\n"),
      )
    )
      return;
    const id = crypto.randomUUID();
    for (const row of rows) {
      const m = state.meals[row.day],
        prior = m.purchases?.["/" + name];
      recordPurchase(state, m, name, who, "已买");
      m.purchases!["/" + name].batch = { id, prior };
    }
    await commit("已更新所选餐次");
    app.querySelector<HTMLDetailsElement>(".bulk")!.open = true;
    return;
  }
  if (a.startsWith("unbatch:")) {
    const batch = completedBatches(state).get(a.slice(8));
    if (!batch) return;
    for (const day of batch.days) {
      const m = state.meals[day],
        k = "/" + batch.name;
      const prior = m.purchases![k].batch?.prior;
      recordPurchase(state, m, batch.name, who, "待买");
      if (prior) m.purchases![k] = prior;
    }
    await commit("已取消合并勾选");
    const list = app.querySelector<HTMLDetailsElement>(".bulk");
    if (list) list.open = true;
    return;
  }
  if (a.startsWith("again:")) {
    const prior = state.meals[a.slice(6)];
    key = nextMeal(state);
    page = "order";
    render();
    const form = app.querySelector<HTMLFormElement>("#orderForm")!;
    for (const i of prior.menu) {
      const input = form.querySelector<HTMLInputElement>(`[name=dish][value="${i}"]`);
      if (input && !input.disabled) input.checked = true;
    }
    captureDraft(form, scenario);
    updateCart();
    toast("已合入待提交清单，请核对份数");
    return;
  }
  if (a.startsWith("restoreSupply:")) {
    const order = state.supplies.find((o) => o.id === a.split(":")[1]);
    if (
      !order?.archive ||
      order.archive === "已过期" ||
      (order.requester !== who && !order.buyer && !order.inStockBy)
    )
      return;
    if (!order.buyer && !order.inStockBy && order.expires && order.expires < dateKey(new Date())) {
      toast("订单已过期，请重新添加");
      return;
    }
    if (
      !order.buyer &&
      !order.inStockBy &&
      state.supplies.some(
        (o) =>
          !o.archive && !o.buyer && !o.inStockBy && o.name.toLowerCase() === order.name.toLowerCase(),
      )
    ) {
      toast("已有同名待买订单");
      return;
    }
    delete order.archive;
    if (!order.buyer && !order.inStockBy)
      state.messages.unshift({
        supply: true,
        key: "",
        topic: "supply/" + order.id,
        recipients: team(state),
        text: who + " 已恢复采购 " + order.name,
      });
    await commit("订单已恢复");
    return;
  }
  if (a.startsWith("cancelSupply:") || a.startsWith("archiveSupply:")) {
    const order = state.supplies.find((o) => o.id === a.split(":")[1]);
    if (!order || order.archive || (order.requester !== who && !order.buyer && !order.inStockBy)) return;
    if (!order.buyer && !order.inStockBy && !confirm("取消采购 " + order.name + "？")) return;
    order.archive = order.buyer ? "已买归档" : order.inStockBy ? "已有归档" : "已取消";
    state.messages = state.messages.filter((n) => n.topic !== "supply/" + order.id);
    if (!order.buyer && !order.inStockBy)
      state.messages.unshift({
        key: "",
        supply: true,
        recipients: team(state),
        text: who + " 已取消采购 " + order.name,
      });
    await commit(order.archive);
    return;
  }
  if (a === "openSupply" || a === "closeSupply" || a.startsWith("editSupply:")) {
    const editor = document.getElementById("supplyEditor")!;
    editor.hidden = a === "closeSupply";
    if (!editor.hidden) {
      const form = editor.querySelector("form")!;
      form.reset();
      const order = state.supplies.find(
        (o) => o.id === a.split(":")[1] && o.requester === who && !o.buyer && !o.inStockBy && !o.archive,
      );
      editor.querySelector("h3")!.textContent = order ? "编辑采购订单" : "添加采购订单";
      form.querySelector<HTMLInputElement>("[name=editId]")!.value = order?.id ?? "";
      if (order)
        for (const [name, value] of Object.entries({
          item: order.name,
          amount: order.amount,
          unit: order.unit,
          note: order.note,
          expires: order.expires ?? "",
        }))
          form.querySelector<HTMLInputElement>(`[name="${name}"]`)!.value = String(value);
      form.querySelector<HTMLInputElement>("[name=item]")!.focus();
    }
    return;
  }
  if (a.startsWith("switch:")) {
    key = a.slice(7);
    render();
    return;
  }
  if (a === "buySelected") {
    page = "buy";
    render();
    return;
  }
  if (a.startsWith("duty:") && (page === "chef" || page === "buy")) {
    const duty = page === "chef" ? "掌勺" : "采购";
    if (!state.roles[who].includes(duty)) return;
    state.dutyStatus[who + ":" + duty] = { date: dateKey(new Date()), busy: a === "duty:1" };
    if (!scenario) await save(state);
    for (const option of app.querySelectorAll<HTMLElement>(".duty-control button"))
      option.setAttribute("aria-pressed", String(option.dataset.act === a));
    toast("今日" + duty + "状态已更新");
    return;
  }
  if (a.startsWith("attend:")) {
    const [, index, day] = a.split(":");
    const target = state.meals[day] ?? emptyMeal();
    const status = attendanceOptions[Number(index)];
    if (target.endedAt || !status || status === (target.attendance[who] ?? "在家吃")) return;
    const id = draftKey(who, day);
    const mine = target.orders.filter((o) => o.who === who);
    const draft = readDraft(id, scenario);
    const clear = index !== "0" && (mine.length || draft?.dishes.length);
    if (clear) {
      const names = [...new Set([...mine.map((o) => o.dish), ...(draft?.dishes.map(Number) ?? [])])].map(
        (i) => target.book?.[i]?.recipe[0] ?? state.recipes[i]?.[0],
      );
      if (
        !confirm(
          `${day} · 改为「${status}」？\n选择不在家吃或待确定会移除你本餐的点菜、份数和待提交清单：${names.join("、")}。\n其他人的点菜和大厨已确认的菜单会保留。取消则不作改动。`,
        )
      )
        return;
      removeVotes(target, who);
    }
    state.meals[day] = target;
    target.attendance[who] = status;
    if (clear) state.messages = state.messages.filter((n) => n.key !== day || n.topic !== "skip/" + who);
    if (mine.length || target.version)
      notify(
        state,
        day,
        "attendance/" + who,
        day + " " + who + " 改为" + status + (clear ? "，已移除本人点菜，请核对备餐量" : ""),
        team(state),
      );
    if (!scenario) await save(state);
    else reviewPurchases(state);
    if (clear || target.version) {
      if (clear) clearDraft(id, scenario);
      const top = app.querySelector("article")!.scrollTop;
      const previous = Array.from(app.querySelectorAll<HTMLElement>(".rsvp")).find(
        (el) => el.dataset.meal === day,
      );
      render();
      const fold = app.querySelector<HTMLDetailsElement>(`details[data-day="${day}"]`);
      if (fold) fold.open = true;
      const updated = Array.from(app.querySelectorAll<HTMLElement>(".rsvp")).find(
        (el) => el.dataset.meal === day,
      );
      if (previous && updated) {
        updated.replaceWith(previous);
        const { count, summary } = attendanceSummary(target);
        registerAttendance(previous, Number(index), count, summary);
      }
      app.querySelector("article")!.scrollTop = top;
      toast(clear ? "已更新登记并移除本餐点菜" : "就餐登记已更新");
      return;
    }
    const row = Array.from(app.querySelectorAll<HTMLElement>(".rsvp")).find(
      (el) => el.dataset.meal === day,
    );
    const { count, summary } = attendanceSummary(target);
    if (row) registerAttendance(row, Number(index), count, summary);
    toast("就餐登记已更新");
    return;
  }
  if (a.startsWith("end:")) {
    const target = state.meals[a.slice(4)];
    if (!target?.servedBy || target.endedAt) return;
    if (!confirm("结束 " + a.slice(4) + " 并存入历史菜单？")) return;
    endMeal(target, who + " 手动结束");
    key = currentMeal(state);
    await commit("本餐已存入厨房的历史菜单");
    return;
  }
  if (a.startsWith("repeat:")) {
    if (!state.roles[who].includes("掌勺")) return;
    const source = state.meals[a.slice(7)];
    const day = nextMeal(state);
    const target = (state.meals[day] ??= emptyMeal());
    target.available = [...new Set([...target.available, ...source.menu])];
    key = day;
    page = "order";
    await commit("已加入下一餐推荐，保留原有点菜");
    return;
  }
  if (a.startsWith("reserve:")) {
    key = a.slice(8);
    page = "order";
    render();
    return;
  }
  if (a.startsWith("remove:")) {
    const [, kind, index] = a.split(":");
    if (kind !== "units" && kind !== "mealTypes" && kind !== "categories") return;
    const list = state[kind],
      value = list[Number(index)];
    if (
      !value ||
      (kind === "units"
        ? unitInUse(state, value)
        : kind === "mealTypes"
          ? slots.includes(value)
          : list.length === 1 || state.recipes.some((r) => r[3] === value))
    )
      return;
    if (kind === "mealTypes" && state.windows) delete state.windows[value];
    list.splice(Number(index), 1);
    await commit("已移除，历史记录保留");
    return;
  }
  if (a === "cancelServe") {
    if (cancelServing(state, key, who)) await commit("已取消开饭，菜单仍保留");
    return;
  }
  if (a === "unconfirm") {
    if (unconfirmMeal(state, key, who)) await commit("已取消确认，点菜和采购记录保留");
    return;
  }
  if (a.startsWith("reopen:")) {
    const day = a.slice(7),
      m = state.meals[day];
    if (
      !m?.endedAt ||
      !m.startedAt ||
      !m.endReason?.endsWith("手动结束") ||
      !state.roles[who].includes("掌勺")
    )
      return;
    if (Object.values(state.meals).some((x) => x.servedBy && !x.endedAt)) {
      toast("还有其他餐次用餐中");
      return;
    }
    m.startedAt += Date.now() - m.endedAt;
    delete m.endReason;
    delete m.endedAt;
    key = day;
    page = "chef";
    await commit("已恢复用餐");
    return;
  }
  if (a === "serve") {
    const warnings: string[] = [];
    const checked = Array.from(app.querySelectorAll<HTMLInputElement>("#chefForm input:checked"), (x) =>
      Number(x.value),
    ).sort();
    if (!meal().pending.length && String(checked) !== String([...meal().menu].sort()))
      warnings.push("勾选内容尚未确认，仍将使用上次确认的菜单");
    if (key.slice(0, 10) !== dateKey(new Date())) warnings.push("该餐不是今天的餐次");
    if (meal().pending.length)
      warnings.push(
        "还有未确认的追加菜品：" +
          meal()
            .pending.map((i) => state.recipes[i][0])
            .join("、") +
          "，继续将不纳入本次菜单",
      );
    if (state.dining.onNext)
      for (const [day, m] of Object.entries(state.meals))
        if (m.servedBy && !m.endedAt) warnings.push("将同时结束 " + day);
    if (warnings.length && !confirm(warnings.join("\n") + "\n确认现在为 " + key + " 开饭？")) return;
    if (serveMeal(state, key, who, true)) await commit("开饭啦！已通知全家");
    return;
  }
  if (a === "reset") {
    if (!confirm("恢复示例数据？本浏览器中的演示任务和照片将清除。")) return;
    leave();
    state = { ...seed(), revision: state.revision };
    resetDrafts();
    key = defaultMeal(state.hours);
    page = "home";
    who = "小林";
    await commit("已恢复示例");
    return;
  }
  if (a === "exit") {
    leave();
    key = defaultMeal(state.hours);
    page = "home";
  } else if (a === "replay") {
    render();
    return;
  } else if (a.startsWith("withdraw:")) {
    withdraw(meal(), who, Number(a.slice(9)));
    if (meal().version)
      notify(state, key, "withdraw/" + who, key + " " + who + " 撤回点菜，请核对备餐量", team(state));
    await commitCatalogChange("已撤票", Number(a.slice(9)));
    return;
  } else if (a.startsWith("meal:")) {
    key = a.slice(5);
    page =
      state.roles[who].includes("采购") || (meal().version && !meal().pending.length) ? "buy" : "chef";
  } else if (a.startsWith("slot:")) key = key.split(" ")[0] + " " + a.slice(5);
  else if (a.startsWith("task:")) {
    const t = state.tasks.find((t) => t.id === a.slice(5));
    if (t) t.done = !t.done;
    await commit("任务状态已更新");
    return;
  } else {
    if (a === "chef" || a === "buy") key = currentMeal(state);
    page = a;
    if (page === "order") key = nextMeal(state);
  }
  render();
}
async function guard(fn: () => Promise<void>) {
  queue = queue.then(fn).catch(async (err) => {
    if (!scenario) state = await read();
    render();
    toast(
      err instanceof StateConflict
        ? "其他页面已修改数据，已刷新，请核对后重试"
        : "操作未保存，请重试或检查浏览器空间",
    );
  });
  await queue;
}
app.addEventListener("click", (e) => {
  const a = (e.target as HTMLElement).closest<HTMLElement>("[data-act]")?.dataset.act;
  if (a) void guard(() => act(a));
});
app.addEventListener("submit", (e) => {
  e.preventDefault();
  const form = e.target as HTMLFormElement;
  if (submitted.has(form)) return;
  submitted.add(form);
  void guard(async () => {
    try {
      const f = new FormData(form),
        menu = f.getAll("dish").map(Number);
      if (form.id === "supplyForm") {
        const error = addSupply(state, who, f);
        if (error) {
          toast(error);
          return;
        }
        await commit("已加入自定义采购");
        return;
      }
      if (form.id === "units" || form.id === "mealTypes" || form.id === "categories") {
        const label = String(f.get("label")).trim(),
          list = state[form.id];
        if (!/^[\p{L}\p{N}·-]{1,16}$/u.test(label)) {
          toast("请输入一个名称，可使用文字、数字、间隔号或短横线");
          return;
        }
        if (
          list.includes(label) ||
          (form.id === "units" && list.some((u) => u.toLowerCase() === label.toLowerCase()))
        ) {
          toast("名称已存在");
          return;
        }
        list.push(label);
        await commit("家庭设置已保存");
        return;
      }
      if(form.id==="ideaForm"){
        const idea=String(f.get("idea")).trim();
        if(!idea){toast("请写下这顿饭吃什么");return}
        const error=saveIdea(state,key,who,idea);
        if(error){toast(error);return}
        await commitCatalogChange("本餐随心菜已更新");
        return;
      }
      if (form.id === "recipeForm") {
        const name = String(f.get("name")).trim();
        const parts = (kind: string): IngredientAmount[] =>
          Array.from(form.querySelectorAll<HTMLElement>(`[data-parts="${kind}"] .amount-row`), (row) => {
            const [part, quantity] = row.querySelectorAll("input");
            return {
              name: part.value.trim(),
              amount: Number(quantity.value),
              unit: row.querySelector("select")!.value,
            };
          });
        const ingredients = parts("食材"),
          spices = parts("调味料");
        const all = [...ingredients, ...spices].map((item) => item.name);
        if (!name || !ingredients.length || all.some((x) => !x)) {
          toast("请填写菜名和至少一种食材，名称不能为空");
          return;
        }
        if (new Set(all).size !== all.length) {
          toast("食材或调味料名称重复，请合并用量");
          return;
        }
        const editing = Number(form.dataset.index);
        const id = editing < 0 ? state.recipes.length : editing;
        if (state.recipes.some((r, i) => i !== id && r[0] === name)) {
          toast("已有同名菜谱");
          return;
        }
        if (ingredients.some((x) => x.name.includes("、"))) {
          toast("请逐项添加食材，名称不能包含顿号");
          return;
        }
        const old = state.recipes[id];
        const file = f.get("image");
        if (file instanceof File && file.size) {
          try {
            (state.images ??= {})[id] = await resizedPhoto(file);
          } catch {
            toast("无法读取菜品照片");
            return;
          }
        } else if (f.has("clearImage") && state.images) delete state.images[id];
        if (old)
          for (const past of Object.values(state.meals)) {
            if (past.endedAt && (past.menu.includes(id) || past.orders.some((o) => o.dish === id))) {
              past.archivedNames ??= {};
              past.archivedNames[id] ??= old[0];
            }
          }
        state.perServing[id] = ingredients.filter((x) => x.amount > 0);
        state.seasonings[id] = spices;
        state.notes[id] = String(f.get("notes")).trim();
        state.recipes[id] = [
          name,
          ingredients.map((x) => x.name).join("、"),
          old?.[2] ?? "🍽️",
          String(f.get("category")),
          f.get("mode") === "individual" ? "individual" : "shared",
        ];
        await commitCatalogChange(old ? "菜谱已更新" : "已加入家庭总菜谱");
        return;
      }
      if (form.id === "orderForm") {
        const amounts: Record<number, number> = {};
        for (const i of menu) {
          const qty = form.querySelector<HTMLInputElement>(`[name="qty-${i}"]`);
          if (!qty) continue;
          if (!qty.validity.valid) {
            toast(state.recipes[i][0] + " 的份数请按 0.5 份递增，至少 0.5 份");
            return;
          }
          amounts[i] = qty.valueAsNumber;
        }
        if (!menu.length) {
          toast("请先选择菜品");
          return;
        }
        if (meal().servedBy || meal().endedAt) {
          toast("该餐已开饭，请选择其他餐次");
          return;
        }
        const alerts = menu.flatMap((i) => preferences(state, who, i, meal()));
        if (
          alerts.length &&
          !confirm("菜谱含有你标注的忌口：" + [...new Set(alerts)].join("、") + "。仍要提交？")
        )
          return;
        if ((meal().attendance[who] ?? "在家吃") !== "在家吃") {
          if (!confirm(key + " 尚未登记在家吃。确认改为在家吃并提交点菜？")) return;
          meal().attendance[who] = "在家吃";
        }
        addVotes(state, key, who, menu, String(f.get("note")).trim(), amounts);
        page = "home";
        await commit("已提交点菜");
        clearDraft(draftKey(who, key), scenario);
        return;
      }
      if (form.id === "chefForm") {
        if (scenario === "failure") {
          scenario = "retry";
          render();
          toast("模拟提交失败，菜单已保留，请重试");
          return;
        }
        if (meal().servedBy) menu.push(...meal().menu);
        if (!menu.length&&!meal().idea) {
          toast("请至少选择一道菜");
          return;
        }
        if (!state.meals[key]) state.meals[key] = emptyMeal();
        if (!confirmMeal(state, key, menu, who)) {
          toast("菜单已是当前版本");
          return;
        }
        await commit("菜单已确认，家庭消息已更新");
        return;
      }
      if (form.id === "taskForm") {
        const title = String(f.get("title")).trim();
        if (!title) {
          toast("请输入任务名称");
          return;
        }
        state.tasks.unshift({
          id: crypto.randomUUID(),
          title,
          who,
          done: false,
        });
        page = "home";
        await commit("家庭任务已发布");
        return;
      }
      if (form.id === "diet") {
        (state.avoid ??= {})[who] = [
          ...new Set(
            String(f.get("avoid"))
              .split(/[、,，\s]+/)
              .filter(Boolean),
          ),
        ];
        await commit("已保存个人忌口");
        return;
      }
      if (form.id === "dining") {
        const windows: Record<string, [number, number]> = {};
        for (const [i, name] of state.mealTypes.entries()) {
          if (slots.includes(name)) continue;
          const from = f.get("from" + i),
            to = f.get("to" + i);
          if (!from && !to) continue;
          const minutes = (raw: FormDataEntryValue | null) =>
            Number(String(raw).slice(0, 2)) * 60 + Number(String(raw).slice(3));
          const a = minutes(from),
            b = minutes(to);
          if (!from || !to || a >= b || Object.values(windows).some(([x, y]) => a < y && b > x)) {
            toast("请填写同日、不重叠的完整预订时段");
            return;
          }
          windows[name] = [a, b];
        }
        state.windows = windows;
        state.dining.auto = f.has("auto");
        state.dining.onNext = f.has("onNext");
        state.mealTypes.forEach(
          (slot, i) => (state.dining.minutes[slot] = Number(f.get("duration" + i))),
        );
        expireMeals(state);
        await commit("用餐设置已保存");
        return;
      }
      if (form.id === "hours") {
        const h = [Number(f.get("first")), Number(f.get("second"))];
        if (h[0] >= h[1]) {
          toast("第二个时段需要更晚");
          return;
        }
        state.hours = h;
        await commit("家庭时段已保存");
      }
    } finally {
      if (form.isConnected) submitted.delete(form);
    }
  });
});
function filterRecipes(direction=0) {
  const search = document.querySelector<HTMLInputElement>("#recipeSearch")!;
  const category = document.querySelector<HTMLElement>("[data-category][aria-pressed=true]")!.dataset
    .category;
  const query = search.value.trim().toLowerCase();
  const collection = library(state, who, category ?? "");
  let count = 0;
  for (const group of document.querySelectorAll<HTMLElement>(".dish-group")) {
    let matches = 0;
    for (const row of group.querySelectorAll<HTMLElement>("[data-recipe]")) {
      const i = Number(row.dataset.recipe);
      const [name, ingredients, , type] = meal().book?.[i]?.recipe ?? state.recipes[i];
      row.hidden =
        !(name + " " + ingredients).toLowerCase().includes(query) ||
        (collection
          ? !collection.includes(Number(row.dataset.recipe))
          : Boolean(category && category !== type));
      if (!row.hidden) matches++;
    }
    group.hidden = !matches;
    count += matches;
  }
  document.getElementById("noRecipes")!.hidden = count > 0;
  document.querySelector(".catalog")!.scrollTop = 0;
  categoryResults(direction);
}
function updateCart() {
  const drafts: string[] = [];
  for (const row of app.querySelectorAll<HTMLElement>("[data-recipe]")) {
    const check = row.querySelector<HTMLInputElement>("[name=dish]")!;
    const qty = row.querySelector<HTMLInputElement>("[type=number]");
    if (!check.checked || check.disabled) continue;
    const name = esc(state.recipes[Number(check.value)][0]);
    drafts.push(
      `<div class="cart-row"><strong>${name}${qty ? " · " + esc(qty.value) + " 份" : ""}</strong><button class="link" type="button" data-remove="${check.value}">移除</button></div>`,
    );
  }
  document.getElementById("drafts")!.innerHTML = drafts.join("") || "<small>还没有待提交的菜品</small>";
  cartCount(drafts.length);
}
function showRecipe(index:number,edit:boolean,source?:HTMLButtonElement){
  const panel=document.getElementById("recipePanel")!;
  const hall=page==="home";
  if(hall&&edit)return;
  const selected=hall?state.meals[source!.dataset.day!]??emptyMeal():meal();
  const renderDish=(id:number)=>recipeScreen(state,id,false,who,selected,hall);
  panel.innerHTML=edit?recipeScreen(state,index,true,who,selected):renderDish(index);
  panel.setAttribute("aria-label",edit?"菜谱编辑":"菜谱详情");
  recipeMotion(panel,edit?null:source);
  recipeGallery(panel,renderDish);
}
app.addEventListener("keydown",e=>{
  const panel=document.getElementById("recipePanel");
  if(e.key==="Escape"&&panel&&!panel.hidden)recipeMotion(panel);
});
let pressTimer = 0;
let startX = 0,
  startY = 0;
function cancelPress() {
  clearTimeout(pressTimer);
}
app.addEventListener("pointerdown", (e) => {
  cancelPress();
  const target = e.target as HTMLElement;
  const card = target.closest<HTMLElement>("[data-recipe]");
  if (!card || e.button !== 0 || target.closest("input,.link,.qty")) return;
  startX = e.clientX;
  startY = e.clientY;
  pressTimer = window.setTimeout(() => {
    if (card.isConnected) showRecipe(Number(card.dataset.recipe), true);
  }, 550);
});
app.addEventListener("pointermove", (e) => {
  if (Math.hypot(e.clientX - startX, e.clientY - startY) > 9) cancelPress();
});
for (const event of ["pointerup", "pointercancel", "blur"]) window.addEventListener(event, cancelPress);
app.addEventListener("contextmenu", (e) => {
  if ((e.target as HTMLElement).closest("[data-recipe] .dish-thumb")) e.preventDefault();
});
app.addEventListener("input", (e) => {
  const target = e.target as HTMLInputElement;

  if (target.closest("#chefForm")) {
    const chosen = Array.from(
      app.querySelectorAll<HTMLInputElement>("#chefForm [name=dish]:checked"),
      (input) => Number(input.value),
    ).sort();
    const badge = app.querySelector("#chefForm .menu-badge");
    if (badge) badge.textContent = chosen.length+(meal().idea?1:0) + " 道";
    const button = app.querySelector<HTMLButtonElement>("[form=chefForm]");
    if (button && meal().version && !meal().servedBy) {
      const same = !meal().pending.length && String(chosen) === String([...meal().menu].sort());
      button.textContent = same ? "取消确认" : "更新菜单";
      button.type = same ? "button" : "submit";
      if (same) button.dataset.act = "unconfirm";
      else delete button.dataset.act;
    }
  }
  if (target.id === "recipeSearch") filterRecipes();
  const form = target.closest<HTMLFormElement>("#orderForm");
  if (form && target.name) {
    try {
      captureDraft(form, scenario);
    } catch {
      toast("草稿未保存，请检查浏览器空间");
    }
  }
  if (!target.closest("[data-recipe]")) return;
  updateCart();
});
app.addEventListener("click", (e) => {
  const button = (e.target as HTMLElement).closest("button");
  const panel=document.getElementById("recipePanel");
  if(!panel)return;
  if(button?.id==="closeRecipe"||(e.target===panel&&panel.querySelector(".recipe-detail"))){
    recipeMotion(panel);return;
  }
  if(!button)return;
  if(button.dataset.detail!==undefined&&panel.hidden){
    showRecipe(Number(button.dataset.detail),false,button);return;
  }
  if(page!=="order")return;
  if(button.id==="mealIdea"){
    panel.innerHTML=ideaScreen(meal(),key);
    panel.setAttribute("aria-label","一句话点餐");
    recipeMotion(panel,null);
    recipeGallery(panel,()=> "");
    panel.querySelector("textarea")!.focus();
    return;
  }
  if(button.id==="removeIdea"){
    if(confirm("移除这餐的随心菜？"))void guard(async()=>{
      const error=saveIdea(state,key,who,"");
      if(error){toast(error);return}
      await commitCatalogChange("已移除随心菜");
    });
    return;
  }
  if (button.hasAttribute("data-category")) {
    const current = app.querySelector<HTMLElement>(".rail [aria-pressed=true]")!;
    if (current === button) return;
    current.setAttribute("aria-pressed", "false");
    button.setAttribute("aria-pressed", "true");
    positionCategory(true);
    filterRecipes(button.offsetTop>current.offsetTop?1:-1);
  }
  if (button.id === "cartToggle" || button.id === "cartMask") {
    const sheet = document.getElementById("sheet")!;
    updateCart();
    sheet.hidden = !sheet.hidden;
    document.getElementById("cartToggle")!.setAttribute("aria-expanded", String(!sheet.hidden));
  }
  if (button.dataset.remove) {
    const row = app.querySelector<HTMLElement>(`[data-recipe="${button.dataset.remove}"]`)!;
    const check = row.querySelector<HTMLInputElement>("[name=dish]")!;
    if (!check.disabled) check.checked = false;
    const qty = row.querySelector<HTMLInputElement>("[type=number]");
    if (qty) qty.value = qty.dataset.initial!;
    captureDraft(check.form!, scenario);
    updateCart();
  }
  if(button.id==="addRecipe")showRecipe(-1,true);
  if(button.dataset.edit!==undefined)showRecipe(Number(button.dataset.edit),true);
  if (button.dataset.add) {
    const kind = button.dataset.add;
    const list = app.querySelector(`[data-parts="${kind}"]`)!;
    list.insertAdjacentHTML("beforeend", ingredientRow(state.units, kind));
    list.lastElementChild!.querySelector("input")!.focus();
  }
  if (button.classList.contains("remove-part")) button.closest(".amount-row")?.remove();
});
app.addEventListener("change", (e) => {
  const el = e.target as HTMLInputElement;
  void guard(async () => {
    if (el.id === "activeSlot") {
      key = key.split(" ")[0] + " " + el.value;
      render();
      return;
    }

    if (el.id === "who") who = el.value;
    else if (el.id === "width") width = Number(el.value);
    else if (el.id === "date") {
      if (el.value) key = el.value + " " + key.split(" ")[1];
      render();
      return;
    } else if (el.id === "pref") {
      state.prefs[who] = el.value;
      await commit("提醒偏好已保存");
      return;
    } else if (el.dataset.role) {
      const roles = state.roles[who].filter((r) => r !== el.dataset.role);
      if (el.checked) roles.push(el.dataset.role);
      state.roles[who] = roles;
      if (!scenario) await save(state);
      toast("角色已更新");
      return;
    } else if (el.dataset.supply) {
      const order = state.supplies.find((o) => o.id === el.dataset.supply);
      if (!order || order.archive) return;
      markSupply(order, who, el.checked ? "已买" : "待买");
      await refreshShopping(el.checked ? "已标记买到" : "已恢复待买", el);
      return;
    } else if (el.dataset.item) {
      recordPurchase(state, meal(), el.dataset.item, who, el.checked ? "已买" : "待买");
      await refreshShopping("采购进度已保存", el);
      return;
    } else if (el.id === "scene") {
      resetDrafts(true);
      leave();
      if (el.value) {
        original = state;
        state = seed();
        scenario = el.value;
        key = defaultMeal(state.hours);
        who = scenario === "photo" ? "阿远" : "阿禾";
        page = scenario === "photo" ? "buy" : "chef";
        if (scenario === "empty") state.meals[key] = emptyMeal();
        if (scenario === "long")
          meal().orders.push({
            id: "long",
            who: "阿远",
            dish: 0,
            note: "请把番茄煮软一些，小朋友的那一份先盛出来，多留一点汤汁拌饭。".repeat(3),
          });
        if (scenario === "photo") confirmMeal(state, key, [0, 1], who);
      }
    } else if (el.id === "photo") {
      const file = el.files?.[0];
      if (!file) return;
      try {
        const image = await resizedPhoto(file);
        const target = (state.meals[key] ??= emptyMeal());
        target.photos.push(image);
        const recipients = Object.keys(state.roles).filter(
          (person) => person !== who && state.roles[person].includes("掌勺"),
        );
        if (recipients.length)
          state.messages.unshift({ key, recipients, text: key + " · " + who + " 上传了采购照片" });
      } catch {
        toast("照片读取失败，请重新选择");
        el.value = "";
        return;
      }
      if (scenario === "photo") scenario = "photo-ok";
      await commit("照片已保存，可继续采购");
      return;
    } else return;
    render();
  });
});
read()
  .then((s) => {
    state = s;
    key = currentMeal(s);
    let lastDay = dateKey(new Date()),
      lastCurrent = currentMeal(s),
      lastNext = nextMeal(s);
    const reconcile = () =>
      guard(async () => {
        const today = dateKey(new Date());
        if (today !== lastDay) {
          lastDay = today;
          const chip = app.querySelector(".date-chip");
          if (chip)
            chip.textContent = new Intl.DateTimeFormat("zh-CN", {
              month: "long",
              day: "numeric",
              weekday: "long",
            }).format(new Date());
        }
        const clock = app.querySelector(".sb-time");
        if (clock) clock.textContent = statusTime();
        const current = currentMeal(state),
          next = nextMeal(state);
        if (page === "home" && (current !== lastCurrent || next !== lastNext)) render();
        lastCurrent = current;
        lastNext = next;
        const expired = expireMeals(state);
        const overdue = expireSupplies(state);
        if (!expired.length && !overdue) return;
        if (!scenario) await save(state);
        if (overdue && page === "buy") render();
        if (!expired.length) return;
        if (page === "home" || (["chef", "buy"].includes(page) && expired.includes(key))) {
          key = currentMeal(state);
          render();
        }
        toast("用餐已自动结束，记录已归档");
      });
    void reconcile();
    window.setInterval(reconcile, 10000);
    document.addEventListener("visibilitychange", () => {
      if (!document.hidden) void reconcile();
    });
    render();
  })
  .catch(() => {
    app.textContent = "请允许浏览器使用本地存储，然后刷新页面。";
  });
