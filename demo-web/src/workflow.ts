import type { State, Meal, Recipe, IngredientAmount } from "./domain";
export interface Snapshot {
  recipe: Recipe;
  parts: IngredientAmount[];
  spices: IngredientAmount[];
  note: string;
  image?: string;
}
export interface Purchase {
  status: string;
  detail: string;
  demand: string;
  who: string;
  review?: boolean;
  batch?: { id: string; prior?: Purchase };
}
export const team = (s: State) => Object.keys(s.roles).filter((p) => s.roles[p].length);
export const diners = (m: Meal, people: string[]) =>
  people.filter((p) => (m.attendance[p] ?? "在家吃") === "在家吃").length;
export function freezeRecipes(s: State, m: Meal, ids: number[]) {
  const book = (m.book ??= {});
  for (const i of ids)
    book[i] ??= structuredClone({
      recipe: s.recipes[i],
      parts: s.perServing[i] ?? [],
      spices: s.seasonings[i] ?? [],
      note: s.notes[i] ?? "",
      image: s.images?.[i],
    });
}
export function mealRecipes(s: State, m: Meal) {
  return s.recipes.map((r, i) => m.book?.[i]?.recipe ?? r);
}

export function notify(s: State, key: string, topic: string, text: string, recipients?: string[]) {
  if (recipients && !recipients.length) return;
  const old = s.messages.find((n) => n.key === key && n.topic === topic);
  if (old?.text === text && JSON.stringify(old.recipients) === JSON.stringify(recipients)) return;
  s.messages = s.messages.filter((n) => n !== old);
  s.messages.unshift({ key, topic, text, recipients });
}
export function removeVotes(m: Meal, person: string, only?: number) {
  const removed = m.orders.filter((o) => o.who === person && (only === undefined || o.dish === only));
  m.orders = m.orders.filter((o) => !removed.includes(o));
  m.pending = m.pending.filter((i) => m.orders.some((o) => o.dish === i));
  return removed;
}

export function extraSlot(s: State, now: Date): string | undefined {
  const time = now.getHours() * 60 + now.getMinutes();
  return Object.entries(s.windows ?? {})
    .filter(([name, [a, b]]) => s.mealTypes.includes(name) && a <= time && time < b)
    .sort((a, b) => a[1][0] - b[1][0])[0]?.[0];
}

export function preferences(s: State, person: string, index: number, m: Meal) {
  const dish = m.book?.[index]?.recipe ?? s.recipes[index];
  const text = [
    dish[0],
    dish[1],
    ...(m.book?.[index]?.spices ?? s.seasonings[index] ?? []).map((a) => a.name),
  ].join("、");
  return (s.avoid?.[person] ?? []).filter((a) => text.includes(a));
}
export function library(s: State, who: string, category: string) {
  const dishes = Object.values(s.meals)
    .filter((m) => m.startedAt)
    .sort((a, b) => b.startedAt! - a.startedAt!)
    .flatMap((m) => m.menu);
  if (category === "@fav") return s.favorites?.[who] ?? [];
  if (category === "@recent") return [...new Set(dishes)].slice(0, 12);
  if (category === "@hot") {
    const tally = new Map<number, number>();
    for (const m of Object.values(s.meals))
      for (const o of m.orders) tally.set(o.dish, (tally.get(o.dish) ?? 0) + 1);
    return [...tally.keys()].sort((a, b) => tally.get(b)! - tally.get(a)!).slice(0, 10);
  }
  return undefined;
}
