import {
  type State,
  type Meal,
  type SupplyOrder,
  shopping,
  requirement,
  quantities,
  dateKey,
} from "./domain";
import { notify, team } from "./workflow";

export const stockTags = ["缺货", "家里有"] as const;
export function markSupply(o: SupplyOrder, who: string, status: string) {
  if (o.archive) return;
  o.buyer = status === "已买" ? who : undefined;
  o.inStockBy = status === "家里有" ? who : undefined;
  o.missingBy = status === "缺货" ? who : undefined;
}
export function recordPurchase(
  s: State,
  m: Meal,
  name: string,
  who: string,
  status: string,
  detail = "",
) {
  if (!["待买", "已买", ...stockTags].includes(status) || m.endedAt || !s.roles[who]) return;
  m.checked = m.checked.filter((x) => x !== name);
  const records = (m.purchases ??= {});
  const day = Object.keys(s.meals).find((k) => s.meals[k] === m);
  if (day)
    s.messages = s.messages.filter(
      (n) => n.key !== day || !(n.topic === "stock/" + name || n.topic === "review/" + name),
    );
  if (status === "待买") {
    delete records["/" + name];
    return;
  }
  records["/" + name] = { status, detail, who, demand: requirement(s, m, name) };
  if (status === "已买" || status === "家里有") m.checked.push(name);
  if (day && status !== "已买")
    notify(
      s,
      day,
      "stock/" + name,
      day + " " + name + " · " + status + (detail ? " · " + detail : ""),
      team(s),
    );
}

export function groupedItems(s: State) {
  const groups = new Map<string, { day: string; amount: string }[]>();
  for (const [day, m] of Object.entries(s.meals)) {
    if (m.endedAt) continue;
    for (const item of shopping(m, s.recipes)) {
      if (item.stage !== "已确认" || m.checked.includes(item.name)) continue;
      const amount = quantities(
        s,
        m,
        item.name,
        item.sources.filter((i) => m.menu.includes(i)),
      );
      if (amount === "无需备料") continue;
      const list = groups.get(item.name) ?? [];
      list.push({ day, amount });
      groups.set(item.name, list);
    }
  }
  return groups;
}
export function combinedAmount(rows: { amount: string }[]) {
  const sums = new Map<string, number>();
  let unknown = false;
  for (const row of rows)
    for (const part of row.amount.split(" + ")) {
      const match = part.match(/^([0-9.]+) (.+)$/);
      if (!match) {
        unknown = true;
        continue;
      }
      const unit = match[2],
        base = unit === "kg" ? "g" : unit === "l" ? "ml" : unit;
      sums.set(base, (sums.get(base) ?? 0) + Number(match[1]) * (base === unit ? 1 : 1000));
    }
  const values = Array.from(sums, ([u, n]) => {
    const big = n >= 1000 && (u === "g" || u === "ml");
    return Number((big ? n / 1000 : n).toFixed(6)) + " " + (big ? (u === "g" ? "kg" : "l") : u);
  });
  if (unknown) values.push("适量");
  return values.join(" + ");
}
export function expireSupplies(s: State) {
  let changed = false;
  for (const o of s.supplies)
    if (!o.buyer && !o.inStockBy && !o.archive && o.expires && o.expires < dateKey(new Date())) {
      o.archive = "已过期";
      changed = true;
    }
  return changed;
}

export function completedBatches(s: State) {
  const batches = new Map<string, { name: string; days: string[] }>();
  for (const [day, m] of Object.entries(s.meals)) {
    if (m.endedAt) continue;
    for (const [key, purchase] of Object.entries(m.purchases ?? {})) {
      if (!purchase.batch || purchase.review || !m.checked.includes(key.slice(1))) continue;
      const id = purchase.batch.id;
      const batch = batches.get(id) ?? { name: key.slice(1), days: [] };
      batch.days.push(day);
      batches.set(id, batch);
    }
  }
  return batches;
}
