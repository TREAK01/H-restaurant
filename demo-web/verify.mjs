import { chromium } from "playwright-core";
import assert from "node:assert/strict";
const browser = await chromium.launch({ channel: "msedge", headless: true });
try {
  const p = await browser.newPage({ viewport: { width: 1360, height: 920 } });
  const errors = [];
  p.on("pageerror", (e) => errors.push(e.message));
  await p.goto("http://127.0.0.1:5173");
  const act = (x) =>
    p
      .locator('[data-act="' + x + '"]')
      .first()
      .click();
  const role = (x) => p.locator("#who").selectOption(x);
  await p.getByText("任务大厅", { exact: false }).first().waitFor();
  p.setDefaultTimeout(4500);
  await act("order");
  await p.locator('#orderForm input[name=dish][value="1"]').check();
  await p.locator(".catalog").evaluate(el=>el.scrollTop=el.scrollHeight);
  await p.locator("article").evaluate(el=>Promise.all(el.getAnimations().map(a=>a.finished)));
  const checkoutY=await p.locator(".checkout").evaluate(el=>el.getBoundingClientRect().top);
  await p.locator(".catalog").evaluate(el=>el.scrollTop=0);
  assert.equal(await p.locator(".checkout").evaluate(el=>el.getBoundingClientRect().top),checkoutY);
  await p.locator("#cartToggle").click();
  await p.locator(".cart-body").getByText(/番茄炒蛋/).first().waitFor();
  await p.locator("#drafts button").click();
  assert.equal(await p.locator("#cartCount").innerText(),"0");
  await p.locator("#cartToggle").click();
  await p.locator('#orderForm input[name=dish][value="1"]').check();
  await p.locator("#recipeSearch").fill("鸡蛋");
  assert.equal(await p.locator(".vote:visible").count(),2);
  await p.locator('[data-category="主食"]').click();
  assert.equal(await p.locator(".vote:visible").count(),1);
  await p.locator("#recipeSearch").fill("不存在");await p.locator("#noRecipes").waitFor();
  await p.locator("#cartToggle").click();
  await p.locator("#drafts").getByText("香菇青菜").waitFor();
  await p.locator("[name=note]").fill("少油");
  await p.getByText("提交点菜", { exact: true }).click();
  await role("阿禾");
  await act("chef");
  assert.equal(await p.locator(".order-note").count(),1);
  await p.locator(".order-note").getByText(/香菇青菜 · 少油/).waitFor();
  await p.getByText("确认菜单", { exact: true }).click();
  await p.getByText("取消确认",{exact:true}).click();
  await p.getByText("确认菜单",{exact:true}).click();
  await act("messages");
  assert.equal(await p.locator(".msg").count(), 1);
  await act("chef");
  assert.equal(await p.locator(".serve-card,#newMeal").count(),0);
  await p.locator(".work-actions [form=chefForm]").waitFor();
  p.on("dialog",acceptServe);
  function acceptServe(dialog){return dialog.accept()}
  await act("serve");await act("home");p.off("dialog",acceptServe);
  await p.locator(".status").filter({hasText:"已开饭"}).waitFor();
  await act("messages");assert.equal(await p.locator(".msg").filter({hasText:"开饭啦"}).count(),1);
  await role("阿远");
  await p.locator(".msg").first().click();
  await p.locator("#photo").setInputFiles({
    name: "food.svg",
    mimeType: "image/svg+xml",
    buffer: Buffer.from(
      '<svg xmlns="http://www.w3.org/2000/svg" width="8" height="8"><rect width="8" height="8" fill="green"/></svg>',
    ),
  });
  // 浏览器对 SVG 位图的支持不同，以 PNG 验证正常上传路径。
  const png = await p.locator(".appbar").screenshot();
  await p
    .locator("#photo")
    .setInputFiles({ name: "test.png", mimeType: "image/png", buffer: png });
  await p.locator(".photos img").first().waitFor();
  assert.equal(await p.locator("[data-act=finish],.meal-dishes").count(),0);
  await p.locator(".work-actions #photo").waitFor({state:"attached"});
  await p.locator(".required [data-item]").first().check();
  await p.locator(".required [data-item]:checked").waitFor();
  await p.reload();
  await role("阿远");
  await act("messages");
  await p.locator(".msg").first().click();
  await p.locator(".required [data-item]:checked").waitFor();
  assert(await p.locator(".photos img").count());
  await role("小林");
  await act("home");
  await act("new");
  await p.locator("[name=title]").fill("取快递");
  await p.getByRole("button", { name: "发布任务", exact: true }).click();
  await p.getByText("取快递", { exact: true }).click();
  await p.getByText("小林 发布 · 已完成", { exact: true }).waitFor();
  for (const w of [360, 390, 430]) {
    await p.locator("#width").selectOption(String(w));
    assert.equal(
      await p.locator("main").evaluate((e) => e.clientWidth >= e.scrollWidth),
      true,
    );
  }
  assert.equal(await p.locator(".other-meal[open]").count(),0);
  await act("order");
  const upcoming=await p.locator("#activeSlot").inputValue();
  await p.locator('#orderForm input[name=dish][value="0"]').check();
  await p.getByText("提交点菜",{exact:true}).click();
  await p.locator(".current .status").filter({hasText:"已开饭"}).waitFor();
  await p.locator(".other-meal summary").first().click();
  await p.locator(".other-meal .rsvp strong").filter({hasText:"3 人在家吃"}).waitFor();
  const away=p.locator(".other-meal .rsvp [data-act^='attend:1:']").first();
  p.once("dialog",dialog=>dialog.dismiss());
  await away.click();
  await p.locator(".other-meal .rsvp strong").filter({hasText:"3 人在家吃"}).waitFor();
  p.once("dialog",dialog=>dialog.accept());
  await away.click();
  await p.locator(".other-meal .rsvp strong").filter({hasText:"2 人在家吃"}).waitFor();
  p.once("dialog",dialog=>dialog.accept());
  await p.locator(".current [data-act^='end:']").click();
  await p.locator(".current h2").filter({hasText:upcoming}).waitFor();
  await role("阿禾");await act("chef");await p.getByText("历史菜单",{exact:true}).click();
  await p.locator(".record").getByText(/手动结束/).waitFor();
  // 两位兼任成员投同一道计划外菜，只触发一次追加。
  await role("阿远");
  await act("order");
  await p.locator('#orderForm input[name=dish][value="4"]').check();
  await p.getByText("提交点菜", { exact: true }).click();
  await p.locator(".current .reportdish").filter({hasText:"南瓜小米粥"}).waitFor();
  await role("阿禾");
  await act("order");
  await p.locator('#orderForm input[name=dish][value="4"]').check();
  await p.getByText("提交点菜", { exact: true }).click();
  await p
    .locator(".reportdish")
    .filter({ hasText: "南瓜小米粥" })
    .getByText("2 票")
    .waitFor();
  await act("messages");
  assert.equal(
    await p.locator(".msg").filter({ hasText: "新增点菜" }).count(),
    2,
  );
  await act("order");
  await act("withdraw:4");
  await p
    .locator(".vote")
    .filter({ hasText: "南瓜小米粥" })
    .getByText(/1 人想吃/)
    .waitFor();
  await role("小林");
  await act("messages");
  assert.equal(
    await p.locator(".msg").filter({ hasText: "新增点菜" }).count(),
    0,
  );
  await p.locator("#scene").selectOption("long");
  await p.getByText("请把番茄煮软一些", { exact: false }).waitFor();
  await act("exit");
  await p.setViewportSize({ width: 360, height: 780 });
  assert(await p.evaluate(() => document.documentElement.scrollWidth <= 360));
  await role("小林");await act("order");
  await p.locator("#addRecipe").click();
  const recipe=p.locator("#recipeForm");await recipe.locator("[name=name]").fill("白米饭");
  await recipe.getByText("＋ 添加食材").click();
  await recipe.getByLabel("食材名称").fill("大米");
  await recipe.getByLabel("食材每人用量").fill("100");
  await recipe.getByText("＋ 添加调味料").click();
  await recipe.getByLabel("调味料名称").fill("芝麻油");
  await recipe.getByLabel("调味料每人用量").fill("2");
  await recipe.getByLabel("调味料单位").selectOption("ml");
  await recipe.locator("textarea").fill("焖十分钟");
  await recipe.locator("[name=category]").selectOption("主食");
  await recipe.locator("[name=mode]").selectOption("individual");
  await recipe.getByText("保存到总菜谱").click();await p.locator(".vote").filter({hasText:"白米饭"}).waitFor();await p.locator("#recipeSearch").fill("大米");
  const rice=p.locator(".vote:visible").filter({hasText:"白米饭"});await rice.locator(".dish-thumb").click();
  await p.getByText("焖十分钟",{exact:true}).waitFor();
  await p.getByText("2 ml",{exact:true}).waitFor();
  await p.locator("#closeRecipe").click();
  assert.equal(await p.locator("#cartCount").innerText(),"0");
  await rice.locator(".dish-thumb").click({delay:700});
  await recipe.locator("textarea").fill("焖十五分钟");
  await recipe.getByText("保存修改").click();
  p.once("dialog",dialog=>dialog.accept());
  await rice.getByRole("checkbox").check();
  await p.getByText("提交点菜",{exact:true}).click();
  await role("阿远");await act("order");await p.locator("#recipeSearch").fill("白米饭");
  await rice.getByRole("checkbox").check();await rice.getByRole("spinbutton").fill("1.5");
  await p.getByText("提交点菜",{exact:true}).click();await p.getByText("按份 · 共 2.5 份",{exact:true}).waitFor();
  await act("buy");await p.getByText("250 g",{exact:true}).waitFor();assert.equal(await p.locator('[data-item="芝麻油"]').count(),0);
  await act("chef");await p.getByText("白米饭 · 2.5 份",{exact:true}).waitFor();
  assert.equal(await p.locator(".work-heading .menu-badge").count(),0);
  await act("order");await p.locator(".date-pick summary").click();
  await p.locator("#date").fill("2030-05-12");
  await p.locator(".date-pick summary").filter({hasText:"2030-05-12"}).waitFor();
  await rice.getByRole("spinbutton").fill("2");
  assert.equal(await p.locator("#cartCount").innerText(),"0");
  assert.equal(await rice.getByRole("checkbox").isChecked(),false);
  await rice.getByRole("checkbox").check();
  await p.locator("#cartToggle").click();
  await p.locator("#drafts").getByText("白米饭 · 2 份").waitFor();
  await p.locator("#recommend").click();
  await p.locator("#sheet").getByText("取消推荐").first().waitFor();
  assert.equal(await p.locator("#recommendPanel,#availableForm").count(),0);
  assert.equal(await p.locator("#cartCount").innerText(),"1");
  await p.locator("#drafts").getByText("白米饭 · 2 份").waitFor();
  await p.locator("#cartToggle").click();
  await p.locator(".dish-group").filter({hasText:"本餐厨师推荐"}).getByText("白米饭",{exact:true}).waitFor();
  await act("home");await p.getByText(/2030-05-12/).first().waitFor();await p.reload();
  await p.getByText("按份 · 共 2.5 份",{exact:true}).waitFor();
  await act("member");await act("settings");
  for(const [id,name] of [["units","袋"],["categories","凉菜"],["mealTypes","下午茶"]]){
    await p.locator("#"+id+" [name=label]").fill(name);
    await p.locator("#"+id+" button").click();
    await p.locator(".tags span").filter({hasText:name}).waitFor();
  }
  await p.reload();await act("order");
  assert.equal(await p.locator("#date").isVisible(),false);
  await p.locator("#activeSlot").selectOption("下午茶");
  await p.locator(".period summary").click();
  await p.locator("#date").fill("2031-05-01");
  await p.locator(".period summary").filter({hasText:"2031-05-01"}).waitFor();
  assert.equal(await p.locator("#activeSlot").inputValue(),"下午茶");
  await p.locator('[data-category="凉菜"]').click();
  await p.locator("#noRecipes").waitFor();
  await act("buy");
  await role("阿远");
  await p.locator(".work-heading #activeSlot").selectOption("下午茶");
  await p.locator(".work-heading .date-pick summary").click();
  await p.locator("#date").fill("2031-05-02");
  await p.locator(".work-heading summary").filter({hasText:"2031-05-02"}).waitFor();
  assert.equal(await p.locator(".work-heading #activeSlot").inputValue(),"下午茶");
  assert.equal(await p.locator(".work-heading #date").inputValue(),"2031-05-02");
  assert.equal(await p.locator(".work-heading > small").count(),0);
  assert.equal(await p.locator(".work-heading").evaluate(el=>el.scrollWidth<=el.clientWidth),true);
  await role("阿禾");
  await act("chef");await act("duty:1");
  await role("小林");
  assert.equal(await p.locator(".staff-card").count(),2);
  assert.equal(await p.locator("#chefForm,.work-actions").count(),0);
  await p.locator(".staff-card").filter({hasText:"阿禾"}).getByText(/忙碌/).waitFor();
  await act("buy");
  assert.equal(await p.locator(".purchase-team[open]").count(),0);
  await act("openSupply");
  const supply=p.locator("#supplyForm");
  await supply.locator("[name=item]").fill("生抽");
  await supply.locator("[name=amount]").fill("2");
  await supply.locator("[name=unit]").fill("瓶");
  await supply.locator("[name=note]").fill("低盐");
  await supply.locator("button").click();
  await p.locator(".supply-card").getByText("2 瓶").waitFor();
  const homeTag=p.locator(".supply-card").getByRole("button",{name:"家里有"});
  await homeTag.click();
  await p.locator("[data-supply]:checked").waitFor();
  await homeTag.click();
  await p.locator("[data-supply]:not(:checked)").waitFor();
  await p.locator("[data-supply]").check();
  await p.locator(".supply-card").getByText("小林 已买").waitFor();
  await p.locator("[data-supply]").uncheck();
  await p.locator(".supply-card .buyer-name").waitFor({state:"hidden"});
  await role("阿远");await act("duty:1");
  await p.locator("[data-supply]").check();
  await p.locator(".supply-card").getByText(/阿远 已买/).waitFor();
  await act("chef");
  assert.equal(await p.locator(".duty-control [aria-pressed=true]").innerText(),"空闲");
  await p.reload();await act("buy");
  await p.locator(".purchase-team > summary").click();
  await p.locator(".buyer-card .busy").waitFor();
  assert(await p.locator("[data-supply]").isChecked());
  const lifecycle=await p.evaluate(async()=>{
    const d=await import("/src/domain.ts");
    const s=d.seed();
    s.meals={};
    const day=new Date(2026,11,16,11,30);
    const lunch=d.nextMeal(s,day);
    const start=(key)=>{
      s.meals[key]=d.emptyMeal();
      d.confirmMeal(s,key,[0],"阿禾");
      d.serveMeal(s,key,"阿禾",true);
    };
    start(lunch);
    const dinner=d.nextMeal(s,day);
    const end=d.deadline(s,lunch);
    const before=d.expireMeals(s,end-1).length;
    const after=d.expireMeals(s,end).length;
    start(dinner);
    const tomorrow=d.nextMeal(s,day);
    start(tomorrow);
    return [lunch,dinner,tomorrow,before,after,s.meals[dinner].endReason];
  });
  assert.deepEqual(lifecycle,["2026-12-16 午餐","2026-12-16 晚餐","2026-12-17 早餐",0,1,"下一餐开饭"]);
  assert.deepEqual(errors, []);
  console.log(
    "PASS: role flow, confirmation deduplication, photo persistence, household task, isolated scenes, responsive widths",
  );
} finally {
  await browser.close();
}
