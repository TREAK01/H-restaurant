import { chromium } from "playwright-core";
import assert from "node:assert/strict";
const browser = await chromium.launch({ channel: "msedge", headless: true });
const errors = [];
const url = "http://127.0.0.1:5173";
async function start() {
  const page = await browser.newPage({ viewport: { width: 375, height: 812 }, reducedMotion: "reduce" });
  page.setDefaultTimeout(4500);
  page.on("pageerror", (e) => errors.push(e.message));
  await page.goto(url);
  await page.locator(".current").waitFor();
  return page;
}
const select = (p, a) =>
  p
    .locator('[data-act="' + a + '"]')
    .first()
    .click();
const role = (p, name) => p.locator("#who").selectOption(name);
async function decision(p, selector, yes) {
  let message = "";
  p.once("dialog", async (d) => {
    message = d.message();
    if (yes) await d.accept();
    else await d.dismiss();
  });
  await p.locator(selector).first().click();
  assert.match(message, /移除/);
}
try {
  const p = await start();
  await select(p, "order");
  await p.locator('[name="qty-4"]').fill("1.5");
  await p.locator('[name=dish][value="4"]').check();
  await p.locator("#cartToggle").click();
  await p.locator("[name=note]").fill("少糖");
  await p.reload();
  await select(p, "order");
  assert.equal(await p.locator("#cartCount").innerText(), "1");
  assert.equal(await p.locator("[name=note]").inputValue(), "少糖");
  await role(p, "阿禾");
  assert.equal(await p.locator("#cartCount").innerText(), "0");
  await p.locator('[name=dish][value="4"]').check();
  await p.locator(".checkout .primary").click();
  await role(p, "小林");
  await select(p, "order");
  await p.locator(".checkout .primary").click();
  const porridge = p.locator(".current .reportdish").filter({ hasText: "南瓜小米粥" });
  await porridge.getByText(/2.5 份/).waitFor();
  const maybe = '.current [data-act^="attend:2:"]';
  await decision(p, maybe, false);
  await porridge.getByText(/2.5 份/).waitFor();
  await decision(p, maybe, true);
  await porridge.getByText(/共 1 份/).waitFor();
  assert.doesNotMatch(await porridge.innerText(), /小林/);
  await p.reload();
  await p.locator(".current .rsvp .chosen").getByText("待确定").waitFor();
  await select(p, "order");
  assert.equal(await p.locator("#cartCount").innerText(), "0");
  await p.locator(".dish-thumb").first().click();
  await p.locator(".fav-link").click();
  await p.getByText("★ 已收藏").waitFor();
  await p.locator("#closeRecipe").click();
  await p.locator('[data-category="@fav"]').click();
  assert.equal(await p.locator(".vote:visible").count(), 1);
  await select(p, "home");
  assert.equal(
    await p
      .locator(".guest-count,.undo-action,.report .progress,.report .stock-list,.report .photos")
      .count(),
    0,
  );
  assert.equal(
    await p.locator(".report.current").evaluate((el) => getComputedStyle(el, "::before").content),
    "none",
  );
  console.log("PASS attendance, personal drafts, favorites, table layout");

  const q = await start();
  const domain = await q.evaluate(async () => {
    const d = await import("/src/domain.ts"),
      pr = await import("/src/procurement.ts");
    const s = d.seed(),
      k = Object.keys(s.meals)[0],
      m = s.meals[k];
    s.perServing[4] = [{ name: "小米", amount: 100, unit: "g" }];
    d.addVotes(s, k, "小林", [4], "", { 4: 1 });
    d.confirmMeal(s, k, [4], "阿禾");
    pr.recordPurchase(s, m, "小米", "阿远", "已买");
    s.recipes[4][0] = "新菜名";
    s.perServing[4][0].amount = 300;
    d.addVotes(s, k, "阿远", [4], "", { 4: 1.5 });
    d.reviewPurchases(s);
    const other = "2031-05-30 晚餐";
    d.addVotes(s, other, "小林", [4], "", { 4: 1 });
    d.confirmMeal(s, other, [4], "阿远");
    const bulk = pr.combinedAmount(pr.groupedItems(s).get("小米"));
    const blocked = d.serveMeal(s, other, "阿远");
    const order = new FormData();
    order.set("item", "盐");
    order.set("amount", "1");
    order.set("unit", "袋");
    d.addSupply(s, "小林", order);
    s.supplies[0].expires = "2001-01-01";
    pr.expireSupplies(s);
    const noon = new Date(2026, 11, 16, 12, 1),
      test = d.seed();
    test.meals = { "2026-12-16 午餐": d.emptyMeal() };
    d.confirmMeal(test, "2026-12-16 午餐", [0], "阿禾");
    test.mealTypes.push("下午茶");
    test.windows = { 下午茶: [840, 960] };
    await d.save(s);
    return [
      m.checked.length,
      m.purchases["/小米"].review,
      d.requirement(s, m, "小米"),
      m.book[4].recipe[0],
      bulk,
      blocked,
      s.supplies[0].archive,
      d.currentMeal(test, noon),
      d.nextMeal(test, new Date(2026, 11, 16, 15)),
    ];
  });
  assert.deepEqual(domain, [
    0,
    true,
    "250 g",
    "南瓜小米粥",
    "550 g",
    false,
    "已过期",
    "2026-12-16 午餐",
    "2026-12-16 下午茶",
  ]);
  await q.reload();
  await role(q, "阿远");
  await select(q, "buy");
  await q.locator(".alert-text").filter({ hasText: "需复核" }).waitFor();
  await q.locator(".bulk summary").click();
  await q.getByText(/小米 · 550 g/).waitFor();
  q.once("dialog", (d) => d.accept());
  await select(q, "bulk:小米");
  await q.locator("[data-item='小米']:checked").waitFor();
  await q.getByText("取消合并勾选", { exact: true }).click();
  await q.locator(".bulk").waitFor();
  await role(q, "小林");
  await q.locator('[data-item="小米"]').check();
  const entry = q.locator(".purchase-entry").filter({ has: q.locator('[data-item="小米"]') });
  await entry.getByText("小林 已买").waitFor();
  await q.reload();
  await select(q, "buy");
  await entry.getByText("小林 已买").waitFor();
  assert.equal(await entry.locator("select").count(), 0);
  assert.equal(await entry.locator(".stock-tag").count(), 2);
  await select(q, "stock:item:缺货:小米");
  await entry.locator("[aria-pressed=true]").filter({ hasText: "缺货" }).waitFor();
  assert.equal(await q.locator('[data-item="小米"]').isChecked(), false);
  await select(q, "stock:item:家里有:小米");
  await entry.locator("[aria-pressed=true]").filter({ hasText: "家里有" }).waitFor();
  assert.equal(await entry.getByText("小林 已买").count(), 0);
  await q.locator("[data-item='小米']:checked").waitFor();
  await role(q, "阿远");
  await entry.getByText("小林 标记").waitFor();
  await select(q, "stock:item:家里有:小米");
  await entry.locator("[data-item]:not(:checked)").waitFor();
  assert.equal(await entry.locator("[aria-pressed=true]").count(), 0);
  await select(q, "messages");
  await select(q, "readAll");
  await q.waitForFunction(() => document.querySelector(".msgcount")?.textContent === "");
  console.log("PASS quantity review, snapshots, merge, stock, undo, meal clock, expiry, messages");
  const reversed = await q.evaluate(async () => {
    const d = await import("/src/domain.ts");
    const s = d.seed(),
      a = "2031-01-15 午餐",
      b = "2031-01-15 晚餐";
    s.meals = {};
    s.dining.onNext = true;
    for (const day of [a, b]) {
      s.meals[day] = d.emptyMeal();
      d.confirmMeal(s, day, [0], "阿禾");
      d.addVotes(s, day, "小林", [2], "少辣");
      d.serveMeal(s, day, "阿禾", true);
    }
    s.meals[b].checked.push("鸡蛋");
    const denied = d.cancelServing(s, b, "小林");
    const cancelled = d.cancelServing(s, b, "阿远");
    const m = s.meals[b];
    return [
      denied,
      cancelled,
      d.currentMeal(s),
      m.menu,
      m.pending,
      m.checked,
      m.orders[0].note,
      s.messages.some((n) => n.key === b && n.topic === "serve"),
    ];
  });
  assert.deepEqual(reversed, [false, true, "2031-01-15 午餐", [0], [2], ["鸡蛋"], "少辣", false]);
  console.log("PASS cancel serving and recover previous meal without reverting unrelated data");
  const r = await start();
  const result = await r.evaluate(async () => {
    const d = await import("/src/domain.ts");
    const db = await new Promise((resolve) => {
      const req = indexedDB.open("hejiali-demo");
      req.onsuccess = () => resolve(req.result);
    });
    const old = d.seed();
    old.tasks[0].title = "旧版";
    await new Promise((resolve) => {
      const t = db.transaction("home", "readwrite");
      t.objectStore("home").put(old, "state");
      t.oncomplete = resolve;
    });
    const a = await d.read(),
      b = await d.read();
    a.tasks[0].title = "新版";
    await d.save(a);
    let conflict = false;
    try {
      await d.save(b);
    } catch (err) {
      conflict = err instanceof d.StateConflict;
    }
    const backup = await new Promise((resolve) => {
      const req = db.transaction("home").objectStore("home").get("before-logic-20261216");
      req.onsuccess = () => resolve(req.result);
    });
    return [conflict, backup.tasks[0].title, (await d.read()).tasks[0].title];
  });
  assert.deepEqual(result, [true, "旧版", "新版"]);
  console.log("PASS migration and stale writer");
  const u = await start();
  await select(u, "member");
  await select(u, "settings");
  await u.locator("#diet input").fill("小米、辣椒");
  await u.locator("#diet button").click();
  await u.locator("#toast").filter({ hasText: "已保存个人忌口" }).waitFor();
  await select(u, "order");
  await u.locator(".vote .alert-text").filter({ hasText: "小米" }).waitFor();
  await u.locator("#addRecipe").click();
  const form = u.locator("#recipeForm");
  await form.locator("[name=name]").fill("夏日凉面");
  await form.locator("[name=image]").setInputFiles({
    name: "dish.png",
    mimeType: "image/png",
    buffer: await u.locator(".appbar").screenshot(),
  });
  await form.locator("[data-add=食材]").click();
  await form.getByLabel("食材名称").fill("面条");
  await form.locator("button.primary").click();
  await u.locator(".vote img.dish-image").waitFor();
  await select(u, "buy");
  await select(u, "openSupply");
  const supply = u.locator("#supplyForm");
  await supply.locator("[name=item]").fill("纸巾");
  await supply.locator("[name=unit]").fill("包");
  await supply.locator("button").click();
  await u.locator("[data-act^='editSupply:']").click();
  await supply.locator("[name=amount]").fill("3");
  await supply.locator("button").click();
  await u.getByText("3 包", { exact: true }).waitFor();
  u.once("dialog", (d) => d.accept());
  await u.locator("[data-act^='cancelSupply:']").click();
  await u.locator(".supply-card .history-info summary").click();
  await u
    .getByText(/已取消/)
    .last()
    .waitFor();
  await role(u, "阿禾");
  await select(u, "chef");
  await u.locator("[form=chefForm]").click();
  await u.locator("[data-act=serve]").waitFor();
  u.on("dialog", (d) => d.accept());
  await select(u, "serve");
  await u.locator("[data-act=cancelServe]").waitFor();
  await u.reload();
  await role(u, "阿禾");
  await select(u, "chef");
  await select(u, "cancelServe");
  await u.locator("[data-act=serve]").waitFor();
  await select(u, "serve");
  await u.locator("[data-act^='end:']").click();
  await select(u, "member");
  await u.locator(".past-meals summary").first().click();
  await u.locator("[data-act^='again:']").first().click();
  await u.locator("#cartCount").filter({ hasText: "1" }).waitFor();
  console.log("PASS dietary flags, dish image, order editing, cancellation, meal reuse");
  const narrow = await start();
  await narrow.setViewportSize({ width: 320, height: 720 });
  await narrow.evaluate(async () => {
    const d = await import("/src/domain.ts");
    const s = d.seed();
    Object.values(s.meals)[0].orders[0].note = "少盐".repeat(120) + "最后一行";
    d.addVotes(s, "2032-06-17 晚餐", "阿远", [0], "另一餐专属备注");
    await d.save(s);
  });
  await narrow.reload();
  await narrow.locator(".current .reportdish").first().click();
  const remarks = narrow.locator("#recipePanel .dish-remarks");
  assert.match(await remarks.innerText(), /最后一行/);
  assert.equal(await narrow.locator("#recipePanel [data-edit]").count(), 0);
  assert.ok(await remarks.evaluate(el => el.scrollWidth <= el.clientWidth));
  await narrow.keyboard.press("Escape");
  const other = narrow.locator('details[data-day="2032-06-17 晚餐"]');
  await other.locator("summary").click();
  await other.locator(".reportdish").first().click();
  assert.match(await remarks.innerText(), /另一餐专属备注/);
  assert.doesNotMatch(await remarks.innerText(), /最后一行/);
  await narrow.locator("#closeRecipe").click();
  console.log("PASS narrow read-only recipe, full notes scoped to meal");

  const solo = await start();
  solo.on("dialog", d => d.accept());
  await select(solo, "order");
  await select(solo, "withdraw:0");
  await solo.locator("#mealIdea").click();
  await solo.locator("#ideaForm textarea").fill("今天用剩菜炒饭");
  await solo.locator("#ideaForm button.primary").click();
  await solo.locator("#mealIdea").filter({hasText:"今天用剩菜炒饭"}).waitFor();
  await role(solo, "阿禾");
  await select(solo, "chef");
  await solo.locator("[form=chefForm]").click();
  await select(solo, "serve");
  await solo.locator("[data-act=cancelServe]").waitFor();
  assert.deepEqual(await solo.evaluate(async () => {
    const d = await import("/src/domain.ts");
    const s = await d.read();
    const m = Object.values(s.meals).find(m => m.idea);
    return [!!m.servedBy, m.menu.length, d.shopping(m,s.recipes).length, s.recipes.length === d.seed().recipes.length];
  }), [true,0,0,true]);
  await select(solo, "home");
  await solo.locator(".current .idea-card").filter({hasText:"今天用剩菜炒饭"}).waitFor();
  console.log("PASS standalone meal idea through serving without catalog or shopping changes");
  assert.deepEqual(errors, []);
} finally {
  await browser.close();
}
